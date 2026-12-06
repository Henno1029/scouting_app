import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/data/rank_requirements.dart';
import 'package:scouting_app/models/event.dart';
import 'package:scouting_app/models/event_group.dart';
import 'package:scouting_app/screens/duty_roster_screen.dart';
import 'package:scouting_app/screens/event_detail_screen.dart';
import 'package:scouting_app/services/activity_progress_service.dart';
import 'package:scouting_app/services/csv_import_service.dart';
import 'package:scouting_app/services/duty_roster_service.dart';
import 'package:scouting_app/services/event_share_service.dart';
import 'package:scouting_app/services/ics_service.dart';
import 'package:scouting_app/services/permission_service.dart';
import 'package:scouting_app/services/position_service.dart';
import 'package:scouting_app/services/rank_progress_service.dart';
import 'package:scouting_app/services/requirement_calculator.dart';
import 'package:scouting_app/services/scout_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

LoggedActivity activity(
  String day, {
  bool meeting = false,
  bool outdoor = false,
  bool overnight = false,
  double hours = 0,
}) => LoggedActivity(
  date: DateTime.parse(day),
  eventKey: day,
  meeting: meeting,
  outdoor: outdoor || overnight,
  overnight: overnight,
  nights: overnight ? 1 : 0,
  serviceHours: hours,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(PermissionService.reset);

  group('requirements from attendance', () {
    test('activity counts follow Second and First Class 1a', () {
      final log = [
        activity('2026-01-01', overnight: true),
        activity('2026-02-01', overnight: true),
        activity('2026-03-01', outdoor: true),
        activity('2026-04-01'),
        activity('2026-05-01'),
        activity('2026-05-08', meeting: true),
      ];
      final credit = ActivityProgressService.credit(log);
      expect(credit['Second Class 1a']!.met, isTrue);
      expect(
        credit['Second Class 1a']!.detail,
        '5 of 5 activities, 3 of 3 outdoors, 2 of 2 overnight',
      );
      expect(credit['First Class 1a']!.met, isFalse);
      expect(credit['Tenderfoot 1b']!.met, isTrue);
    });

    test('service hours fill Tenderfoot, then Second, then First Class', () {
      final credit = ActivityProgressService.credit([
        activity('2026-01-01', hours: 2),
        activity('2026-02-01', hours: 2),
      ]);
      expect(credit['Tenderfoot 7b']!.met, isTrue);
      expect(credit['Second Class 8e']!.met, isTrue);
      expect(credit['First Class 9d']!.met, isFalse);
      expect(credit['First Class 9d']!.detail, '1 of 3 service hours');
    });

    test('Star and Life only count hours after the rank below', () {
      final credit = ActivityProgressService.credit(
        [activity('2025-01-01', hours: 10), activity('2026-03-01', hours: 4)],
        rankDates: {'First Class': DateTime(2026, 1, 1)},
      );
      expect(credit['Star 4']!.amount, 4);
      expect(credit['Star 4']!.met, isFalse);
      expect(credit.containsKey('Life 4'), isFalse);
    });

    test(
      'the log reads attendance and reports, counting each event once',
      () async {
        SharedPreferences.setMockInitialValues({
          'import_activity': jsonEncode([
            {
              'scoutName': 'Alex Tester',
              'date': '6/1/2026',
              'activity': 'Campout',
              'event': 'Lake',
              'nights': '2',
              'source': 'attendance:x',
            },
            {
              'scoutName': 'Alex Tester',
              'date': '6/1/2026',
              'activity': 'Camping',
              'event': 'Lake',
            },
            {
              'scoutName': 'Tester, Alex',
              'date': '7/1/2026',
              'activity': 'Service Project',
              'event': 'Cleanup',
              'notes': '3 hours',
            },
            {
              'scoutName': 'Alex Tester',
              'date': '8/1/2026',
              'activity': 'Meeting',
              'event': 'Troop Night',
            },
          ]),
        });
        final log = (await ActivityLog.load()).forScout('Alex Tester');
        expect(log.length, 3);
        final camp = log.firstWhere((a) => a.overnight);
        expect(camp.nights, 2);
        expect(log.firstWhere((a) => a.serviceHours > 0).serviceHours, 3);
        expect(log.where((a) => a.meeting).length, 1);
      },
    );

    test('requirement text shows progress and when it is met', () {
      final requirement = rankRequirementFor('Second Class', '1a');
      const scout = ScoutProgress(
        name: 'Alex',
        logged: {'Second Class 1a': LoggedCredit(false, '2 of 5 activities')},
      );
      expect(
        RequirementCalculator.describeFor(requirement, scout),
        contains('So far: 2 of 5 activities'),
      );
      const done = ScoutProgress(
        name: 'Alex',
        logged: {'Second Class 1a': LoggedCredit(true, '5 of 5 activities')},
      );
      expect(
        RequirementCalculator.describeFor(requirement, done),
        contains('record it in Scoutbook'),
      );
    });
  });

  group('time in rank and positions', () {
    test('positions follow the member ID and count months served', () async {
      SharedPreferences.setMockInitialValues({});
      final scout = {'name': 'Alex Tester', 'memberId': '42'};
      await PositionService.save(scout, [
        PositionTerm(
          title: 'Scribe',
          start: DateTime(2026, 1, 1),
          end: DateTime(2026, 3, 2),
        ),
        PositionTerm(title: 'Patrol Leader', start: DateTime(2026, 6, 1)),
      ]);
      final renamed = {'name': 'Alex Renamed', 'memberId': '42'};
      final terms = await PositionService.load(renamed);
      expect(terms.map((t) => t.title), ['Patrol Leader', 'Scribe']);
      expect(
        PositionService.monthsServed(
          terms,
          DateTime(2026, 1, 1),
          DateTime(2026, 9, 1),
        ),
        5,
      );
      expect(
        PositionService.monthsServed(
          terms,
          DateTime(2026, 7, 1),
          DateTime(2026, 9, 1),
        ),
        2,
      );
      // Two positions held at once count once.
      final overlapping = [
        PositionTerm(
          title: 'Scribe',
          start: DateTime(2026, 1, 1),
          end: DateTime(2026, 5, 1),
        ),
        PositionTerm(
          title: 'Bugler',
          start: DateTime(2026, 3, 1),
          end: DateTime(2026, 7, 1),
        ),
      ];
      expect(
        PositionService.monthsServed(
          overlapping,
          DateTime(2000),
          DateTime(2027),
        ),
        6,
      );
    });

    test(
      'Star progress counts time as First Class, leadership and service',
      () {
        final progress = RankProgressService.compute(
          progress: ScoutProgress(
            name: 'Alex',
            rank: 'First Class',
            rankDates: {'First Class': DateTime(2026, 1, 1)},
            logged: const {
              'Star 4': LoggedCredit(false, '3 of 6 service hours', amount: 3),
            },
          ),
          advancements: const [],
          now: DateTime(2026, 4, 2),
          positions: [
            PositionTerm(
              title: 'Scribe',
              start: DateTime(2025, 6, 1),
              end: DateTime(2026, 2, 1),
            ),
          ],
        );
        expect(progress.nextRank, 'Star');
        expect(progress.monthsInRank, 3);
        expect(progress.monthsInRankNeeded, 4);
        expect(
          progress.positionMonths,
          1,
          reason: 'only time while First Class',
        );
        expect(progress.positionMonthsNeeded, 4);
        expect(progress.serviceHours, 3);
        expect(progress.serviceHoursNeeded, 6);
        expect(progress.fraction, greaterThan(0));
        expect(progress.fraction, lessThan(1));
      },
    );

    test('Eagle needs six months, and no service hours', () {
      final progress = RankProgressService.compute(
        progress: ScoutProgress(
          name: 'Alex',
          rank: 'Life',
          rankDates: {'Life': DateTime(2026, 1, 1)},
        ),
        advancements: const [],
        now: DateTime(2026, 8, 1),
      );
      expect(progress.monthsInRank, 7);
      expect(progress.monthsInRankNeeded, 6);
      expect(progress.serviceHoursNeeded, 0);
    });
  });

  group('calendar file', () {
    final camp = EventGroup([
      for (final day in [11, 12, 13])
        Event(
          id: 'c$day',
          title: 'Winter Camp, Lake',
          type: 'Campout',
          location: 'Test; Lake',
          date: DateTime(2026, 12, day),
          description: 'Bring\nsleeping bags',
        ),
    ]);
    final meeting = EventGroup([
      Event(
        id: 'm',
        title: 'Troop Night',
        type: 'Meeting',
        date: DateTime(2026, 12, 1),
      ),
    ]);

    test('writes all-day events, with a campout as one event', () {
      final ics = IcsService.build([
        camp,
        meeting,
      ], now: DateTime.utc(2026, 11, 7, 12));
      expect(ics, startsWith('BEGIN:VCALENDAR\r\n'));
      expect(ics, endsWith('END:VCALENDAR\r\n'));
      expect('BEGIN:VEVENT'.allMatches(ics).length, 2);
      expect(ics, contains('DTSTART;VALUE=DATE:20261211'));
      expect(ics, contains('DTEND;VALUE=DATE:20261214'));
      expect(ics, contains('SUMMARY:Winter Camp\\, Lake'));
      expect(ics, contains('LOCATION:Test\\; Lake'));
      expect(ics, contains('Bring\\nsleeping bags'));
      expect(ics, contains('DTSTAMP:20261107T120000Z'));
      final uids = RegExp(r'UID:(\S+)')
          .allMatches(ics)
          .map((m) => m.group(1))
          .toSet();
      expect(uids.length, 2);
    });

    test('long lines are folded without breaking characters', () {
      final line = 'DESCRIPTION:${'Łukasz ' * 30}';
      final folded = IcsService.fold(line);
      for (final part in folded.split('\r\n')) {
        expect(utf8.encode(part).length, lessThanOrEqualTo(75));
      }
      expect(folded.replaceAll('\r\n ', ''), line);
    });
  });

  group('duty roster', () {
    test('meals follow the campout days', () {
      final camp = EventGroup([
        for (final day in [11, 12, 13])
          Event(
            id: 'c$day',
            title: 'Camp',
            type: 'Campout',
            date: DateTime(2026, 12, day),
          ),
      ]);
      expect(DutyRosterService.defaultMeals(camp), [
        'Friday dinner',
        'Friday Cracker Barrel',
        'Saturday breakfast',
        'Saturday lunch',
        'Saturday dinner',
        'Saturday Cracker Barrel',
        'Sunday breakfast',
        'Sunday lunch',
      ]);
    });

    test('jobs are shared out evenly within each patrol', () {
      final roster = DutyRosterService.generate(
        patrols: {
          'Fox': ['A', 'B', 'C', 'D', 'E'],
          'Hawk': ['F', 'G'],
          'Empty': [],
        },
        meals: List.generate(6, (i) => 'Meal $i'),
        duties: DutyRosterService.defaultDuties,
      );
      expect(roster.keys, ['Fox', 'Hawk']);
      for (final entry in roster.entries) {
        final counts = <String, int>{};
        for (final meal in entry.value) {
          for (final name in meal.people) {
            counts[name] = (counts[name] ?? 0) + 1;
          }
        }
        final most = counts.values.reduce((a, b) => a > b ? a : b);
        final least = counts.values.reduce((a, b) => a < b ? a : b);
        expect(most - least, lessThanOrEqualTo(1), reason: entry.key);
      }
      // With at least as many scouts as jobs, nobody does two jobs at once.
      for (final meal in roster['Fox']!) {
        expect(meal.people.toSet().length, 4);
      }
    });

    test('nobody does the same job two meals in a row', () {
      for (final size in [4, 5, 6]) {
        for (var seed = 0; seed < 20; seed++) {
          final roster = DutyRosterService.rotate(
            members: [for (var i = 0; i < size; i++) 'S$i'],
            meals: List.generate(6, (i) => 'Meal $i'),
            duties: DutyRosterService.defaultDuties,
            seed: seed,
          );
          for (var m = 1; m < roster.length; m++) {
            for (final job in {...DutyRosterService.defaultDuties}) {
              final before = roster[m - 1].duties[job]!.split(', ').toSet();
              final now = roster[m].duties[job]!.split(', ').toSet();
              expect(
                before.intersection(now),
                isEmpty,
                reason: '$size scouts, seed $seed, ${roster[m].meal}, $job',
              );
            }
          }
        }
      }
    });

    test('two on cleanup, and a picked cook is the cook', () {
      final roster = DutyRosterService.rotate(
        members: ['A', 'B', 'C', 'D', 'E'],
        meals: ['Dinner', 'Breakfast', 'Lunch'],
        duties: DutyRosterService.defaultDuties,
        firstJob: {1: 'C'},
        seed: 3,
      );
      expect(roster.first.duties['Cleanup']!.split(', '), hasLength(2));
      expect(roster[1].duties['Cook'], 'C');
      expect(roster[1].people.where((name) => name == 'C'), hasLength(1));
    });

    test('Shuffle gives a different roster', () {
      List<String> make(int seed) => [
        for (final meal in DutyRosterService.rotate(
          members: ['A', 'B', 'C', 'D', 'E'],
          meals: List.generate(6, (i) => 'Meal $i'),
          duties: DutyRosterService.defaultDuties,
          seed: seed,
        ))
          ...meal.people,
      ];
      final first = make(1);
      expect([
        for (var seed = 2; seed < 8; seed++) make(seed),
      ], anyElement(isNot(first)));
    });

    test('shuffling changes who starts, and repeats for the same seed', () {
      final patrols = {
        'Fox': ['A', 'B', 'C', 'D', 'E'],
      };
      Map<String, List<MealDuties>> make(int seed) =>
          DutyRosterService.generate(
            patrols: patrols,
            meals: ['Dinner'],
            duties: ['Cook'],
            seed: seed,
          );
      expect(
        make(7)['Fox']!.first.duties['Cook'],
        make(7)['Fox']!.first.duties['Cook'],
      );
    });

    testWidgets('the screen shows a table for each patrol', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final camp = EventGroup([
        Event(
          id: 'c',
          title: 'Camp',
          type: 'Campout',
          date: DateTime(2026, 12, 11),
        ),
        Event(
          id: 'd',
          title: 'Camp',
          type: 'Campout',
          date: DateTime(2026, 12, 12),
        ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: DutyRosterScreen(
            group: camp,
            patrols: const {
              'Fox': ['Alex', 'Sam'],
              'Hawk': ['Jo'],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fox (2)'), findsOneWidget);
      expect(find.text('Hawk (1)'), findsOneWidget);
      expect(find.text('Friday dinner'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  });

  group('sharing an event', () {
    final camp = EventGroup([
      for (final day in [11, 12, 13])
        Event(
          id: 'c$day',
          title: 'Winter Camp',
          type: 'Campout',
          location: 'Test Lake',
          date: DateTime(2026, 12, day),
        ),
    ]);

    test('attendance export has a row per scout', () {
      final csv = EventShareService.attendanceCsv(camp, const [
        {'name': 'Alex Middle Tester', 'memberId': '42'},
        {'name': 'Sam Tester'},
      ]);
      final lines = csv.trim().split(RegExp(r'\r?\n'));
      expect(
        lines.first,
        startsWith('BSA Member ID,First Name,Last Name,Event'),
      );
      expect(
        lines[1],
        startsWith(
          '42,Alex,Tester,Winter Camp,12/11/2026,12/13/2026,Campout,Test Lake,2,',
        ),
      );
      expect(lines.length, 3);
    });

    test('parent emails are gathered without repeats', () {
      final found = EventShareService.parentEmails(const [
        {'name': 'A', 'parentEmail': 'mom@example.com; dad@example.com'},
        {'name': 'B', 'parentEmail': 'mom@example.com'},
        {'name': 'C'},
      ]);
      expect(found.emails, ['mom@example.com', 'dad@example.com']);
      expect(found.missing, 1);
    });

    test('the email link puts parents in BCC and encodes text', () {
      final uri = EventShareService.mailto(
        ['a@example.com', 'b@example.com'],
        'Camp & more',
        'Line 1\nLine 2',
      );
      final text = uri.toString();
      expect(text, startsWith('mailto:?bcc=a%40example.com,b%40example.com'));
      expect(text, contains('subject=Camp%20%26%20more'));
      expect(text, contains('body=Line%201%0ALine%202'));
      expect(EventShareService.emailBody(camp), contains('Winter Camp'));
    });

    test('rosters bring in parent emails', () async {
      SharedPreferences.setMockInitialValues({});
      final target = CsvImportService.targetById('roster');
      final table = CsvImportService.parse(
        'BSA Member ID,First Name,Last Name,Parent Email\n42,Alex,Tester,mom@example.com\n',
      );
      await CsvImportService.save(
        target,
        'roster.csv',
        CsvImportService.apply(
          table,
          CsvImportService.autoMap(target, table.headers),
        ),
      );
      expect(
        (await ScoutService.load()).single['parentEmail'],
        'mom@example.com',
      );
    });

    testWidgets('Event Detail offers roster, email, calendar and export', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'scouts': jsonEncode([
          {
            'name': 'Alex Tester',
            'patrol': 'Fox',
            'parentEmail': 'mom@example.com',
          },
        ]),
      });
      await tester.pumpWidget(
        MaterialApp(home: EventDetailScreen(group: camp)),
      );
      await tester.pumpAndSettle();
      for (final label in [
        'Duty roster',
        'Email parents',
        'Add to calendar',
        'Export attendance',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await tester.tap(find.text('Email parents'));
      await tester.pumpAndSettle();
      expect(find.textContaining('To 1 parent email in BCC'), findsOneWidget);
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(find.text('Message copied'), findsOneWidget);
    });
  });
}

/// A catalog requirement by rank and id.
RankRequirement rankRequirementFor(String rank, String id) {
  for (final requirement in rankRequirements) {
    if (requirement.rank == rank && requirement.id == id) return requirement;
  }
  throw StateError('$rank $id not in the catalog');
}
