import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scouting_app/screens/ask_screen.dart';
import 'package:scouting_app/services/cloud/ai_relay.dart';
import 'package:scouting_app/services/cloud/troop_cloud.dart';
import 'package:scouting_app/services/troop_question_service.dart';
import 'package:scouting_app/widgets/notification_bell.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_sync_test.dart' show FakeCloud;

void main() {
  late FakeCloud cloud;

  // This device has no Ollama of its own, like a phone.
  TroopQuestionService noLocalAi() => TroopQuestionService(
    client: MockClient((_) async => http.Response('', 500)),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    cloud = FakeCloud()
      ..user = const CloudUser(uid: 'u1', name: 'Leader')
      ..helper = AiHelperInfo(uid: 'computer', lastSeen: DateTime.now());
    AiRelay.cloudForTests = cloud;
    AiRelay.troopForTests = 't1';
    AiNotifications.instance.follow(null, null);
  });

  tearDown(() {
    AiRelay.cloudForTests = null;
    AiRelay.troopForTests = null;
    AiNotifications.instance.follow(null, null);
    AiNotifications.instance.answeredHere.clear();
  });

  Future<void> ask(WidgetTester tester, String question) async {
    await tester.pumpWidget(MaterialApp(home: AskScreen(service: noLocalAi())));
    await tester.enterText(find.byType(TextField), question);
    await tester.tap(find.byTooltip('Ask'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('a phone asks the troop computer and gets the answer', (
    tester,
  ) async {
    cloud.autoAnswer = 'Alex and Sam.';
    await ask(tester, 'Who needs Swimming?');
    await tester.pumpAndSettle();
    expect(cloud.aiJobs.single.kind, 'ask');
    expect(cloud.aiJobs.single.label, 'Who needs Swimming?');
    expect(find.text('Alex and Sam.'), findsOneWidget);
    // Answered on screen, so it isn't a new notification.
    expect(cloud.aiJobs.single.seen, isTrue);
  });

  testWidgets('when the computer is off it offers to queue the question', (
    tester,
  ) async {
    cloud.helper = AiHelperInfo(
      uid: 'computer',
      lastSeen: DateTime.now().subtract(const Duration(hours: 3)),
    );
    await ask(tester, 'Who needs Swimming?');
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Sorry, unable to do that at this very moment. Would you like to put '
        'it on queue so that when it is online, it will do it then?',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(cloud.aiJobs, isEmpty);

    await tester.enterText(find.byType(TextField), 'Who needs Cooking?');
    await tester.tap(find.byTooltip('Ask'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(cloud.aiJobs.single.label, 'Who needs Cooking?');
    expect(find.textContaining('Put on queue'), findsOneWidget);
  });

  testWidgets('no computer set up yet says so', (tester) async {
    cloud.helper = const AiHelperInfo();
    await ask(tester, 'Who needs Swimming?');
    await tester.pumpAndSettle();
    expect(find.textContaining('no troop computer is set up'), findsOneWidget);
    expect(cloud.aiJobs, isEmpty);
  });

  testWidgets('a queued answer shows in the notification center', (
    tester,
  ) async {
    await cloud.addAiJob(
      't1',
      kind: 'ask',
      label: 'Who needs Cooking?',
      request: '{}',
    );
    AiNotifications.instance.follow(cloud, 't1');
    final popped = <AiJob>[];
    final sub = AiNotifications.instance.arrived.stream.listen(popped.add);
    addTearDown(sub.cancel);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(appBar: AppBar(actions: const [NotificationBell()])),
      ),
    );
    await tester.pump();
    expect(AiNotifications.instance.unread, 0);

    cloud.answer('job1', 'Pat and Lee.');
    await tester.pump();
    await tester.pump();
    expect(AiNotifications.instance.unread, 1);
    expect(popped.single.answer, 'Pat and Lee.');
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.byTooltip('Notifications (1 new)'));
    await tester.pumpAndSettle();
    expect(
      find.text('It answered your question. Here is the answer:'),
      findsOneWidget,
    );
    expect(find.text('Pat and Lee.'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(cloud.aiJobs.single.seen, isTrue);
    expect(AiNotifications.instance.unread, 0);
  });

  test('the computer counts as on for two minutes after it checks in', () {
    final now = DateTime(2027, 1, 1, 12);
    AiHelperInfo seen(int seconds) => AiHelperInfo(
      uid: 'computer',
      lastSeen: now.subtract(Duration(seconds: seconds)),
    );
    expect(seen(30).onlineAt(now), isTrue);
    expect(seen(200).onlineAt(now), isFalse);
    expect(const AiHelperInfo().onlineAt(now), isFalse);
  });
}
