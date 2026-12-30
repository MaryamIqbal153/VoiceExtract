import 'package:flutter/material.dart';

/// VoiceExtract — shared design tokens.
///
/// Concept: a light, professional base with ONE deliberate signature
/// element — a green→teal gradient — used consistently on primary actions
/// and the waveform. Everything else (cards, text, borders) stays quiet
/// and flat around it.
///
/// To adjust the theme later, change values here — every screen reads
/// from this file, so a single edit updates the whole app.
class AppTheme {
  AppTheme._(); // no instances — this is just a bag of constants

  // ---- Base surfaces ----
  static const Color bg        = Color(0xFFE9EFEC); // slightly deeper, so cards visibly pop
  static const Color card      = Color(0xFFFFFFFF); // plain white cards
  static const Color border    = Color(0xFFC9D2CD); // darker, clearly visible edges

  // ---- Text ----
  static const Color textPrimary   = Color(0xFF16231F); // deep charcoal, not pure black
  static const Color textSecondary = Color(0xFF5C6B67); // muted slate

  // ---- Accent (the one signature gradient) ----
  static const Color accentStart = Color(0xFF1FAE7A); // medium-saturation green
  static const Color accentEnd   = Color(0xFF0E9488); // deeper teal-green

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [accentStart, accentEnd],
  );

  // A single flat accent color, for places a gradient doesn't fit
  // (small icons, text highlights, thin borders on selected states).
  static const Color accentSolid = accentStart;

  // ---- Semantic ----
  static const Color error   = Color(0xFFD64545);
  static const Color warning = Color(0xFFC98A1B);
  static const Color errorBg   = Color(0xFFFBEAEA);
  static const Color warningBg = Color(0xFFFBF3E3);

  // ---- Shared text styles ----
  static const TextStyle heading = TextStyle(
    color: textPrimary,
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle sectionLabel = TextStyle(
    color: textSecondary,
    fontSize: 11,
    letterSpacing: 1.0,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle body = TextStyle(
    color: textPrimary,
    fontSize: 14,
    height: 1.5,
  );

  static const TextStyle bodyDim = TextStyle(
    color: textSecondary,
    fontSize: 12,
  );

  // ---- Shared shapes ----
  static BoxDecoration cardDecoration = BoxDecoration(
    color: card,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: border),
    boxShadow: [
      BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 3)),
    ],
  );

  static InputDecoration fieldDecoration({String? hint}) => InputDecoration(
        filled: true,
        fillColor: bg,
        hintText: hint,
        hintStyle: bodyDim,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: accentSolid, width: 1.4),
        ),
      );
}

/// Reusable primary action button with the signature gradient.
/// Use this for the one or two most important actions per screen
/// (Enroll Speaker, Extract Voice) — not for every button, so the
/// gradient stays meaningful rather than decorative.
class GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;

  const GradientButton({
    super.key,
    required this.label,
    this.icon,
    required this.onPressed,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null || loading;
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: AppTheme.accentGradient,
          borderRadius: BorderRadius.circular(12),
          boxShadow: disabled
              ? []
              : [
                  BoxShadow(
                    color: AppTheme.accentEnd.withValues(alpha: 0.25),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
        ),
        child: Opacity(
          opacity: disabled ? 0.55 : 1.0,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: disabled ? null : onPressed,
              child: Center(
                child: loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.5,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (icon != null) ...[
                            const SizedBox(width: 6),
                            Icon(icon, color: Colors.white, size: 18),
                          ],
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reusable card shell — replaces the repeated `_card_()` helper that
/// used to be copy-pasted into every screen.
class SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const SectionCard({super.key, required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: AppTheme.cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTheme.sectionLabel),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

/// Progress panel for long server jobs (extraction, upload, ...).
/// The bar keeps moving (it is "indeterminate" because the server does not
/// report real percentages) and a timer shows how long the job has run.
class ProgressPanel extends StatelessWidget {
  final String title;
  final int elapsedSeconds;
  final String? note;

  const ProgressPanel({
    super.key,
    required this.title,
    required this.elapsedSeconds,
    this.note,
  });

  String get _elapsedText {
    final minutes = elapsedSeconds ~/ 60;
    final seconds = (elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.accentSolid),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                _elapsedText,
                style: const TextStyle(
                  color: AppTheme.accentSolid,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: const LinearProgressIndicator(
              minHeight: 6,
              color: AppTheme.accentSolid,
              backgroundColor: AppTheme.border,
            ),
          ),
          if (note != null) ...[
            const SizedBox(height: 10),
            Text(note!, style: AppTheme.bodyDim),
          ],
        ],
      ),
    );
  }
}