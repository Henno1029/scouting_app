import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/widgets/campsite/campsite_background.dart';
import 'package:scouting_app/widgets/campsite/campsite_clock.dart';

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
    expect(
      CampActivity.values.where((a) => a.cooking),
      [CampActivity.breakfast, CampActivity.lunch, CampActivity.dinner],
    );
  });

  test('the sun crosses the sky by day and the moon by night', () {
    expect(CampsiteClock.sunProgress(6), 0);
    expect(CampsiteClock.sunProgress(13), 0.5);
    expect(CampsiteClock.sunProgress(20), 1);
    expect(CampsiteClock.sunProgress(23), isNull);
    expect(CampsiteClock.sunProgress(3), isNull);
    expect(CampsiteClock.sunProgress(9)!,
        lessThan(CampsiteClock.sunProgress(15)!));
    expect(CampsiteClock.moonProgress(13), isNull);
    expect(CampsiteClock.moonProgress(21)!,
        lessThan(CampsiteClock.moonProgress(2)!));
    expect(CampsiteClock.darkness(12), 0);
    expect(CampsiteClock.darkness(23), 1);
  });

  test('the light changes gradually, never in a jump', () {
    for (var m = 0; m < 24 * 60; m++) {
      final a = m / 60;
      final b = (m + 1) / 60;
      expect((CampsiteClock.darkness(a) - CampsiteClock.darkness(b)).abs(),
          lessThan(0.02), reason: CampsiteClock.format(a));
      final ca = CampsiteClock.skyTop(a);
      final cb = CampsiteClock.skyTop(b);
      expect((ca.r - cb.r).abs() + (ca.g - cb.g).abs() + (ca.b - cb.b).abs(),
          lessThan(0.05), reason: CampsiteClock.format(a));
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
        await tester.pumpWidget(const MaterialApp(
          home: CampsiteBackground(child: SizedBox()),
        ));
        expect(tester.takeException(), isNull,
            reason: '${CampsiteClock.format(hour)} at $size');
      }
    }
    tester.view.reset();
  });

  testWidgets('the scene is described for screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    CampsiteClock.setHour(21);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CampsiteBackground(child: SizedBox())),
    ));
    expect(find.bySemanticsLabel(RegExp('Campsite at bonfire')),
        findsOneWidget);
    CampsiteClock.setHour(7.25);
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('Campsite at breakfast')),
        findsOneWidget);
    semantics.dispose();
  });

  testWidgets('every page has the faint campsite behind it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: CampsiteBackground.behindEveryPage(ThemeData()),
      home: const Scaffold(body: Text('A page')),
      routes: {'/next': (_) => const Scaffold(body: Text('Next page'))},
    ));
    final faint = find.byWidgetPredicate(
        (w) => w is CampsiteBackground && w.faint);
    expect(faint, findsOneWidget);
    expect(find.byTooltip('Campsite time (debug)'), findsNothing,
        reason: 'the debug button is only on the full campsite');
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/next');
    await tester.pumpAndSettle();
    expect(find.text('Next page'), findsOneWidget);
    expect(faint, findsWidgets);
    expect(Theme.of(tester.element(find.text('Next page')))
        .scaffoldBackgroundColor, Colors.transparent);
  });

  testWidgets('the debug panel picks the time of day', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: CampsiteBackground(child: SizedBox())),
    ));
    await tester.tap(find.byTooltip('Campsite time (debug)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('(real time)'), findsOneWidget);

    await tester.tap(find.text('Bonfire'));
    await tester.pump();
    expect(CampsiteClock.hour, 21);
    expect(find.text('9:00 PM - Bonfire'), findsOneWidget);

    await tester.tap(find.text('Breakfast'));
    await tester.pump();
    expect(CampsiteClock.activityAt(CampsiteClock.hour),
        CampActivity.breakfast);

    await tester.tap(find.text('Fast-forward'));
    await tester.pump(const Duration(seconds: 5));
    expect(CampsiteClock.hour, closeTo(7.5 + 1, 0.05),
        reason: '5 seconds is an hour when a day takes 2 minutes');
    await tester.tap(find.text('Back to real time'));
    await tester.pump();
    expect(CampsiteClock.override.value, isNull);
    expect(CampsiteClock.fastForward.value, isFalse);
  });
}
