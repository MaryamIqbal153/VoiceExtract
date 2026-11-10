"""
VoiceExtract dictation client (v2)
----------------------------------
Listens to your microphone in short chunks, sends each chunk to the VoiceExtract
API (/v1/transcribe), and pastes the returned text into the window you chose
(Word, Notepad, ...). Only the enrolled speaker's words are typed.

Setup (once, in the client_venv):
    pip install sounddevice requests pyperclip pyautogui numpy

Run:
    python dictation_client.py --key vx_YOURKEY --speaker Mary

Then click inside Notepad/Word when asked, and DON'T click the terminal again.
Press F8 (works from any window) to stop.
"""
import argparse
import io
import os
import queue
import sys
import threading
import time
import wave

import numpy as np
import pyautogui
import pyperclip
import requests
import sounddevice as sd

SR = 16000
IS_WIN = sys.platform == "win32"

if IS_WIN:
    import ctypes
    _user32 = ctypes.windll.user32
    _user32.GetForegroundWindow.restype = ctypes.c_void_p


def fg_window():
    return _user32.GetForegroundWindow() if IS_WIN else None


def window_title(hwnd):
    if not IS_WIN or not hwnd:
        return ""
    buf = ctypes.create_unicode_buffer(256)
    _user32.GetWindowTextW(ctypes.c_void_p(hwnd), buf, 256)
    return buf.value


def f8_pressed():
    return bool(_user32.GetAsyncKeyState(0x77) & 0x8000)


def to_wav_bytes(audio_int16: np.ndarray) -> bytes:
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(audio_int16.tobytes())
    return buf.getvalue()


def wait_for_target_window():
    """Waits until the user clicks into another window, and remembers it."""
    if not IS_WIN:
        for i in range(5, 0, -1):
            print(f"Click inside the window you want to type into... starting in {i}")
            time.sleep(1)
        return None
    own = fg_window()
    print("Now click inside the window you want to type into (Notepad, Word...).")
    print("Waiting for you to switch windows...")
    t0 = time.time()
    while time.time() - t0 < 90:
        time.sleep(0.5)
        if fg_window() != own:
            time.sleep(1.5)  # let the click settle
            target = fg_window()
            print(f"Typing target: '{window_title(target)}'")
            return target
    print("No other window was selected; text will go to whatever window is in front.")
    return None


def type_text(text, target):
    pyperclip.copy(text + " ")
    if target is not None and fg_window() != target:
        print(f"[hold] '{window_title(target)}' is not in front. Text is on the clipboard "
              f"- press Ctrl+V there yourself: {text!r}")
        return
    pyautogui.hotkey("ctrl", "v")


def stop_key_watcher(stop_event):
    while not stop_event.is_set():
        if f8_pressed():
            print("\n[F8] stopping...")
            stop_event.set()
            return
        time.sleep(0.1)


def recorder(q, seconds, stop_event, max_chunks):
    n = 0
    while not stop_event.is_set() and n < max_chunks:
        audio = sd.rec(int(seconds * SR), samplerate=SR, channels=1, dtype="int16")
        sd.wait()
        if stop_event.is_set():
            break
        q.put(audio.reshape(-1))
        n += 1
        if q.qsize() > 2:
            print(f"  (warning: {q.qsize()} chunks waiting - the server is slower than real time)")
    q.put(None)


def worker(q, args, target, stop_event):
    url = args.url.rstrip("/") + "/v1/transcribe"
    headers = {"X-API-Key": args.key}
    sent = 0
    while not stop_event.is_set():
        try:
            chunk = q.get(timeout=0.5)
        except queue.Empty:
            continue
        if chunk is None:
            break

        level = float(np.abs(chunk).mean())
        peak = int(np.abs(chunk).max())
        if level < args.silence:
            print(f"[skip] too quiet (level {level:.0f} < {args.silence:.0f})")
            continue

        sent += 1
        if args.save_chunks:
            os.makedirs(args.save_chunks, exist_ok=True)
            with open(os.path.join(args.save_chunks, f"chunk_{sent:03d}.wav"), "wb") as f:
                f.write(to_wav_bytes(chunk))

        print(f"[send] level {level:.0f}, peak {peak} - waiting for the server...")
        started = time.time()
        try:
            r = requests.post(
                url, headers=headers,
                data={"speaker_name": args.speaker},
                params={"language": args.language},
                files={"audio": ("chunk.wav", to_wav_bytes(chunk), "audio/wav")},
                timeout=900,
            )
        except requests.RequestException as e:
            print(f"[error] could not reach the server: {e}")
            continue
        if r.status_code != 200:
            print(f"[error] server answered {r.status_code}: {r.text[:200]}")
            continue

        data = r.json()
        text = (data.get("text") or "").strip()
        conf = data.get("speaker_match_confidence", 0.0)
        print(f"[done] {time.time() - started:.0f}s | confidence {conf:.2f} | text: {text!r}")

        if not text:
            continue
        if conf < args.min_confidence:
            print(f"[skip] confidence {conf:.2f} is below {args.min_confidence:.2f} - nothing typed")
            continue
        type_text(text, target)


def main():
    p = argparse.ArgumentParser(description="VoiceExtract dictation client")
    p.add_argument("--key", required=True, help="your API key (starts with vx_)")
    p.add_argument("--speaker", required=True, help="name of the enrolled speaker")
    p.add_argument("--url", default="http://localhost:8000", help="server address")
    p.add_argument("--seconds", type=float, default=8.0, help="length of each recorded chunk")
    p.add_argument("--language", default="ur", help="spoken language code")
    p.add_argument("--min-confidence", type=float, default=0.30,
                   help="do not type if the speaker match is below this")
    p.add_argument("--silence", type=float, default=30.0,
                   help="chunks quieter than this are skipped")
    p.add_argument("--max-chunks", type=int, default=30, help="stop after this many chunks")
    p.add_argument("--save-chunks", default=None,
                   help="folder where every chunk that is sent is saved as a wav (for debugging)")
    args = p.parse_args()

    try:
        r = requests.get(args.url.rstrip("/") + "/v1/me", headers={"X-API-Key": args.key}, timeout=15)
    except requests.RequestException as e:
        print(f"Cannot reach the server at {args.url}: {e}")
        sys.exit(1)
    if r.status_code != 200:
        print(f"The server rejected the key ({r.status_code}): {r.text[:200]}")
        sys.exit(1)
    info = r.json()
    print(f"Connected as owner '{info['owner']}'. Enrolled speakers: {info['speakers']}")
    if args.speaker not in info["speakers"]:
        print(f"Speaker '{args.speaker}' is not enrolled under this key.")
        sys.exit(1)

    target = wait_for_target_window()
    print("Listening. Speak normally. Press F8 (any window) to stop. Do not click the terminal.\n")

    q = queue.Queue()
    stop_event = threading.Event()
    threads = [
        threading.Thread(target=recorder, args=(q, args.seconds, stop_event, args.max_chunks), daemon=True),
        threading.Thread(target=worker, args=(q, args, target, stop_event), daemon=True),
    ]
    if IS_WIN:
        threads.append(threading.Thread(target=stop_key_watcher, args=(stop_event,), daemon=True))
    for t in threads:
        t.start()

    try:
        while not stop_event.is_set() and threads[1].is_alive():
            time.sleep(0.2)
    except KeyboardInterrupt:
        print("\nStopping...")
    stop_event.set()
    try:
        sd.stop()
    except Exception:
        pass
    print("Stopped.")


if __name__ == "__main__":
    main()