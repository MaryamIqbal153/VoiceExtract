import os
import shutil
import tempfile
import uuid
from pathlib import Path

import numpy as np
import soundfile as sf
import torch
import torchaudio
from fastapi import FastAPI, File, UploadFile, Form
from fastapi.responses import JSONResponse

# Make sure ffmpeg is available for audio conversion (needed for the .m4a/.ogg
# files your app sends). We reuse the ffmpeg binary that imageio-ffmpeg already
# downloaded for us, instead of making you install ffmpeg separately.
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

from pydub import AudioSegment

app = FastAPI(title="VoiceExtract API v2")

TMP_DIR = Path(tempfile.gettempdir()) / "voiceextract"
TMP_DIR.mkdir(exist_ok=True)

enrolled_speakers = {}  # { speaker_name: {"embedding": np.ndarray} }

print("[startup] Loading models (this reuses what test_models.py already downloaded)...")

from speechbrain.inference.separation import SepformerSeparation
from speechbrain.inference.speaker import EncoderClassifier
import whisper

DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
print(f"[startup] Using device: {DEVICE}")

separator = SepformerSeparation.from_hparams(
    source="speechbrain/sepformer-whamr16k",
    savedir="pretrained_models/sepformer-whamr16k",
    run_opts={"device": DEVICE},
)

speaker_encoder = EncoderClassifier.from_hparams(
    source="speechbrain/spkrec-ecapa-voxceleb",
    savedir="pretrained_models/spkrec-ecapa-voxceleb",
    run_opts={"device": DEVICE},
)

whisper_model = whisper.load_model("base", device=DEVICE)

print("[startup] All models loaded. Ready.")

TARGET_SR = 16000

def _save_upload_as_wav(upload_bytes: bytes, original_filename: str) -> str:
    """Convert whatever format was uploaded (m4a/ogg/wav/...) into a 16kHz
    mono wav file on disk, and return its path."""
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


def _embed(wav_path: str) -> np.ndarray:
    """Turn a wav file into a voiceprint (a list of numbers representing
    that voice's characteristics)."""
    data, fs = sf.read(wav_path, dtype="float32", always_2d=False)
    signal = torch.from_numpy(data).unsqueeze(0)  # shape: [1, num_samples]
    if fs != TARGET_SR:
        signal = torchaudio.functional.resample(signal, fs, TARGET_SR)
    with torch.no_grad():
        emb = speaker_encoder.encode_batch(signal.to(DEVICE))
    return emb.squeeze().detach().cpu().numpy()


def _cosine(a: np.ndarray, b: np.ndarray) -> float:
    """How similar two voiceprints are: 1.0 = identical voice, 0 = unrelated."""
    return float(np.dot(a, b) / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-8))

@app.get("/")
def root():
    return {"message": "VoiceExtract API v2 is running!", "device": DEVICE}


@app.post("/enroll")
async def enroll_speaker(
    speaker_name: str = Form(...),
    audio: UploadFile = File(...),
):
    contents = await audio.read()
    wav_path = _save_upload_as_wav(contents, audio.filename)
    embedding = _embed(wav_path)

    enrolled_speakers[speaker_name] = {"embedding": embedding}

    return JSONResponse({
        "status": "success",
        "message": f"Speaker '{speaker_name}' enrolled successfully",
        "speaker_id": speaker_name,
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

    # split the mixture into estimated separate voices
    mix_data, mix_fs = sf.read(mixture_wav, dtype="float32", always_2d=False)
    mix_tensor = torch.from_numpy(mix_data).unsqueeze(0)  # shape: [1, num_samples]
    if mix_fs != TARGET_SR:
        mix_tensor = torchaudio.functional.resample(mix_tensor, mix_fs, TARGET_SR)
    with torch.no_grad():
        est_sources = separator.separate_batch(mix_tensor.to(DEVICE))  # shape [1, T, n_src] 
    n_src = est_sources.shape[-1]

    target_embedding = enrolled_speakers[speaker_name]["embedding"]

    best_score, best_path = -1.0, None
    candidate_paths = []
    for i in range(n_src):
        cand_path = str(TMP_DIR / f"{uuid.uuid4().hex}_src{i}.wav")
        sf.write(cand_path, est_sources[:, :, i].squeeze().detach().cpu().numpy(), TARGET_SR)
        candidate_paths.append(cand_path)
        score = _cosine(_embed(cand_path), target_embedding)
        if score > best_score:
            best_score, best_path = score, cand_path

    # transcribe the winning stream
    ur_result = whisper_model.transcribe(best_path, language="ur", task="transcribe")
    en_result = whisper_model.transcribe(best_path, language="ur", task="translate")

    for p in candidate_paths:
        if p != best_path:
            Path(p).unlink(missing_ok=True)

    return JSONResponse({
        "status": "success",
        "speaker": speaker_name,
        "transcript": ur_result.get("text", "").strip(),
        "transcript_en": en_result.get("text", "").strip(),
        "speaker_match_confidence": round(best_score, 3),
        "num_speakers_detected": n_src,
        "language": "Urdu",
        "audio_duration": round(duration_sec, 2),
        "model_note": "Pretrained English-trained separation model (interim integration, not yet fine-tuned on Urdu speech).",
    })

@app.get("/speakers")
def get_speakers():
    return {"speakers": list(enrolled_speakers.keys())}


if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)