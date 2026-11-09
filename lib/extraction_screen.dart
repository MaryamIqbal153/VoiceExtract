import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'results_screen.dart';
import 'app_theme.dart';
import 'api_config.dart';
import 'dart:typed_data';

class ExtractionScreen extends StatefulWidget {
  const ExtractionScreen({super.key});

  @override
  State<ExtractionScreen> createState() => _ExtractionScreenState();
}

class _ExtractionScreenState extends State<ExtractionScreen> {
  List<String> _speakers = [];
  bool _loadingSpeakers = true;
  String? _selectedSpeaker;

  String? _audioFileName;
  String? _audioFilePath;
  bool _isExtracting = false;
  Uint8List? _audioFileBytes;

  // Drives the progress panel: counts the seconds since Extract was tapped.
  Timer? _timer;
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _loadSpeakers();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadSpeakers() async {
    try {
      final speakersResponse = await http
        .get(Uri.parse('${ApiConfig.baseUrl}/speakers'))
        .timeout(const Duration(seconds: 10));
      if (speakersResponse.statusCode == 200) {
        final data = jsonDecode(speakersResponse.body);
        setState(() {
          _speakers = List<String>.from(data['speakers'] ?? []);
          _loadingSpeakers = false;
        });
      } else {
        setState(() => _loadingSpeakers = false);
      }
    } catch (e) {
      setState(() => _loadingSpeakers = false);
      _showSnack('Could not reach backend to load enrolled speakers');
    }
  }

  /// Asks for confirmation, then permanently deletes the selected speaker
  /// (voice sample + voiceprint) on the server and refreshes the list.
  Future<void> _deleteSelectedSpeaker() async {
    final name = _selectedSpeaker;
    if (name == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete speaker?'),
        content: Text(
          'Delete "$name"? Their voice sample and voiceprint will be '
          'permanently removed from the server. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.error),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final response = await http
          .delete(Uri.parse('${ApiConfig.baseUrl}/speakers/${Uri.encodeComponent(name)}'))
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;

      if (response.statusCode == 200) {
        setState(() {
          _speakers.remove(name);
          _selectedSpeaker = null;
        });
        _showSnack('Speaker "$name" deleted');
      } else if (response.statusCode == 404) {
        // Already gone on the server — just refresh our list.
        _showSnack('Speaker was not found on the server. List refreshed.');
        setState(() => _selectedSpeaker = null);
        await _loadSpeakers();
      } else {
        _showSnack('Could not delete speaker (server error ${response.statusCode})');
      }
    } catch (e) {
      if (mounted) _showSnack('Could not reach the server to delete the speaker');
    }
  }

  Future<void> _pickAudioFile() async {
    if (_isExtracting) return;
    final result = await FilePicker.platform.pickFiles(
      type: FileType.audio,
      withData: true,
    );
    if (result != null) {
      final file = result.files.single;
      setState(() {
        _audioFileName  = file.name;
        _audioFilePath  = file.path;
        _audioFileBytes = file.bytes;
      });
    }
  }

   Future<void> _extractVoice() async {
    final List<String> missing = [];
    if (_selectedSpeaker == null) missing.add('Target speaker');
    if (_audioFilePath == null && _audioFileBytes == null) missing.add('Noisy audio file');

    if (missing.isNotEmpty) {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Missing information'),
          content: Text('Please provide the following before extracting:\n\n• ${missing.join('\n• ')}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }

    setState(() {
      _isExtracting = true;
      _elapsedSeconds = 0;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSeconds++);
    });

    try {
      debugPrint('DEBUG: starting extract request');
      final apiUrl = '${ApiConfig.baseUrl}/extract';
      final request = http.MultipartRequest('POST', Uri.parse(apiUrl))
        ..fields['speaker_name'] = _selectedSpeaker!;

      if (_audioFileBytes != null) {
        request.files.add(http.MultipartFile.fromBytes(
          'audio',
          _audioFileBytes!,
          filename: _audioFileName ?? 'noisy.wav',
        ));
      } else {
        request.files.add(await http.MultipartFile.fromPath('audio', _audioFilePath!));
      }

      final streamedResponse =
          await request.send().timeout(const Duration(seconds: 300));
      debugPrint('DEBUG: got response with status ${streamedResponse.statusCode}');

      final response = await http.Response.fromStream(streamedResponse);
      debugPrint('DEBUG: response body: ${response.body}');

      Map<String, dynamic>? result;
      if (response.statusCode == 200) {
        result = jsonDecode(response.body) as Map<String, dynamic>;
      }

      debugPrint('DEBUG: mounted = $mounted, about to navigate');
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ResultsScreen(
              speakerName: _selectedSpeaker!,
              fileName: _audioFileName!,
              success: response.statusCode == 200,
              transcriptUrdu: result?['transcript'] as String?,
              transcriptEnglish: result?['transcript_en'] as String?,
              matchConfidence: (result?['speaker_match_confidence'] as num?)?.toDouble(),
              numSpeakersDetected: result?['num_speakers_detected'] as int?,
              audioDuration: (result?['audio_duration'] as num?)?.toDouble(),
              processingSeconds: (result?['processing_seconds'] as num?)?.toDouble(),
              asrModel: result?['asr_model'] as String?,
              extractedAudioFilename: result?['extracted_audio_filename'] as String?,
              noisyAudioBytes: _audioFileBytes,
              enrollmentAudioFilename: result?['enrollment_audio_filename'] as String?,
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('DEBUG: caught exception: $e');
      if (mounted) {
        _showSnack('REAL ERROR: $e');
      }
    } finally {
      _timer?.cancel();
      if (mounted) setState(() => _isExtracting = false);
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppTheme.card),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: AppTheme.bg,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppTheme.textSecondary),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Extract Voice', style: AppTheme.heading),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionCard(
              title: 'TARGET SPEAKER',
              child: _loadingSpeakers
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('Loading enrolled speakers…', style: AppTheme.bodyDim),
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            // New key whenever the list changes, so the field
                            // resets properly after a speaker is deleted.
                            key: ValueKey(_speakers.join('|')),
                            isExpanded: true,
                            initialValue: _selectedSpeaker,
                            dropdownColor: AppTheme.card,
                            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14),
                            decoration: AppTheme.fieldDecoration(),
                            hint: Text(
                              _speakers.isEmpty ? 'No speakers enrolled yet' : 'Select enrolled speaker',
                              style: AppTheme.bodyDim,
                            ),
                            items: _speakers
                                .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                                .toList(),
                            onChanged: _isExtracting
                                ? null
                                : (val) => setState(() => _selectedSpeaker = val),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Delete selected speaker',
                          onPressed: (_selectedSpeaker == null || _isExtracting)
                              ? null
                              : _deleteSelectedSpeaker,
                          icon: Icon(
                            Icons.delete_outline,
                            color: _selectedSpeaker == null ? AppTheme.border : AppTheme.error,
                          ),
                        ),
                      ],
                    ),
            ),

            const SizedBox(height: 16),

            SectionCard(
              title: 'NOISY AUDIO FILE',
              child: Column(
                children: [
                  const Text(
                    'Upload a recording from a crowded environment',
                    style: AppTheme.bodyDim,
                  ),
                  const SizedBox(height: 14),
                  GestureDetector(
                    onTap: _pickAudioFile,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: AppTheme.bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _audioFileName != null ? AppTheme.accentSolid : AppTheme.border,
                          width: _audioFileName != null ? 1.4 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            _audioFileName != null ? Icons.check_circle_outline : Icons.upload_file,
                            color: _audioFileName != null ? AppTheme.accentSolid : AppTheme.textSecondary,
                            size: 28,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _audioFileName ?? 'Tap to choose audio file',
                            style: TextStyle(
                              color: _audioFileName != null ? AppTheme.accentSolid : AppTheme.textSecondary,
                              fontSize: 13,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            GradientButton(
              label: 'Extract Voice',
              icon: Icons.arrow_forward,
              loading: _isExtracting,
              onPressed: _isExtracting ? null : _extractVoice,
            ),
            if (_isExtracting) ...[
              const SizedBox(height: 16),
              ProgressPanel(
                title: 'Extracting and transcribing…',
                elapsedSeconds: _elapsedSeconds,
                note: 'Running on the server. This can take up to a minute or two on a CPU.',
              ),
            ],
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }
}