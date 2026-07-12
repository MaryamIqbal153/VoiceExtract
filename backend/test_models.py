print("Loading SpeechBrain separation model (downloads ~50MB first time)...")
from speechbrain.inference.separation import SepformerSeparation
separator = SepformerSeparation.from_hparams(
    source="speechbrain/sepformer-whamr16k",
    savedir="pretrained_models/sepformer-whamr16k",
)
print("Separation model OK.")

print("Loading SpeechBrain speaker embedding model (downloads ~20MB first time)...")
from speechbrain.inference.speaker import EncoderClassifier
speaker_encoder = EncoderClassifier.from_hparams(
    source="speechbrain/spkrec-ecapa-voxceleb",
    savedir="pretrained_models/spkrec-ecapa-voxceleb",
)
print("Speaker embedding model OK.")

print("Loading Whisper 'small' model (downloads ~460MB first time)...")
import whisper
whisper_model = whisper.load_model("small")
print("Whisper model OK.")

print("ALL MODELS LOADED SUCCESSFULLY.")