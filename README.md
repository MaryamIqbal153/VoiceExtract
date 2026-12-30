# VoiceExtract
### AI-Powered Target Speaker Extraction and Speech Transcription

VoiceExtract is an AI-powered speech processing application designed to isolate a specific speaker's voice from noisy or mixed audio recordings and generate speech transcriptions.

The application allows users to enroll a target speaker using a voice sample, upload an audio recording containing multiple speakers or background noise, and extract the target speaker's speech. It also provides Urdu and English transcription outputs.

## Key Features

- **Speaker Enrollment:** Record or upload a voice sample to register a target speaker.
- **Target Speaker Extraction:** Isolate the enrolled speaker's voice from mixed or noisy audio recordings.
- **Audio Upload:** Upload existing audio files for processing.
- **Speaker Management:** View and manage enrolled speakers, including deleting existing speaker profiles.
- **Speech Transcription:** Generate Urdu and English transcription outputs.
- **Audio Playback:** Listen to the original recording, enrolled speaker sample, and extracted audio.
- **Extraction Results:** View speaker match confidence, audio duration, detected speaker information, and transcription results.
- **Transcript Copying:** Copy generated Urdu transcripts for further use.

## Technologies Used

| Component | Technologies |
|---|---|
| Frontend | Flutter, Dart |
| Backend | Python, FastAPI |
| Deep Learning | PyTorch, Torchaudio |
| Speaker Recognition | SpeechBrain, ECAPA-TDNN |
| Speaker Extraction | Fine-tuned PS4 / BSRNN model |
| Speech Recognition | OpenAI Whisper |
| Audio Processing | Pydub, NumPy |

## Project Architecture

VoiceExtract consists of two main components:

**1. Flutter Frontend**

The Flutter application provides the user interface for:
- Speaker enrollment
- Audio recording and uploading
- Selecting enrolled speakers
- Submitting audio for extraction
- Viewing transcription and extraction results
- Playing and comparing audio outputs

**2. Python Backend**

The Python backend handles:
- Audio upload and preprocessing
- Speaker enrollment and voice embedding generation
- Target speaker extraction using the trained PS4 model
- Speech transcription using Whisper
- Audio processing and result delivery through REST APIs

## Project Structure

```text
VoiceExtract/
│
├── android/
├── ios/
├── lib/
│   ├── main.dart
│   ├── api_config.dart
│   ├── app_theme.dart
│   ├── enrollment_screen.dart
│   ├── extraction_screen.dart
│   └── results_screen.dart
│
├── backend/
│   ├── main.py
│   ├── inference.py
│   ├── requirements.txt
│   ├── create_api_key.py
│   └── test_models.py
│
├── test/
├── web/
├── windows/
│
├── dictation_client.py
├── app-release.apk
├── VoiceExtract_Thesis_Final.pdf
├── pubspec.yaml
├── pubspec.lock
└── README.md
```

## Installation and Setup

### Prerequisites

- Flutter SDK
- Dart SDK
- Python
- Android Studio or an Android emulator
- Required trained model checkpoints
- FFmpeg/audio processing dependencies where required

### 1. Clone the Repository

```bash
git clone https://github.com/MaryamIqbal153/VoiceExtract.git
cd VoiceExtract
```

### 2. Set Up the Flutter Application

Install Flutter dependencies:

```bash
flutter pub get
```

### 3. Set Up the Python Backend

Navigate to the backend directory:

```bash
cd backend
```

Create and activate a Python virtual environment:

```bash
python -m venv venv
```

Install the required dependencies:

```bash
pip install -r requirements.txt
```

### 4. Configure Trained Models

Place the required trained model checkpoints in their expected directories:

- `backend/models/whisper_urdu_best/`
- `backend/pretrained_models/spkrec-ecapa-voxceleb/`
- PS4 target speaker extraction checkpoint at the path configured in `backend/main.py`.

The trained model weights are required for backend inference and must be obtained separately if they are not included in the repository.

### 5. Start the Backend Server

From the backend directory, run:

```bash
uvicorn main:app --host 0.0.0.0 --port 8000
```

The backend API will be available at:

```text
http://localhost:8000
```

API documentation (when the server is running):

```text
http://localhost:8000/docs
```

### 6. Configure and Run the Flutter Application

The application uses the local backend URL by default:

- Android Emulator: `http://10.0.2.2:8000`
- Web: `http://localhost:8000`

For a remote backend, configure the API URL using:

```bash
flutter run --dart-define=API_URL=YOUR_BACKEND_URL
```

## API Functionality

The backend provides REST API functionality for:

- Speaker enrollment
- Retrieving enrolled speakers
- Deleting enrolled speakers
- Target speaker extraction
- Retrieving processed audio files
- Speech transcription

The interactive API documentation is available through FastAPI Swagger UI at `/docs`.

## Android Application

A pre-built Android application package is available in the repository:

[Download VoiceExtract APK](app-release.apk)

## Project Documentation

The final project thesis is available in the repository:

[View VoiceExtract Final Thesis](VoiceExtract_Thesis_Final.pdf)

## Academic Project

**Project Name:** VoiceExtract  
**Project Type:** Final Year Project (FYP)  
**Application Framework:** Flutter  
**Backend Framework:** FastAPI / Python

For further technical details, implementation methodology, system design, and project evaluation, please refer to the final thesis included in this repository.

---

Developed as an academic Final Year Project.
