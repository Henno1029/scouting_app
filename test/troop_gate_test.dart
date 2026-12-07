import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/screens/troop_gate.dart';
import 'package:scouting_app/services/cloud/cloud_session.dart';
import 'package:scouting_app/services/cloud/troop_cloud.dart';
import 'package:scouting_app/services/permission_service.dart';
import 'package:scouting_app/widgets/relation_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final session = CloudSession.instance;
  tearDown(() {
    session.required = false;
    session.state.value = const CloudState();
  });

  Widget app() => MaterialApp(
    builder: (context, child) => TroopGate(child: child!),
    home: const Text('Troop home'),
  );

  testWidgets('without sign-in required, the app opens straight away', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    expect(find.text('Troop home'), findsOneWidget);
  });

  testWidgets('sign in, then troop code, then the troop', (tester) async {
    session.required = true;
    session.state.value = const CloudState(available: true);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Troop home'), findsNothing);

    const user = CloudUser(uid: 'u1', email: 'leader@example.com', name: 'Pat');
    session.state.value = const CloudState(available: true, user: user);
    await tester.pumpAndSettle();
    expect(find.text('Welcome, Pat'), findsOneWidget);
    expect(find.text('Troop code'), findsOneWidget);

    session.state.value = const CloudState(
      available: true,
      user: user,
      troop: TroopInfo(
        id: 't1',
        name: 'Troop 1',
        joinCode: 'X',
        role: PermissionLevel.admin,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Troop home'), findsOneWidget);
  });

  testWidgets('the troop from last time opens while Firebase loads', (
    tester,
  ) async {
    session.required = true;
    session.state.value = const CloudState(
      user: CloudUser(uid: 'u1', email: 'leader@example.com', name: 'Pat'),
      troop: TroopInfo(
        id: 't1',
        name: 'Troop 1',
        joinCode: 'X',
        role: PermissionLevel.editor,
      ),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Troop home'), findsOneWidget);
    expect(find.text('Connecting to your troop...'), findsNothing);
  });

  testWidgets('offline, the device copy can still be used', (tester) async {
    session.required = true;
    session.state.value = const CloudState(failed: true);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Can\'t reach the troop right now'), findsOneWidget);
    await tester.ensureVisible(find.text('Use this device\'s copy'));
    await tester.tap(find.text('Use this device\'s copy'));
    await tester.pumpAndSettle();
    expect(find.text('Troop home'), findsOneWidget);
  });

  testWidgets('a new Viewer says if they are a parent or a Scout first', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'scouts': '[{"name":"Sam Chen"},{"name":"Alex Rivera"}]',
    });
    session.required = true;
    session.state.value = const CloudState(
      available: true,
      user: CloudUser(uid: 'u1', email: 'p@example.com', name: 'Pat'),
      troop: TroopInfo(
        id: 't1',
        name: 'Troop 1',
        joinCode: 'X',
        role: PermissionLevel.viewer,
      ),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Who are you in the troop?'), findsOneWidget);
    expect(find.text('Troop home'), findsNothing);
    FilledButton continueButton() => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Continue'),
    );
    expect(continueButton().onPressed, isNull);

    await tester.tap(find.text('Parent'));
    await tester.pumpAndSettle();
    expect(find.text('Alex Rivera'), findsOneWidget);
    expect(continueButton().onPressed, isNull, reason: 'pick a Scout');
    await tester.tap(find.text('Sam Chen'));
    await tester.pumpAndSettle();
    expect(continueButton().onPressed, isNotNull);

    // A Scout picks just one.
    await tester.tap(find.text('Scout'));
    await tester.pumpAndSettle();
    expect(find.text('Which Scout are you?'), findsOneWidget);
    expect(continueButton().onPressed, isNotNull);

    // Once they've said, the troop opens.
    session.state.value = CloudState(
      available: true,
      user: session.state.value.user,
      troop: session.state.value.troop!.copyWith(
        relation: MemberRelation.scout,
        scouts: ['Sam Chen'],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Troop home'), findsOneWidget);
  });

  testWidgets('Editors and Admins are not asked', (tester) async {
    session.required = true;
    session.state.value = const CloudState(
      user: CloudUser(uid: 'u1', email: 'l@example.com', name: 'Lee'),
      troop: TroopInfo(
        id: 't1',
        name: 'Troop 1',
        joinCode: 'X',
        role: PermissionLevel.editor,
      ),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Troop home'), findsOneWidget);
  });

  test('what a member is, in words, and what counts as chosen', () {
    const parent = TroopMember(
      uid: 'p',
      role: PermissionLevel.viewer,
      relation: MemberRelation.parent,
      scouts: ['Alex', 'Sam', 'Jo'],
    );
    expect(parent.relationText, 'Parent of Alex, Sam and Jo');
    expect(
      const TroopMember(
        uid: 's',
        role: PermissionLevel.viewer,
        relation: MemberRelation.scout,
        scouts: ['Sam'],
      ).relationText,
      'Scout: Sam',
    );
    expect(
      const TroopMember(uid: 'x', role: PermissionLevel.viewer).relationText,
      '',
    );
    expect(
      RelationPicker.complete((relation: MemberRelation.leader, scouts: [])),
      isTrue,
    );
    expect(
      RelationPicker.complete((relation: MemberRelation.parent, scouts: [])),
      isFalse,
    );
    expect(
      RelationPicker.complete((
        relation: MemberRelation.scout,
        scouts: ['A', 'B'],
      )),
      isFalse,
    );
    expect(RelationPicker.complete((relation: null, scouts: ['A'])), isFalse);
  });
}
