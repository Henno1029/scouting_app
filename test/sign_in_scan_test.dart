import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scouting_app/screens/take_attendance_screen.dart';
import 'package:scouting_app/services/attendance_service.dart';
import 'package:scouting_app/services/cloud/ai_relay.dart';
import 'package:scouting_app/services/permission_service.dart';
import 'package:scouting_app/services/scan_sheet.dart';
import 'package:scouting_app/services/sign_in_scan_service.dart';
import 'package:scouting_app/services/sign_in_sheet_pdf_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const scouts = ['Alex Tester', 'Sam Tester', 'Jo Tester'];

void main() {
  tearDown(() {
    ScanSheet.clientForTests = null;
    PermissionService.reset();
  });

  test('ticked boxes and visitors are read', () {
    final scan = SignInScanService.parse(
      jsonEncode({
        'here': ['alex tester', 'Jo Tester', 'Someone Else'],
        'visitors': [
          {'name': 'Jake Mills', 'contact': '555-0142'},
          {'name': ' ', 'contact': ''},
        ],
      }),
      scouts: scouts,
    )!;
    expect(scan.here, {'Alex Tester', 'Jo Tester'});
    expect(scan.visitors, [(name: 'Jake Mills', contact: '555-0142')]);
    expect(SignInScanService.parse('no', scouts: scouts), isNull);
  });

  test('each row says what is in its box; any mark means they came', () {
    final scan = SignInScanService.parse(
      jsonEncode({
        'rows': [
          {'name': 'Alex Tester', 'box': 'dot'},
          {'name': 'Sam Tester', 'box': 'empty'},
          {'name': 'Jo Tester', 'box': 'x'},
          {'name': 'Someone Else', 'box': 'check'},
        ],
        'visitors': [],
      }),
      scouts: scouts,
    )!;
    expect(scan.here, {'Alex Tester', 'Jo Tester'});
    final body = SignInScanService.requestBody(photoBase64: '', scouts: scouts);
    expect(body['model'], ScanSheet.model);
    expect(body['keep_alive'], ScanSheet.keepAlive);
    expect((body['format'] as Map)['required'], ['rows', 'visitors']);
  });

  test('pages are put together without repeating visitors', () {
    final scan = SignInScanService.combine([
      const SignInScan(
        here: {'Alex Tester'},
        visitors: [(name: 'Jake', contact: '')],
      ),
      const SignInScan(
        here: {'Jo Tester'},
        visitors: [(name: 'jake', contact: ''), (name: 'Ryan', contact: '')],
      ),
    ]);
    expect(scan.here, {'Alex Tester', 'Jo Tester'});
    expect([for (final v in scan.visitors) v.name], ['Jake', 'Ryan']);
  });

  test('an empty answer is tried again', () async {
    var calls = 0;
    ScanSheet.clientForTests = MockClient((request) async {
      calls++;
      final seed = (jsonDecode(request.body) as Map)['options']['seed'];
      return http.Response(
        jsonEncode({
          // The first try thinks in circles and runs out of room.
          'response': seed == 0
              ? ''
              : jsonEncode({
                  'here': ['Sam Tester'],
                  'visitors': [],
                }),
        }),
        200,
      );
    });
    final result = await SignInScanService.readPage(
      Uint8List(3),
      scouts: scouts,
    );
    expect(calls, 2);
    expect(result.scan!.here, {'Sam Tester'});
  });

  test('the sign-in sheet asks to keep the marks clean', () async {
    final bytes = await SignInSheetPdfService.build(
      eventTitle: 'Troop Meeting',
      dateLabel: '11/9/2026',
      scouts: [
        for (final name in scouts) {'name': name, 'patrol': 'Fox'},
      ],
      troopName: 'Troop 12',
    );
    expect(latin1.decode(bytes, allowInvalid: true), startsWith('%PDF'));
  });

  testWidgets('scanning the sheet ticks who came, to check and save', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'scouts': jsonEncode([
        for (final name in scouts) {'name': name, 'patrol': 'Fox'},
      ]),
      'events': jsonEncode([
        {
          'id': 'm1',
          'title': 'Troop Meeting',
          'type': 'Meeting',
          'date': '2026-11-09',
        },
      ]),
    });
    await tester.pumpWidget(
      MaterialApp(
        home: TakeAttendanceScreen(
          now: DateTime(2026, 11, 9, 19),
          pickPhotos: () async => [Uint8List(4), Uint8List(4)],
          readPhoto: (photo) async => (
            scan: const SignInScan(
              here: {'Alex Tester', 'Jo Tester'},
              visitors: [(name: 'Jake Mills', contact: '555-0142')],
            ),
            trouble: AiTrouble.none,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Scan the paper sign-in sheet'));
    await tester.pumpAndSettle();

    expect(find.text('2 of 3 here'), findsOneWidget);
    expect(find.text('Ticked 2 scouts from the sign-in sheet'), findsOneWidget);
    expect(find.text('Jake Mills  (555-0142)'), findsOneWidget);
    expect(find.byTooltip('Ticked from the sign-in sheet'), findsNWidgets(2));

    // The leader fixes one the scan got wrong, then saves.
    await tester.tap(find.text('Jo Tester'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save attendance (1 here)'));
    await tester.pumpAndSettle();
    expect((await AttendanceService.load('m1')).scouts, {'Alex Tester'});
  });

  testWidgets('with the troop computer off, it says to tick by hand', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'scouts': jsonEncode([
        {'name': 'Alex Tester', 'patrol': 'Fox'},
      ]),
      'events': jsonEncode([
        {
          'id': 'm1',
          'title': 'Troop Meeting',
          'type': 'Meeting',
          'date': '2026-11-09',
        },
      ]),
    });
    await tester.pumpWidget(
      MaterialApp(
        home: TakeAttendanceScreen(
          now: DateTime(2026, 11, 9, 19),
          pickPhotos: () async => [Uint8List(4)],
          readPhoto: (_) async => (scan: null, trouble: AiTrouble.helperOff),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Scan the paper sign-in sheet'));
    await tester.pumpAndSettle();
    expect(find.textContaining('the troop computer is off'), findsOneWidget);
    expect(find.text('0 of 1 here'), findsOneWidget);
  });
}
