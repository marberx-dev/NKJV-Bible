import 'dart:convert';
import 'dart:math' as math;

import 'package:biblebookapp/streak/streak_service.dart';
import 'package:biblebookapp/streak_flow/mood_prayer_data.dart';
import 'package:biblebookapp/streak_flow/streak_flow_screens.dart';
import 'package:biblebookapp/view/constants/colors.dart';
import 'package:biblebookapp/view/constants/share_preferences.dart';
import 'package:biblebookapp/view/constants/theme_provider.dart';
import 'package:biblebookapp/view/constants/images.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

/// "Your Faith Journey" full screen: calendar and streak cards.
/// Shown when user taps info (i) on Daily Journey instead of the pop-up dialog.
class YourFaithJourneyScreen extends StatefulWidget {
  const YourFaithJourneyScreen({super.key});

  @override
  State<YourFaithJourneyScreen> createState() => _YourFaithJourneyScreenState();
}

class _YourFaithJourneyScreenState extends State<YourFaithJourneyScreen> {
  static const Color _brown = Color(0xFF3D2914);
  static const Color _panel = Color(0xFFF8F4EB);
  static const Color _gold = Color(0xFFC9A227);
  static const Color _startedOrange = Color(0xFFE8A030);

  int _currentStreak = 0;
  int _bestStreak = 0;
  int _totalDays = 0;
  /// Steps of today's journey done so far (0–4).
  int _stepsToday = 0;
  List<String> _completedDates = [];
  String? _startedNotFinishedDate;
  Map<String, int> _stepsByDay = {};
  DateTime? _installDateOnly;
  bool _restoreActive = false;
  String? _restoreDate;
  DateTime _viewMonth = DateTime.now();

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final streak = await StreakService.getCurrentStreak();
    final dates =
        await SharPreferences.getStringList(SharPreferences.streakCompletedDates) ??
            <String>[];
    final started =
        await SharPreferences.getString(SharPreferences.streakFlowStartedDate);
    final stepsCompletedToday =
        await SharPreferences.getInt(SharPreferences.streakFlowStepsCompletedToday) ??
            0;
    final installRaw =
        await SharPreferences.getString(SharPreferences.appInstalledDate);
    final rawStepsMap =
        await SharPreferences.getString(SharPreferences.streakFlowStepsByDay);
    Map<String, int> parsedStepsMap = {};
    if (rawStepsMap != null && rawStepsMap.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawStepsMap);
        if (decoded is Map) {
          parsedStepsMap = decoded.map((k, v) {
            final numVal = v is num ? v : int.tryParse(v.toString()) ?? 0;
            return MapEntry(k.toString(), numVal.toInt());
          });
        }
      } catch (_) {
        parsedStepsMap = {};
      }
    }
    final DateTime installDate;
    if (installRaw != null && installRaw.trim().isNotEmpty) {
      installDate = DateTime.tryParse(installRaw) ?? DateTime.now();
    } else {
      installDate =
          _earliestTrackedDate(dates, parsedStepsMap) ?? DateTime.now();
    }
    final restoreActive =
        await SharPreferences.getBoolean(SharPreferences.streakFlowRestoreActive) ??
            false;
    final restoreDate =
        await SharPreferences.getString(SharPreferences.streakFlowRestoreDate);
    final today = DateTime.now().toIso8601String().split('T')[0];
    final best = _computeBestStreak(dates);
    if (mounted) {
      setState(() {
        _currentStreak = streak;
        _completedDates = List.from(dates);
        _totalDays = dates.length;
        final mapToday = parsedStepsMap[today] ?? 0;
        final prefToday = started == today ? stepsCompletedToday : 0;
        _stepsToday = dates.contains(today)
            ? 4
            : math.max(mapToday, prefToday).clamp(0, 4).toInt();
        _bestStreak = best;
        _startedNotFinishedDate =
            (started == today && !dates.contains(today) && stepsCompletedToday > 0)
            ? today
            : null;
        _stepsByDay = parsedStepsMap;
        _installDateOnly = _dateOnly(installDate);
        _restoreActive = restoreActive;
        _restoreDate = restoreDate;
      });
    }
  }

  DateTime? _earliestTrackedDate(
    List<String> dates,
    Map<String, int> stepsByDay,
  ) {
    final keys = <String>{...dates, ...stepsByDay.keys};
    DateTime? earliest;
    for (final key in keys) {
      final parsed = DateTime.tryParse(key);
      if (parsed == null) continue;
      final day = _dateOnly(parsed);
      if (earliest == null || day.isBefore(earliest)) {
        earliest = day;
      }
    }
    return earliest;
  }

  bool _isMissedDay(DateTime date, String key, DateTime today) {
    final d = _dateOnly(date);
    final todayOnly = _dateOnly(today);
    if (d.isAfter(todayOnly) || d == todayOnly) return false;
    if (_completedDates.contains(key)) return false;
    final steps = _stepsByDay[key] ?? 0;
    if (steps >= 4) return false;
    if (steps > 0) return false;
    if (_installDateOnly != null && d.isBefore(_installDateOnly!)) return false;
    return true;
  }

  int _computeBestStreak(List<String> sortedDates) {
    if (sortedDates.isEmpty) return 0;
    final sorted = List<String>.from(sortedDates)..sort();
    int best = 1;
    int current = 1;
    for (int i = 1; i < sorted.length; i++) {
      try {
        final prev = DateTime.parse(sorted[i - 1]);
        final cur = DateTime.parse(sorted[i]);
        final diff = cur.difference(DateTime(prev.year, prev.month, prev.day)).inDays;
        if (diff == 1) {
          current++;
        } else {
          if (current > best) best = current;
          current = 1;
        }
      } catch (_) {
        current = 1;
      }
    }
    if (current > best) best = current;
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final isVintage =
        themeProvider.currentCustomTheme == AppCustomTheme.vintage;
    final usesLightCustom = themeProvider.currentCustomTheme ==
            AppCustomTheme.white ||
        themeProvider.currentCustomTheme == AppCustomTheme.lightbrown;
    final isDark =
        themeProvider.themeMode == ThemeMode.dark && !usesLightCustom;
    final bgColor =
        isDark ? CommanColor.darkPrimaryColor : themeProvider.backgroundColor;
    final isWhiteLight =
        !isDark && themeProvider.currentCustomTheme == AppCustomTheme.white;
    final Color accentBrown = isWhiteLight ? const Color(0xFF424242) : _brown;
    final textColor = isDark ? Colors.white : accentBrown;
    final panelColor = isDark
        ? Colors.white.withOpacity(0.12)
        : (isWhiteLight ? const Color(0xFFF0F0F0) : _panel);
    final isTablet = MediaQuery.sizeOf(context).width > 450;

    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: isVintage
            ? BoxDecoration(
                image: DecorationImage(
                  image: AssetImage(Images.bgImage(context)),
                  fit: BoxFit.cover,
                ),
              )
            : BoxDecoration(color: bgColor),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.arrow_back_ios, color: textColor),
                      onPressed: () => Get.back(),
                    ),
                    Expanded(
                      child: Text(
                        'Your Faith Journey',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: isTablet ? 26 : 22,
                          fontWeight: FontWeight.w700,
                          color: textColor,
                          fontFamily: 'Georgia',
                        ),
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 8),
                          _daysConnectedCard(textColor, panelColor, isDark),
                          const SizedBox(height: 12),
                          _streakRowCard(textColor, panelColor),
                          const SizedBox(height: 12),
                          _calendarCard(
                              context, textColor, panelColor, isDark),
                          const SizedBox(height: 12),
                          _todaysJourneyCard(textColor, panelColor, isDark),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  BoxDecoration _cardDecoration(Color textColor, Color panelColor) {
    return BoxDecoration(
      color: panelColor,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: textColor.withOpacity(0.18)),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withOpacity(0.05),
          blurRadius: 10,
          offset: const Offset(0, 3),
        ),
      ],
    );
  }

  // Card 2253: the wreath and the Bible are bright, glossy pictures. This
  // tones both down by the same small amount (a little less colour, a touch
  // warmer) so they sit with the Old Paper browns and golds and match each
  // other. Set [_topArtToned] to false to see the original pictures.
  static const bool _topArtToned = true;
  static const double _topArtWidth = 150;
  static const ColorFilter _topArtTone = ColorFilter.matrix(<double>[
    0.826, 0.140, 0.014, 0, 0, //
    0.040, 0.896, 0.014, 0, 0, //
    0.038, 0.129, 0.733, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  Widget _topArt(String asset, {required Widget fallback}) {
    final image = Image.asset(
      asset,
      width: _topArtWidth,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => fallback,
    );
    if (!_topArtToned) return image;
    return ColorFiltered(colorFilter: _topArtTone, child: image);
  }

  // ── Days Connected ────────────────────────────────────────────────────────
  Widget _daysConnectedCard(Color textColor, Color panelColor, bool isDark) {
    final tagline = _stepsToday >= 4
        ? 'You walked with God today.'
        : (_totalDays == 0
            ? 'Make time for God today.'
            : 'Keep walking with faith.');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
      decoration: _cardDecoration(textColor, panelColor),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              // Equal halves so the wreath and the Bible get the same width.
              flex: 5,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Days Connected',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                      fontFamily: 'Georgia',
                    ),
                  ),
                  const SizedBox(height: 6),
                  // The wreath image has an open centre for the number.
                  SizedBox(
                    width: 150,
                    height: 117,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        _topArt(
                          'assets/journey/faith_journey_laurels.png',
                          fallback: const SizedBox.shrink(),
                        ),
                        SizedBox(
                          width: 62,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$_totalDays',
                              style: TextStyle(
                                fontSize: 50,
                                height: 1.0,
                                fontWeight: FontWeight.w700,
                                color: textColor,
                                fontFamily: 'Georgia',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tagline,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontStyle: FontStyle.italic,
                      color: textColor.withOpacity(0.85),
                      fontFamily: 'Georgia',
                    ),
                  ),
                ],
              ),
            ),
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              color: _gold.withOpacity(0.45),
            ),
            Expanded(
              flex: 5,
              child: Center(
                child: _topArt(
                  'assets/journey/faith_journey_bible.png',
                  fallback: Icon(
                    Icons.menu_book_rounded,
                    size: 64,
                    color: _gold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Current / Best streak ────────────────────────────────────────────────
  Widget _streakRowCard(Color textColor, Color panelColor) {
    Widget item(IconData icon, String label, int value) {
      return Expanded(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 34, color: _gold),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      color: textColor.withOpacity(0.85),
                      fontFamily: 'Georgia',
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$value ${value == 1 ? 'Day' : 'Days'}',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: textColor,
                      fontFamily: 'Georgia',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: _cardDecoration(textColor, panelColor),
      child: Row(
        children: [
          item(Icons.local_fire_department_rounded, 'Current Streak',
              _currentStreak),
          Container(width: 1, height: 36, color: _gold.withOpacity(0.45)),
          item(Icons.workspace_premium_outlined, 'Best Streak', _bestStreak),
        ],
      ),
    );
  }

  // ── Calendar ─────────────────────────────────────────────────────────────
  Widget _calendarCard(
      BuildContext context, Color textColor, Color panelColor, bool isDark) {
    final year = _viewMonth.year;
    final month = _viewMonth.month;
    final first = DateTime(year, month, 1);
    final last = DateTime(year, month + 1, 0);
    final daysInMonth = last.day;
    final firstWeekday = first.weekday % 7;
    final today = DateTime.now();
    final todayOnly = _dateOnly(today);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
      decoration: _cardDecoration(textColor, panelColor),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: Icon(Icons.chevron_left, color: textColor, size: 28),
                onPressed: () {
                  setState(() {
                    _viewMonth =
                        DateTime(_viewMonth.year, _viewMonth.month - 1);
                  });
                },
              ),
              Text(
                _monthYearLabel(month, year),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: textColor,
                  fontFamily: 'Georgia',
                ),
              ),
              IconButton(
                icon: Icon(Icons.chevron_right, color: textColor, size: 28),
                onPressed: () {
                  setState(() {
                    _viewMonth =
                        DateTime(_viewMonth.year, _viewMonth.month + 1);
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, constraints) {
              final cellW = constraints.maxWidth / 7;
              return Row(
                children: ['S', 'M', 'T', 'W', 'T', 'F', 'S']
                    .map(
                      (d) => SizedBox(
                        width: cellW,
                        child: Text(
                          d,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: textColor,
                            fontFamily: 'Georgia',
                          ),
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final cellW = constraints.maxWidth / 7;
              const double cellH = 44;
              final rows = <Widget>[];
              int day = 1;
              for (int i = 0; i < 6; i++) {
                final rowChildren = <Widget>[];
                var rowHasDay = false;
                for (int j = 0; j < 7; j++) {
                  if ((i == 0 && j < firstWeekday) || day > daysInMonth) {
                    rowChildren.add(SizedBox(width: cellW, height: cellH));
                    continue;
                  }
                  final date = DateTime(year, month, day);
                  final key = date.toIso8601String().split('T')[0];
                  final isToday = date.year == today.year &&
                      date.month == today.month &&
                      date.day == today.day;
                  final steps = _stepsByDay[key] ?? 0;
                  final isCompleted =
                      _completedDates.contains(key) || steps >= 4;
                  final isStartedNotFinished =
                      (steps > 0 && steps < 4 && !isCompleted) ||
                          (_startedNotFinishedDate == key && !isCompleted);
                  final isMissed = _isMissedDay(date, key, today);
                  rowHasDay = true;
                  rowChildren.add(
                    SizedBox(
                      width: cellW,
                      height: cellH,
                      child: Center(
                        child: _dayCell(
                          day: day,
                          isToday: isToday,
                          isCompleted: isCompleted,
                          isStartedNotFinished: isStartedNotFinished,
                          isMissed: isMissed,
                          isFuture: _dateOnly(date).isAfter(todayOnly),
                          textColor: textColor,
                          isDark: isDark,
                        ),
                      ),
                    ),
                  );
                  day++;
                }
                if (!rowHasDay) continue;
                rows.add(
                  SizedBox(
                    width: constraints.maxWidth,
                    child: Row(children: rowChildren),
                  ),
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: rows,
              );
            },
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: textColor.withOpacity(0.15)),
          const SizedBox(height: 12),
          _legendRow(textColor, isDark: isDark),
        ],
      ),
    );
  }

  String _monthYearLabel(int month, int year) {
    const names = [
      'JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE',
      'JULY', 'AUGUST', 'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER'
    ];
    return '${names[month - 1]} $year';
  }

  /// One calendar day: the number, with its state shown by the ring or fill
  /// around it. [day] null draws the bare marker for the legend.
  Widget _dayCell({
    int? day,
    required bool isToday,
    required bool isCompleted,
    required bool isStartedNotFinished,
    required bool isMissed,
    required bool isFuture,
    required Color textColor,
    required bool isDark,
    double size = 36,
  }) {
    final legend = day == null;
    final Color fill = isDark ? _gold : textColor;
    final Color onFill = isDark ? _brown : Colors.white;
    Color numberColor = textColor;
    FontWeight weight = FontWeight.w600;
    BoxDecoration? decoration;
    CustomPainter? painter;
    Widget? legendChild;

    if (isCompleted) {
      // Card 2297: a completed date keeps its number and gets the same
      // tick mark as the legend under it (was a plain filled circle).
      weight = FontWeight.w700;
      if (legend) {
        decoration = BoxDecoration(shape: BoxShape.circle, color: fill);
        legendChild = Icon(Icons.check, size: size * 0.62, color: onFill);
      }
    } else if (isStartedNotFinished) {
      decoration = BoxDecoration(
        shape: BoxShape.circle,
        color: _startedOrange.withOpacity(0.14),
        border: Border.all(color: _startedOrange, width: legend ? 2 : 2.2),
      );
      weight = FontWeight.w700;
    } else if (isToday) {
      decoration = BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: textColor, width: legend ? 1.5 : 1.8),
      );
      weight = FontWeight.w700;
      legendChild = Container(
        width: size * 0.42,
        height: size * 0.42,
        decoration: BoxDecoration(shape: BoxShape.circle, color: textColor),
      );
    } else if (isMissed) {
      painter = _DashedCirclePainter(color: textColor.withOpacity(0.5));
      numberColor = textColor.withOpacity(0.7);
    } else if (isFuture) {
      numberColor = textColor.withOpacity(0.42);
      weight = FontWeight.w400;
      if (legend) {
        decoration = BoxDecoration(
          shape: BoxShape.circle,
          color: textColor.withOpacity(0.08),
          border: Border.all(color: textColor.withOpacity(0.25)),
        );
      }
    }

    final Widget child = legend
        ? (legendChild ?? const SizedBox.shrink())
        : isCompleted
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$day',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.0,
                      fontWeight: weight,
                      color: numberColor,
                      fontFamily: 'Georgia',
                    ),
                  ),
                  const SizedBox(height: 3),
                  Container(
                    width: 15,
                    height: 15,
                    alignment: Alignment.center,
                    decoration:
                        BoxDecoration(shape: BoxShape.circle, color: fill),
                    child: Icon(Icons.check, size: 10.5, color: onFill),
                  ),
                ],
              )
            : Text(
            '$day',
            style: TextStyle(
              fontSize: 15,
              height: 1.0,
              fontWeight: weight,
              color: numberColor,
              fontFamily: 'Georgia',
            ),
          );

    return CustomPaint(
      painter: painter,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: decoration,
        child: child,
      ),
    );
  }

  Widget _legendRow(Color textColor, {bool isDark = false}) {
    Widget item(
      String label, {
      bool completed = false,
      bool started = false,
      bool today = false,
      bool missed = false,
      bool future = false,
    }) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _dayCell(
            isToday: today,
            isCompleted: completed,
            isStartedNotFinished: started,
            isMissed: missed,
            isFuture: future,
            textColor: textColor,
            isDark: isDark,
            size: 16,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: textColor,
              fontFamily: 'Georgia',
            ),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        item('Completed', completed: true),
        item('In Progress', started: true),
        item('Today', today: true),
        item('Missed', missed: true),
        item('Upcoming', future: true),
      ],
    );
  }

  // ── Today's Journey ──────────────────────────────────────────────────────
  bool _openingStep = false;

  /// Today's verse / devotional / prayer, as saved by the check-in.
  Future<MoodPrayerItem?> _resolveTodayItem() async {
    final todayKey = DateTime.now().toIso8601String().split('T')[0];
    final rawItems =
        await SharPreferences.getString(SharPreferences.streakFlowItemByDay);
    if (rawItems != null && rawItems.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawItems);
        final raw = decoded is Map ? decoded[todayKey] : null;
        if (raw is Map) {
          return MoodPrayerItem(
            connectionLevel: (raw['connectionLevel'] as num?)?.toInt() ?? 20,
            bookName: (raw['bookName'] ?? '').toString(),
            bookNumber: (raw['bookNumber'] as num?)?.toInt() ?? 0,
            chapterNumber: (raw['chapterNumber'] as num?)?.toInt() ?? 0,
            verseNumber: (raw['verseNumber'] as num?)?.toInt() ?? 0,
            verseText: (raw['verseText'] ?? '').toString(),
            devotionalText: (raw['devotionalText'] ?? '').toString(),
            prayerText: (raw['prayerText'] ?? '').toString(),
            connectionSliderValue:
                (raw['connectionSliderValue'] as num?)?.toDouble(),
          );
        }
      } catch (_) {}
    }
    return MoodPrayerLoader.pickItem(connectionIndex: 1);
  }

  /// Opens a step of today's journey, the same way the Daily Journey cards
  /// do. [step] is 1 = Check-in, 2 = Verse, 3 = Devotion, 4 = Prayer.
  Future<void> _openTodayStep(int step) async {
    if (_openingStep) return;
    _openingStep = true;
    try {
      // Not started yet: every step begins at the check-in. A later step
      // is remembered and opened after Continue / Skip on Connect.
      if (_stepsToday < 1) {
        await Get.to(() => FaithJourneyStepPager(
              initialStep: 1,
              pendingStep: step > 1 ? step : null,
            ));
        return;
      }
      final item = await _resolveTodayItem();
      if (!mounted) return;
      if (_stepsToday >= 4) {
        // Finished: read-only, swipeable through all four.
        await Get.to(() => FaithJourneyStepPager(
              initialStep: step,
              item: item,
              initialSliderValue: item?.connectionSliderValue,
              viewOnly: true,
              stepsCompleted: 4,
            ));
        return;
      }
      if (step == 1) {
        await Get.to(() => StreakConnectionScreen(
              viewOnly: false,
              initialSliderValue: item?.connectionSliderValue,
            ));
        return;
      }
      if (item == null) return;
      if (_stepsToday >= step) {
        // A step already done today opens on its own.
        switch (step) {
          case 2:
            await Get.to(
                () => StreakVerseScreen(item: item, viewOnly: false));
            break;
          case 3:
            await Get.to(
                () => StreakDevotionalScreen(item: item, viewOnly: false));
            break;
          default:
            await Get.to(
                () => StreakPrayerScreen(item: item, viewOnly: false));
        }
        return;
      }
      await Get.to(() => FaithJourneyStepPager(
            initialStep: step,
            item: item,
            initialSliderValue: item.connectionSliderValue,
            stepsCompleted: _stepsToday,
          ));
    } finally {
      _openingStep = false;
      // Refresh ticks, streak and calendar after coming back.
      if (mounted) await _load();
    }
  }

  Widget _todaysJourneyCard(Color textColor, Color panelColor, bool isDark) {
    const steps = <(IconData, String)>[
      (Icons.event_available_outlined, 'Connection\nCheck-in'),
      (Icons.menu_book_outlined, 'Verse'),
      (Icons.layers_outlined, 'Devotion'),
      (Icons.volunteer_activism_outlined, 'Prayer'),
    ];
    // Card 2296: smaller circles, and a lighter fill in the normal theme.
    const double node = 40;
    final Color fill = isDark ? _gold : textColor.withOpacity(0.72);
    final Color onFill = isDark ? _brown : Colors.white;

    Widget line(bool done) => Expanded(
          child: Container(
            height: 1.5,
            color: done ? fill : textColor.withOpacity(0.25),
          ),
        );

    final nodes = <Widget>[];
    final labels = <Widget>[];
    for (var i = 0; i < steps.length; i++) {
      final done = _stepsToday > i;
      // Half-lines on both sides keep every circle centred over its label.
      nodes.add(
        Expanded(
          child: Row(
            children: [
              i == 0 ? const Spacer() : line(_stepsToday > i),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openTodayStep(i + 1),
                child: Container(
                  width: node,
                  height: node,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done ? fill : _gold.withOpacity(0.14),
                    border: Border.all(
                      color: done ? fill : _gold.withOpacity(0.7),
                      width: 1.2,
                    ),
                  ),
                  child: Icon(
                    done ? Icons.check_rounded : steps[i].$1,
                    size: 19,
                    color: done ? onFill : textColor,
                  ),
                ),
              ),
              i == steps.length - 1
                  ? const Spacer()
                  : line(_stepsToday > i + 1),
            ],
          ),
        ),
      );
      labels.add(
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openTodayStep(i + 1),
            child: Text(
              steps[i].$2,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.2,
                fontWeight: done ? FontWeight.w700 : FontWeight.w500,
                color: textColor,
                fontFamily: 'Georgia',
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 16),
      decoration: _cardDecoration(textColor, panelColor),
      child: Column(
        children: [
          Text(
            "Today's Journey",
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: textColor,
              fontFamily: 'Georgia',
            ),
          ),
          const SizedBox(height: 14),
          Row(children: nodes),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: labels,
          ),
          const SizedBox(height: 10),
          Text(
            _stepsToday >= 4
                ? "Today's journey is complete."
                : 'Complete all 4 steps to keep your streak alive.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: textColor.withOpacity(0.8),
              fontFamily: 'Georgia',
            ),
          ),
        ],
      ),
    );
  }
}

/// Dashed ring for a missed day.
class _DashedCirclePainter extends CustomPainter {
  const _DashedCirclePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width < 20 ? 1.0 : 1.3;
    final rect = Offset.zero & size;
    const dashes = 14;
    const sweep = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect.deflate(1), i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}
