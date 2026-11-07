import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'api_config.dart';

class ResultsScreen extends StatefulWidget {
  final String speakerName;
  final String fileName;
  final bool success;
  final bool demoMode;

  final String? transcriptUrdu;
  final String? transcriptEnglish;
  final double? matchConfidence;
  final int? numSpeakersDetected;
  final double? audioDuration;

  // NEW: what we need to actually play all 3 audios.
  final String? extractedAudioFilename;   // fetched from backend via /audio/<filename>
  final String? enrollmentAudioFilename;  // fetched from backend via /audio/<filename>
  final Uint8List? noisyAudioBytes;       // already in memory, no fetch needed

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
    this.extractedAudioFilename,
    this.enrollmentAudioFilename,
    this.noisyAudioBytes,
  });

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  final AudioPlayer _player = AudioPlayer();

  // which row is currently playing/loading, so we can show the right icon
  // on the right row. null = nothing playing.
  String? _activeId;
  bool _loadingId = false;

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _activeId = null);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  bool get _hasRealData => widget.transcriptUrdu != null && widget.transcriptUrdu!.isNotEmpty;

    Future<void> _toggle(String id, Future<Source?> Function() buildSource) async {
    if (_loadingId) return; // ignore taps while audio is still loading

    if (_activeId == id) {
      await _player.stop();
      if (mounted) setState(() => _activeId = null);
      return;
    }

    final somethingElsePlaying = _activeId != null;
    setState(() {
      _activeId = id;
      _loadingId = true;
    });

    try {
      final source = await buildSource();
      if (source == null) {
        if (mounted) {
          setState(() {
            _activeId = null;
            _loadingId = false;
          });
        }
        return;
      }
      if (somethingElsePlaying) await _player.stop();
      await _player.play(source);
    } catch (e) {
      debugPrint('DEBUG: playback error for $id: $e');
      final isAbort = e.toString().contains('AbortError');
      if (mounted && !isAbort) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not play audio: $e'), backgroundColor: AppTheme.card),
        );
      }
      if (mounted) setState(() => _activeId = null);
    } finally {
      if (mounted) setState(() => _loadingId = false);
    }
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
        title: const Text('Results', style: AppTheme.heading),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            if (widget.demoMode)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppTheme.warningBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.warning),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, color: AppTheme.warning, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Demo mode — backend not connected yet',
                        style: TextStyle(color: AppTheme.warning, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            if (_hasRealData)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFFE6F5F0),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.accentSolid),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.smart_toy_outlined, color: AppTheme.accentSolid, size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Live model output (fine-tuned target speaker extraction, PS4)',
                        style: TextStyle(color: AppTheme.accentSolid, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),

            // ---- Playback card: all 3 audios ----
            SectionCard(
              title: 'AUDIO PLAYBACK',
              child: Column(
                children: [
                  _playRow(
                    id: 'enrollment',
                    label: 'Enrollment sample',
                    subtitle: widget.speakerName,
                    enabled: widget.enrollmentAudioFilename != null,
                    onTap: () => _toggle('enrollment', () async {
                      if (widget.enrollmentAudioFilename == null) return null;
                      return UrlSource('${ApiConfig.baseUrl}/audio/${widget.enrollmentAudioFilename}');
                    }),
                  ),
                  const SizedBox(height: 12),
                  _playRow(
                    id: 'mixture',
                    label: 'Noisy mixture (uploaded)',
                    subtitle: widget.fileName,
                    enabled: widget.noisyAudioBytes != null,
                    onTap: () => _toggle('mixture', () async {
                      if (widget.noisyAudioBytes == null) return null;
                      return BytesSource(widget.noisyAudioBytes!);
                    }),
                  ),
                  const SizedBox(height: 12),
                  _playRow(
                    id: 'extracted',
                    label: 'Extracted voice',
                    subtitle: '${widget.speakerName} · isolated',
                    enabled: widget.extractedAudioFilename != null,
                    onTap: () => _toggle('extracted', () async {
                      if (widget.extractedAudioFilename == null) return null;
                      return UrlSource('${ApiConfig.baseUrl}/audio/${widget.extractedAudioFilename}');
                    }),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // transcript card
            SectionCard(
              title: 'TRANSCRIPT (URDU / ENGLISH)',
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.bg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _hasRealData ? widget.transcriptUrdu! : 'آج مارکیٹ میں بہت بھیڑ ہے...',
                      style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14, height: 1.6),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _hasRealData
                          ? '"${widget.transcriptEnglish ?? ''}"'
                          : '"Today the market is very crowded..."',
                      style: AppTheme.bodyDim,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // metrics card
            SectionCard(
              title: 'MODEL METRICS',
              child: Column(
                children: _hasRealData
                    ? [
                        _metricRow('Speaker match confidence',
                            widget.matchConfidence != null ? widget.matchConfidence!.toStringAsFixed(2) : 'n/a'),
                        _metricRow('Audio duration',
                            widget.audioDuration != null ? '${widget.audioDuration!.toStringAsFixed(1)}s' : 'n/a'),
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
              child: GradientButton(
                label: 'Back to Home',
                onPressed: () => Navigator.popUntil(context, (r) => r.isFirst),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _playRow({
    required String id,
    required String label,
    required String subtitle,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    final isActive = _activeId == id;
    final isLoading = isActive && _loadingId;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: isActive ? AppTheme.accentSolid : AppTheme.border),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: enabled ? onTap : null,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: enabled ? AppTheme.accentGradient : null,
                color: enabled ? null : AppTheme.border,
              ),
              child: isLoading
                  ? const Padding(
                      padding: EdgeInsets.all(10),
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                    )
                  : Icon(
                      isActive ? Icons.stop : Icons.play_arrow,
                      color: enabled ? Colors.white : AppTheme.textSecondary,
                      size: 20,
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        color: AppTheme.textPrimary, fontSize: 13, fontWeight: FontWeight.w600)),
                Text(
                  enabled ? subtitle : 'Not available',
                  style: AppTheme.bodyDim,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metricRow(String label, String value, {bool isLast = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: isLast ? null : const Border(bottom: BorderSide(color: AppTheme.border, width: 0.5)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppTheme.bodyDim),
          Text(value,
              style: const TextStyle(
                  color: AppTheme.accentSolid, fontSize: 13, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}