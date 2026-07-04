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

  final List<String> _speakers = ['Ahmed Iqbal', 'Sara Khan', 'Bilal Hussain'];
  String? _selectedSpeaker;

  String? _audioFileName;
  String? _audioFilePath;
  bool _isExtracting = false;

  Future<void> _pickAudioFile() async {
  setState(() {
    _audioFileName = 'test_audio.ogg';
    _audioFilePath = null; // will use demo mode
  });
}

  Future<void> _extractVoice() async {
    if (_selectedSpeaker == null) {
      _showSnack('Please select a target speaker');
      return;
    }

    setState(() => _isExtracting = true);

    // If no real file, go straight to results in demo mode
    if (_audioFilePath == null) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ResultsScreen(
          speakerName: _selectedSpeaker!,
          fileName: _audioFileName ?? 'test_audio.ogg',
          success: true,
         ),
        ),
      );
      return;
    }

    try {
      const apiUrl = 'http://10.0.2.2:8000/extract';
      final request = http.MultipartRequest('POST', Uri.parse(apiUrl))
        ..fields['speaker_name'] = _selectedSpeaker!
        ..files.add(await http.MultipartFile.fromPath('audio', _audioFilePath!));

      final response = await request.send().timeout(const Duration(seconds: 30));

      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ResultsScreen(
              speakerName: _selectedSpeaker!,
              fileName: _audioFileName!,
              success: response.statusCode == 200,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ResultsScreen(
              speakerName: _selectedSpeaker!,
              fileName: _audioFileName!,
              success: true,
            ),
          ),
        );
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
              child: DropdownButtonFormField<String>(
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
                hint: const Text('Select enrolled speaker',
                    style: TextStyle(color: _textDim, fontSize: 13)),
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