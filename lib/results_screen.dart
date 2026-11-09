import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_theme.dart';
import 'api_config.dart';
import 'enrollment_screen.dart';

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
  final double? processingSeconds; // how long the server took
  final String? asrModel;          // 'finetuned' or 'base' (from the server)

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
    this.processingSeconds,
    this.asrModel,
    this.extractedAudioFilename,
    this.enrollmentAudioFilename,
    this.noisyAudioBytes,
  });

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  // Speaker-match thresholds (on the confidence rounded to 2 decimals, as displayed):
  //   below 0.40        -> Voice not detected
  //   0.40 to 0.60      -> Possible match
  //   above 0.60        -> Good match
  static const double _possibleMatchFrom = 0.40;
  static const double _goodMatchAbove = 0.60;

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

  /// Copies the Urdu transcript to the clipboard (for pasting into Word etc.).
  Future<void> _copyTranscript() async {
    final text = widget.transcriptUrdu;
    if (text == null || text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Transcript copied'), duration: Duration(seconds: 2)),
    );
  }

  /// What the transcript card shows: the real transcript, or an honest
  /// message when the server failed or found no speech. No made-up text.
  Widget _transcriptContent() {
    if (!widget.success) {
      return const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: AppTheme.error, size: 18),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Extraction failed on the server. Please try again, and check that the backend is running.',
              style: TextStyle(color: AppTheme.error, fontSize: 13, height: 1.5),
            ),
          ),
        ],
      );
    }

    if (!_hasRealData) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'No speech detected for this speaker in this recording.',
            style: TextStyle(
              color: AppTheme.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'The selected voice may not be in the recording, or it was too quiet. '
            'Check the speaker match confidence below, and listen to the extracted voice above.',
            style: AppTheme.bodyDim,
          ),
        ],
      );
    }

    final english = widget.transcriptEnglish?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Urdu reads right-to-left: aligned to the right, larger for readability.
        SizedBox(
          width: double.infinity,
          child: Text(
            widget.transcriptUrdu!,
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.start,
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 20, height: 1.9),
          ),
        ),
        if (english.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Divider(height: 1, color: AppTheme.border),
          const SizedBox(height: 10),
          Text('"$english"', style: AppTheme.bodyDim),
          const SizedBox(height: 4),
          const Text(
            'Automatic translation — may be inaccurate',
            style: TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 11,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _copyTranscript,
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy transcript'),
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.accentSolid,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
          ),
        ),
      ],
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
                child: _transcriptContent(),
              ),
            ),

            // metrics card: only real values, and only when the server answered
            if (widget.success) ...[
              const SizedBox(height: 16),
              SectionCard(
                title: 'MODEL METRICS',
                child: Column(
                  children: [
                    _matchRow(),
                    _metricRow('Audio duration',
                        widget.audioDuration != null ? '${widget.audioDuration!.toStringAsFixed(1)}s' : 'n/a'),
                    _metricRow('Processing time',
                        widget.processingSeconds != null ? '${widget.processingSeconds!.toStringAsFixed(1)}s' : 'n/a'),
                    _metricRow('Extraction model', 'PS4 (Urdu fine-tuned)'),
                    _metricRow('Transcription model', _asrModelText),
                    _metricRow('Language', 'Urdu', isLast: true),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 24),

            SizedBox(
              width: double.infinity,
              height: 54,
              child: GradientButton(
                label: 'Back to Home',
                // Start a fresh Enrollment screen so it re-checks which speakers exist
                // and clears any old recording / name.
                onPressed: () => Navigator.pushAndRemoveUntil(
                  context,
                  MaterialPageRoute(builder: (_) => const EnrollmentScreen()),
                  (route) => false,
                ),
              ),
            ),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  String get _asrModelText {
    switch (widget.asrModel) {
      case 'finetuned':
        return 'Whisper small (Urdu fine-tuned)';
      case 'base':
        return 'Whisper base';
      default:
        return 'n/a';
    }
  }

  _MatchInfo _matchInfo(double rounded) {
    if (rounded > _goodMatchAbove) {
      return const _MatchInfo('Good match', AppTheme.accentSolid, Color(0xFFE6F5F0));
    }
    if (rounded >= _possibleMatchFrom) {
      return const _MatchInfo('Possible match', AppTheme.warning, AppTheme.warningBg);
    }
    return const _MatchInfo('Voice not detected', AppTheme.error, AppTheme.errorBg);
  }

  /// The confidence number with a plain-language label next to it.
  Widget _matchRow() {
    final c = widget.matchConfidence;
    if (c == null) return _metricRow('Speaker match confidence', 'n/a');

    final info = _matchInfo(double.parse(c.toStringAsFixed(2)));
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppTheme.border, width: 0.5)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text('Speaker match confidence', style: AppTheme.bodyDim),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: info.background,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: info.color),
                ),
                child: Text(
                  info.label,
                  style: TextStyle(color: info.color, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                c.toStringAsFixed(2),
                style: TextStyle(color: info.color, fontSize: 13, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ],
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
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                      color: AppTheme.accentSolid, fontSize: 13, fontWeight: FontWeight.w500)),
            ),
          ),
        ],
      ),
    );
  }
}

/// Label, text/border colour and background colour of the match pill.
class _MatchInfo {
  final String label;
  final Color color;
  final Color background;
  const _MatchInfo(this.label, this.color, this.background);
}