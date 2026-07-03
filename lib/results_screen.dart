import 'package:flutter/material.dart';

class ResultsScreen extends StatelessWidget {
  final String speakerName;
  final String fileName;
  final bool success;
  final bool demoMode;

  const ResultsScreen({
    super.key,
    required this.speakerName,
    required this.fileName,
    required this.success,
    this.demoMode = false,
  });

  static const _bg     = Color(0xFF0D0F12);
  static const _card   = Color(0xFF161A1F);
  static const _green  = Color(0xFF1D9E75);
  static const _text   = Color(0xFFF0F0F0);
  static const _textDim= Color(0xFF8A8A8A);
  static const _border = Color(0xFF2A2D32);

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
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('آج مارکیٹ میں بہت بھیڑ ہے...',
                        style: TextStyle(color: Colors.white70, fontSize: 14, height: 1.6)),
                    SizedBox(height: 6),
                    Text('"Today the market is very crowded..."',
                        style: TextStyle(color: _textDim, fontSize: 12)),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // metrics card
            _card_(
              title: 'MODEL METRICS',
              child: Column(
                children: [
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