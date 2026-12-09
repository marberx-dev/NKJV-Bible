import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';

/// Bottom-sheet loader for the paywall (app icon + 3 progress dots).
///
/// The buy / restore code shows its progress with EasyLoading from many
/// places. Between [begin] and [end] that centre loader is made invisible and
/// [visible] follows it instead, so the paywall can draw
/// [PaywallSheetLoaderView] at the bottom of the screen. Nothing in the buy or
/// restore logic changes. Toasts keep their normal look.
class PaywallSheetLoader {
  PaywallSheetLoader._();

  /// True while a loader should be on screen.
  static final ValueNotifier<bool> visible = ValueNotifier<bool>(false);

  static int _depth = 0;
  static int _toasts = 0;
  static bool _hidden = false;

  // Cards 2257 / 2259 (8 Dec): what the buy code asks for is kept in
  // [_wanted]; [visible] is what is drawn.
  //  - While the app is not in front (Apple's purchase sheet or password
  //    prompt is up) the sheet loader is hidden at once.
  //  - A dismiss followed quickly by a new show (the buy code does this
  //    several times in a row) no longer makes the sheet slide out and in:
  //    hiding waits a moment, and showing after the app comes back waits a
  //    moment too.
  static bool _wanted = false;
  static bool _appInFront = true;
  static Timer? _hideTimer;
  static Timer? _showTimer;
  static final _SheetLoaderLifecycle _lifecycle = _SheetLoaderLifecycle();
  static const Duration _kHideDelay = Duration(milliseconds: 400);
  static const Duration _kShowAfterResumeDelay = Duration(milliseconds: 450);

  static void _setWanted(bool wanted) {
    _wanted = wanted;
    _apply();
  }

  static void _onLifecycle(AppLifecycleState state) {
    final inFront = state == AppLifecycleState.resumed;
    if (inFront == _appInFront) return;
    _appInFront = inFront;
    if (!inFront) {
      _showTimer?.cancel();
      _hideTimer?.cancel();
      visible.value = false;
      return;
    }
    if (!_wanted) return;
    _showTimer?.cancel();
    _showTimer = Timer(_kShowAfterResumeDelay, _apply);
  }

  static void _apply() {
    final show = _wanted && _appInFront && _depth > 0 && _toasts == 0;
    if (show) {
      _hideTimer?.cancel();
      if (_showTimer?.isActive ?? false) return; // waiting after resume
      visible.value = true;
      return;
    }
    _showTimer?.cancel();
    if (!visible.value) return;
    if (!_appInFront || _depth == 0 || _toasts > 0) {
      _hideTimer?.cancel();
      visible.value = false;
      return;
    }
    if (_hideTimer?.isActive ?? false) return;
    _hideTimer = Timer(_kHideDelay, () {
      if (_wanted && _appInFront && _depth > 0 && _toasts == 0) return;
      visible.value = false;
    });
  }

  static Color? _bg;
  static Color? _text;
  static Color? _indicator;
  static Widget? _indicatorWidget;
  static List<BoxShadow>? _shadow;

  /// Start of a paywall buy / restore tap.
  static void begin() {
    _depth++;
    if (_depth != 1) return;
    EasyLoading.addStatusCallback(_onStatus);
    _hide();
    _appInFront = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(_lifecycle);
    _setWanted(EasyLoading.isShow);
  }

  /// End of that tap (success, cancel or error).
  static void end() {
    if (_depth == 0) return;
    _depth--;
    if (_depth == 0) _stop();
  }

  /// Paywall closed: always give the normal loader back.
  static void reset() {
    if (_depth == 0) return;
    _depth = 0;
    _stop();
  }

  /// Called by [Constants.showToast] so a toast is never invisible.
  static void toastStarted() {
    if (_depth == 0) return;
    _toasts++;
    _hideTimer?.cancel();
    _showTimer?.cancel();
    visible.value = false;
    _unhide();
  }

  static void toastEnded() {
    if (_toasts == 0) return;
    _toasts--;
    if (_toasts == 0 && _depth > 0) _hide();
  }

  static void _stop() {
    EasyLoading.removeCallback(_onStatus);
    WidgetsBinding.instance.removeObserver(_lifecycle);
    _hideTimer?.cancel();
    _showTimer?.cancel();
    _wanted = false;
    _unhide();
    visible.value = false;
  }

  static void _onStatus(EasyLoadingStatus status) {
    if (_depth == 0) return;
    _setWanted(status != EasyLoadingStatus.dismiss);
  }

  static void _hide() {
    if (_hidden) return;
    final e = EasyLoading.instance;
    _bg = e.backgroundColor;
    _text = e.textColor;
    _indicator = e.indicatorColor;
    _indicatorWidget = e.indicatorWidget;
    _shadow = e.boxShadow;
    e
      ..backgroundColor = Colors.transparent
      ..textColor = Colors.transparent
      ..indicatorColor = Colors.transparent
      ..indicatorWidget = const SizedBox.shrink()
      ..boxShadow = const <BoxShadow>[];
    _hidden = true;
  }

  static void _unhide() {
    if (!_hidden) return;
    EasyLoading.instance
      ..backgroundColor = _bg
      ..textColor = _text
      ..indicatorColor = _indicator
      ..indicatorWidget = _indicatorWidget
      ..boxShadow = _shadow;
    _hidden = false;
  }
}

class _SheetLoaderLifecycle with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    PaywallSheetLoader._onLifecycle(state);
  }
}

/// The sheet itself. Put it in a `Positioned.fill` above the paywall.
class PaywallSheetLoaderView extends StatelessWidget {
  const PaywallSheetLoaderView({super.key});

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final sheet = Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(24, 30, 24, bottom + 34),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFDF8),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 24,
            offset: Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x4050320F),
                  blurRadius: 16,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.asset(
              'assets/Icon-1024.png',
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const ColoredBox(
                color: Color(0xFFE8D5C4),
                child: Icon(Icons.menu_book,
                    size: 34, color: Color(0xFF96712E)),
              ),
            ),
          ),
          const SizedBox(height: 18),
          _SheetLoaderDots(animate: !reduceMotion),
        ],
      ),
    );

    return Semantics(
      label: 'Please wait',
      liveRegion: true,
      child: Stack(
        children: [
          // Dim the paywall and stop taps while the purchase is working.
          const Positioned.fill(
            child: AbsorbPointer(
              child: ColoredBox(color: Color(0x59000000)),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: reduceMotion
                ? sheet
                : TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 1, end: 0),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    builder: (_, t, child) => FractionalTranslation(
                      translation: Offset(0, t),
                      child: child,
                    ),
                    child: sheet,
                  ),
          ),
        ],
      ),
    );
  }
}

class _SheetLoaderDots extends StatefulWidget {
  const _SheetLoaderDots({required this.animate});

  final bool animate;

  @override
  State<_SheetLoaderDots> createState() => _SheetLoaderDotsState();
}

class _SheetLoaderDotsState extends State<_SheetLoaderDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant _SheetLoaderDots oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.animate && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const on = Color(0xFF9A5323);
    const off = Color(0xFFE2D2B2);
    return SizedBox(
      height: 10,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          // One dot is lit at a time, moving left to right.
          final active = widget.animate ? (_c.value * 3).floor() % 3 : 1;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: i == active ? 22 : 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: i == active ? on : off,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
