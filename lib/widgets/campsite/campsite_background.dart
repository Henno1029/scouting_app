import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../services/cloud/cloud_session.dart';
import '../../services/event_service.dart';
import '../../services/patrol_points_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/reduced_motion.dart';
import 'campsite_clock.dart';
import 'campsite_painter.dart';

/// The campsite drawn behind [child], changing with the time of day.
class CampsiteBackground extends StatefulWidget {
  const CampsiteBackground({super.key, required this.child}) : faint = false;

  /// The campsite washed out almost to the page color, behind every other
  /// page. It holds still, so it costs next to nothing to draw.
  const CampsiteBackground.faint({super.key, this.child = const SizedBox()})
    : faint = true;

  final Widget child;
  final bool faint;

  /// How much of the page color covers the faint campsite.
  static const double faintCover = 0.78;

  /// The page color under everything.
  static const Color pageColor = AppTheme.scoutingLightTan;

  /// Puts the faint campsite behind every page in [theme]: pages become see-
  /// through, and each page brings its own faint campsite with it as it
  /// slides in.
  static ThemeData behindEveryPage(ThemeData theme) {
    const apple = CupertinoPageTransitionsBuilder();
    const other = ZoomPageTransitionsBuilder();
    return theme.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: _WithCampsite(
              platform == TargetPlatform.iOS || platform == TargetPlatform.macOS
                  ? apple
                  : other,
            ),
        },
      ),
    );
  }

  /// Moves the flames, smoke and stars. Tests turn this off so pages can
  /// finish settling.
  static bool animate = true;

  /// What today's troop calendar means for the campsite, shared by every
  /// copy of the background.
  static final ValueNotifier<CampOccasion> calendarToday = ValueNotifier(
    CampOccasion.none,
  );
  static bool _followingTroop = false;

  /// Reads today's events again, after the calendar or the date changes.
  static Future<void> refreshCalendar() async {
    if (!_followingTroop) {
      _followingTroop = true;
      // Another leader's change can add or move today's event.
      CloudSession.instance.dataChanged.addListener(refreshCalendar);
    }
    try {
      calendarToday.value = CampOccasion.today(
        await EventService.load(),
        DateTime.now(),
      );
    } catch (_) {
      // The campsite just shows a normal day.
    }
    try {
      // The patrol in the lead flies its flag by the flagpole.
      CampsitePainter.leadingPatrol = PatrolPointsService.leaderOf(
        await PatrolPointsService.loadStandings(),
      );
    } catch (_) {
      CampsitePainter.leadingPatrol = null;
    }
  }

  /// The occasion being shown: the debug choice, or today's calendar.
  static CampOccasion get occasion =>
      CampsiteClock.occasionOverride.value ?? calendarToday.value;

  /// What the campsite shows, for screen readers.
  static String describe() {
    final hour = CampsiteClock.hour;
    final occasion = CampsiteBackground.occasion;
    final activity = occasion == CampOccasion.noMeeting
        ? CampActivity.quiet
        : CampsiteClock.activityAt(hour);
    final extra = switch (occasion) {
      CampOccasion.campout => ' It is a campout, so extra tents are up.',
      CampOccasion.courtOfHonor => ' A banner says Court of Honor tonight.',
      CampOccasion.committee =>
        ' Committee members sit at a table with papers and coffee.',
      CampOccasion.councilActivity =>
        ' A council banner is up, with a canopy tent.',
      CampOccasion.oa => ' Torches burn around the fire ring.',
      CampOccasion.holiday => ' String lights hang across camp.',
      CampOccasion.elections => ' A ballot box sits by a Vote Today sign.',
      CampOccasion.serviceProject =>
        ' Rakes, shovels and full trash bags wait by the trailer.',
      CampOccasion.advancement => ' A board of review table is set up.',
      CampOccasion.swim => ' A lake shines past camp, by a swim buddy board.',
      CampOccasion.fundraiser => ' A popcorn stand is open.',
      CampOccasion.hike => ' Backpacks are lined up by a trail sign.',
      _ => '',
    };
    return 'Campsite in ${CampsiteClock.season.label.toLowerCase()}, '
        '${activity.label.toLowerCase()}. ${activity.description}$extra';
  }

  @override
  State<CampsiteBackground> createState() => _CampsiteBackgroundState();
}

class _CampsiteBackgroundState extends State<CampsiteBackground>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _seconds = ValueNotifier(0);
  final ValueNotifier<int> _minute = ValueNotifier(0);
  Ticker? _ticker;
  Timer? _clock;
  int _day = DateTime.now().day;

  @override
  void initState() {
    super.initState();
    CampsiteBackground.refreshCalendar();
    // Follow the clock even when nothing is moving, and notice a new day.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      _minute.value++;
      final today = DateTime.now().day;
      if (today != _day) {
        _day = today;
        CampsiteBackground.refreshCalendar();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Hold still for "Reduce motion", on the faint copies, and in tests.
    final still =
        !CampsiteBackground.animate ||
        widget.faint ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
        browserPrefersReducedMotion();
    if (still) {
      _ticker?.stop();
      _seconds.value = 0;
    } else {
      _ticker ??= createTicker((elapsed) {
        _seconds.value = elapsed.inMicroseconds / 1e6;
      });
      if (!_ticker!.isActive) _ticker!.start();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _clock?.cancel();
    _seconds.dispose();
    _minute.dispose();
    super.dispose();
  }

  /// Everything that changes the picture apart from the animation.
  late final Listenable _changes = Listenable.merge([
    _minute,
    CampsiteClock.override,
    CampsiteClock.seasonOverride,
    CampsiteClock.occasionOverride,
    CampsiteBackground.calendarToday,
  ]);

  @override
  Widget build(BuildContext context) {
    if (widget.faint) {
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: CampsiteBackground.pageColor),
          ExcludeSemantics(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: CampsitePainter(
                  hourOf: () => CampsiteClock.hour,
                  timeOf: () => 0,
                  seasonOf: () => CampsiteClock.season,
                  occasionOf: () => CampsiteBackground.occasion,
                  repaint: _changes,
                ),
              ),
            ),
          ),
          ColoredBox(
            color: CampsiteBackground.pageColor.withValues(
              alpha: CampsiteBackground.faintCover,
            ),
          ),
          widget.child,
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ListenableBuilder(
          listenable: _changes,
          builder: (context, _) => Semantics(
            label: CampsiteBackground.describe(),
            child: RepaintBoundary(
              child: CustomPaint(
                painter: CampsitePainter(
                  hourOf: () => CampsiteClock.hour,
                  timeOf: () => _seconds.value,
                  seasonOf: () => CampsiteClock.season,
                  occasionOf: () => CampsiteBackground.occasion,
                  repaint: Listenable.merge([_seconds, _changes]),
                ),
              ),
            ),
          ),
        ),
        widget.child,
        if (CampsiteClock.debugTools)
          Positioned(
            left: 8,
            bottom: 8,
            child: SafeArea(
              child: Material(
                color: Colors.black.withValues(alpha: 0.35),
                shape: const CircleBorder(),
                child: IconButton(
                  icon: const Icon(Icons.bug_report_outlined),
                  color: Colors.white,
                  tooltip: 'Campsite time (debug)',
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => const CampsiteDebugPanel(),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Debug tools: try any time of day without waiting for it.
class CampsiteDebugPanel extends StatelessWidget {
  const CampsiteDebugPanel({super.key});

  static const List<(String, double)> _jumps = [
    ('Sunrise', 6.5),
    ('Breakfast', 7.5),
    ('Morning', 10),
    ('Lunch', 12.5),
    ('Afternoon', 15),
    ('Dinner', 18.5),
    ('Sunset', 19.5),
    ('Bonfire', 21),
    ('Late night', 23),
  ];

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: ListenableBuilder(
          listenable: Listenable.merge([
            CampsiteClock.override,
            CampsiteClock.seasonOverride,
            CampsiteClock.occasionOverride,
            CampsiteBackground.calendarToday,
          ]),
          builder: (context, _) {
            final override = CampsiteClock.override.value;
            final hour = CampsiteClock.hour;
            final activity = CampsiteClock.activityAt(hour);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Campsite time (debug)',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  '${CampsiteClock.format(hour)} - ${activity.label}'
                  '${override == null ? ' (real time)' : ''}',
                ),
                Text(
                  activity.description,
                  style: const TextStyle(fontSize: 12),
                ),
                Slider(
                  value: hour % 24,
                  max: 24,
                  divisions: 96,
                  label: CampsiteClock.format(hour),
                  onChanged: (value) {
                    CampsiteClock.setFastForward(false);
                    CampsiteClock.setHour(value);
                  },
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (label, at) in _jumps)
                      ActionChip(
                        label: Text(label),
                        onPressed: () {
                          CampsiteClock.setFastForward(false);
                          CampsiteClock.setHour(at);
                        },
                      ),
                  ],
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: CampsiteClock.fastForward,
                  builder: (context, fast, _) => SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Fast-forward'),
                    subtitle: Text(
                      'A whole day in '
                      '${CampsiteClock.fastDay.inMinutes} minutes',
                    ),
                    value: fast,
                    onChanged: CampsiteClock.setFastForward,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Season',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  _seasonStarts(DateTime.now().year),
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(
                        'Today '
                        '(${CampSeason.of(DateTime.now()).label})',
                      ),
                      selected: CampsiteClock.seasonOverride.value == null,
                      onSelected: (_) =>
                          CampsiteClock.seasonOverride.value = null,
                    ),
                    for (final season in CampSeason.values)
                      ChoiceChip(
                        label: Text(season.label),
                        selected: CampsiteClock.seasonOverride.value == season,
                        onSelected: (_) =>
                            CampsiteClock.seasonOverride.value = season,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Calendar',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(
                        'From calendar '
                        '(${CampsiteBackground.calendarToday.value.label})',
                      ),
                      selected: CampsiteClock.occasionOverride.value == null,
                      onSelected: (_) =>
                          CampsiteClock.occasionOverride.value = null,
                    ),
                    for (final occasion in CampOccasion.values)
                      ChoiceChip(
                        label: Text(occasion.label),
                        selected:
                            CampsiteClock.occasionOverride.value == occasion,
                        onSelected: (_) =>
                            CampsiteClock.occasionOverride.value = occasion,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed:
                      override == null &&
                          CampsiteClock.seasonOverride.value == null &&
                          CampsiteClock.occasionOverride.value == null
                      ? null
                      : CampsiteClock.reset,
                  icon: const Icon(Icons.schedule),
                  label: const Text('Back to real time and calendar'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// "This year: spring Mar 20, summer Jun 21, ...", in local time.
String _seasonStarts(int year) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final dates = SeasonDates.of(year);
  final parts = [
    for (final season in CampSeason.values)
      () {
        final start = dates.start(season).toLocal();
        return '${season.label.toLowerCase()} ${months[start.month - 1]} '
            '${start.day}';
      }(),
  ];
  return '$year: ${parts.join(', ')}';
}

/// A page transition that carries the faint campsite with the page.
class _WithCampsite extends PageTransitionsBuilder {
  const _WithCampsite(this.inner);

  final PageTransitionsBuilder inner;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return inner.buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      CampsiteBackground.faint(child: child),
    );
  }
}
