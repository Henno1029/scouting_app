import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/models/event.dart';
import 'package:scouting_app/widgets/campsite/campsite_background.dart';
import 'package:scouting_app/widgets/campsite/campsite_clock.dart';
import 'package:scouting_app/widgets/campsite/campsite_painter.dart';

void main() {
  tearDown(CampsiteClock.reset);

  test('each time of day shows the right scene', () {
    final expected = {
      0.0: CampActivity.night,
      3.0: CampActivity.night,
      5.99: CampActivity.night,
      6.0: CampActivity.sunrise,
      6.99: CampActivity.sunrise,
      7.0: CampActivity.breakfast,
      7.5: CampActivity.breakfast,
      8.0: CampActivity.morning,
      11.99: CampActivity.morning,
      12.0: CampActivity.lunch,
      13.0: CampActivity.afternoon,
      17.99: CampActivity.afternoon,
      18.0: CampActivity.dinner,
      19.0: CampActivity.sunset,
      20.0: CampActivity.bonfire,
      21.0: CampActivity.bonfire,
      22.0: CampActivity.night,
      23.99: CampActivity.night,
    };
    expected.forEach((hour, activity) {
      expect(CampsiteClock.activityAt(hour), activity, reason: '$hour');
    });
  });

  test('each meal cooks for exactly one hour, and the bonfire for two', () {
    final minutes = <CampActivity, int>{};
    for (var m = 0; m < 24 * 60; m++) {
      final activity = CampsiteClock.activityAt(m / 60);
      minutes[activity] = (minutes[activity] ?? 0) + 1;
    }
    expect(minutes[CampActivity.breakfast], 60);
    expect(minutes[CampActivity.lunch], 60);
    expect(minutes[CampActivity.dinner], 60);
    expect(minutes[CampActivity.bonfire], 120);
    expect(CampActivity.values.where((a) => a.cooking), [
      CampActivity.breakfast,
      CampActivity.lunch,
      CampActivity.dinner,
    ]);
  });

  test('the sun crosses the sky by day and the moon by night', () {
    expect(CampsiteClock.sunProgress(6), 0);
    expect(CampsiteClock.sunProgress(13), 0.5);
    expect(CampsiteClock.sunProgress(20), 1);
    expect(CampsiteClock.sunProgress(23), isNull);
    expect(CampsiteClock.sunProgress(3), isNull);
    expect(
      CampsiteClock.sunProgress(9)!,
      lessThan(CampsiteClock.sunProgress(15)!),
    );
    expect(CampsiteClock.moonProgress(13), isNull);
    expect(
      CampsiteClock.moonProgress(21)!,
      lessThan(CampsiteClock.moonProgress(2)!),
    );
    expect(CampsiteClock.darkness(12), 0);
    expect(CampsiteClock.darkness(23), 1);
  });

  test('the light changes gradually, never in a jump', () {
    for (var m = 0; m < 24 * 60; m++) {
      final a = m / 60;
      final b = (m + 1) / 60;
      expect(
        (CampsiteClock.darkness(a) - CampsiteClock.darkness(b)).abs(),
        lessThan(0.02),
        reason: CampsiteClock.format(a),
      );
      final ca = CampsiteClock.skyTop(a);
      final cb = CampsiteClock.skyTop(b);
      expect(
        (ca.r - cb.r).abs() + (ca.g - cb.g).abs() + (ca.b - cb.b).abs(),
        lessThan(0.05),
        reason: CampsiteClock.format(a),
      );
    }
  });

  test('tent lights go out one by one, all out by midnight', () {
    int lit(double hour) =>
        [for (var i = 0; i < 5; i++) CampsiteClock.tentLit(hour, i)]
            .where((on) => on)
            .length;
    expect(lit(21.9), 0, reason: 'still at the bonfire');
    expect(lit(22), 5);
    var last = 5;
    for (var m = 22 * 60; m < 24 * 60; m++) {
      final now = lit(m / 60);
      expect(last - now, lessThanOrEqualTo(1), reason: 'one at a time');
      last = now;
    }
    expect(lit(23.99), greaterThan(0));
    expect(lit(0), 0, reason: 'all out at midnight');
    expect(lit(3), 0);
  });

  test('campout tents are never in a tree', () {
    for (final size in const [
      Size(1300, 760),
      Size(1920, 1080),
      Size(1024, 768),
      Size(800, 900),
      Size(400, 860),
      Size(360, 740),
    ]) {
      final layout = CampsitePainter.campoutLayout(size);
      expect(layout.tents, isNotEmpty);
      for (final tent in layout.tents) {
        for (final tree in layout.trees) {
          expect(
            (tent - tree).abs(),
            greaterThan(layout.halfWidth),
            reason: 'tent at $tent, tree at $tree, screen $size',
          );
        }
      }
    }
  });

  test("seasons start at that year's real equinoxes and solstices", () {
    // Published times (UTC) from the US Naval Observatory.
    final published = {
      2024: [
        '2024-03-20 03:06',
        '2024-06-20 20:51',
        '2024-09-22 12:44',
        '2024-12-21 09:20',
      ],
      2025: [
        '2025-03-20 09:01',
        '2025-06-21 02:42',
        '2025-09-22 18:19',
        '2025-12-21 15:03',
      ],
      2026: [
        '2026-03-20 14:46',
        '2026-06-21 08:24',
        '2026-09-23 00:05',
        '2026-12-21 20:50',
      ],
    };
    for (final MapEntry(key: year, value: times) in published.entries) {
      final dates = SeasonDates.of(year);
      final worked = [dates.spring, dates.summer, dates.fall, dates.winter];
      for (var i = 0; i < 4; i++) {
        final expected = DateTime.parse('${times[i]}Z');
        expect(
          worked[i].difference(expected).inSeconds.abs(),
          lessThan(3 * 60),
          reason: '$year season ${i + 1}: ${worked[i]} vs $expected',
        );
      }
    }
  });

  test('the season comes from the date', () {
    DateTime utc(int y, int m, int d, [int h = 0, int min = 0]) =>
        DateTime.utc(y, m, d, h, min);
    // 2026: spring Mar 20 14:46, summer Jun 21 08:24, fall Sep 23 00:05,
    // winter Dec 21 20:50 (UTC).
    expect(CampSeason.of(utc(2026, 1, 15)), CampSeason.winter);
    expect(CampSeason.of(utc(2026, 3, 20, 14, 40)), CampSeason.winter);
    expect(CampSeason.of(utc(2026, 3, 20, 14, 50)), CampSeason.spring);
    expect(CampSeason.of(utc(2026, 6, 21, 8)), CampSeason.spring);
    expect(CampSeason.of(utc(2026, 6, 21, 9)), CampSeason.summer);
    expect(CampSeason.of(utc(2026, 9, 22, 23)), CampSeason.summer);
    expect(CampSeason.of(utc(2026, 9, 23, 1)), CampSeason.fall);
    expect(CampSeason.of(utc(2026, 12, 5)), CampSeason.fall);
    expect(CampSeason.of(utc(2026, 12, 21, 21)), CampSeason.winter);
    expect(CampSeason.of(utc(2027, 3, 1)), CampSeason.winter);
  });

  test("today's calendar changes the campsite", () {
    final today = DateTime(2027, 4, 10, 15);
    Event on(String title, DateTime date, {String type = ''}) =>
        Event(id: '$title$date', title: title, date: date, type: type);

    expect(CampOccasion.today([], today), CampOccasion.none);
    expect(
      CampOccasion.today([on('Troop meeting', today, type: 'Meeting')], today),
      CampOccasion.none,
    );
    expect(
      CampOccasion.today([
        on('Spring Campout', DateTime(2027, 4, 9), type: 'Campout'),
        on('Spring Campout', DateTime(2027, 4, 10), type: 'Campout'),
        on('Spring Campout', DateTime(2027, 4, 11), type: 'Campout'),
      ], today),
      CampOccasion.campout,
      reason: 'the middle day of a campout',
    );
    expect(
      CampOccasion.today([on('Court of Honor', today)], today),
      CampOccasion.courtOfHonor,
      reason: 'found from the title alone',
    );
    expect(
      CampOccasion.today([
        on('Court of Honor', today),
        on('No meeting - school break', today),
      ], today),
      CampOccasion.noMeeting,
      reason: 'No Meeting wins',
    );
    expect(
      CampOccasion.today([on('Campout', DateTime(2027, 4, 12))], today),
      CampOccasion.none,
      reason: 'not today',
    );
    for (final (type, occasion) in const [
      ('Committee', CampOccasion.committee),
      ('Council Activity', CampOccasion.councilActivity),
      ('OA', CampOccasion.oa),
      ('Holiday', CampOccasion.holiday),
      ('Elections', CampOccasion.elections),
      ('Service Project', CampOccasion.serviceProject),
      ('Advancement', CampOccasion.advancement),
      ('Swim', CampOccasion.swim),
      ('Fundraiser', CampOccasion.fundraiser),
      ('PLC', CampOccasion.none),
      ('Roundtable', CampOccasion.none),
      ('Special Event', CampOccasion.none),
    ]) {
      expect(
        CampOccasion.today([on('Something', today, type: type)], today),
        occasion,
        reason: type,
      );
    }
    expect(
      CampOccasion.today([on('Day hike at the state park', today)], today),
      CampOccasion.hike,
    );
    expect(
      CampOccasion.today([
        on('Swim night', today, type: 'Swim'),
        on('Spring Campout', today, type: 'Campout'),
      ], today),
      CampOccasion.campout,
      reason: 'a campout wins over the other scenes',
    );
  });

  testWidgets('every season and calendar day draws, wide and on a phone', (
    tester,
  ) async {
    for (final size in const [Size(1300, 760), Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      for (final season in CampSeason.values) {
        for (final occasion in CampOccasion.values) {
          for (final hour in const [6.5, 7.5, 10.0, 15.0, 19.5, 21.0, 22.5]) {
            CampsiteClock.seasonOverride.value = season;
            CampsiteClock.occasionOverride.value = occasion;
            CampsiteClock.setHour(hour);
            await tester.pumpWidget(
              const MaterialApp(home: CampsiteBackground(child: SizedBox())),
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '$season $occasion $hour at $size',
            );
          }
        }
      }
    }
    tester.view.reset();
  });

  testWidgets('"Reduce motion" holds the campsite still', (tester) async {
    CampsiteBackground.animate = true;
    addTearDown(() => CampsiteBackground.animate = false);
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: CampsiteBackground(child: SizedBox()),
        ),
      ),
    );
    // With the animation running this would never settle.
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  test('times read like a clock', () {
    expect(CampsiteClock.format(0), '12:00 AM');
    expect(CampsiteClock.format(7.5), '7:30 AM');
    expect(CampsiteClock.format(12), '12:00 PM');
    expect(CampsiteClock.format(21.25), '9:15 PM');
  });

  testWidgets('the campsite draws at every hour', (tester) async {
    for (var hour = 0.0; hour < 24; hour += 0.5) {
      CampsiteClock.setHour(hour);
      for (final size in const [Size(1400, 800), Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          const MaterialApp(home: CampsiteBackground(child: SizedBox())),
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '${CampsiteClock.format(hour)} at $size',
        );
      }
    }
    tester.view.reset();
  });

  testWidgets('the scene is described for screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    CampsiteClock.setHour(21);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CampsiteBackground(child: SizedBox())),
      ),
    );
    expect(
      find.bySemanticsLabel(RegExp('Campsite in .*, bonfire')),
      findsOneWidget,
    );
    CampsiteClock.setHour(7.25);
    await tester.pump();
    expect(
      find.bySemanticsLabel(RegExp('Campsite in .*, breakfast')),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('every page has the faint campsite behind it', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: CampsiteBackground.behindEveryPage(ThemeData()),
        home: const Scaffold(body: Text('A page')),
        routes: {'/next': (_) => const Scaffold(body: Text('Next page'))},
      ),
    );
    final faint = find.byWidgetPredicate(
      (w) => w is CampsiteBackground && w.faint,
    );
    expect(faint, findsOneWidget);
    expect(
      find.byTooltip('Campsite time (debug)'),
      findsNothing,
      reason: 'the debug button is only on the full campsite',
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/next');
    await tester.pumpAndSettle();
    expect(find.text('Next page'), findsOneWidget);
    expect(faint, findsWidgets);
    expect(
      Theme.of(tester.element(find.text('Next page'))).scaffoldBackgroundColor,
      Colors.transparent,
    );
  });

  testWidgets('the debug button shows only while debug tools are on', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: CampsiteBackground(child: SizedBox())),
      ),
    );
    final button = find.byTooltip('Campsite time (debug)');
    if (!CampsiteClock.debugTools) {
      // Off for the troop: leaders never see it.
      expect(button, findsNothing);
      return;
    }
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(CampsiteDebugPanel), findsOneWidget);
  });

  testWidgets('the debug panel picks the time of day', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CampsiteDebugPanel())),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('(real time)'), findsOneWidget);

    await tester.tap(find.text('Bonfire'));
    await tester.pump();
    expect(CampsiteClock.hour, 21);
    expect(find.text('9:00 PM - Bonfire'), findsOneWidget);

    await tester.tap(find.text('Breakfast'));
    await tester.pump();
    expect(
      CampsiteClock.activityAt(CampsiteClock.hour),
      CampActivity.breakfast,
    );

    await tester.tap(find.text('Fast-forward'));
    await tester.pump(const Duration(seconds: 5));
    expect(
      CampsiteClock.hour,
      closeTo(7.5 + 1, 0.05),
      reason: '5 seconds is an hour when a day takes 2 minutes',
    );
    await tester.ensureVisible(find.text('Back to real time and calendar'));
    await tester.tap(find.text('Back to real time and calendar'));
    await tester.pump();
    expect(CampsiteClock.override.value, isNull);
    expect(CampsiteClock.fastForward.value, isFalse);
  });
}
