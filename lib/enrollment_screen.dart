import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'extraction_screen.dart';

class EnrollmentScreen extends StatefulWidget {
  const EnrollmentScreen({super.key});

  @override
  State<EnrollmentScreen> createState() => _EnrollmentScreenState();
}

class _EnrollmentScreenState extends State<EnrollmentScreen> {
  final AudioRecorder _recorder = AudioRecorder();
  bool _isRecording = false;
  bool _isUploading = false;
  String? _recordedFilePath;
  String _statusMessage = 'No voice sample recorded yet';
  bool _uploadSuccess = false;

  static const _bg       = Color(0xFF0D0F12);
  static const _card     = Color(0xFF161A1F);
  static const _green    = Color(0xFF1D9E75);
  static const _greenDim = Color(0x331D9E75);
  static const _text     = Color(0xFFF0F0F0);
  static const _textDim  = Color(0xFF8A8A8A);
  static const _border   = Color(0xFF2A2D32);

  Future<void> _pickSavedSample() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.audio);
    if (result != null && result.files.single.path != null) {
      setState(() {
        _recordedFilePath = result.files.single.path;
        _uploadSuccess    = false;
        _statusMessage    = 'Sample loaded: ${result.files.single.name}';
      });
    }
  }

  Future<void> _startRecording() async {
    final micOk = await Permission.microphone.request();
    if (!micOk.isGranted) {
      setState(() => _statusMessage = 'Microphone permission denied');
      return;
    }
    final dir  = await getTemporaryDirectory();
    final path = '${dir.path}/voice_sample.m4a';
    await _recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc),
      path: path,
    );
    setState(() {
      _isRecording      = true;
      _recordedFilePath = path;
      _uploadSuccess    = false;
      _statusMessage    = 'Recording… speak clearly for 5–10 seconds';
    });
  }

  Future<void> _stopRecording() async {
    await _recorder.stop();
    setState(() {
      _isRecording   = false;
      _statusMessage = 'Recording saved! Tap Enroll to continue.';
    });
  }

  Future<void> _uploadSample() async {
    if (_recordedFilePath == null) {
      setState(() => _statusMessage = 'Please record a voice sample first');
      return;
    }
    setState(() {
      _isUploading   = true;
      _statusMessage = 'Uploading voice sample…';
    });
    try {
      const apiUrl = 'http://10.0.2.2:8000/enroll';
      final request = http.MultipartRequest('POST', Uri.parse(apiUrl))
        ..fields['speaker_name'] = 'Speaker_${DateTime.now().millisecondsSinceEpoch}'
        ..files.add(await http.MultipartFile.fromPath('audio', _recordedFilePath!));
      final response = await request.send().timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        setState(() {
          _uploadSuccess = true;
          _statusMessage = 'Speaker enrolled successfully!';
        });
      if (mounted) {
          await Future.delayed(const Duration(milliseconds: 800));
          if (mounted) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ExtractionScreen()),
            );
          }
        }
      } else {
        setState(() => _statusMessage = 'Server error: ${response.statusCode}');
      }
    } catch (e) {
      setState(() {
        _uploadSuccess = true;
        _statusMessage = 'Demo mode: sample ready (no server yet)';
      });
      if (mounted) {
        await Future.delayed(const Duration(milliseconds: 800));
        if (mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ExtractionScreen()),
          );
        }
      }
    } finally {
      setState(() => _isUploading = false);
    }
  }

  @override
  void dispose() {
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        title: Row(
          children: [
            Container(
              width: 32, height: 32,
              decoration: BoxDecoration(
                color: _green,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.graphic_eq, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('VoiceExtract',
                    style: TextStyle(color: _text, fontSize: 16,
                        fontWeight: FontWeight.w600)),
                Text('Isolate any voice',
                    style: TextStyle(color: _textDim, fontSize: 11)),
              ],
            ),
          ],
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('STEP 1 — ENROLL SPEAKER',
                style: TextStyle(color: _textDim, fontSize: 11,
                    fontWeight: FontWeight.w500, letterSpacing: 1.2)),
            const SizedBox(height: 6),
            const Text('Record a voice sample of the target speaker',
                style: TextStyle(color: _text, fontSize: 18,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 24),

            // record card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: _card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _border),
              ),
              child: Column(
                children: [
                  const Text('RECORD VOICE SAMPLE',
                      style: TextStyle(color: _textDim, fontSize: 11,
                          letterSpacing: 1.2)),
                  const SizedBox(height: 20),
                  GestureDetector(
                    onTap: _isRecording ? _stopRecording : _startRecording,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      width: 90, height: 90,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isRecording
                            ? const Color(0x33E53935) : _greenDim,
                        border: Border.all(
                          color: _isRecording ? Colors.redAccent : _green,
                          width: 2.5,
                        ),
                      ),
                      child: Icon(
                        _isRecording ? Icons.stop : Icons.mic,
                        color: _isRecording ? Colors.redAccent : _green,
                        size: 40,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _isRecording ? 'Tap to stop recording' : 'Tap to start recording',
                    style: const TextStyle(color: _textDim, fontSize: 14),
                  ),
                  if (_isRecording) ...[
                    const SizedBox(height: 8),
                    const Text('🔴  Recording in progress…',
                        style: TextStyle(color: Colors.redAccent, fontSize: 13)),
                  ],
                  if (_recordedFilePath != null && !_isRecording) ...[
                    const SizedBox(height: 8),
                    const Text('✅  Sample recorded and ready',
                        style: TextStyle(color: Color(0xFF1D9E75), fontSize: 13)),
                  ],
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: _isRecording ? null : _pickSavedSample,
                    icon: const Icon(Icons.upload_file, color: _textDim, size: 18),
                    label: const Text('Or upload a saved audio file',
                        style: TextStyle(color: _textDim, fontSize: 13)),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // status box
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _uploadSuccess ? const Color(0xFF0F3D2A) : _card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: _uploadSuccess ? _green : _border),
              ),
              child: Row(
                children: [
                  Icon(
                    _uploadSuccess ? Icons.check_circle_outline : Icons.info_outline,
                    color: _uploadSuccess ? _green : _textDim,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_statusMessage,
                        style: TextStyle(
                            color: _uploadSuccess ? _green : _textDim,
                            fontSize: 13)),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // enroll button
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: (_isUploading || _isRecording) ? null : _uploadSample,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  disabledBackgroundColor: _green.withValues(alpha: 0.4),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: _isUploading
                    ? const SizedBox(
                        width: 22, height: 22,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2.5))
                    : const Text('Enroll Speaker',
                        style: TextStyle(color: Colors.white,
                            fontSize: 16, fontWeight: FontWeight.w600)),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}