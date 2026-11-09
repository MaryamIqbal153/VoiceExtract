import 'dart:async' show TimeoutException, Timer;
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'extraction_screen.dart';
import 'app_theme.dart';
import 'api_config.dart';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;

class EnrollmentScreen extends StatefulWidget {
  const EnrollmentScreen({super.key});

  @override
  State<EnrollmentScreen> createState() => _EnrollmentScreenState();
}

class _EnrollmentScreenState extends State<EnrollmentScreen> {
  final AudioRecorder _recorder = AudioRecorder();
  final TextEditingController _nameController = TextEditingController();

  bool _isRecording = false;
  bool _isUploading = false;
  String? _recordedFilePath;
  String _statusMessage = 'No voice sample recorded yet';
  bool _uploadSuccess = false;
  bool _statusIsError = false; // true -> the status box is shown in red
  bool _statusIsWarning = false; // true -> the status box is shown in amber

  // Recording timer: counts the length of the sample while recording.
  static const double _minRecommendedSeconds = 3.0;
  final Stopwatch _recordWatch = Stopwatch();
  Timer? _recordTimer;
  double? _lastRecordingSeconds; // length of the last recorded sample (not set for uploaded files)
  Uint8List? _recordedFileBytes;
  String? _recordedFileName;
  bool _hasEnrolledSpeakers = false;

 @override
void initState() {
  super.initState();
  _checkExistingSpeakers();
}

Future<void> _checkExistingSpeakers() async {
  try {
    final response = await http
        .get(Uri.parse('${ApiConfig.baseUrl}/speakers'))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final existing = List<String>.from(data['speakers'] ?? []);
      if (mounted) setState(() => _hasEnrolledSpeakers = existing.isNotEmpty);
    }
  } catch (e) {
    // silently ignore — worst case, the skip option just doesn't show
  }
}

  String _sanitizeSpeakerName(String rawName) {
    final dotIndex = rawName.lastIndexOf('.');
    final base = dotIndex > 0 ? rawName.substring(0, dotIndex) : rawName;
    final cleaned = base.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    return cleaned.isEmpty ? '' : cleaned;
  }

  Future<void> _pickSavedSample() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      withData: true, // forces bytes to be included, needed for web
    );
    if (result != null) {
      final file = result.files.single;
      setState(() {
        _recordedFilePath  = file.path;
        _recordedFileBytes = file.bytes;
        _recordedFileName  = file.name;
        _uploadSuccess      = false;
        _statusIsError      = false;
        _statusIsWarning    = false;
        _lastRecordingSeconds = null;
        _statusMessage      = 'Sample loaded: ${file.name}';
        // Pre-fill the name field, but the user can still edit it freely.
        _nameController.text = _sanitizeSpeakerName(file.name);
      });
    }
  }

  Future<void> _startRecording() async {
    String path = '';

    if (kIsWeb) {
      // Browser asks the user for mic permission itself.
      final ok = await _recorder.hasPermission();
      if (!ok) {
        setState(() {
          _statusIsError = true;
          _statusMessage =
              'Microphone permission denied — allow it in the browser address bar';
        });
        return;
      }
    } else {
      final micOk = await Permission.microphone.request();
      if (!micOk.isGranted) {
        setState(() {
          _statusIsError = true;
          _statusMessage = 'Microphone permission denied';
        });
        return;
      }
      final dir = await getTemporaryDirectory();
      path = '${dir.path}/voice_sample.m4a';
    }

    await _recorder.start(
      RecordConfig(encoder: kIsWeb ? AudioEncoder.wav : AudioEncoder.aacLc),
      path: path,
    );

    _recordWatch
      ..reset()
      ..start();
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) setState(() {}); // refresh the on-screen timer
    });

    setState(() {
      _isRecording       = true;
      _recordedFilePath  = path.isEmpty ? null : path;
      _recordedFileBytes = null;   // clear any previously uploaded file's bytes
      _recordedFileName  = null;
      _uploadSuccess     = false;
      _statusIsError     = false;
      _statusIsWarning   = false;
      _lastRecordingSeconds = null;
      _statusMessage     = 'Recording… speak clearly for 5–10 seconds';
    });
  }

  Future<void> _stopRecording() async {
    _recordTimer?.cancel();
    _recordWatch.stop();
    final length = _recordWatch.elapsed.inMilliseconds / 1000.0;
    final tooShort = length < _minRecommendedSeconds;
    final shortMessage =
        'Sample is only ${length.toStringAsFixed(1)} s long. A very short sample gives a '
        'weak voiceprint — try 5–10 seconds. You can still enroll.';
    final okMessage =
        'Recording saved (${length.toStringAsFixed(0)} s)! Enter a name below, then tap Enroll.';

    final stoppedPath = await _recorder.stop();

    Uint8List? webBytes;
    if (kIsWeb && stoppedPath != null) {
      try {
        // On web, stoppedPath is a blob URL. Download it into bytes.
        final res = await http.get(Uri.parse(stoppedPath));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          webBytes = res.bodyBytes;
        }
      } catch (e) {
        debugPrint('DEBUG: could not read web recording: $e');
      }
    }

    if (!mounted) return;
    setState(() {
      _isRecording = false;
      if (kIsWeb) {
        _recordedFileBytes = webBytes;
        _recordedFileName  = webBytes != null ? 'voice_sample.wav' : null;
        _recordedFilePath  = webBytes != null ? stoppedPath : null;
        _statusIsError     = webBytes == null;
        _statusIsWarning   = webBytes != null && tooShort;
        _lastRecordingSeconds = webBytes != null ? length : null;
        _statusMessage = webBytes == null
            ? 'Recording failed on this browser — please try again'
            : (tooShort ? shortMessage : okMessage);
      } else {
        _statusIsError = false;
        _statusIsWarning = tooShort;
        _lastRecordingSeconds = length;
        _statusMessage = tooShort ? shortMessage : okMessage;
      }
    });
  }

  /// Checks the backend's current speaker list. Returns true if the
  /// upload should proceed (name is free, or user chose to overwrite),
  /// false if it should be cancelled.
  Future<bool> _confirmNameIsOkToUse(String speakerName) async {
    try {
      final response = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/speakers'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return true; // can't check — don't block the user

      final data = jsonDecode(response.body);
      final existing = List<String>.from(data['speakers'] ?? []);
      if (!existing.contains(speakerName)) return true; // name is free

      if (!mounted) return false;
      final overwrite = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Speaker already exists'),
          content: Text(
            'A speaker named "$speakerName" is already enrolled. '
            'Do you want to overwrite it with this new sample?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Overwrite'),
            ),
          ],
        ),
      );
      return overwrite ?? false;
    } catch (e) {
      return true; // if the check itself fails, don't block enrollment over it
    }
  }

  Future<void> _uploadSample() async {
    if (_recordedFilePath == null && _recordedFileBytes == null) {
      setState(() {
        _statusIsError = true;
        _statusMessage = 'Please record or upload a voice sample first';
      });
      return;
    }

    final speakerName = _nameController.text.trim();
    if (speakerName.isEmpty) {
      setState(() {
        _statusIsError = true;
        _statusMessage = 'Please enter a name for this speaker';
      });
      return;
    }

    setState(() {
      _isUploading   = true;
      _statusIsError = false;
      _statusIsWarning = false;
      _statusMessage = 'Checking speaker name…';
    });

    final okToProceed = await _confirmNameIsOkToUse(speakerName);
    if (!okToProceed) {
      setState(() {
        _isUploading   = false;
        _statusMessage = 'Enrollment cancelled — choose a different name to enroll a new speaker.';
      });
      return;
    }

    setState(() => _statusMessage = 'Uploading voice sample…');

    try {
      final apiUrl = '${ApiConfig.baseUrl}/enroll';
      final request = http.MultipartRequest('POST', Uri.parse(apiUrl))
        ..fields['speaker_name'] = speakerName;

      if (_recordedFileBytes != null) {
        request.files.add(http.MultipartFile.fromBytes(
          'audio',
          _recordedFileBytes!,
          filename: _recordedFileName ?? 'sample.wav',
        ));
      } else {
        request.files.add(await http.MultipartFile.fromPath('audio', _recordedFilePath!));
      }
      final response = await request.send().timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        setState(() {
          _uploadSuccess = true;
          _statusIsError = false;
          _statusMessage = 'Speaker "$speakerName" enrolled successfully!';
        });
        if (mounted) {
          setState(() {
            _hasEnrolledSpeakers = true;
        });
          await Future.delayed(const Duration(milliseconds: 800));
          if (mounted) {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ExtractionScreen()),
            );
            // Back from the Extraction screen: speakers may have been deleted
            // there, so re-check whether the "Skip to Extraction" link applies.
            _checkExistingSpeakers();
          }
        }
      } else {
        setState(() {
          _uploadSuccess = false;
          _statusIsError = true;
          _statusMessage = 'Server error: ${response.statusCode}';
        });
      }
    } catch (e) {
      // No fake "demo mode" success any more: tell the user what really happened.
      if (mounted) {
        setState(() {
          _uploadSuccess = false;
          _statusIsError = true;
          _statusMessage = e is TimeoutException
              ? 'The server took too long to respond. Please try again.'
              : 'Could not reach the server. Check that the backend is running, then try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  @override
  void dispose() {
    _recordTimer?.cancel();
    _recorder.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Color get _statusColor => _statusIsError
      ? AppTheme.error
      : _statusIsWarning
          ? AppTheme.warning
          : (_uploadSuccess ? AppTheme.accentSolid : AppTheme.textSecondary);

  Color get _statusBackground => _statusIsError
      ? AppTheme.errorBg
      : _statusIsWarning
          ? AppTheme.warningBg
          : (_uploadSuccess ? const Color(0xFFE6F5F0) : AppTheme.card);

  Color get _statusBorder => _statusIsError
      ? AppTheme.error
      : _statusIsWarning
          ? AppTheme.warning
          : (_uploadSuccess ? AppTheme.accentSolid : AppTheme.border);

  IconData get _statusIcon => _statusIsError
      ? Icons.error_outline
      : _statusIsWarning
          ? Icons.warning_amber_rounded
          : (_uploadSuccess ? Icons.check_circle_outline : Icons.info_outline);

  String _formatSeconds(int seconds) =>
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: AppTheme.bg,
        elevation: 0,
        title: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                gradient: AppTheme.accentGradient,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.graphic_eq, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('VoiceExtract', style: AppTheme.heading),
                Text('Isolate any voice', style: AppTheme.bodyDim),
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
            const Text('STEP 1 — ENROLL SPEAKER', style: AppTheme.sectionLabel),
            const SizedBox(height: 6),
            const Text(
              'Record a voice sample of the target speaker',
              style: TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 24),

            // record card
            SectionCard(
              title: 'RECORD VOICE SAMPLE',
              child: Column(
                children: [
                  GestureDetector(
                    onTap: _isRecording ? _stopRecording : _startRecording,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      width: 90,
                      height: 90,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: _isRecording ? null : AppTheme.accentGradient,
                        color: _isRecording ? const Color(0x1AD64545) : null,
                        border: Border.all(
                          color: _isRecording ? AppTheme.error : Colors.transparent,
                          width: 2.5,
                        ),
                        boxShadow: _isRecording
                            ? []
                            : [
                                BoxShadow(
                                  color: AppTheme.accentEnd.withValues(alpha: 0.25),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                      ),
                      child: Icon(
                        _isRecording ? Icons.stop : Icons.mic,
                        color: _isRecording ? AppTheme.error : Colors.white,
                        size: 40,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _isRecording ? 'Tap to stop recording' : 'Tap to start recording',
                    style: AppTheme.bodyDim,
                  ),
                  if (_isRecording) ...[
                    const SizedBox(height: 8),
                    Text('🔴  Recording…  ${_formatSeconds(_recordWatch.elapsed.inSeconds)}',
                        style: const TextStyle(
                            color: AppTheme.error, fontSize: 14, fontWeight: FontWeight.w600)),
                  ],
                  if (_recordedFilePath != null && !_isRecording) ...[
                    const SizedBox(height: 8),
                    Text(
                      _lastRecordingSeconds != null
                          ? '✅  Sample recorded (${_lastRecordingSeconds!.toStringAsFixed(0)} s) and ready'
                          : '✅  Sample recorded and ready',
                      style: const TextStyle(color: AppTheme.accentSolid, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: _isRecording ? null : _pickSavedSample,
                    icon: const Icon(Icons.upload_file, color: AppTheme.textSecondary, size: 18),
                    label: const Text('Or upload a saved audio file',
                        style: AppTheme.bodyDim),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // NEW: speaker name field — pre-filled from a picked file's
            // name, but always editable, and required before Enroll.
            SectionCard(
              title: 'SPEAKER NAME',
              child: TextField(
                controller: _nameController,
                enabled: !_isRecording,
                style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14),
                decoration: AppTheme.fieldDecoration(hint: 'e.g. Ahmed, Mother, Speaker_1'),
              ),
            ),

            const SizedBox(height: 24),

            // status box (red when something went wrong)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _statusBackground,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _statusBorder),
              ),
              child: Row(
                children: [
                  Icon(_statusIcon, color: _statusColor, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _statusMessage,
                      style: TextStyle(
                        color: _statusColor,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            GradientButton(
              label: 'Enroll Speaker',
              loading: _isUploading,
              onPressed: (_isUploading || _isRecording) ? null : _uploadSample,
            ),
            const SizedBox(height: 30),
            if (_hasEnrolledSpeakers) ...[
              const SizedBox(height: 12),
              TextButton(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ExtractionScreen()),
                  );
                  // Speakers may have been deleted on the Extraction screen.
                  _checkExistingSpeakers();
                },
                child: const Text(
                  'Already enrolled someone? Skip to Extraction →',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}