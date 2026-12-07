import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/screens/scan_test_screen.dart';
import 'package:scouting_app/services/cloud/ai_relay.dart';
import 'package:scouting_app/services/scan_test_service.dart';

String answer({Map<String, String> wrong = const {}, String? unmarked}) =>
    jsonEncode({
      'name': 'Owen Hall',
      'copied': {
        for (final box in ScanTestService.copyBoxes)
          box.id: wrong[box.id] ?? box.expected,
      },
      'marked': {
        for (final box in ScanTestService.tickBoxes)
          box.id: box.id == unmarked ? false : box.mark,
      },
    });

void main() {
  test('everything right earns Eagle', () {
    final score = ScanTestService.score(answer())!;
    expect(score.name, 'Owen Hall');
    expect(score.percent, 100);
    expect(score.rank, 'Eagle');
  });

  test('a misspelling and a missed tick count against it', () {
    final score = ScanTestService.score(
      answer(wrong: {'2': 'Garlick bread'}, unmarked: 'D'),
    )!;
    expect(score.right, 14);
    expect(score.percent, 88);
    expect(score.rank, 'Star');
    final garlic = score.results.firstWhere((r) => r.box.id == '2');
    expect(garlic.right, isFalse);
    expect(garlic.read, 'Garlick bread');
  });

  test('capitals, spaces and punctuation do not matter', () {
    expect(
      ScanTestService.sameText('smores hot cocoa', "S'mores + hot cocoa"),
      isTrue,
    );
    expect(ScanTestService.sameText('11.50', r'$11.50'), isTrue);
    expect(ScanTestService.sameText('', 'Pancakes'), isFalse);
    expect(ScanTestService.score('not json'), isNull);
  });

  test('ranks go from Scout to Eagle', () {
    expect(ScanTestService.rankFor(0), 'Scout');
    expect(ScanTestService.rankFor(55), 'Tenderfoot');
    expect(ScanTestService.rankFor(75), 'First Class');
    expect(ScanTestService.rankFor(99), 'Life');
  });

  test('the challenge prints on one page', () async {
    final bytes = await ScanTestService.buildPdf(troopName: 'Troop 12');
    expect(latin1.decode(bytes, allowInvalid: true), startsWith('%PDF'));
  });

  testWidgets('scanning shows the score and each box', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ScanTestScreen(
          pickPhoto: () async => Uint8List(4),
          readPhoto: (_) async => (
            score: ScanTestService.score(answer(wrong: {'5': '11.30'})),
            trouble: AiTrouble.none,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Scan a filled-in one'));
    await tester.pumpAndSettle();
    expect(find.text('94%'), findsOneWidget);
    expect(find.text('Life rank'), findsOneWidget);
    expect(find.text('Read: 11.30'), findsOneWidget);
    expect(
      find.text('9 of 10 words and 6 of 6 tick boxes read right'),
      findsOneWidget,
    );
  });
}
