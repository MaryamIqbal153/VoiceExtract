"""
Creates an API key for a named owner and saves it in data/api_keys.json.

Usage (from the backend folder):
    python create_api_key.py maryam
    python create_api_key.py word_demo
"""
import json
import re
import secrets
import sys
from pathlib import Path

KEYS_FILE = Path(__file__).resolve().parent / "data" / "api_keys.json"

if len(sys.argv) < 2:
    print("Usage: python create_api_key.py <owner_name>")
    sys.exit(1)

owner = re.sub(r"[^a-zA-Z0-9_\-]", "_", sys.argv[1].strip())
if not owner:
    print("Owner name must contain letters or digits")
    sys.exit(1)

KEYS_FILE.parent.mkdir(parents=True, exist_ok=True)
keys = json.loads(KEYS_FILE.read_text(encoding="utf-8")) if KEYS_FILE.exists() else {}

new_key = "vx_" + secrets.token_urlsafe(24)
keys[new_key] = owner
KEYS_FILE.write_text(json.dumps(keys, indent=2), encoding="utf-8")

print(f"Created API key for owner '{owner}':")
print(new_key)
print("Keep it private. Send it in the X-API-Key header.")