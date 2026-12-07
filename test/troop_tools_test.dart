import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/models/event_group.dart';
import 'package:scouting_app/screens/badge_planner_screen.dart';
import 'package:scouting_app/screens/calculation_screen.dart';
import 'package:scouting_app/screens/counselors_screen.dart';
import 'package:scouting_app/screens/take_attendance_screen.dart';
import 'package:scouting_app/services/attendance_service.dart';
import 'package:scouting_app/services/counselor_service.dart';
import 'package:scouting_app/services/event_service.dart';
import 'package:scouting_app/services/paperwork_service.dart';
import 'package:scouting_app/services/permission_service.dart';
import 'package:scouting_app/services/troop_stats_service.dart';
import 'package:scouting_app/services/update_service.dart';
import 'package:scouting_app/widgets/event_paperwork_card.dart';
import 'package:scouting_app/widgets/update_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(PermissionService.reset);

  void seed([Map<String, Object> extra = const {}]) {
    SharedPreferences.setMockInitialValues({
      'scouts': jsonEncode([
        {'name': 'Alex Tester', 'rank': 'Scout', 'patrol': 'Fox'},
        {'name': 'Sam Tester', 'rank': 'Tenderfoot', 'patrol': 'Hawk'},
      ]),
      'events': jsonEncode([
        {
          'id': 'm1',
          'title': 'Troop Meeting',
          'type': 'Meeting',
          'date': '2026-11-02',
        },
        {
          'id': 'm2',
          'title': 'Troop Meeting',
          'type': 'Meeting',
          'date': '2026-11-09',
        },
        {
          'id': 'm3',
          'title': 'Troop Meeting',
          'type': 'Meeting',
          'date': '2026-11-16',
        },
        {
          'id': 'hike',
          'title': 'Fall Hike',
          'type': 'Hike',
          'date': '2026-11-14',
        },
        {
          'id': 'off',
          'title': 'No meeting',
          'type': 'No Meeting',
          'date': '2026-11-23',
        },
      ]),
      ...extra,
    });
  }

  Future<EventGroup> groupOf(String id) async =>
      EventGroup.combine(await EventService.load())
          .firstWhere((group) => group.id == id);

  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('meeting attendance', () {
    test('statistics count meetings each scout came to', () async {
      seed();
      await AttendanceService.save(await groupOf('m1'), {'Alex Tester'});
      await AttendanceService.save(await groupOf('m2'), {
        'Alex Tester',
        'Sam Tester',
      });
      // A hike isn't a meeting, so it doesn't count.
      await AttendanceService.save(await groupOf('hike'), {'Sam Tester'});

      final stats = await TroopStatsService.build(
        since: DateTime(2026, 11, 1),
        now: DateTime(2026, 11, 30),
      );
      expect(stats.meetingsTaken, 2);
      final alex = stats.scouts.firstWhere((s) => s.name == 'Alex Tester');
      final sam = stats.scouts.firstWhere((s) => s.name == 'Sam Tester');
      expect(alex.meetingsAttended, 2);
      expect(sam.meetingsAttended, 1);
      expect(stats.averageAtMeeting, 1.5);
      expect(stats.attendanceRate, 0.75);
    });

    testWidgets('Take Attendance opens today\'s meeting and saves it', (
      tester,
    ) async {
      bigScreen(tester);
      seed();
      await tester.pumpWidget(
        MaterialApp(home: TakeAttendanceScreen(now: DateTime(2026, 11, 9, 19))),
      );
      await tester.pumpAndSettle();
      expect(find.text('11/9/2026 - Troop Meeting'), findsOneWidget);
      expect(find.text('0 of 2 here'), findsOneWidget);

      await tester.tap(find.text('Sam Tester'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 here'), findsOneWidget);
      await tester.tap(find.text('Save attendance (1 here)'));
      await tester.pumpAndSettle();

      expect((await AttendanceService.load('m2')).scouts, {'Sam Tester'});
    });

    testWidgets('with no meeting today, the latest one is picked', (
      tester,
    ) async {
      bigScreen(tester);
      seed();
      await tester.pumpWidget(
        MaterialApp(home: TakeAttendanceScreen(now: DateTime(2026, 11, 12))),
      );
      await tester.pumpAndSettle();
      expect(find.text('11/9/2026 - Troop Meeting'), findsOneWidget);
    });

    testWidgets('the Calculation Page ticks who was at the event', (
      tester,
    ) async {
      bigScreen(tester);
      seed({
        'events': jsonEncode([
          {
            'id': 'future',
            'title': 'Park Cleanup',
            'type': 'Service Project',
            'date': '2099-05-01',
          },
        ]),
      });
      await AttendanceService.save(await groupOf('future'), {'Sam Tester'});
      await tester.pumpWidget(const MaterialApp(home: CalculationScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Park Cleanup').last);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Filled in from the attendance'),
        findsOneWidget,
      );
      bool ticked(String name) => tester
          .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, name))
          .value!;
      expect(ticked('Sam Tester'), isTrue);
      expect(ticked('Alex Tester'), isFalse);
    });
  });

  group('permission slips and payments', () {
    test('saved per event and per scout', () async {
      seed();
      var paperwork = const EventPaperwork()
          .withCost('\$25')
          .withScout('Alex Tester', const ScoutPaperwork(slip: true))
          .withScout(
            'Sam Tester',
            const ScoutPaperwork(slip: true, paid: true),
          );
      await PaperworkService.save('hike', paperwork);
      paperwork = await PaperworkService.load('hike');
      expect(paperwork.costAmount, 25);
      expect(paperwork.slips, 2);
      expect(paperwork.paid, 1);
      expect((await PaperworkService.load('m1')).isEmpty, isTrue);

      // Clearing a scout's boxes takes them off.
      paperwork = paperwork.withScout('Alex Tester', const ScoutPaperwork());
      expect(paperwork.scouts.keys, ['Sam Tester']);
    });

    testWidgets('ticking a box saves it, and shows the money in', (
      tester,
    ) async {
      bigScreen(tester);
      seed({
        'event_paperwork': jsonEncode({
          'hike': {'cost': '10', 'scouts': {}},
        }),
      });
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EventPaperworkCard(
                eventId: 'hike',
                scouts: ['Alex Tester', 'Sam Tester'],
                going: {'Alex Tester', 'Sam Tester'},
                canEdit: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Paid: 0 of 2'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Alex Tester paid'));
      await tester.pumpAndSettle();
      expect(find.text('Paid: 1 of 2'), findsOneWidget);
      expect(find.text('\$10 of \$20 collected'), findsOneWidget);
      expect(
        (await PaperworkService.load('hike')).of('Alex Tester').paid,
        isTrue,
      );
    });
  });

  group('merit badge counselors', () {
    test('a badge matches however it is typed', () {
      const counselor = Counselor(
        id: '1',
        name: 'Pat Leader',
        badges: ['First Aid MB', 'Camping'],
      );
      expect(counselor.counsels('first aid'), isTrue);
      expect(counselor.counsels('Camping Merit Badge'), isTrue);
      expect(counselor.counsels('Cooking'), isFalse);
    });

    testWidgets('added on the list, then suggested by the planner', (
      tester,
    ) async {
      bigScreen(tester);
      seed({'badge_planner_list': 'First Aid\nCooking'});
      await tester.pumpWidget(
        MaterialApp(
          home: const BadgePlannerScreen(),
          routes: {'/counselors': (_) => const CounselorsScreen()},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('No counselor listed'), findsNWidgets(2));

      await tester.tap(find.byTooltip('Merit badge counselors'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add counselor'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name'),
        'Pat Leader',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Merit badges they counsel'),
        'First Aid, Swimming',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Pat Leader'), findsOneWidget);
      expect((await CounselorService.load()).single.badges, [
        'First Aid',
        'Swimming',
      ]);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('Counselor: Pat Leader'), findsOneWidget);
      expect(find.textContaining('No counselor listed'), findsOneWidget);
    });
  });

  testWidgets('a newer version offers a reload, which can wait', (
    tester,
  ) async {
    final updates = UpdateService.instance;
    addTearDown(() => updates.available.value = false);
    await tester.pumpWidget(
      const MaterialApp(home: UpdateBanner(child: Text('Troop home'))),
    );
    expect(find.text('Reload'), findsNothing);

    updates.available.value = true;
    await tester.pump();
    expect(
      find.text('A new version of Troop Manager is ready.'),
      findsOneWidget,
    );
    expect(find.text('Troop home'), findsOneWidget);

    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.text('Reload'), findsNothing);
  });
}
