import 'package:biblebookapp/view/constants/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// The five text-size steps used by the ":" menu on the reading screen and
/// on both chat screens.
const List<double> kTextSizeSteps = <double>[0.88, 1.0, 1.12, 1.25, 1.4];

/// Index of the step closest to [scale].
int nearestTextSizeStep(double scale) {
  var best = 0;
  var bestDiff = double.infinity;
  for (var i = 0; i < kTextSizeSteps.length; i++) {
    final d = (kTextSizeSteps[i] - scale).abs();
    if (d < bestDiff) {
      bestDiff = d;
      best = i;
    }
  }
  return best;
}

/// ":" (more) button for a top bar. Opens a small menu under the button with
/// an optional Night mode switch and a 5-step Text size slider.
class TextSizeMenuButton extends StatelessWidget {
  const TextSizeMenuButton({
    super.key,
    required this.color,
    required this.stepIndex,
    required this.onStepChanged,
    this.showNightMode = false,
    this.iconSize = 24,
  });

  final Color color;

  /// Current position, 0–4 (see [kTextSizeSteps]).
  final int stepIndex;
  final ValueChanged<int> onStepChanged;

  /// Reading screen only: adds the Night mode switch row.
  final bool showNightMode;
  final double iconSize;

  void _open(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    var top = 96.0;
    if (box != null && overlay != null) {
      top = box.localToGlobal(Offset(0, box.size.height), ancestor: overlay).dy +
          4;
    }
    showDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (dialogContext) => _TextSizeMenu(
        top: top,
        initialStep: stepIndex.clamp(0, kTextSizeSteps.length - 1),
        showNightMode: showNightMode,
        onStepChanged: onStepChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => _open(context),
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(Icons.more_vert, color: color, size: iconSize),
      ),
    );
  }
}

class _TextSizeMenu extends StatefulWidget {
  const _TextSizeMenu({
    required this.top,
    required this.initialStep,
    required this.showNightMode,
    required this.onStepChanged,
  });

  final double top;
  final int initialStep;
  final bool showNightMode;
  final ValueChanged<int> onStepChanged;

  @override
  State<_TextSizeMenu> createState() => _TextSizeMenuState();
}

class _TextSizeMenuState extends State<_TextSizeMenu> {
  late int _step = widget.initialStep;

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final isDark = themeProvider.isDarkMode;
    final bg = isDark ? const Color(0xFF2A251F) : const Color(0xFFFFFAF0);
    final border = isDark ? const Color(0xFF4A4036) : const Color(0xFFDCCFB6);
    final ink = isDark ? const Color(0xFFF2E8D8) : const Color(0xFF2A2018);
    final muted = isDark ? const Color(0xFFBFB3A2) : const Color(0xFF6B5A4C);
    const accent = Color(0xFFB9772A);

    return Stack(
      children: [
        // Tap outside closes the menu.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
        Positioned(
          top: widget.top,
          right: 12,
          width: 236,
          child: Material(
            color: Colors.transparent,
            child: Container(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF3C230A).withOpacity(0.30),
                    blurRadius: 26,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.showNightMode) ...[
                    InkWell(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(16),
                      ),
                      onTap: () => themeProvider.toggleTheme(!isDark),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                        child: Row(
                          children: [
                            Icon(Icons.nightlight_round,
                                size: 18, color: ink),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Night mode',
                                style: TextStyle(fontSize: 15, color: ink),
                              ),
                            ),
                            Switch.adaptive(
                              value: isDark,
                              activeColor: accent,
                              onChanged: (v) => themeProvider.toggleTheme(v),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Divider(height: 1, thickness: 1, color: border),
                  ],
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Text(
                      'Text size',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                        color: muted,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Row(
                      children: [
                        Text(
                          'A',
                          style: TextStyle(
                            fontSize: 13,
                            fontFamily: 'Georgia',
                            color: ink,
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 4,
                              activeTrackColor: accent,
                              inactiveTrackColor: isDark
                                  ? const Color(0xFF4A4036)
                                  : const Color(0xFFEFE4CC),
                              thumbColor: const Color(0xFF7A4A2A),
                              activeTickMarkColor: Colors.transparent,
                              inactiveTickMarkColor: accent.withOpacity(0.55),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 16,
                              ),
                            ),
                            child: Slider(
                              min: 0,
                              max: (kTextSizeSteps.length - 1).toDouble(),
                              divisions: kTextSizeSteps.length - 1,
                              value: _step.toDouble(),
                              onChanged: (v) {
                                final i = v.round();
                                if (i == _step) return;
                                setState(() => _step = i);
                                widget.onStepChanged(i);
                              },
                            ),
                          ),
                        ),
                        Text(
                          'A',
                          style: TextStyle(
                            fontSize: 22,
                            fontFamily: 'Georgia',
                            color: ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
