import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/services/cloud/cloud_session.dart';
import 'package:scouting_app/services/cloud/sync_service.dart';
import 'package:scouting_app/services/cloud/troop_cloud.dart';
import 'package:scouting_app/services/permission_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An in-memory troop, standing in for Firebase.
class FakeCloud implements TroopCloud {
  final Map<String, String> values = {};
  final StreamController<List<StoredValue>> remote =
      StreamController.broadcast();
  final StreamController<PermissionLevel?> role = StreamController.broadcast();
  final List<String> writes = [];
  CloudUser? user;
  TroopInfo? troop;
  bool failWrites = false;

  /// Another leader saves something.
  void otherLeaderSaves(String key, String? text) {
    if (text == null) {
      values.remove(key);
    } else {
      values[key] = text;
    }
    remote.add([StoredValue(key, text)]);
  }

  @override
  CloudUser? get currentUser => user;
  @override
  Stream<CloudUser?> authChanges() => Stream.value(user);
  @override
  Future<CloudUser> signIn(String email, String password) async =>
      user = CloudUser(uid: 'u1', email: email, name: 'Leader');
  @override
  Future<CloudUser> signInWithGoogle() async => user = const CloudUser(
    uid: 'u1',
    email: 'leader@example.com',
    name: 'Google Leader',
  );
  @override
  Future<CloudUser> createAccount(
    String email,
    String password,
    String name,
  ) async => user = CloudUser(uid: 'u1', email: email, name: name);
  @override
  Future<void> sendPasswordReset(String email) async {}
  @override
  Future<void> signOut() async => user = null;
  @override
  Future<TroopInfo?> myTroop() async => troop;
  @override
  Future<TroopInfo> createTroop(String name) async => troop = TroopInfo(
    id: 't1',
    name: name,
    joinCode: 'CODE123456',
    role: PermissionLevel.admin,
  );
  @override
  Future<TroopInfo> joinTroop(String joinCode) async {
    if (joinCode != 'CODE123456')
      throw const CloudException('That join code wasn\'t found.');
    return troop = const TroopInfo(
      id: 't1',
      name: 'Troop 1',
      joinCode: '',
      role: PermissionLevel.viewer,
    );
  }

  @override
  Future<void> leaveTroop(String troopId) async => troop = null;
  @override
  Stream<TroopMember?> watchMe(String troopId) => role.stream.map(
    (level) => level == null
        ? null
        : TroopMember(
            uid: user?.uid ?? 'u1',
            role: level,
            relation: troop?.relation,
            scouts: troop?.scouts ?? const [],
            approved: troop?.approved ?? false,
          ),
  );
  @override
  Future<List<TroopMember>> members(String troopId) async => memberList;
  List<TroopMember> memberList = [];
  final StreamController<List<TroopMember>> memberChanges =
      StreamController.broadcast();
  @override
  Stream<List<TroopMember>> watchMembers(String troopId) async* {
    yield memberList;
    yield* memberChanges.stream;
  }

  /// Each family member's copy, and its changes.
  final Map<String, String> family = {};
  final StreamController<(String, String?)> familyChanges =
      StreamController.broadcast();
  @override
  Future<String?> readFamily(String troopId, String uid) async => family[uid];
  @override
  Stream<String?> watchFamily(String troopId, String uid) async* {
    yield family[uid];
    yield* familyChanges.stream
        .where((change) => change.$1 == uid)
        .map((change) => change.$2);
  }

  @override
  Future<void> writeFamily(String troopId, String uid, String text) async {
    family[uid] = text;
    familyChanges.add((uid, text));
  }

  @override
  Future<void> deleteFamily(String troopId, String uid) async {
    family.remove(uid);
    familyChanges.add((uid, null));
  }

  List<String> roster = [];
  @override
  Future<List<String>> readRoster(String troopId) async => roster;
  @override
  Future<void> writeRoster(String troopId, List<String> names) async =>
      roster = names;
  @override
  Future<void> setRole(
    String troopId,
    String uid,
    PermissionLevel role,
  ) async {}
  @override
  Future<void> setPosition(String troopId, String uid, String position) async =>
      positions[uid] = position;
  final Map<String, String> positions = {};
  @override
  Future<void> setRelation(
    String troopId,
    String uid,
    MemberRelation relation,
    List<String> scouts, {
    bool byAdmin = false,
  }) async {
    relations[uid] = (relation, scouts);
    if (troop != null)
      troop = troop!.copyWith(
        relation: relation,
        scouts: scouts,
        approved: byAdmin ? relation == MemberRelation.leader : null,
      );
  }

  final Map<String, (MemberRelation, List<String>)> relations = {};
  @override
  Future<void> removeMember(String troopId, String uid) async {}
  @override
  Future<Map<String, String>> readAll(String troopId) async => Map.of(values);
  @override
  Future<void> write(String troopId, String key, String text) async {
    if (failWrites)
      throw const CloudException('Your account isn\'t allowed to do that.');
    values[key] = text;
    writes.add(key);
  }

  @override
  Future<void> delete(String troopId, String key) async => values.remove(key);
  @override
  Stream<List<StoredValue>> watch(String troopId) => remote.stream;

  // The AI helper: tests that need it fill these in.
  AiHelperInfo helper = const AiHelperInfo();
  final List<AiJob> aiJobs = [];

  /// When set, the troop computer answers every request with this at once.
  String? autoAnswer;
  final StreamController<List<AiJob>> aiJobChanges =
      StreamController.broadcast();

  @override
  Future<AiHelperInfo> aiHelper(String troopId) async => helper;
  @override
  Future<void> setAiHelper(String troopId, String? uid) async =>
      helper = AiHelperInfo(uid: uid, lastSeen: helper.lastSeen);
  @override
  Future<String> addAiJob(
    String troopId, {
    required String kind,
    required String label,
    required String request,
  }) async {
    final id = 'job${aiJobs.length + 1}';
    aiJobs.insert(0, AiJob(id: id, kind: kind, label: label));
    aiJobChanges.add(List.of(aiJobs));
    if (autoAnswer != null) answer(id, autoAnswer!);
    return id;
  }

  @override
  Stream<List<AiJob>> watchMyAiJobs(String troopId) async* {
    yield List.of(aiJobs);
    yield* aiJobChanges.stream;
  }

  /// The helper answers a request.
  void answer(String id, String text) {
    final i = aiJobs.indexWhere((job) => job.id == id);
    final job = aiJobs[i];
    aiJobs[i] = AiJob(
      id: id,
      kind: job.kind,
      label: job.label,
      status: 'done',
      answer: text,
      answeredAt: DateTime.now(),
    );
    aiJobChanges.add(List.of(aiJobs));
  }

  @override
  Future<void> markAiJobSeen(String troopId, String jobId) async {
    final i = aiJobs.indexWhere((job) => job.id == jobId);
    if (i < 0) return;
    final job = aiJobs[i];
    aiJobs[i] = AiJob(
      id: job.id,
      kind: job.kind,
      label: job.label,
      status: job.status,
      answer: job.answer,
      answeredAt: job.answeredAt,
      seen: true,
    );
    aiJobChanges.add(List.of(aiJobs));
  }

  @override
  Future<void> deleteAiJob(String troopId, String jobId) async {
    aiJobs.removeWhere((job) => job.id == jobId);
    aiJobChanges.add(List.of(aiJobs));
  }
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  late FakeCloud cloud;
  late SyncService sync;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'scouts': '[{"name":"Alex"}]',
      'flag': true,
      'count': 3,
      'ratio': 1.5,
      'branding_patrol_names': ['Fox', 'Hawk'],
      'users': '[{"id":"local"}]',
      'current_user': 'local',
    });
    cloud = FakeCloud();
    sync = SyncService(cloud, interval: const Duration(hours: 1));
  });

  tearDown(() async {
    await sync.stop();
    PermissionService.reset();
  });

  test('every type of value survives the trip', () {
    for (final value in <Object>[
      'text with s: in it',
      true,
      7,
      2.5,
      ['a', 'b,c'],
    ]) {
      final text = SyncService.encode(value)!;
      expect(text.length, greaterThan(2));
    }
    expect(SyncService.encode(null), isNull);
    expect(SyncService.shared('scouts'), isTrue);
    expect(SyncService.shared('users'), isFalse);
    expect(SyncService.shared('sync_hashes'), isFalse);
  });

  test(
    'starting a troop sends everything except device-only settings',
    () async {
      await sync.start('t1');
      expect(cloud.values.keys.toSet(), {
        'scouts',
        'flag',
        'count',
        'ratio',
        'branding_patrol_names',
      });
    },
  );

  test(
    'changes and deletions on this device are sent; nothing else is',
    () async {
      await sync.start('t1');
      cloud.writes.clear();
      await sync.syncNow();
      expect(cloud.writes, isEmpty, reason: 'nothing changed');

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('scouts', '[{"name":"Alex"},{"name":"Sam"}]');
      await prefs.remove('flag');
      await sync.syncNow();
      expect(cloud.writes, ['scouts']);
      expect(cloud.values['scouts'], 's:[{"name":"Alex"},{"name":"Sam"}]');
      expect(cloud.values.containsKey('flag'), isFalse);
    },
  );

  test('another leader\'s change arrives, in every type', () async {
    await sync.start('t1');
    final changes = <int>[];
    sync.revision.addListener(() => changes.add(sync.revision.value));

    cloud.otherLeaderSaves('events', 's:[{"id":"e1"}]');
    cloud.otherLeaderSaves('count', 'i:9');
    cloud.otherLeaderSaves('branding_patrol_names', 'l:["Owl"]');
    cloud.otherLeaderSaves('scouts', null);
    await settle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('events'), '[{"id":"e1"}]');
    expect(prefs.getInt('count'), 9);
    expect(prefs.getStringList('branding_patrol_names'), ['Owl']);
    expect(prefs.containsKey('scouts'), isFalse);
    expect(changes, isNotEmpty);

    cloud.writes.clear();
    await sync.syncNow();
    expect(cloud.writes, isEmpty, reason: 'received changes aren\'t sent back');
  });

  test('a change made here wins over one that crossed with it', () async {
    await sync.start('t1');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('scouts', 'mine');
    cloud.otherLeaderSaves('scouts', 's:theirs');
    await settle();
    expect(prefs.getString('scouts'), 'mine');
    await sync.syncNow();
    expect(cloud.values['scouts'], 's:mine');
  });

  test('a Viewer only receives, and the troop\'s copy wins', () async {
    sync.canUpload = false;
    cloud.values['scouts'] = 's:troop copy';
    await sync.download('t1');
    await sync.start('t1');
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('scouts', 'viewer edit');
    cloud.failWrites = true;
    await sync.syncNow();
    expect(
      sync.status.value.phase,
      SyncPhase.synced,
      reason: 'no failed uploads',
    );
    cloud.otherLeaderSaves('scouts', 's:new troop copy');
    await settle();
    expect(prefs.getString('scouts'), 'new troop copy');
  });

  test(
    'joining replaces this device\'s data but keeps its own settings',
    () async {
      cloud.values['events'] = 's:troop events';
      await sync.download('t1');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('events'), 'troop events');
      expect(prefs.containsKey('scouts'), isFalse);
      expect(prefs.getString('current_user'), 'local');
      expect(await SyncService.lastSynced('t1'), isTrue);
      expect(await SyncService.lastSynced('t2'), isFalse);
    },
  );

  test('signing out on a shared computer removes the troop\'s data', () async {
    await sync.start('t1');
    await SyncService.clearDevice();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('scouts'), isFalse);
    expect(prefs.getString('users'), isNotNull);
    expect(await SyncService.lastSynced('t1'), isFalse);
  });

  test('a failed upload is reported and retried', () async {
    await sync.start('t1');
    cloud.failWrites = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('scouts', 'changed');
    await sync.syncNow();
    expect(sync.status.value.phase, SyncPhase.error);
    cloud.failWrites = false;
    await sync.syncNow();
    expect(cloud.values['scouts'], 's:changed');
    expect(sync.status.value.phase, SyncPhase.synced);
  });

  group('session', () {
    final session = CloudSession.instance;
    tearDown(() async => session.detach());

    test('the troop role sets permissions, and removal ends sync', () async {
      await session.attach(cloud, sync: sync);
      await session.createAccount('leader@example.com', 'secret1', 'Leader');
      await session.createTroop('Troop 1');
      var state = PermissionService.state.value;
      expect(state.troopAccount, isTrue);
      expect(state.canAdmin, isTrue);
      expect(state.setupMode, isFalse);
      expect(cloud.values.containsKey('scouts'), isTrue, reason: 'uploaded');

      cloud.role.add(PermissionLevel.viewer);
      await settle();
      state = PermissionService.state.value;
      expect(state.canEdit, isFalse);
      expect(sync.canUpload, isFalse);
      expect(session.state.value.troop!.role, PermissionLevel.viewer);

      cloud.role.add(null);
      await settle();
      expect(PermissionService.state.value.troopAccount, isFalse);
      expect(session.state.value.troop, isNull);
      expect(sync.status.value.phase, SyncPhase.off);
    });

    test('joining takes only their own copy and starts as a Viewer', () async {
      cloud.values['events'] = 's:troop events';
      cloud.values['scouts'] = 's:[{"name":"Sam"},{"name":"Alex"}]';
      cloud.family['u1'] = jsonEncode({'events': 's:troop events'});
      await session.attach(cloud, sync: sync);
      await session.createAccount('parent@example.com', 'secret1', 'Parent');
      await expectLater(
        session.joinTroop('WRONG'),
        throwsA(isA<CloudException>()),
      );
      await session.joinTroop('CODE123456');
      await settle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('events'), 'troop events');
      // Not the troop's Scouts, and not what this device had before.
      expect(prefs.getString('scouts'), isNull);
      expect(prefs.getStringList('branding_patrol_names'), isNull);
      expect(prefs.getString('users'), isNotNull);
      expect(sync.familyMode, isTrue);
      expect(PermissionService.state.value.canEdit, isFalse);
    });

    test('made an Editor: the whole troop comes down', () async {
      cloud.values['scouts'] = 's:[{"name":"Sam"},{"name":"Alex"}]';
      cloud.family['u1'] = jsonEncode({'scouts': 's:[{"name":"Sam"}]'});
      await session.attach(cloud, sync: sync);
      await session.createAccount('parent@example.com', 'secret1', 'Parent');
      await session.joinTroop('CODE123456');
      await session.setMyRelation(MemberRelation.parent, ['Sam']);
      await settle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('scouts'), '[{"name":"Sam"}]');
      cloud.troop = cloud.troop!.copyWith(role: PermissionLevel.editor);
      cloud.role.add(PermissionLevel.editor);
      await settle();
      expect(sync.familyMode, isFalse);
      expect(prefs.getString('scouts'), '[{"name":"Sam"},{"name":"Alex"}]');
      // And back to only their own when made a Viewer again.
      cloud.troop = cloud.troop!.copyWith(role: PermissionLevel.viewer);
      cloud.role.add(PermissionLevel.viewer);
      await settle();
      expect(sync.familyMode, isTrue);
      expect(prefs.getString('scouts'), '[{"name":"Sam"}]');
    });

    test('new Viewers say who they are, and it is remembered', () async {
      await session.attach(cloud, sync: sync);
      await session.createAccount('parent@example.com', 'secret1', 'Parent');
      await session.joinTroop('CODE123456');
      expect(session.state.value.troop!.needsRelation, isTrue);
      await session.setMyRelation(MemberRelation.parent, ['Sam Chen']);
      expect(cloud.relations['u1']!.$1, MemberRelation.parent);
      expect(cloud.relations['u1']!.$2, ['Sam Chen']);
      final troop = session.state.value.troop!;
      expect(troop.needsRelation, isFalse);
      expect(troop.scouts, ['Sam Chen']);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().any(
          (key) => (prefs.get(key)?.toString() ?? '').contains(
            '"relation":"parent"',
          ),
        ),
        isTrue,
        reason: 'kept for next time',
      );

      // An Admin changes it; the app picks it up.
      cloud.troop = cloud.troop!.copyWith(
        relation: MemberRelation.scout,
        scouts: ['Sam Chen'],
      );
      await session.refreshMembership();
      expect(session.state.value.troop!.relation, MemberRelation.scout);
    });

    test('a role change keeps who they are', () async {
      await session.attach(cloud, sync: sync);
      await session.createAccount('parent@example.com', 'secret1', 'Parent');
      await session.joinTroop('CODE123456');
      await session.setMyRelation(MemberRelation.leader, const []);
      cloud.role.add(PermissionLevel.editor);
      await settle();
      final troop = session.state.value.troop!;
      expect(troop.role, PermissionLevel.editor);
      expect(troop.relation, MemberRelation.leader);
    });

    test(
      'Google sign-in finds the troop of the account and downloads it',
      () async {
        cloud.troop = const TroopInfo(
          id: 't1',
          name: 'Troop 1',
          joinCode: '',
          role: PermissionLevel.editor,
        );
        cloud.values['events'] = 's:troop events';
        await session.attach(cloud, sync: sync);
        await session.signInWithGoogle();
        expect(session.state.value.user!.name, 'Google Leader');
        expect(session.state.value.troop!.id, 't1');
        expect(session.state.value.checking, isFalse);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('events'), 'troop events');
        expect(PermissionService.state.value.canEdit, isTrue);
      },
    );

    test('a failed connection can be retried or skipped', () async {
      var tries = 0;
      await session.connect(() async {
        tries++;
        if (tries == 1) throw Exception('offline');
        return cloud;
      });
      expect(session.state.value.failed, isTrue);
      await session.retry();
      expect(session.state.value.available, isTrue);
      session.continueOffline();
      expect(session.state.value.offline, isTrue);
    });

    /// Signs in to a troop once, so this device remembers it, then
    /// disconnects as if the page were closed.
    Future<void> wasInTroopBefore() async {
      cloud.troop = const TroopInfo(
        id: 't1',
        name: 'Troop 1',
        joinCode: 'J',
        role: PermissionLevel.editor,
      );
      await session.attach(cloud, sync: sync);
      await session.signIn('leader@example.com', 'secret1');
      expect(session.state.value.troop, isNotNull);
      await sync.stop();
      await session.detach();
      cloud.troop = null; // looking the troop up again would find nothing
    }

    test('a device that was in a troop opens it without waiting', () async {
      await wasInTroopBefore();
      final firebase = Completer<TroopCloud>();
      final connecting = session.connect(() => firebase.future);
      await settle();
      var now = session.state.value;
      expect(now.troop?.id, 't1', reason: 'open before Firebase answers');
      expect(now.user?.email, 'leader@example.com');
      expect(now.connecting, isFalse);
      expect(PermissionService.state.value.canEdit, isTrue);

      firebase.complete(cloud);
      await connecting;
      await settle();
      now = session.state.value;
      expect(now.available, isTrue);
      expect(now.troop?.id, 't1', reason: 'still signed in, so it stays');
      expect(
        session.sync!.status.value.phase,
        isNot(SyncPhase.off),
        reason: 'syncing starts once Firebase confirms the sign-in',
      );
      await session.sync!.stop();
    });

    test('signed out since last time: back to the sign-in page', () async {
      await wasInTroopBefore();
      cloud.user = null;
      await session.connect(() async => cloud);
      await settle();
      expect(session.state.value.troop, isNull);
      expect(session.state.value.user, isNull);
      expect(PermissionService.state.value.troopAccount, isFalse);
      // And it doesn't open the troop again next time.
      await session.detach();
      final firebase = Completer<TroopCloud>();
      unawaited(session.connect(() => firebase.future));
      await settle();
      expect(session.state.value.troop, isNull);
      expect(session.state.value.connecting, isTrue);
    });

    test('no connection: the remembered troop opens offline', () async {
      await wasInTroopBefore();
      await session.connect(() async => throw Exception('no signal'));
      final now = session.state.value;
      expect(now.offline, isTrue);
      expect(now.troop?.id, 't1');
    });

    test('signing out can leave or clear this device\'s data', () async {
      await session.attach(cloud, sync: sync);
      await session.createAccount('leader@example.com', 'secret1', 'Leader');
      await session.createTroop('Troop 1');
      await session.signOut(clearDevice: true);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('scouts'), isFalse);
      expect(PermissionService.state.value.troopAccount, isFalse);
      expect(session.state.value.user, isNull);
    });
  });
}
