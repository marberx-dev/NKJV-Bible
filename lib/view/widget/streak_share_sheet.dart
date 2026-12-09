import 'package:biblebookapp/view/constants/theme_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Card 2249: share bottom sheet for Streak → Devotion ("Share Devotional").
///
/// Two rows, in this order: Share as Text, Share as Image. Drag down, tap
/// outside or the close "×" closes it. The sheet closes itself before it
/// calls [onShareAsText] / [onShareAsImage].
Future<void> showStreakShareSheet(
  BuildContext context, {
  required String title,
  required String textSubtitle,
  required String imageSubtitle,
  required VoidCallback onShareAsText,
  required VoidCallback onShareAsImage,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.35),
    // Keeps the sheet a sensible width on iPad; phones use the full width.
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (sheetContext) => _StreakShareSheet(
      title: title,
      textSubtitle: textSubtitle,
      imageSubtitle: imageSubtitle,
      onShareAsText: () {
        Navigator.of(sheetContext).pop();
        onShareAsText();
      },
      onShareAsImage: () {
        Navigator.of(sheetContext).pop();
        onShareAsImage();
      },
    ),
  );
}

class _StreakShareSheet extends StatelessWidget {
  const _StreakShareSheet({
    required this.title,
    required this.textSubtitle,
    required this.imageSubtitle,
    required this.onShareAsText,
    required this.onShareAsImage,
  });

  final String title;
  final String textSubtitle;
  final String imageSubtitle;
  final VoidCallback onShareAsText;
  final VoidCallback onShareAsImage;

  @override
  Widget build(BuildContext context) {
    final isDark =
        Provider.of<ThemeProvider>(context).isDarkMode;
    final bg = isDark ? const Color(0xFF2A251F) : const Color(0xFFFBF3E7);
    final ink = isDark ? const Color(0xFFF2E8D8) : const Color(0xFF4A2C17);
    final muted = isDark ? const Color(0xFFBFB3A2) : const Color(0xFF8A7566);
    final line = isDark ? const Color(0xFF4A4036) : const Color(0xFFE6D9C6);
    final grabber = isDark ? const Color(0xFF6B5F52) : const Color(0xFFB9AA9A);
    final width = MediaQuery.of(context).size.width;
    final isTablet = width > 600;

    return Material(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: grabber,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 44,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 44),
                          child: Text(
                            title,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Georgia',
                              fontSize: isTablet ? 21 : 19,
                              fontWeight: FontWeight.w700,
                              color: ink,
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            tooltip: 'Close',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                            icon: Icon(Icons.close, color: ink, size: 22),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _row(
                    icon: Icons.description_outlined,
                    label: 'Share as Text',
                    subtitle: textSubtitle,
                    ink: ink,
                    muted: muted,
                    onTap: onShareAsText,
                  ),
                  Divider(height: 1, thickness: 1, color: line),
                  _row(
                    icon: Icons.image_outlined,
                    label: 'Share as Image',
                    subtitle: imageSubtitle,
                    ink: ink,
                    muted: muted,
                    onTap: onShareAsImage,
                  ),
                ],
              ),
            ),
          ),
    );
  }

  Widget _row({
    required IconData icon,
    required String label,
    required String subtitle,
    required Color ink,
    required Color muted,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 2),
        child: Row(
          children: [
            Icon(icon, color: ink, size: 30),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'Georgia',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, color: ink, size: 26),
          ],
        ),
      ),
    );
  }
}
