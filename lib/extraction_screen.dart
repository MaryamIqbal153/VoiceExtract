import 'package:file_picker/file_picker.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'results_screen.dart';

class ExtractionScreen extends StatefulWidget {
  const ExtractionScreen({super.key});

  @override
  State<ExtractionScreen> createState() => _ExtractionScreenState();
}

class _ExtractionScreenState extends State<ExtractionScreen> {
  static const _bg     = Color(0xFF0D0F12);
  static const _card   = Color(0xFF161A1F);
  static const _green  = Color(0xFF1D9E75);
  static const _text   = Color(0xFFF0F0F0);
  static const _textDim= Color(0xFF8A8A8A);
  static const _border = Color(0xFF2A2D32);

  List<String> _speakers = [];
  bool _loadingSpeakers = true;
  String? _selectedSpeaker;

  String? _audioFileName;
  String? _audioFilePath;
  bool _isExtracting = false;

  @override
  void initState() {
    super.initState();
    _loadSpeakers();
  }

  Future<void> _loadSpeakers() async {
    try {
      final speakersResponse = await http
          .get(Uri.parse('http://10.0.2.2:8000/speakers'))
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

  Future<void> _pickAudioFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.audio,
    );
    if (result != null && result.files.single.path != null) {
      setState(() {
        _audioFileName = result.files.single.name;
        _audioFilePath = result.files.single.path;
      });
    }
  }

  Future<void> _extractVoice() async {
    if (_selectedSpeaker == null) {
      _showSnack('Please select a target speaker');
      return;
    }

    setState(() => _isExtracting = true);

    // If no real file, go straight to results in demo mode
    if (_audioFilePath == null) {
      setState(() => _isExtracting = false);
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ResultsScreen(
            speakerName: _selectedSpeaker!,
            fileName: _audioFileName ?? 'test_audio.ogg',
            success: true,
            demoMode: true,
          ),
        ),
      );
      return;
    }

    try {
      debugPrint('DEBUG: starting extract request');
      const apiUrl = 'http://10.0.2.2:8000/extract';
      final request = http.MultipartRequest('POST', Uri.parse(apiUrl))
        ..fields['speaker_name'] = _selectedSpeaker!
        ..files.add(await http.MultipartFile.fromPath('audio', _audioFilePath!));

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
      if (mounted) setState(() => _isExtracting = false);
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: _card),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: _textDim),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Extract Voice',
            style: TextStyle(color: _text, fontSize: 16, fontWeight: FontWeight.w600)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _card_(
              title: 'TARGET SPEAKER',
              child: _loadingSpeakers
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('Loading enrolled speakers…',
                          style: TextStyle(color: _textDim, fontSize: 13)),
                    )
                  : DropdownButtonFormField<String>(
                      initialValue: _selectedSpeaker,
                      dropdownColor: _card,
                      style: const TextStyle(color: _text, fontSize: 14),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: _bg,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: _border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: _border),
                        ),
                      ),
                      hint: Text(
                        _speakers.isEmpty
                            ? 'No speakers enrolled yet'
                            : 'Select enrolled speaker',
                        style: const TextStyle(color: _textDim, fontSize: 13),
                      ),
                      items: _speakers
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (val) => setState(() => _selectedSpeaker = val),
                    ),
            ),

            const SizedBox(height: 16),

            _card_(
              title: 'NOISY AUDIO FILE',
              child: Column(
                children: [
                  const Text(
                    'Upload a recording from a crowded environment',
                    style: TextStyle(color: _textDim, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  GestureDetector(
                    onTap: _pickAudioFile,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: _bg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _audioFileName != null ? _green : _border,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            _audioFileName != null
                                ? Icons.check_circle_outline
                                : Icons.upload_file,
                            color: _audioFileName != null ? _green : _textDim,
                            size: 28,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _audioFileName ?? 'Tap to choose audio file',
                            style: TextStyle(
                              color: _audioFileName != null ? _green : _textDim,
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

            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed: _isExtracting ? null : _extractVoice,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _green,
                  disabledBackgroundColor: _green.withValues(alpha: 0.4),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: _isExtracting
                    ? const SizedBox(
                        width: 22, height: 22,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2.5))
                    : const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('Extract Voice',
                              style: TextStyle(color: Colors.white,
                                  fontSize: 16, fontWeight: FontWeight.w600)),
                          SizedBox(width: 6),
                          Icon(Icons.arrow_forward, color: Colors.white, size: 18),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _card_({required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  color: _textDim, fontSize: 11, letterSpacing: 1.2)),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}