"""
VoiceExtract Backend — v3 (Target Speaker Extraction with PS4)
----------------------------------------------------------------
This replaces the v2 pipeline (blind SepFormer separation + post-hoc
speaker matching) with a real target speaker extraction (TSE) model: PS4
(BSRNN separator + ECAPA-TDNN speaker encoder), fine-tuned on synthetic
Urdu mixtures.

WHY THIS IS DIFFERENT FROM v2:
  v2 split every mixture into a FIXED number of streams (2) and picked
  whichever one matched the enrolled speaker. That only works for exactly
  2 speakers, which was never the right fit for "extract one voice from a
  crowded place."
  PS4 takes the mixture AND the enrolled speaker's voice together, and
  outputs directly the one target voice — it never needs to know or count
  how many other people are in the mixture. This is the architecturally
  correct approach the project's original proposal called for.

CONFIDENCE SCORE: PS4's own internal speaker encoder isn't easily reused
standalone from outside the model, so we keep the existing, already-proven
SpeechBrain ECAPA-TDNN model purely as an independent quality check: after
PS4 extracts a voice, we embed both the enrollment sample and the
extracted result with ECAPA-TDNN and report their cosine similarity. PS4
does the extraction; ECAPA-TDNN independently verifies it.
"""

import os
import re
import shutil
import tempfile
import uuid
from pathlib import Path

import numpy as np
import soundfile as sf
import torch
import torchaudio
from fastapi import FastAPI, File, UploadFile, Form
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from fastapi.responses import FileResponse

# ---------------------------------------------------------------------------
# 0. ffmpeg setup (unchanged from v2)
# ---------------------------------------------------------------------------
def _ensure_ffmpeg_on_path():
    try:
        import imageio_ffmpeg
        src = imageio_ffmpeg.get_ffmpeg_exe()
        bin_dir = os.path.dirname(src)
        target_name = "ffmpeg.exe" if os.name == "nt" else "ffmpeg"
        target = os.path.join(bin_dir, target_name)
        if not os.path.exists(target):
            shutil.copy(src, target)
        if bin_dir not in os.environ["PATH"]:
            os.environ["PATH"] = bin_dir + os.pathsep + os.environ["PATH"]
        print(f"[startup] ffmpeg ready at: {target}")
    except Exception as e:
        print(f"[startup] WARNING: ffmpeg auto-setup failed ({e})")

_ensure_ffmpeg_on_path()

from pydub import AudioSegment  # noqa: E402

app = FastAPI(title="VoiceExtract API v3 (PS4 Target Speaker Extraction)")

# CORS — needed so the Flutter web build (Chrome) can reach this backend.
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

TMP_DIR = Path(tempfile.gettempdir()) / "voiceextract"
TMP_DIR.mkdir(exist_ok=True)

# ---------------------------------------------------------------------------
# Persistent speaker storage: each speaker = <name>.wav + <name>.npy on disk
# ---------------------------------------------------------------------------
SPEAKER_DIR = Path(__file__).resolve().parent / "data" / "speakers"
SPEAKER_DIR.mkdir(parents=True, exist_ok=True)


def _safe_name(name: str) -> str:
    """Keep only letters, digits, _ and - so the name is safe as a filename."""
    return re.sub(r"[^a-zA-Z0-9_\-]", "_", name.strip())


def _load_saved_speakers() -> dict:
    """Rebuild the speaker list from disk each time the server starts."""
    loaded = {}
    for npy_file in SPEAKER_DIR.glob("*.npy"):
        wav_file = SPEAKER_DIR / f"{npy_file.stem}.wav"
        if wav_file.exists():
            loaded[npy_file.stem] = {
                "embedding": np.load(npy_file),
                "enroll_wav": str(wav_file),
            }
    return loaded


enrolled_speakers = _load_saved_speakers()
print(f"[startup] Loaded {len(enrolled_speakers)} saved speaker(s) from disk")

TARGET_SR = 16000

# ---------------------------------------------------------------------------
# 1. Load models
# ---------------------------------------------------------------------------
print("[startup] Loading models...")

from speechbrain.inference.speaker import EncoderClassifier
import whisper
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from inference import BSRNN  # this is the PS4 model code, must sit next to main.py

DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
print(f"[startup] Using device: {DEVICE}")

# --- PS4: the actual target speaker extractor ---
ps4_model = BSRNN(
    feat_type="consistent", feature_dim=128, num_repeat=6, spk_emb_dim=192,
    spk_fuse_type="multiply", multi_fuse=False, spk_model="ECAPA_TDNN_GLOB_c512",
    sr=TARGET_SR, win=512, stride=128,
    spk_args={"feat_dim": 80, "embed_dim": 192, "pooling_func": "ASTP"},
    spk_model_freeze=True, use_spk_transform=False, joint_training=True,
    multi_task=False, spk_feat=False,
)
_ps4_ckpt_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ps4_finetuned_urdu_v2_epoch6.pt")
_ps4_state = torch.load(_ps4_ckpt_path, map_location="cpu")
ps4_model.load_state_dict(_ps4_state, strict=False)
ps4_model = ps4_model.to(DEVICE)
ps4_model.eval()
print("[startup] PS4 (fine-tuned, Urdu) target speaker extractor loaded")

# --- ECAPA-TDNN: kept only for the independent confidence check ---
speaker_encoder = EncoderClassifier.from_hparams(
    source="speechbrain/spkrec-ecapa-voxceleb",
    savedir="pretrained_models/spkrec-ecapa-voxceleb",
    run_opts={"device": DEVICE},
)

# --- Whisper: transcription, unchanged from v2 ---
whisper_model = whisper.load_model("base", device=DEVICE)

print("[startup] All models loaded. Ready.")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def _save_upload_as_wav(upload_bytes: bytes, original_filename: str) -> str:
    """Convert whatever format was uploaded into a 16kHz mono wav file."""
    suffix = Path(original_filename).suffix or ".m4a"
    raw_path = TMP_DIR / f"{uuid.uuid4().hex}{suffix}"
    with open(raw_path, "wb") as f:
        f.write(upload_bytes)

    wav_path = TMP_DIR / f"{uuid.uuid4().hex}.wav"
    audio = AudioSegment.from_file(raw_path)
    audio = audio.set_frame_rate(TARGET_SR).set_channels(1)
    audio.export(wav_path, format="wav")

    raw_path.unlink(missing_ok=True)
    return str(wav_path)


def _load_tensor(wav_path: str) -> torch.Tensor:
    """Load a 16kHz mono wav as a [1, T] float tensor, ready for PS4."""
    data, fs = sf.read(wav_path, dtype="float32", always_2d=False)
    signal = torch.from_numpy(data).unsqueeze(0)
    if fs != TARGET_SR:
        signal = torchaudio.functional.resample(signal, fs, TARGET_SR)
    return signal


def _embed(wav_path: str) -> np.ndarray:
    """ECAPA-TDNN voiceprint — used only for the confidence check now."""
    signal = _load_tensor(wav_path)
    with torch.no_grad():
        emb = speaker_encoder.encode_batch(signal.to(DEVICE))
    return emb.squeeze().detach().cpu().numpy()


def _cosine(a: np.ndarray, b: np.ndarray) -> float:
    return float(np.dot(a, b) / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-8))


# ---------------------------------------------------------------------------
# Routes
# ---------------------------------------------------------------------------
@app.get("/")
def root():
    return {"message": "VoiceExtract API v3 (PS4) is running!", "device": DEVICE}


@app.post("/enroll")
async def enroll_speaker(
    speaker_name: str = Form(...),
    audio: UploadFile = File(...),
):
    safe = _safe_name(speaker_name)
    if not safe:
        return JSONResponse(
            {"status": "error", "message": "Invalid speaker name"}, status_code=400
        )

    contents = await audio.read()
    tmp_wav = _save_upload_as_wav(contents, audio.filename)
    embedding = _embed(tmp_wav)

    # Save permanently: the audio as <name>.wav, the voiceprint as <name>.npy
    final_wav = SPEAKER_DIR / f"{safe}.wav"
    shutil.copyfile(tmp_wav, final_wav)
    os.remove(tmp_wav)
    np.save(SPEAKER_DIR / f"{safe}.npy", embedding)

    is_update = safe in enrolled_speakers
    enrolled_speakers[safe] = {
        "embedding": embedding,
        "enroll_wav": str(final_wav),
    }

    return JSONResponse({
        "status": "success",
        "message": f"Speaker '{safe}' {'updated' if is_update else 'enrolled successfully'}",
        "speaker_id": safe,
    })


@app.post("/extract")
async def extract_voice(
    speaker_name: str = Form(...),
    audio: UploadFile = File(...),
):
    if speaker_name not in enrolled_speakers:
        return JSONResponse(
            {"status": "error", "message": f"Speaker '{speaker_name}' is not enrolled"},
            status_code=400,
        )

    contents = await audio.read()
    mixture_wav = _save_upload_as_wav(contents, audio.filename)

    info = sf.info(mixture_wav)
    duration_sec = info.frames / info.samplerate

    enrolled = enrolled_speakers[speaker_name]
    mixture_tensor = _load_tensor(mixture_wav).to(DEVICE)
    enroll_tensor = _load_tensor(enrolled["enroll_wav"]).to(DEVICE)

    # This is the actual target speaker extraction — one direct call,
    # no separation into a fixed number of streams, no matching step.
    with torch.no_grad():
        extracted_tensor, _ = ps4_model(mixture_tensor, enroll_tensor)

    extracted_path = str(TMP_DIR / f"{uuid.uuid4().hex}_extracted.wav")
    sf.write(extracted_path, extracted_tensor.squeeze(0).cpu().numpy(), TARGET_SR)

    # Independent confidence check via the (separate, already-proven) ECAPA-TDNN model
    extracted_embedding = _embed(extracted_path)
    match_confidence = _cosine(extracted_embedding, enrolled["embedding"])

    # Transcribe the extracted result
    ur_result = whisper_model.transcribe(extracted_path, language="ur", task="transcribe")
    en_result = whisper_model.transcribe(extracted_path, language="ur", task="translate")

    return JSONResponse({
        "status": "success",
        "speaker": speaker_name,
        "transcript": ur_result.get("text", "").strip(),
        "transcript_en": en_result.get("text", "").strip(),
        "speaker_match_confidence": round(match_confidence, 3),
        "language": "Urdu",
        "audio_duration": round(duration_sec, 2),
        "extracted_audio_filename": Path(extracted_path).name,
        "enrollment_audio_filename": Path(enrolled["enroll_wav"]).name,
        "model_note": "PS4 target speaker extraction, fine-tuned on synthetic Urdu mixtures "
                       "(5,500 mixtures, 6 epochs).",
    })


@app.get("/speakers")
def get_speakers():
    return {"speakers": list(enrolled_speakers.keys())}


@app.get("/audio/{filename}")
def get_audio(filename: str):
    name = Path(filename).name   # blocks tricks like ../../
    for folder in (TMP_DIR, SPEAKER_DIR):
        candidate = folder / name
        if candidate.is_file():
            return FileResponse(str(candidate), media_type="audio/wav")
    return JSONResponse({"status": "error", "message": "File not found"}, status_code=404)


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)