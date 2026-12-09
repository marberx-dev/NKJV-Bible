import 'dart:ui' show ImageFilter;

import 'package:biblebookapp/services/wallet_service.dart';
import 'package:flutter/material.dart';

/// An AI answer the user has no credits for: the first lines are shown
/// blurred, with the "Today's free questions are used" card under them.
/// Used by Chat and Prayer. The text itself is never readable or copyable
/// until [onUnlock] succeeds and the caller shows the normal answer.
class LockedAnswerView extends StatelessWidget {
  const LockedAnswerView({
    super.key,
    required this.text,
    required this.isDark,
    this.onUnlock,
    this.previewStyle,
  });

  final String text;
  final bool isDark;

  /// Null hides the button (read-only places such as chat history).
  final VoidCallback? onUnlock;
  final TextStyle? previewStyle;

  static String get _body {
    final n = WalletService.dailyFreeQuestions;
    if (n > 0) {
      return 'Unlock this answer now, or come back tomorrow for $n more '
          'free question${n == 1 ? '' : 's'}.';
    }
    // No daily free-question count is configured in the app yet.
    return 'Unlock this answer now, or come back later for more free '
        'questions.';
  }

  @override
  Widget build(BuildContext context) {
    final ink = isDark ? const Color(0xFFF7F0E6) : const Color(0xFF4A2C17);
    final muted = isDark
        ? Colors.white.withOpacity(0.72)
        : const Color(0xFF7A6455);
    final cardBg =
        isDark ? Colors.white.withOpacity(0.08) : const Color(0xFFF6E9D6);
    final cardBorder =
        isDark ? Colors.white.withOpacity(0.18) : const Color(0xFFE9D7B8);
    final preview = text.characters.take(260).toString();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Blurred, fading preview. Not readable, not selectable.
        ExcludeSemantics(
          child: IgnorePointer(
            child: SizedBox(
              height: 96,
              child: ClipRect(
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.white, Colors.transparent],
                    stops: [0.3, 1.0],
                  ).createShader(rect),
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Text(
                        preview,
                        maxLines: 4,
                        overflow: TextOverflow.clip,
                        textScaler: TextScaler.noScaling,
                        style: (previewStyle ??
                                const TextStyle(fontSize: 16, height: 1.5))
                            .copyWith(color: ink),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: const BoxDecoration(
                      color: Color(0xFF8D5A34),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.lock, size: 15, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "Today's free questions are used",
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _body,
                style: TextStyle(fontSize: 13, height: 1.35, color: muted),
              ),
              if (onUnlock != null) ...[
                const SizedBox(height: 12),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: onUnlock,
                    borderRadius: BorderRadius.circular(24),
                    child: Ink(
                      height: 46,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        gradient: const LinearGradient(
                          colors: [Color(0xFFA9673C), Color(0xFF7A4524)],
                        ),
                      ),
                      child: const Center(
                        child: Text(
                          'Unlock this answer',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
