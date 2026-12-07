import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scouting_app/models/event.dart';
import 'package:scouting_app/models/event_group.dart';
import 'package:scouting_app/screens/campfire_program_screen.dart';
import 'package:scouting_app/screens/gear_screen.dart';
import 'package:scouting_app/screens/health_forms_screen.dart';
import 'package:scouting_app/screens/leader_guide_screen.dart';
import 'package:scouting_app/screens/packing_list_screen.dart';
import 'package:scouting_app/screens/patrol_points_screen.dart';
import 'package:scouting_app/screens/skit_screen.dart';
import 'package:scouting_app/services/campfire_service.dart';
import 'package:scouting_app/services/cloud/ai_relay.dart';
import 'package:scouting_app/services/gear_label_service.dart';
import 'package:scouting_app/services/gear_service.dart';
import 'package:scouting_app/services/health_form_service.dart';
import 'package:scouting_app/services/leader_guide.dart';
import 'package:scouting_app/services/packing_list_service.dart';
import 'package:scouting_app/services/paperwork_service.dart';
import 'package:scouting_app/services/patrol_points_service.dart';
import 'package:scouting_app/services/permission_service.dart';
import 'package:scouting_app/services/permission_slip_service.dart';
import 'package:scouting_app/services/scan_sheet.dart';
import 'package:scouting_app/services/skit_service.dart';
import 'package:scouting_app/services/weather_service.dart';
import 'package:scouting_app/widgets/event_paperwork_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zxing2/qrcode.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    PermissionService.reset();
    ScanSheet.clientForTests = null;
    WeatherService.clientForTests = null;
    WeatherService.clearCache();
  });

  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  EventGroup event(
    DateTime start, {
    int days = 3,
    String type = 'Campout',
    String location = '',
  }) => EventGroup([
    for (var i = 0; i < days; i++)
      Event(
        id: 'e$i',
        title: 'Fall Campout',
        type: type,
        location: location,
        date: DateTime(start.year, start.month, start.day + i),
      ),
  ]);

  final campout = event(DateTime(2027, 10, 8), location: 'Camp Whitsett');

  int pages(Uint8List pdf) =>
      RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(pdf)).length;

  group('leader guide', () {
    test('bold pieces', () {
      expect(LeaderGuide.pieces('Tap **Print** now'), [
        ('Tap ', false),
        ('Print', true),
        (' now', false),
      ]);
    });

    test('covers the new tools and prints', () async {
      final all = LeaderGuide.sections
          .expand((section) => section.blocks)
          .map((block) => '${block.text} ${block.lines.join(' ')}')
          .join(' ');
      for (final tool in [
        'Patrol Points',
        'Permission slip',
        'Health',
        'Packing list',
        'Weather',
        'Campfire',
        'QR',
      ]) {
        expect(all.toLowerCase(), contains(tool.toLowerCase()));
      }
      final pdf = await LeaderGuide.buildPdf(troopName: 'Troop 12');
      expect(pages(pdf), greaterThan(1));
    });

    testWidgets('reads in the app', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LeaderGuideScreen()));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Print the leader guide'), findsOneWidget);
      expect(find.text(LeaderGuide.sections.first.title), findsOneWidget);
    });
  });

  group('permission slips', () {
    const scouts = ['Alex Rivera', 'Sam Chen'];

    test('one page per Scout', () async {
      final pdf = await PermissionSlipService.buildPdf(
        group: campout,
        scouts: scouts,
        troopName: 'Troop 12',
        cost: '25',
      );
      expect(pages(pdf), 2);
    });

    test('only reads the name, signature and payment box', () {
      final body = PermissionSlipService.requestBody(
        photoBase64: 'x',
        scouts: scouts,
      );
      final properties = (body['format'] as Map)['properties'] as Map;
      expect(properties.keys, unorderedEquals(['scout', 'signed', 'paid']));
      expect((properties['scout'] as Map)['enum'], scouts);
    });

    test('parses an answer, matching the name loosely', () {
      final slip = PermissionSlipService.parse(
        '{"scout": "sam chen", "signed": true, "paid": false}',
        scouts: scouts,
      );
      expect(slip, (scout: 'Sam Chen', signed: true, paid: false));
      expect(
        PermissionSlipService.parse('{"scout": "Nobody"}', scouts: scouts),
        isNull,
      );
      expect(PermissionSlipService.parse('nope', scouts: scouts), isNull);
    });

    testWidgets('scanning ticks signed slips and lists who is missing', (
      tester,
    ) async {
      bigScreen(tester);
      SharedPreferences.setMockInitialValues({});
      final readings = [
        (scout: 'Sam Chen', signed: true, paid: true),
        (scout: 'Jo Park', signed: false, paid: false),
      ];
      var next = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: EventPaperworkCard(
                eventId: campout.id,
                group: campout,
                scouts: const ['Alex Rivera', 'Jo Park', 'Sam Chen'],
                canEdit: true,
                pickPhotos: () async => [Uint8List(1), Uint8List(1)],
                readPhoto: (_) async =>
                    (slip: readings[next++], trouble: AiTrouble.none),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Print slips'), findsOneWidget);
      await tester.tap(find.text('Scan signed slips'));
      await tester.pumpAndSettle();
      expect(find.text('Marked in (1): Sam Chen'), findsOneWidget);
      expect(
        find.text('Not signed yet, so not marked: Jo Park'),
        findsOneWidget,
      );
      expect(
        find.text('Still missing (2): Alex Rivera, Jo Park'),
        findsOneWidget,
      );
      final saved = await PaperworkService.load(campout.id);
      expect(saved.of('Sam Chen').slip, isTrue);
      expect(saved.of('Sam Chen').paid, isTrue);
      expect(saved.of('Jo Park').slip, isFalse);
    });
  });

  group('gear QR labels', () {
    const tent = GearItem(id: 'g42', name: 'Tent #3', category: 'Tents');

    test('the code names the gear', () {
      expect(GearLabelService.codeFor(tent), 'TROOPGEAR:g42');
      expect(GearLabelService.idIn('TROOPGEAR:g42'), 'g42');
      expect(GearLabelService.idIn('https://example.com'), isNull);
    });

    test('twelve labels to a page', () async {
      final pdf = await GearLabelService.buildPdf(
        items: [
          for (var i = 0; i < 13; i++)
            GearItem(id: 'g$i', name: 'Thing $i', category: 'Misc'),
        ],
        troopName: 'Troop 12',
      );
      expect(pages(pdf), 2);
    });

    test('reads a QR code from pixels', () {
      final matrix = Encoder.encode(
        GearLabelService.codeFor(tent),
        ErrorCorrectionLevel.m,
      ).matrix!;
      const scale = 6;
      const quiet = 4;
      final size = (matrix.width + quiet * 2) * scale;
      final pixels = Int32List(size * size);
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final mx = x ~/ scale - quiet;
          final my = y ~/ scale - quiet;
          final dark =
              mx >= 0 &&
              my >= 0 &&
              mx < matrix.width &&
              my < matrix.height &&
              matrix.get(mx, my) == 1;
          pixels[y * size + x] = dark ? 0xFF000000 : 0xFFFFFFFF;
        }
      }
      expect(
        GearLabelService.decodePixels(pixels, size, size),
        'TROOPGEAR:g42',
      );
      expect(
        GearLabelService.decodePixels(
          Int32List(100 * 100)..fillRange(0, 10000, 0xFFFFFFFF),
          100,
          100,
        ),
        isNull,
      );
    });

    testWidgets('the gear page has scan and print buttons', (tester) async {
      bigScreen(tester);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const MaterialApp(home: GearScreen()));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Scan a gear label'), findsOneWidget);
      expect(find.byTooltip('Print QR labels'), findsOneWidget);
    });
  });

  group('patrol points', () {
    final scouts = [
      {'name': 'A', 'patrol': 'Eagles'},
      {'name': 'B', 'patrol': 'Eagles'},
      {'name': 'C', 'patrol': 'Foxes'},
      {'name': 'D', 'patrol': 'No patrol'},
    ];
    final days = {'old': DateTime(2027, 1, 5), 'new': DateTime(2027, 3, 5)};
    final attendance = {
      'old': {'A', 'B', 'C', 'D'},
      'new': {'A', 'C'},
    };
    PointsEntry give(String patrol, int points, DateTime date) => PointsEntry(
      id: '$patrol$points$date',
      patrol: patrol,
      points: points,
      reason: 'Test',
      date: date,
    );

    test('attendance and given points add up', () {
      final standings = PatrolPointsService.standings(
        points: PatrolPoints(entries: [give('Foxes', 5, DateTime(2027, 3, 6))]),
        scouts: scouts,
        attendance: attendance,
        eventDays: days,
      );
      expect(standings.map((s) => (s.patrol, s.total)), [
        ('Foxes', 7),
        ('Eagles', 3),
      ]);
      expect(PatrolPointsService.leaderOf(standings), 'Foxes');
    });

    test('a new season only counts from its start', () {
      final standings = PatrolPointsService.standings(
        points: PatrolPoints(
          since: DateTime(2027, 2, 1),
          entries: [give('Eagles', 10, DateTime(2027, 1, 10))],
        ),
        scouts: scouts,
        attendance: attendance,
        eventDays: days,
      );
      expect(standings.map((s) => s.total), [1, 1]);
      expect(PatrolPointsService.leaderOf(standings), isNull, reason: 'tie');
    });

    test('attendance can be turned off, and it saves', () {
      final points = PatrolPoints(
        countAttendance: false,
        entries: [give('Eagles', 2, DateTime(2027, 3, 1))],
      );
      final back = PatrolPoints.fromJson(
        jsonDecode(jsonEncode(points.toJson())),
      );
      expect(back.countAttendance, isFalse);
      final standings = PatrolPointsService.standings(
        points: back,
        scouts: scouts,
        attendance: attendance,
        eventDays: days,
      );
      expect(standings.first.patrol, 'Eagles');
      expect(standings.first.total, 2);
    });

    testWidgets('give points from the page', (tester) async {
      bigScreen(tester);
      SharedPreferences.setMockInitialValues({'scouts': jsonEncode(scouts)});
      await tester.pumpWidget(const MaterialApp(home: PatrolPointsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Give points'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Campsite inspection (+10)'));
      await tester.pump();
      await tester.tap(find.text('Give'));
      await tester.pumpAndSettle();
      expect(find.text('10'), findsOneWidget);
      expect(
        find.textContaining('flag flies over the campsite'),
        findsOneWidget,
      );
      final saved = await PatrolPointsService.load();
      expect(saved.entries.single.reason, 'Campsite inspection');
    });
  });

  group('skits', () {
    const answer = {
      'title': 'The Lost Compass',
      'cast': ['Scout 1', 'Scout 2'],
      'props': ['compass'],
      'setup': 'Two Scouts on a trail.',
      'script': [
        {'who': 'Scout 1', 'line': 'Which way is north?'},
        {'who': 'Scout 2', 'line': 'Wherever the compass points!'},
      ],
      'ending': 'They walk off the wrong way.',
    };

    test('the rules go to the AI, and only the idea', () {
      final body = SkitService.requestBody(idea: 'A lost compass', actors: 2);
      expect(body['prompt'], contains('No put-downs'));
      expect(body['prompt'], contains('No hazing'));
      expect(body['prompt'], contains('A lost compass'));
      expect(body['model'], 'qwen3:8b');
    });

    test('parses a skit and checks the words', () {
      final skit = SkitService.parse(jsonEncode(answer))!;
      expect(skit.lines, hasLength(2));
      expect(SkitService.looksSafe(skit), isTrue);
      final rude = Skit.fromJson({
        ...answer,
        'script': [
          {'who': 'Scout 1', 'line': "You're so stupid!"},
        ],
      })!;
      expect(SkitService.looksSafe(rude), isFalse);
      expect(SkitService.parse('no skit here'), isNull);
    });

    test('a skit that breaks the rules is written again', () async {
      var calls = 0;
      ScanSheet.clientForTests = MockClient((request) async {
        calls++;
        final skit = calls == 1
            ? {
                ...answer,
                'script': [
                  {'who': 'Scout 1', 'line': 'Then I pour a bucket of water'},
                ],
              }
            : answer;
        return http.Response(jsonEncode({'response': jsonEncode(skit)}), 200);
      });
      final result = await SkitService.write(idea: 'compass');
      expect(calls, 2);
      expect(result.skit?.title, 'The Lost Compass');
    });

    testWidgets('write a skit on the page', (tester) async {
      bigScreen(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: SkitScreen(
            write: (idea, actors) async =>
                (skit: Skit.fromJson(answer), trouble: AiTrouble.none),
          ),
        ),
      );
      await tester.tap(find.text('Write a skit'));
      await tester.pumpAndSettle();
      expect(find.text('The Lost Compass'), findsOneWidget);
      expect(find.textContaining('read it through'), findsOneWidget);
    });
  });

  group('campfire program', () {
    test('the usual program gives every patrol a skit', () {
      final acts = CampfireService.template(['Eagles', 'Foxes', 'Owls']);
      expect(acts.first.kind, ActKind.opening);
      expect(acts.last.kind, ActKind.closing);
      final skits = [
        for (final act in acts)
          if (act.kind == ActKind.skit) act.by,
      ];
      expect(skits, unorderedEquals(['Eagles', 'Foxes', 'Owls']));
      expect(acts.map((act) => act.id).toSet(), hasLength(acts.length));
    });

    test('saves with a skit and prints the script', () async {
      SharedPreferences.setMockInitialValues({});
      final skit = Skit(
        title: 'The Lost Compass',
        lines: const [SkitLine('Scout 1', 'Which way?')],
      );
      final acts = [
        CampfireAct(id: 'a', kind: ActKind.skit, by: 'Foxes', skit: skit),
        const CampfireAct(id: 'b', kind: ActKind.song, minutes: 4),
      ];
      await CampfireService.save('c1', acts);
      final back = (await CampfireService.load('c1'))!;
      expect(back.first.skit?.title, 'The Lost Compass');
      expect(back.first.name, 'The Lost Compass');
      expect(CampfireService.totalMinutes(back), 7);
      final pdf = await CampfireService.buildPdf(
        group: campout,
        acts: back,
        troopName: 'Troop 12',
      );
      expect(pages(pdf), 2, reason: 'the order, then the script');
    });

    testWidgets('the program page', (tester) async {
      bigScreen(tester);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        MaterialApp(
          home: CampfireProgramScreen(
            group: campout,
            patrols: const ['Eagles', 'Foxes'],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Print for the emcee'), findsOneWidget);
      expect(find.byTooltip('Write a skit'), findsNWidgets(2));
      await tester.tap(find.text("Scoutmaster's Minute"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.text("Scoutmaster's Minute"), findsNothing);
      final saved = await CampfireService.load(campout.id);
      expect(saved!.any((act) => act.kind == ActKind.minute), isFalse);
    });
  });

  group('weather', () {
    final forecast = {
      'daily': {
        'time': ['2027-01-08', '2027-01-09'],
        'weather_code': [95, 3],
        'temperature_2m_max': [55, 92],
        'temperature_2m_min': [28, 45],
        'precipitation_probability_max': [70, 10],
        'wind_speed_10m_max': [12, 8],
        'wind_gusts_10m_max': [30, 10],
      },
    };

    test('reads a forecast and warns leaders', () {
      final days = WeatherService.parse(forecast)!;
      expect(days, hasLength(2));
      expect(days.first.summary, 'Thunderstorms');
      final text = WeatherService.warnings(days).map((w) => w.text).join(' ');
      expect(text, contains('Thunderstorms'));
      expect(text, contains('Below freezing'));
      expect(text, contains('rain'));
      expect(text, contains('gusts to 30 mph'));
      expect(text, contains('Hot'));
      expect(WeatherService.warnings(const []), isEmpty);
    });

    test('finds the town and state in a location', () {
      expect(
        WeatherService.stateIn('Camp X, Springville, CA 93265'),
        'California',
      );
      expect(WeatherService.stateIn('Springville, Utah'), 'Utah');
      expect(WeatherService.stateIn('Yosemite Valley'), isNull);
      expect(WeatherService.searchNames('Camp X, Springville, CA 93265'), [
        'Camp X, Springville, CA 93265',
        'Springville',
        'Camp X',
      ]);
    });

    test('only the location is sent, and in the right state', () async {
      SharedPreferences.setMockInitialValues({});
      final asked = <Uri>[];
      WeatherService.clientForTests = MockClient((request) async {
        asked.add(request.url);
        if (request.url.host.startsWith('geocoding')) {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'name': 'Springville',
                  'admin1': 'Utah',
                  'latitude': 40,
                  'longitude': -111,
                },
                {
                  'name': 'Springville',
                  'admin1': 'California',
                  'latitude': 36,
                  'longitude': -118,
                },
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode(forecast), 200);
      });
      final now = DateTime(2027, 1, 6);
      final weather = await WeatherService.forEvent(
        event(DateTime(2027, 1, 8), days: 2, location: 'Springville, CA'),
        now: now,
      );
      expect(weather.status, WeatherStatus.ready);
      expect(weather.place?.name, 'Springville, California');
      expect(asked.last.queryParameters['latitude'], '36.0');
      for (final uri in asked) {
        expect(uri.query, isNot(contains('Fall')), reason: 'no event title');
      }
    });

    test('too far ahead or already over', () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2027, 1, 1);
      expect(
        (await WeatherService.forEvent(
          event(DateTime(2027, 3, 1), location: 'X'),
          now: now,
        )).status,
        WeatherStatus.tooFar,
      );
      expect(
        (await WeatherService.forEvent(
          event(DateTime(2026, 12, 1), location: 'X'),
          now: now,
        )).status,
        WeatherStatus.past,
      );
    });
  });

  group('packing list', () {
    DayForecast day(double low, double high, {int rain = 0, int code = 1}) =>
        DayForecast(
          date: DateTime(2027, 1, 8),
          code: code,
          high: high,
          low: low,
          rainChance: rain,
          wind: 5,
          gusts: 5,
        );

    test('counts socks by nights, and dresses for the forecast', () {
      final names = PackingListService.suggested(
        campout,
        forecast: [day(25, 40, rain: 70)],
      ).map((item) => item.name).toList();
      expect(PackingListService.nightsOf(campout), 2);
      expect(names, contains('3 pairs of socks (wool or synthetic)'));
      expect(names, contains('Sleeping bag rated to 0°F to 15°F'));
      expect(names, contains('Warm hat (beanie)'));
      expect(names, contains('Extra plastic bags to keep clothes dry'));
    });

    test('a summer day hike needs no sleeping bag', () {
      final hike = event(DateTime(2027, 7, 10), days: 1, type: 'Hike');
      final names = PackingListService.suggested(hike)
          .map((item) => item.name)
          .toList();
      expect(names.any((name) => name.contains('Sleeping bag')), isFalse);
      expect(names, contains('Water bottle (1 quart or more)'));
      expect(names, contains('Bug spray'));
    });

    test('leaders can add and take off things, and print it', () async {
      SharedPreferences.setMockInitialValues({});
      const changes = PackingChanges(
        added: [(category: 'Also bring', name: 'Swimsuit')],
        removed: {'Whistle'},
      );
      await PackingListService.save('c1', changes);
      final back = await PackingListService.load('c1');
      final names = PackingListService.listFor(
        campout,
        back,
      ).map((item) => item.name);
      expect(names, contains('Swimsuit'));
      expect(names, isNot(contains('Whistle')));
      final pdf = await PackingListService.buildPdf(
        group: campout,
        items: PackingListService.listFor(campout, back),
        troopName: 'Troop 12',
      );
      expect(pages(pdf), greaterThanOrEqualTo(1));
    });

    testWidgets('the packing list page', (tester) async {
      bigScreen(tester);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        MaterialApp(home: PackingListScreen(group: campout)),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Print the packing list'), findsOneWidget);
      expect(find.text('Ten Essentials'), findsOneWidget);
    });
  });

  group('health forms', () {
    test('good for a year, with a month of warning', () {
      final signed = DateTime(2026, 3, 15);
      expect(HealthFormService.expiresOn(signed), DateTime(2027, 3, 15));
      expect(
        HealthFormService.expiresOn(DateTime(2024, 2, 29)),
        DateTime(2025, 2, 28),
      );
      expect(
        HealthFormService.status(signed, DateTime(2027, 1, 1)),
        FormStatus.ok,
      );
      expect(
        HealthFormService.status(signed, DateTime(2027, 2, 20)),
        FormStatus.expiring,
      );
      expect(
        HealthFormService.status(signed, DateTime(2027, 3, 15)),
        FormStatus.expired,
      );
      expect(
        HealthFormService.status(null, DateTime(2027, 1, 1)),
        FormStatus.missing,
      );
    });

    test('Part C only for events over 72 hours', () {
      final weekend = campout; // Fri to Sun
      final week = event(DateTime(2027, 7, 1), days: 6);
      expect(HealthFormService.needsPartC(weekend), isFalse);
      expect(HealthFormService.needsPartC(week), isTrue);
      final forms = {
        'Alex': HealthForms(partsAB: DateTime(2027, 1, 1)),
        'Sam': HealthForms(partsAB: DateTime(2026, 6, 1)),
      };
      expect(HealthFormService.problemsFor(weekend, ['Alex', 'Sam'], forms), [
        (scout: 'Sam', part: 'Parts A and B', status: FormStatus.expired),
      ]);
      final problems = HealthFormService.problemsFor(week, ['Alex'], forms);
      expect(problems.single.part, 'Part C');
    });

    test('counts and saves', () async {
      SharedPreferences.setMockInitialValues({});
      final forms = {
        'Alex': HealthForms(partsAB: DateTime(2026, 1, 2)),
        'Sam': HealthForms(partC: DateTime(2026, 12, 20)),
        'Jo': const HealthForms(),
      };
      await HealthFormService.save(forms);
      final back = await HealthFormService.load();
      expect(back.keys, unorderedEquals(['Alex', 'Sam']));
      expect(
        HealthFormService.counts(
          ['Alex', 'Sam', 'Jo'],
          back,
          DateTime(2027, 1, 1),
        ),
        (expired: 0, expiring: 1),
      );
      expect(
        HealthFormService.counts(['Alex', 'Sam'], back, DateTime(2027, 1, 3)),
        (expired: 1, expiring: 0),
      );
    });

    testWidgets('the health forms page', (tester) async {
      bigScreen(tester);
      SharedPreferences.setMockInitialValues({
        'scouts': jsonEncode([
          {'name': 'Alex Tester'},
          {'name': 'Sam Chen'},
        ]),
        HealthFormService.key: jsonEncode({
          'Alex Tester': {'ab': '2026-01-02', 'c': '2026-06-01'},
        }),
      });
      await tester.pumpWidget(
        MaterialApp(home: HealthFormsScreen(now: DateTime(2027, 1, 3))),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 Scout has a form that ran out.'), findsOneWidget);
      expect(find.text('Parts A & B: ran out 1/2/2027'), findsOneWidget);
      expect(find.text('Part C: good to 6/1/2027'), findsOneWidget);
      expect(find.text('Part C: none'), findsOneWidget);
    });
  });
}
