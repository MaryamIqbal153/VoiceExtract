"""
VoiceExtract Backend — v4 (PS4 target speaker extraction + REST API service)
-----------------------------------------------------------------------------
What is new in v4 compared with v3:
  * /v1 routes: a clean, documented API that other apps can call
  * API keys (X-API-Key header); every key owns its own private speakers
  * Persistent speakers on disk (data/speakers/...)
  * Model lock + threadpool: two requests can no longer crash the models
  * Translation is OPTIONAL (?translate=true) because it is a full 2nd Whisper pass
  * Temp files are cleaned up automatically
  * Old routes (/enroll, /extract, /speakers, /audio) still work, so the
    Flutter app from the 60% milestone keeps working unchanged.

Open http://localhost:8000/docs for the automatic API documentation.
"""

import os
import re
import sys
import time
import json
import shutil
import tempfile
import threading
import uuid
from pathlib import Path

import numpy as np
import soundfile as sf
import torch
import torchaudio
from fastapi import FastAPI, File, UploadFile, Form, Query, Depends, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, FileResponse
from fastapi.security import APIKeyHeader
from starlette.background import BackgroundTask


# ---------------------------------------------------------------------------
# 0. ffmpeg setup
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

app = FastAPI(
    title="VoiceExtract API v4",
    description=(
        "Target speaker extraction as a service. Enroll a voice once, then send "
        "noisy audio and get back only that person's speech (as audio or as text).\n\n"
        "Click **Authorize** and paste your API key to try the /v1 endpoints."
    ),
    version="4.0",
)

# CORS — needed so the Flutter web build (Chrome) can reach this backend.
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["X-Match-Confidence", "X-Processing-Seconds"],
)

# ---------------------------------------------------------------------------
# Folders and settings
# ---------------------------------------------------------------------------
TMP_DIR = Path(tempfile.gettempdir()) / "voiceextract"
TMP_DIR.mkdir(exist_ok=True)

DATA_DIR = Path(__file__).resolve().parent / "data"
SPEAKER_DIR = DATA_DIR / "speakers"          # legacy (Flutter app) speakers live here
USERS_DIR = SPEAKER_DIR / "users"            # one sub-folder per API-key owner
KEYS_FILE = DATA_DIR / "api_keys.json"       # {"vx_key...": "owner_name"}
SPEAKER_DIR.mkdir(parents=True, exist_ok=True)
USERS_DIR.mkdir(parents=True, exist_ok=True)

TARGET_SR = 16000
MAX_UPLOAD_MB = 25

# Only one request may use the models at a time (they are not thread-safe).
MODEL_LOCK = threading.Lock()


def _safe_name(name: str) -> str:
    """Keep only letters, digits, _ and - so the name is safe as a filename."""
    return re.sub(r"[^a-zA-Z0-9_\-]", "_", name.strip())


def _rm(path):
    try:
        Path(path).unlink(missing_ok=True)
    except Exception:
        pass


def _cleanup_tmp(max_age_seconds: int = 3600):
    """Delete temp files older than max_age_seconds."""
    now = time.time()
    for p in TMP_DIR.glob("*"):
        try:
            if p.is_file() and now - p.stat().st_mtime > max_age_seconds:
                p.unlink()
        except Exception:
            pass


_cleanup_tmp()

# ---------------------------------------------------------------------------
# 1. Load models
# ---------------------------------------------------------------------------
print("[startup] Loading models...")

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

DEVICE = "cuda" if torch.cuda.is_available() else "cpu"
print(f"[startup] Using device: {DEVICE}")

import whisper

# --- Whisper: speech to text -------------------------------------------------
# IMPORTANT: this block must stay BEFORE the speechbrain import below.
# SpeechBrain registers "lazy" modules (e.g. k2_fsa) that break when the
# transformers library scans the loaded modules during its own import.
#
# Default: our fine-tuned Urdu whisper-small (backend/models/whisper_urdu_best).
# To force the original base model, start the server with:  set WHISPER_MODEL=base
WHISPER_DIR = Path(__file__).resolve().parent / "models" / "whisper_urdu_best"
whisper_mode = "base"
hf_processor = None
hf_whisper = None
_base_whisper = None

if os.environ.get("WHISPER_MODEL", "finetuned").lower() == "finetuned" and WHISPER_DIR.is_dir():
    try:
        import transformers
        from transformers import WhisperProcessor, WhisperForConditionalGeneration
        transformers.logging.set_verbosity_error()
        hf_processor = WhisperProcessor.from_pretrained(str(WHISPER_DIR))
        hf_whisper = WhisperForConditionalGeneration.from_pretrained(str(WHISPER_DIR)).to(DEVICE).eval()
        hf_whisper.config.use_cache = True
        whisper_mode = "finetuned"
    except Exception as e:
        print(f"[startup] WARNING: could not load the fine-tuned Whisper ({e}); using whisper base instead")

if whisper_mode == "base":
    _base_whisper = whisper.load_model("base", device=DEVICE)
print(f"[startup] Whisper mode: {whisper_mode}")

# --- Everything below may import speechbrain ---
from speechbrain.inference.speaker import EncoderClassifier
from inference import BSRNN  # PS4 model code, must sit next to main.py

ps4_model = BSRNN(
    feat_type="consistent", feature_dim=128, num_repeat=6, spk_emb_dim=192,
    spk_fuse_type="multiply", multi_fuse=False, spk_model="ECAPA_TDNN_GLOB_c512",
    sr=TARGET_SR, win=512, stride=128,
    spk_args={"feat_dim": 80, "embed_dim": 192, "pooling_func": "ASTP"},
    spk_model_freeze=True, use_spk_transform=False, joint_training=True,
    multi_task=False, spk_feat=False,
)
_ps4_ckpt_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "ps4_finetuned_urdu_v3_epoch3.pt")
_ps4_state = torch.load(_ps4_ckpt_path, map_location="cpu")
ps4_model.load_state_dict(_ps4_state, strict=False)
ps4_model = ps4_model.to(DEVICE)
ps4_model.eval()
print("[startup] PS4 (fine-tuned, Urdu) target speaker extractor loaded")

speaker_encoder = EncoderClassifier.from_hparams(
    source="speechbrain/spkrec-ecapa-voxceleb",
    savedir="pretrained_models/spkrec-ecapa-voxceleb",
    run_opts={"device": DEVICE},
)

print("[startup] All models loaded. Ready.")


# ---------------------------------------------------------------------------
# Audio helpers
# ---------------------------------------------------------------------------
def _save_upload_as_wav(upload_bytes: bytes, original_filename: str) -> str:
    """Convert whatever format was uploaded into a 16kHz mono wav file."""
    suffix = Path(original_filename or "").suffix or ".m4a"
    raw_path = TMP_DIR / f"{uuid.uuid4().hex}{suffix}"
    with open(raw_path, "wb") as f:
        f.write(upload_bytes)
    wav_path = TMP_DIR / f"{uuid.uuid4().hex}.wav"
    try:
        audio = AudioSegment.from_file(raw_path)
        audio = audio.set_frame_rate(TARGET_SR).set_channels(1)
        audio.export(wav_path, format="wav")
    finally:
        raw_path.unlink(missing_ok=True)
    return str(wav_path)


def _upload_to_wav(upload: UploadFile) -> str:
    """Read an uploaded file, validate it, and convert it to a 16kHz mono wav."""
    contents = upload.file.read()
    if not contents:
        raise HTTPException(status_code=400, detail="Uploaded audio file is empty")
    if len(contents) > MAX_UPLOAD_MB * 1024 * 1024:
        raise HTTPException(status_code=413, detail=f"File too large (max {MAX_UPLOAD_MB} MB)")
    try:
        return _save_upload_as_wav(contents, upload.filename)
    except Exception:
        raise HTTPException(status_code=400, detail="Could not decode the audio file")


def _load_tensor(wav_path: str) -> torch.Tensor:
    data, fs = sf.read(wav_path, dtype="float32", always_2d=False)
    signal = torch.from_numpy(data).unsqueeze(0)
    if fs != TARGET_SR:
        signal = torchaudio.functional.resample(signal, fs, TARGET_SR)
    return signal


def _embed(wav_path: str) -> np.ndarray:
    """ECAPA-TDNN voiceprint. Caller must hold MODEL_LOCK."""
    signal = _load_tensor(wav_path)
    with torch.no_grad():
        emb = speaker_encoder.encode_batch(signal.to(DEVICE))
    return emb.squeeze().detach().cpu().numpy()


def _cosine(a: np.ndarray, b: np.ndarray) -> float:
    return float(np.dot(a, b) / (np.linalg.norm(a) * np.linalg.norm(b) + 1e-8))


def _get_base_whisper():
    """The original whisper-base, loaded only when it is really needed (e.g. translation)."""
    global _base_whisper
    if _base_whisper is None:
        _base_whisper = whisper.load_model("base", device=DEVICE)
    return _base_whisper


def _transcribe_hf(wav_path: str, language: str) -> str:
    """Transcribe with the fine-tuned model. Long audio is cut into 28 s windows."""
    audio, _ = sf.read(wav_path, dtype="float32", always_2d=False)
    if audio.ndim > 1:
        audio = audio.mean(axis=1)
    window = 28 * TARGET_SR
    pieces = []
    for start in range(0, len(audio), window):
        part = audio[start:start + window]
        if len(part) < TARGET_SR // 4:      # ignore a tiny leftover
            continue
        feats = hf_processor.feature_extractor(
            part, sampling_rate=TARGET_SR, return_tensors="pt"
        ).input_features.to(DEVICE)
        with torch.no_grad():
            ids = hf_whisper.generate(
                input_features=feats, language=language, task="transcribe",
                max_new_tokens=200, use_cache=True,
            )
        pieces.append(hf_processor.batch_decode(ids, skip_special_tokens=True)[0].strip())
    return " ".join(p for p in pieces if p)


def _transcribe(wav_path: str, language: str, task: str) -> str:
    # The fine-tuned model only knows Urdu transcription, so translation uses whisper-base.
    if task == "transcribe" and whisper_mode == "finetuned":
        return _transcribe_hf(wav_path, language)
    return _get_base_whisper().transcribe(wav_path, language=language, task=task).get("text", "").strip()


# ---------------------------------------------------------------------------
# Speaker storage (works on any folder, so each API-key owner gets their own)
# ---------------------------------------------------------------------------
def _list_speakers(folder: Path) -> list:
    return sorted(
        p.stem for p in folder.glob("*.npy") if (folder / f"{p.stem}.wav").exists()
    )


def _get_speaker(folder: Path, name: str):
    safe = _safe_name(name)
    npy, wav = folder / f"{safe}.npy", folder / f"{safe}.wav"
    if safe and npy.exists() and wav.exists():
        return {"embedding": np.load(npy), "enroll_wav": str(wav)}
    return None


def _save_speaker(folder: Path, name: str, upload: UploadFile):
    """Enroll (or overwrite) a speaker. Returns (safe_name, was_update)."""
    safe = _safe_name(name)
    if not safe:
        raise HTTPException(status_code=400, detail="Invalid speaker name")
    tmp_wav = _upload_to_wav(upload)
    try:
        with MODEL_LOCK:
            embedding = _embed(tmp_wav)
        is_update = (folder / f"{safe}.npy").exists()
        shutil.copyfile(tmp_wav, folder / f"{safe}.wav")
        np.save(folder / f"{safe}.npy", embedding)
    finally:
        _rm(tmp_wav)
    return safe, is_update


def _delete_speaker(folder: Path, name: str) -> bool:
    safe = _safe_name(name)
    npy, wav = folder / f"{safe}.npy", folder / f"{safe}.wav"
    existed = npy.exists() or wav.exists()
    _rm(npy)
    _rm(wav)
    return existed


print(f"[startup] {len(_list_speakers(SPEAKER_DIR))} legacy speaker(s) found on disk")


# ---------------------------------------------------------------------------
# The core pipeline: extract -> verify -> (optionally) transcribe
# ---------------------------------------------------------------------------
def _run_pipeline(mixture_wav, enrolled, transcribe=True, translate=False, language="ur"):
    started = time.perf_counter()
    info = sf.info(mixture_wav)
    duration_sec = info.frames / info.samplerate

    mixture_tensor = _load_tensor(mixture_wav).to(DEVICE)
    # Training mixtures were peak-normalised to 0.9. Very quiet (or very loud)
    # recordings, e.g. from a laptop mic, confuse the model, so match that level.
    peak = mixture_tensor.abs().max()
    if peak > 1e-4:
        mixture_tensor = mixture_tensor / peak * 0.9
    enroll_tensor = _load_tensor(enrolled["enroll_wav"]).to(DEVICE)
    extracted_path = str(TMP_DIR / f"{uuid.uuid4().hex}_extracted.wav")
    text, text_en = None, None

    with MODEL_LOCK:
        with torch.no_grad():
            extracted_tensor, _ = ps4_model(mixture_tensor, enroll_tensor)
        sf.write(extracted_path, extracted_tensor.squeeze(0).cpu().numpy(), TARGET_SR)

        # Independent confidence check (ECAPA-TDNN)
        confidence = _cosine(_embed(extracted_path), enrolled["embedding"])

        if transcribe:
            text = _transcribe(extracted_path, language, "transcribe")
            if translate:
                text_en = _transcribe(extracted_path, language, "translate")

    return {
        "extracted_path": extracted_path,
        "confidence": round(confidence, 3),
        "duration": round(duration_sec, 2),
        "text": text,
        "text_en": text_en,
        "seconds": round(time.perf_counter() - started, 2),
    }


# ---------------------------------------------------------------------------
# API keys
# ---------------------------------------------------------------------------
api_key_header = APIKeyHeader(name="X-API-Key", auto_error=False)


def _load_keys() -> dict:
    if KEYS_FILE.exists():
        try:
            return json.loads(KEYS_FILE.read_text(encoding="utf-8"))
        except Exception:
            return {}
    return {}


def require_api_key(key: str = Depends(api_key_header)) -> str:
    """Returns the owner name for a valid key, otherwise answers 401."""
    owner = _load_keys().get(key) if key else None
    if not owner:
        raise HTTPException(status_code=401, detail="Missing or invalid API key")
    return owner


def _owner_dir(owner: str) -> Path:
    d = USERS_DIR / _safe_name(owner)
    d.mkdir(parents=True, exist_ok=True)
    return d


# ===========================================================================
# NEW: /v1 API (needs an API key)
# ===========================================================================
@app.get("/v1/me", tags=["v1"], summary="Check that your API key works")
def v1_me(owner: str = Depends(require_api_key)):
    return {"owner": owner, "speakers": _list_speakers(_owner_dir(owner)), "device": DEVICE}


@app.post("/v1/speakers", tags=["v1"], summary="Enroll (or overwrite) a speaker")
def v1_enroll(
    speaker_name: str = Form(...),
    audio: UploadFile = File(...),
    owner: str = Depends(require_api_key),
):
    safe, is_update = _save_speaker(_owner_dir(owner), speaker_name, audio)
    return {
        "status": "success",
        "speaker_id": safe,
        "message": f"Speaker '{safe}' {'updated' if is_update else 'enrolled'}",
    }


@app.get("/v1/speakers", tags=["v1"], summary="List your enrolled speakers")
def v1_list(owner: str = Depends(require_api_key)):
    return {"speakers": _list_speakers(_owner_dir(owner))}


@app.delete("/v1/speakers/{speaker_name}", tags=["v1"], summary="Delete a speaker and their voice data")
def v1_delete(speaker_name: str, owner: str = Depends(require_api_key)):
    if not _delete_speaker(_owner_dir(owner), speaker_name):
        raise HTTPException(status_code=404, detail="Speaker not found")
    return {"status": "deleted", "speaker_id": _safe_name(speaker_name)}


@app.post("/v1/extract", tags=["v1"], summary="Return only the target speaker's voice as a wav file")
def v1_extract(
    speaker_name: str = Form(...),
    audio: UploadFile = File(...),
    owner: str = Depends(require_api_key),
):
    enrolled = _get_speaker(_owner_dir(owner), speaker_name)
    if enrolled is None:
        raise HTTPException(status_code=404, detail=f"Speaker '{speaker_name}' is not enrolled")
    mixture_wav = _upload_to_wav(audio)
    try:
        result = _run_pipeline(mixture_wav, enrolled, transcribe=False)
    finally:
        _rm(mixture_wav)
    return FileResponse(
        result["extracted_path"],
        media_type="audio/wav",
        filename="extracted.wav",
        headers={
            "X-Match-Confidence": str(result["confidence"]),
            "X-Processing-Seconds": str(result["seconds"]),
        },
        background=BackgroundTask(_rm, result["extracted_path"]),
    )


@app.post("/v1/transcribe", tags=["v1"], summary="Extract the target speaker and return their speech as text")
def v1_transcribe(
    speaker_name: str = Form(...),
    audio: UploadFile = File(...),
    translate: bool = Query(False, description="Also return an English translation (slower)"),
    language: str = Query("ur", description="Spoken language code, e.g. ur, en"),
    owner: str = Depends(require_api_key),
):
    enrolled = _get_speaker(_owner_dir(owner), speaker_name)
    if enrolled is None:
        raise HTTPException(status_code=404, detail=f"Speaker '{speaker_name}' is not enrolled")
    mixture_wav = _upload_to_wav(audio)
    try:
        result = _run_pipeline(mixture_wav, enrolled, transcribe=True, translate=translate, language=language)
    finally:
        _rm(mixture_wav)
    _rm(result["extracted_path"])
    return {
        "status": "success",
        "speaker": _safe_name(speaker_name),
        "text": result["text"],
        "text_en": result["text_en"],
        "speaker_match_confidence": result["confidence"],
        "audio_duration": result["duration"],
        "processing_seconds": result["seconds"],
        "language": language,
        "asr_model": whisper_mode,
    }


# ===========================================================================
# OLD routes: used by the Flutter app (no API key, same responses as v3)
# ===========================================================================
@app.get("/", tags=["legacy"])
def root():
    return {"message": "VoiceExtract API v4 is running!", "device": DEVICE, "asr_model": whisper_mode, "docs": "/docs"}


@app.post("/enroll", tags=["legacy"])
def enroll_speaker(speaker_name: str = Form(...), audio: UploadFile = File(...)):
    safe, is_update = _save_speaker(SPEAKER_DIR, speaker_name, audio)
    return JSONResponse({
        "status": "success",
        "message": f"Speaker '{safe}' {'updated' if is_update else 'enrolled successfully'}",
        "speaker_id": safe,
    })


@app.post("/extract", tags=["legacy"])
def extract_voice(speaker_name: str = Form(...), audio: UploadFile = File(...)):
    enrolled = _get_speaker(SPEAKER_DIR, speaker_name)
    if enrolled is None:
        return JSONResponse(
            {"status": "error", "message": f"Speaker '{speaker_name}' is not enrolled"},
            status_code=400,
        )
    _cleanup_tmp()
    mixture_wav = _upload_to_wav(audio)
    try:
        result = _run_pipeline(mixture_wav, enrolled, transcribe=True, translate=True)
    finally:
        _rm(mixture_wav)

    return JSONResponse({
        "status": "success",
        "speaker": speaker_name,
        "transcript": result["text"],
        "transcript_en": result["text_en"],
        "speaker_match_confidence": result["confidence"],
        "language": "Urdu",
        "audio_duration": result["duration"],
        "processing_seconds": result["seconds"],
        "asr_model": whisper_mode,
        "extracted_audio_filename": Path(result["extracted_path"]).name,
        "enrollment_audio_filename": Path(enrolled["enroll_wav"]).name,
        "model_note": "PS4 target speaker extraction, fine-tuned on synthetic Urdu mixtures.",
    })


@app.get("/speakers", tags=["legacy"])
def get_speakers():
    return {"speakers": _list_speakers(SPEAKER_DIR)}


@app.delete("/speakers/{speaker_name}", tags=["legacy"])
def delete_legacy_speaker(speaker_name: str):
    """Used by the Flutter app: permanently removes a speaker's voice sample and voiceprint."""
    if not _delete_speaker(SPEAKER_DIR, speaker_name):
        return JSONResponse({"status": "error", "message": "Speaker not found"}, status_code=404)
    return {"status": "deleted", "speaker_id": _safe_name(speaker_name)}


@app.get("/audio/{filename}", tags=["legacy"])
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