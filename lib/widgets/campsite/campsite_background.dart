import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../theme/app_theme.dart';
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

  @override
  State<CampsiteBackground> createState() => _CampsiteBackgroundState();
}

class _CampsiteBackgroundState extends State<CampsiteBackground>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<double> _seconds = ValueNotifier(0);
  final ValueNotifier<int> _minute = ValueNotifier(0);
  Ticker? _ticker;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    if (CampsiteBackground.animate && !widget.faint) {
      _ticker = createTicker((elapsed) {
        _seconds.value = elapsed.inMicroseconds / 1e6;
      })..start();
    } else {
      // Without animation, still follow the clock.
      _clock = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _minute.value++,
      );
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
                  repaint: Listenable.merge([_minute, CampsiteClock.override]),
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
        ValueListenableBuilder<double?>(
          valueListenable: CampsiteClock.override,
          builder: (context, _, _) {
            final activity = CampsiteClock.activityAt(CampsiteClock.hour);
            return Semantics(
              label:
                  'Campsite at ${activity.label.toLowerCase()}. '
                  '${activity.description}',
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: CampsitePainter(
                    hourOf: () => CampsiteClock.hour,
                    timeOf: () => _seconds.value,
                    repaint: Listenable.merge([
                      _seconds,
                      _minute,
                      CampsiteClock.override,
                    ]),
                  ),
                ),
              ),
            );
          },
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
        child: ValueListenableBuilder<double?>(
          valueListenable: CampsiteClock.override,
          builder: (context, override, _) {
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
                OutlinedButton.icon(
                  onPressed: override == null ? null : CampsiteClock.reset,
                  icon: const Icon(Icons.schedule),
                  label: const Text('Back to real time'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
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
