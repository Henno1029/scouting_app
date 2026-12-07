import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/screens/home_screen.dart';
import 'package:scouting_app/services/cloud/cloud_session.dart';
import 'package:scouting_app/services/cloud/troop_cloud.dart';
import 'package:scouting_app/services/permission_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() {
    CloudSession.instance.state.value = const CloudState();
    PermissionService.reset();
  });

  Widget app() => MaterialApp(
    home: const HomeScreen(),
    routes: {'/members': (_) => const Text('Members page')},
  );

  testWidgets('Troop Members & Positions is in the top bar for a troop', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(
      find.byIcon(Icons.groups_2_outlined),
      findsOneWidget,
      reason: 'always in the top bar, even before joining a troop',
    );

    PermissionService.useTroopRole(PermissionLevel.admin, name: 'Pat');
    CloudSession.instance.state.value = const CloudState(
      available: true,
      user: CloudUser(uid: 'u1', email: 'pat@example.com', name: 'Pat'),
      troop: TroopInfo(
        id: 't1',
        name: 'Troop 1',
        joinCode: 'X',
        role: PermissionLevel.admin,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Troop Members & Positions'),
      findsNothing,
      reason: 'no longer a button in the list',
    );
    await tester.tap(find.byTooltip('Troop Members & Positions'));
    await tester.pumpAndSettle();
    expect(find.text('Members page'), findsOneWidget);
  });
}
