// Checks the real Firebase code in a browser against the local Firebase
// emulators, with the security rules applied as in the troop's project. It
// plays two leaders and an outsider, then shows PASS or FAIL on the page.
//
//   flutter build web -t tool/cloud_check.dart -o build/cloud_check
//   firebase emulators:start --only auth,firestore --project demo-troop-manager
//   (serve build/cloud_check, e.g. python -m http.server 8094, and open it)
import 'dart:collection';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:scouting_app/services/cloud/firestore_troop_cloud.dart';
import 'package:scouting_app/services/cloud/troop_cloud.dart';
import 'package:scouting_app/services/permission_service.dart';

final List<String> log = _Log();

/// Also prints each step, so the browser console shows how far it got.
class _Log extends ListBase<String> {
  final List<String> _lines = [];
  @override
  int get length => _lines.length;
  @override
  set length(int value) => _lines.length = value;
  @override
  String operator [](int index) => _lines[index];
  @override
  void operator []=(int index, String value) => _lines[index] = value;
  @override
  void add(String element) {
    // ignore: avoid_print
    print('STEP $element');
    _lines.add(element);
  }
}

void check(bool ok, String what) {
  log.add('${ok ? 'ok  ' : 'FAIL'} $what');
  if (!ok) throw StateError(what);
}

Future<void> refused(Future<Object?> action, String what) async {
  try {
    await action;
  } on CloudException {
    log.add('ok   $what');
    return;
  }
  check(false, what);
}

Future<FirestoreTroopCloud> device(String name) async {
  final app = await Firebase.initializeApp(
    name: name,
    options: const FirebaseOptions(
      apiKey: 'demo-key',
      appId: '1:1:web:1',
      messagingSenderId: '1',
      projectId: 'demo-troop-manager',
    ),
  );
  final auth = FirebaseAuth.instanceFor(app: app);
  await auth.useAuthEmulator('127.0.0.1', 9099);
  final db = FirebaseFirestore.instanceFor(app: app);
  db.useFirestoreEmulator('127.0.0.1', 8085);
  return FirestoreTroopCloud(auth: auth, firestore: db);
}

Future<void> scenario() async {
  final run = DateTime.now().millisecondsSinceEpoch;
  final leader = await device('leader');
  final parent = await device('parent');
  final stranger = await device('stranger');

  await leader.createAccount('leader$run@example.com', 'secret123', 'Leader');
  final troop = await leader.createTroop('Troop 9999');
  check(troop.role == PermissionLevel.admin, 'the creator is Admin');
  check(troop.joinCode.length == 10, 'a 10-character join code');
  check(
    (await leader.myTroop())?.id == troop.id,
    'the account remembers its troop',
  );

  final big = 's:${'x' * 700000}';
  await leader.write(troop.id, 'import_advancement', big);
  await leader.write(troop.id, 'scouts', 's:[{"name":"Alex"}]');
  await leader.write(troop.id, 'a/b key', 'i:5');
  var all = await leader.readAll(troop.id);
  check(all['import_advancement'] == big, 'a 700,000-character value in parts');
  check(all['a/b key'] == 'i:5', 'a key with a slash');
  await leader.write(troop.id, 'import_advancement', 's:short');
  check(
    (await leader.readAll(troop.id))['import_advancement'] == 's:short',
    'a shorter value replaces a longer one',
  );

  await parent.createAccount('parent$run@example.com', 'secret123', 'Parent');
  check(await parent.myTroop() == null, 'a new account has no troop');
  await refused(parent.joinTroop('WRONGCODE1'), 'a wrong join code is refused');
  final joined = await parent.joinTroop(troop.joinCode.toLowerCase());
  check(
    joined.id == troop.id && joined.role == PermissionLevel.viewer,
    'the right code joins as a Viewer',
  );
  await refused(
    parent.readAll(troop.id),
    'a new member can\'t read the whole troop',
  );
  await refused(
    parent.members(troop.id),
    'a new member can\'t list the members',
  );
  final uid = parent.currentUser!.uid;
  await parent.setRelation(troop.id, uid, MemberRelation.parent, ['Alex']);
  await refused(
    parent.setRelation(
      troop.id,
      uid,
      MemberRelation.leader,
      const [],
      byAdmin: true,
    ),
    'a member can\'t confirm themselves as a leader',
  );
  await leader.writeRoster(troop.id, ['Alex', 'Sam']);
  check(
    (await parent.readRoster(troop.id)).length == 2,
    'a new member reads the names to pick from',
  );
  final copy = 'x' * 30000;
  await leader.writeFamily(troop.id, uid, copy);
  check(
    await parent.readFamily(troop.id, uid) == copy,
    'a parent reads their own copy, in parts',
  );
  await refused(
    parent.writeFamily(troop.id, uid, '{}'),
    'a parent can\'t write their own copy',
  );
  await refused(
    parent.write(troop.id, 'scouts', 's:hacked'),
    'a Viewer can\'t change data',
  );
  await refused(
    parent.setRole(troop.id, parent.currentUser!.uid, PermissionLevel.admin),
    'a Viewer can\'t make themselves Admin',
  );

  final seen = parent
      .watchFamily(troop.id, uid)
      .firstWhere((text) => text == '{"events":"s:[]"}');
  await leader.writeFamily(troop.id, uid, '{"events":"s:[]"}');
  await seen.timeout(const Duration(seconds: 20));
  log.add('ok   the parent sees their copy change live');

  final promoted = parent
      .watchMe(troop.id)
      .firstWhere((me) => me?.role == PermissionLevel.editor);
  check(
    (await leader.members(troop.id)).length == 2,
    'the Admin sees 2 members',
  );
  await leader.setRole(
    troop.id,
    parent.currentUser!.uid,
    PermissionLevel.editor,
  );
  await promoted.timeout(const Duration(seconds: 20));
  log.add('ok   the new role arrives live');
  await parent.write(troop.id, 'scouts', 's:[{"name":"Alex"},{"name":"Sam"}]');
  check(
    (await leader.readAll(troop.id))['scouts'] ==
        's:[{"name":"Alex"},{"name":"Sam"}]',
    'an Editor\'s change reaches the Admin',
  );

  await stranger.createAccount(
    'stranger$run@example.com',
    'secret123',
    'Stranger',
  );
  await refused(
    stranger.readAll(troop.id),
    'an outsider can\'t read the troop',
  );
  await refused(stranger.members(troop.id), 'an outsider can\'t list members');

  final removed = parent.watchMe(troop.id).firstWhere((me) => me == null);
  await leader.removeMember(troop.id, parent.currentUser!.uid);
  await removed.timeout(const Duration(seconds: 20));
  await refused(parent.readAll(troop.id), 'a removed member loses access');

  await leader.delete(troop.id, 'a/b key');
  check(
    !(await leader.readAll(troop.id)).containsKey('a/b key'),
    'deleting removes the value',
  );

  await leader.signOut();
  await refused(
    leader.signIn('leader$run@example.com', 'wrong-pass'),
    'a wrong password gets a plain message',
  );
  await refused(
    leader.createAccount('leader$run@example.com', 'secret123', 'Again'),
    'a reused email gets a plain message',
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String result;
  try {
    await scenario();
    result = 'PASS';
  } catch (error) {
    result = 'FAIL: $error';
  }
  runApp(
    MaterialApp(
      title: result,
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(result, style: const TextStyle(fontSize: 24)),
            for (final line in log) Text(line),
          ],
        ),
      ),
    ),
  );
}
