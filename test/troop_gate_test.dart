import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/screens/troop_gate.dart';
import 'package:scouting_app/services/cloud/cloud_session.dart';
import 'package:scouting_app/services/cloud/troop_cloud.dart';
import 'package:scouting_app/services/permission_service.dart';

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

  testWidgets('without sign-in required, the app opens straight away',
      (tester) async {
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
          id: 't1', name: 'Troop 1', joinCode: 'X', role: PermissionLevel.admin),
    );
    await tester.pumpAndSettle();
    expect(find.text('Troop home'), findsOneWidget);
  });

  testWidgets('the troop from last time opens while Firebase loads',
      (tester) async {
    session.required = true;
    session.state.value = const CloudState(
      user: CloudUser(uid: 'u1', email: 'leader@example.com', name: 'Pat'),
      troop: TroopInfo(
          id: 't1', name: 'Troop 1', joinCode: 'X', role: PermissionLevel.editor),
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
}
