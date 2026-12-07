import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/models/event.dart';
import 'package:scouting_app/screens/newsletter_screen.dart';
import 'package:scouting_app/services/newsletter_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object> data() => {
  'branding_troop_name': 'Troop 000',
  'branding_troop_website': 'https://example.org',
  'scouts': jsonEncode([
    {
      'name': 'Alex Tester',
      'birthday': '2013-12-09',
      'parentEmail': 'mom@example.com',
    },
    {'name': 'Sam Tester', 'birthday': '2014-03-01'},
  ]),
  'import_advancement': jsonEncode([
    {
      'firstName': 'Alex',
      'lastName': 'Tester',
      'advancementType': 'Rank',
      'advancement': 'Tenderfoot Rank',
      'dateCompleted': '11/14/2026',
    },
    {
      'firstName': 'Alex',
      'lastName': 'Tester',
      'advancementType': 'Merit Badges',
      'advancement': 'Swimming MB',
      'dateCompleted': '11/20/2026',
    },
    {
      'firstName': 'Sam',
      'lastName': 'Tester',
      'advancementType': 'Merit Badges',
      'advancement': 'Chess MB',
      'dateCompleted': '10/02/2026',
    },
  ]),
  'events': jsonEncode([
    for (final day in [11, 12, 13])
      Event(
        id: 'c$day',
        title: 'Winter Camp',
        type: 'Campout',
        location: 'Test Lake',
        date: DateTime(2026, 12, day),
      ).toJson(),
    Event(
      id: 'm',
      title: 'Knots <and> "Lashings"',
      type: 'Meeting',
      date: DateTime(2026, 12, 1),
    ).toJson(),
    Event(
      id: 'h',
      title: 'Christmas',
      type: 'Holiday',
      date: DateTime(2026, 12, 25),
    ).toJson(),
    Event(
      id: 'n',
      title: 'Klondike',
      type: 'Campout',
      date: DateTime(2027, 1, 22),
    ).toJson(),
    Event(
      id: 'o',
      title: 'Old Hike',
      type: 'Hike',
      date: DateTime(2026, 11, 2),
    ).toJson(),
  ]),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(data()));

  test(
    'gathers the month\'s events, last month\'s awards and birthdays',
    () async {
      final letter = await NewsletterService.build(DateTime(2026, 12));
      expect(letter.troopName, 'Troop 000');
      expect(letter.events.map((g) => g.first.title), [
        'Knots <and> "Lashings"',
        'Winter Camp',
      ], reason: 'holidays left out, a campout listed once');
      expect(letter.campouts.single.dateLabel, '12/11 to 12/13/2026');
      expect(letter.nextMonthEvents.single.first.title, 'Klondike');
      expect(letter.recognitions.map((r) => '${r.scout} ${r.title}'), [
        'Alex Tester Tenderfoot',
        'Alex Tester Swimming',
      ], reason: 'only November, ranks first');
      expect(letter.birthdays.single.name, 'Alex');
      expect(letter.birthdays.single.turning, 13);
      expect(letter.subject, 'Troop 000: December 2026 Newsletter');
    },
  );

  test('names can be left out', () async {
    final letter = await NewsletterService.build(
      DateTime(2026, 12),
      recognize: false,
      birthdays: false,
    );
    expect(letter.recognitions, isEmpty);
    expect(letter.birthdays, isEmpty);
  });

  test('the formatted email escapes text and has every section', () async {
    await NewsletterService.saveNote(
      DateTime(2026, 12),
      'Welcome back!\nSee you <soon>.',
    );
    final html = NewsletterService.html(
      await NewsletterService.build(DateTime(2026, 12)),
    );
    expect(html, startsWith('<!DOCTYPE html>'));
    expect(html, contains('Knots &lt;and&gt; &quot;Lashings&quot;'));
    expect(html, isNot(contains('<and>')));
    expect(html, contains('Welcome back!<br>See you &lt;soon&gt;.'));
    for (final section in [
      'This Month',
      'Campouts',
      'Congratulations',
      'Happy Birthday',
      'Coming Up Next Month',
    ]) {
      expect(html, contains(section), reason: section);
    }
    expect(html, contains('href="https://example.org"'));
  });

  test('the plain text version reads well on its own', () async {
    final text = NewsletterService.plainText(
      await NewsletterService.build(DateTime(2026, 12)),
    );
    expect(text, contains('TROOP 000: DECEMBER 2026'));
    expect(text, contains('- Tue 12/1: Knots <and> "Lashings"'));
    expect(text, contains('- Fri 12/11 to Sun 12/13: Winter Camp (Test Lake)'));
    expect(text, contains('- Alex Tester: Tenderfoot, Swimming'));
    expect(text, contains('- Alex, 12/9 (turning 13)'));
  });

  test('the note is remembered for each month', () async {
    await NewsletterService.saveNote(DateTime(2026, 12), 'December note');
    expect(
      await NewsletterService.loadNote(DateTime(2026, 12)),
      'December note',
    );
    expect(await NewsletterService.loadNote(DateTime(2027, 1)), '');
    await NewsletterService.saveNote(DateTime(2026, 12), '');
    expect(await NewsletterService.loadNote(DateTime(2026, 12)), '');
  });

  testWidgets('the screen previews the email and copies it', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: NewsletterScreen()));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Copy formatted email'), findsOneWidget);
    expect(find.text('This Month'), findsOneWidget);

    await tester.tap(find.text('Copy formatted email'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    // Tests aren't a browser, so it falls back to plain text.
    expect(find.textContaining('Copied as plain text'), findsOneWidget);

    await tester.tap(find.byTooltip('Next month'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
