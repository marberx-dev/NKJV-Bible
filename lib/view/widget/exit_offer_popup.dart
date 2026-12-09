import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Exit offer pop-up card (prototype v26): dimmed, blurred backdrop, sunrise
/// image on top, gold badge, headline, price card with tick chips, CTA,
/// fine print and the "No thanks" link.
///
/// UI only. The caller owns the product, the purchase and the "shown once"
/// flag. Used by the auto-renewable paywall (30% off the first year) and the
/// one-time paywall (30% off Lifetime).
class ExitOfferPopup extends StatelessWidget {
  const ExitOfferPopup({
    super.key,
    required this.badge,
    required this.headlineStart,
    required this.headlineAccent,
    required this.headlineEnd,
    required this.subLine,
    required this.cardTitle,
    required this.wasPrice,
    required this.nowPrice,
    required this.priceSuffix,
    required this.chips,
    required this.ctaLabel,
    required this.finePrint,
    required this.onClaim,
    required this.onClose,
    required this.onDecline,
    this.cardNote,
    this.showClose = true,
  });

  /// Sunrise Bible-reading backdrop, shared with the paywall.
  static const String heroAsset = 'assets/onboarding/paywall_sunrise.jpg';

  static const String declineLabel =
      "No thanks, I'll continue with limited access";

  /// Shown in capitals, e.g. "✦ One-time offer".
  final String badge;

  /// "Wait, take " + accent "30% off" + "\nyour first year."
  final String headlineStart;
  final String headlineAccent;
  final String headlineEnd;

  final String subLine;
  final String cardTitle;

  /// Crossed-out price. Empty hides it.
  final String wasPrice;
  final String nowPrice;

  /// "first year" / "one time".
  final String priceSuffix;

  /// Small line under the price, e.g. "Includes 5,000 AI credits".
  final String? cardNote;
  final List<String> chips;
  final String ctaLabel;
  final String finePrint;

  /// Null disables the button (product not ready).
  final VoidCallback? onClaim;
  final VoidCallback onClose;
  final VoidCallback onDecline;
  final bool showClose;

  static const Color _paper = Color(0xFFFBF4E2);
  static const Color _gold = Color(0xFFB08B3F);
  static const Color _accent = Color(0xFF9A5323);
  static const String _serif = 'Georgia';

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Dim + blur whatever is behind. Taps here do nothing.
          ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: const ColoredBox(color: Color(0x991E140A)),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Material(
                    color: Colors.transparent,
                    child: _card(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card() {
    return Container(
      decoration: BoxDecoration(
        color: _paper,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0xCCD6AA5A), width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0xB3000000),
            blurRadius: 70,
            spreadRadius: -22,
            offset: Offset(0, 34),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _hero(),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontFamily: _serif,
                      fontWeight: FontWeight.w700,
                      fontSize: 24,
                      height: 1.12,
                      color: Color(0xFF241A0F),
                    ),
                    children: [
                      TextSpan(text: headlineStart),
                      TextSpan(
                        text: headlineAccent,
                        style: const TextStyle(color: _accent),
                      ),
                      TextSpan(text: headlineEnd),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 7),
                Text(
                  subLine,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF5A4A30),
                  ),
                ),
                const SizedBox(height: 14),
                _priceCard(),
                const SizedBox(height: 14),
                _cta(),
                const SizedBox(height: 8),
                Text(
                  finePrint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 10.8,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF7A6A4E),
                  ),
                ),
                const SizedBox(height: 3),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onDecline,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Text(
                      declineLabel,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF6B5A44),
                        decoration: TextDecoration.underline,
                        decorationColor: Color(0xFF6B5A44),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _hero() {
    return SizedBox(
      height: 148,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            heroAsset,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -0.76),
            errorBuilder: (_, __, ___) =>
                const ColoredBox(color: Color(0xFFEEDBA6)),
          ),
          // Darker at the top, fading into the card colour at the bottom.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x471E140A),
                  Color(0x00FBF4E2),
                  Color(0x9EFBF4E2),
                  _paper,
                ],
                stops: [0.0, 0.36, 0.74, 1.0],
              ),
            ),
          ),
          if (showClose)
            Positioned(
              top: 4,
              right: 4,
              child: Semantics(
                button: true,
                label: 'Close',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onClose,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0x61FFFFFF),
                      ),
                      child: const Icon(
                        Icons.close,
                        size: 12,
                        color: Color(0xB83C2D19),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 4,
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFB5712E), Color(0xFFD6B063)],
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0xB3784614),
                      blurRadius: 16,
                      spreadRadius: -8,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Text(
                  badge.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.85,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _priceCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _gold, width: 2),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFBF2), Color(0xFFF8EFD6)],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x8096712E),
            blurRadius: 38,
            spreadRadius: -18,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            cardTitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: _serif,
              fontWeight: FontWeight.w700,
              fontSize: 18,
              color: Color(0xFF241A0F),
            ),
          ),
          const SizedBox(height: 7),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                children: [
                  if (wasPrice.isNotEmpty && wasPrice != nowPrice) ...[
                    TextSpan(
                      text: wasPrice,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFB09A74),
                        decoration: TextDecoration.lineThrough,
                        // Explicit colour: dark theme otherwise paints a
                        // near-invisible strike.
                        decorationColor: Color(0xFF8A7550),
                        decorationThickness: 2,
                      ),
                    ),
                    const TextSpan(text: '  '),
                  ],
                  TextSpan(
                    text: nowPrice,
                    style: const TextStyle(
                      fontFamily: _serif,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      color: _accent,
                    ),
                  ),
                  TextSpan(
                    text: ' $priceSuffix',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF6B5A44),
                    ),
                  ),
                ],
              ),
              maxLines: 1,
            ),
          ),
          if (cardNote != null && cardNote!.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              cardNote!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF6B5A44),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final chip in chips)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F1E3),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '✓ $chip',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF4F6A45),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cta() {
    final enabled = onClaim != null;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: SizedBox(
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFC07A3C), Color(0xFF9A5323)],
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Color(0xB39A5323),
                blurRadius: 26,
                spreadRadius: -12,
                offset: Offset(0, 14),
              ),
            ],
          ),
          child: ElevatedButton(
            onPressed: onClaim,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                ctaLabel,
                maxLines: 1,
                style: const TextStyle(
                  fontFamily: _serif,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFFFF6EA),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
