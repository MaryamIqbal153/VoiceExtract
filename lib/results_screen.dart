import 'package:flutter/material.dart';

class ResultsScreen extends StatelessWidget {
  final String speakerName;
  final String fileName;
  final bool success;
  final bool demoMode;

  // NEW: real values from the backend response. All optional, so the screen
  // still works with the old demo text if any of these are missing.
  final String? transcriptUrdu;
  final String? transcriptEnglish;
  final double? matchConfidence;
  final int? numSpeakersDetected;
  final double? audioDuration;

  const ResultsScreen({
    super.key,
    required this.speakerName,
    required this.fileName,
    required this.success,
    this.demoMode = false,
    this.transcriptUrdu,
    this.transcriptEnglish,
    this.matchConfidence,
    this.numSpeakersDetected,
    this.audioDuration,
  });

  static const _bg     = Color(0xFF0D0F12);
  static const _card   = Color(0xFF161A1F);
  static const _green  = Color(0xFF1D9E75);
  static const _text   = Color(0xFFF0F0F0);
  static const _textDim= Color(0xFF8A8A8A);
  static const _border = Color(0xFF2A2D32);

  bool get _hasRealData => transcriptUrdu != null && transcriptUrdu!.isNotEmpty;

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
        title: const Text('Results',
            style: TextStyle(color: _text, fontSize: 16, fontWeight: FontWeight.w600)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            if (demoMode)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF2A2410),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFBA7517)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, color: Color(0xFFEF9F27), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Demo mode — backend not connected yet',
                        style: TextStyle(color: Color(0xFFEF9F27), fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            // NEW: green banner confirming this is a real model result, not
            // canned text — good to have visible during your presentation.
            if (_hasRealData)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF102A1D),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _green),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.smart_toy_outlined, color: _green, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Live model output (pretrained, not yet fine-tuned on Urdu)',
                        style: TextStyle(color: _green, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            // clean audio card
            _card_(
              title: 'CLEAN AUDIO',
              child: Column(
                children: [
                  _fakeWaveform(),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 44, height: 44,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle, color: _green,
                        ),
                        child: const Icon(Icons.play_arrow, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      Text('$speakerName · extracted',
                          style: const TextStyle(color: _textDim, fontSize: 12)),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // transcript card
            _card_(
              title: 'TRANSCRIPT (URDU / ENGLISH)',
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _bg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _hasRealData ? transcriptUrdu! : 'آج مارکیٹ میں بہت بھیڑ ہے...',
                      style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.6),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _hasRealData
                          ? '"${transcriptEnglish ?? ''}"'
                          : '"Today the market is very crowded..."',
                      style: const TextStyle(color: _textDim, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // metrics card
            _card_(
              title: 'MODEL METRICS',
              child: Column(
                children: _hasRealData
                    ? [
                        _metricRow('Speaker match confidence',
                            matchConfidence != null ? matchConfidence!.toStringAsFixed(2) : 'n/a'),
                        _metricRow('Speakers detected in mixture',
                            numSpeakersDetected?.toString() ?? 'n/a'),
                        _metricRow('Audio duration',
                            audioDuration != null ? '${audioDuration!.toStringAsFixed(1)}s' : 'n/a'),
                        _metricRow('Language', 'Urdu', isLast: true),
                      ]
                    : [
                        _metricRow('SI-SNRi', '+12.4 dB'),
                        _metricRow('WER', '8.2%'),
                        _metricRow('Language', 'Urdu', isLast: true),
                      ],
              ),
            ),

            const SizedBox(height: 24),

            SizedBox(
              width: double.infinity,
              height: 54,
              child: OutlinedButton(
                onPressed: () => Navigator.popUntil(context, (r) => r.isFirst),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: _border),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Back to Home',
                    style: TextStyle(color: _text, fontSize: 15, fontWeight: FontWeight.w500)),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _fakeWaveform() {
    final heights = [8.0, 20.0, 28.0, 18.0, 32.0, 22.0, 28.0, 14.0, 26.0, 20.0, 10.0];
    return SizedBox(
      height: 36,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: heights
            .map((h) => Container(
                  width: 4, height: h,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: _green,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _metricRow(String label, String value, {bool isLast = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(bottom: BorderSide(color: _border, width: 0.5)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: _textDim, fontSize: 12)),
          Text(value,
              style: const TextStyle(color: _green, fontSize: 13, fontWeight: FontWeight.w500)),
        ],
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