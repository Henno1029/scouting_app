import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../permission_service.dart';
import 'troop_cloud.dart';

/// [TroopCloud] on Firebase: accounts in Firebase Authentication and the
/// troop's data in Cloud Firestore, guarded by firestore.rules.
///
/// Layout:
/// - users/{uid}: which troop the account belongs to
/// - joinCodes/{code}: the troop a join code opens
/// - troops/{troopId}: name, join code, creator
/// - troops/{troopId}/members/{uid}: name, email, role
/// - troops/{troopId}/data/{key}: one saved value's version and part count
/// - troops/{troopId}/data/{key}/parts/{n}: the value's text, in pieces,
///   because a Firestore document holds at most 1 MB
/// - troops/{troopId}/aiJobs/{id}: requests for the AI on the troop's
///   computer, and its answers
/// - troops/{troopId}/aiStatus/helper: when that computer last checked in
class FirestoreTroopCloud implements TroopCloud {
  FirestoreTroopCloud({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _db;

  /// Characters per part. Text can take up to 3 bytes a character, so this
  /// keeps each part under Firestore's 1 MB limit.
  static const int partSize = 300000;

  /// No 0/O or 1/I, so codes are easy to read out loud.
  static const String _codeLetters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String newJoinCode() {
    final random = Random.secure();
    return List.generate(
      10,
      (_) => _codeLetters[random.nextInt(_codeLetters.length)],
    ).join();
  }

  CloudUser? _user(User? user) => user == null
      ? null
      : CloudUser(
          uid: user.uid,
          email: user.email ?? '',
          name: user.displayName ?? '',
        );

  String get _uid {
    final user = _auth.currentUser;
    if (user == null) throw const CloudException('Please sign in first.');
    return user.uid;
  }

  static PermissionLevel _level(Object? role) =>
      PermissionLevel.values.firstWhere(
        (level) => level.name == role,
        orElse: () => PermissionLevel.viewer,
      );

  /// Turns Firebase's error codes into plain messages.
  static CloudException _explain(FirebaseException error) => CloudException(
    switch (error.code) {
      'invalid-email' => 'That email address doesn\'t look right.',
      'user-not-found' || 'wrong-password' || 'invalid-credential' =>
        'That email and password don\'t match an account.',
      'email-already-in-use' =>
        'An account already uses that email. Try signing in.',
      'weak-password' => 'Choose a password of at least 6 characters.',
      'too-many-requests' => 'Too many tries. Wait a few minutes.',
      'network-request-failed' ||
      'unavailable' => 'Can\'t reach the internet right now.',
      'operation-not-allowed' =>
        'That way of signing in isn\'t switched on for this troop app yet.',
      'popup-closed-by-user' ||
      'cancelled-popup-request' => 'Sign-in was cancelled.',
      'popup-blocked' =>
        'The browser blocked the sign-in window. Allow pop-ups and try again.',
      'account-exists-with-different-credential' =>
        'That email already has an account. Sign in with its password.',
      'unauthorized-domain' => 'Sign-in isn\'t allowed from this web address.',
      'permission-denied' => 'Your account isn\'t allowed to do that.',
      _ => error.message ?? 'Something went wrong (${error.code}).',
    },
  );

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on FirebaseException catch (error) {
      throw _explain(error);
    }
  }

  // ---------------------------------------------------------------- Accounts

  @override
  CloudUser? get currentUser => _user(_auth.currentUser);

  @override
  Stream<CloudUser?> authChanges() => _auth.authStateChanges().map(_user);

  @override
  Future<CloudUser> signIn(String email, String password) => _guard(() async {
    final result = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return _user(result.user)!;
  });

  @override
  Future<CloudUser> signInWithGoogle() => _guard(() async {
    final provider = GoogleAuthProvider()
      ..setCustomParameters({'prompt': 'select_account'});
    final result = await _auth.signInWithPopup(provider);
    return _user(result.user)!;
  });

  @override
  Future<CloudUser> createAccount(String email, String password, String name) =>
      _guard(() async {
        final result = await _auth.createUserWithEmailAndPassword(
          email: email.trim(),
          password: password,
        );
        await result.user!.updateDisplayName(name.trim());
        return CloudUser(
          uid: result.user!.uid,
          email: email.trim(),
          name: name.trim(),
        );
      });

  @override
  Future<void> sendPasswordReset(String email) =>
      _guard(() => _auth.sendPasswordResetEmail(email: email.trim()));

  @override
  Future<void> signOut() => _auth.signOut();

  // ------------------------------------------------------------------ Troops

  DocumentReference<Map<String, dynamic>> _troop(String id) =>
      _db.collection('troops').doc(id);

  Map<String, dynamic> _me() {
    final user = _auth.currentUser!;
    return {
      'name': user.displayName ?? '',
      'email': user.email ?? '',
      'joinedAt': FieldValue.serverTimestamp(),
    };
  }

  @override
  Future<TroopInfo?> myTroop() => _guard(() async {
    final link = await _db.collection('users').doc(_uid).get();
    final troopId = link.data()?['troopId'] as String?;
    if (troopId == null) return null;
    // Both at once: one round trip instead of two on a slow connection.
    final member = _troop(troopId).collection('members').doc(_uid).get();
    final troopRecord = _troop(troopId)
        .get()
        .then<DocumentSnapshot<Map<String, dynamic>>?>(
          (record) => record,
          // Only members can read the troop, so this fails if they aren't one.
          onError: (_) => null,
        );
    if (!(await member).exists) return null;
    final troop = await troopRecord;
    if (troop == null) return null;
    final memberData = (await member).data();
    return TroopInfo(
      id: troopId,
      name: troop.data()?['name'] as String? ?? '',
      joinCode: troop.data()?['joinCode'] as String? ?? '',
      role: _level(memberData?['role']),
      relation: MemberRelation.named(memberData?['relation']),
      scouts: _names(memberData?['scouts']),
      approved: memberData?['approved'] == true,
    );
  });

  static TroopMember _member(DocumentSnapshot<Map<String, dynamic>> doc) =>
      TroopMember(
        uid: doc.id,
        name: doc.data()?['name'] as String? ?? '',
        email: doc.data()?['email'] as String? ?? '',
        role: _level(doc.data()?['role']),
        position: doc.data()?['position'] as String? ?? '',
        relation: MemberRelation.named(doc.data()?['relation']),
        scouts: _names(doc.data()?['scouts']),
        approved: doc.data()?['approved'] == true,
      );

  static List<String> _names(Object? list) => [
    if (list is List)
      for (final name in list)
        if (name is String) name,
  ];

  @override
  Future<TroopInfo> createTroop(String name) => _guard(() async {
    final uid = _uid;
    final ref = _db.collection('troops').doc();
    final code = newJoinCode();
    // In this order, because each step's rule checks the one before.
    await ref.set({
      'name': name.trim(),
      'joinCode': code,
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await ref.collection('members').doc(uid).set({..._me(), 'role': 'admin'});
    await _db.collection('joinCodes').doc(code).set({'troopId': ref.id});
    await _db.collection('users').doc(uid).set({'troopId': ref.id});
    return TroopInfo(
      id: ref.id,
      name: name.trim(),
      joinCode: code,
      role: PermissionLevel.admin,
    );
  });

  @override
  Future<TroopInfo> joinTroop(String joinCode) => _guard(() async {
    final uid = _uid;
    final code = joinCode.trim().toUpperCase().replaceAll(RegExp(r'\s'), '');
    final lookup = await _db.collection('joinCodes').doc(code).get();
    final troopId = lookup.data()?['troopId'] as String?;
    if (troopId == null) {
      throw const CloudException('That join code wasn\'t found.');
    }
    await _troop(troopId)
        .collection('members')
        .doc(uid)
        .set({..._me(), 'role': 'viewer', 'joinCode': code});
    await _db.collection('users').doc(uid).set({'troopId': troopId});
    return (await myTroop())!;
  });

  @override
  Future<void> leaveTroop(String troopId) => _guard(() async {
    final uid = _uid;
    await _troop(troopId).collection('members').doc(uid).delete();
    await _db.collection('users').doc(uid).delete();
  });

  @override
  Stream<TroopMember?> watchMe(String troopId) => _troop(troopId)
      .collection('members')
      .doc(_uid)
      .snapshots()
      .map<TroopMember?>((doc) => doc.exists ? _member(doc) : null)
      .transform(
        StreamTransformer.fromHandlers(
          handleError: (error, stackTrace, sink) {
            // Being refused also means this account is no longer in the troop.
            if (error is FirebaseException &&
                error.code == 'permission-denied') {
              sink.add(null);
            } else {
              sink.addError(error, stackTrace);
            }
          },
        ),
      );

  @override
  Future<List<TroopMember>> members(String troopId) => _guard(() async {
    final docs = await _troop(troopId).collection('members').get();
    return [for (final doc in docs.docs) _member(doc)]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  });

  @override
  Stream<List<TroopMember>> watchMembers(String troopId) =>
      _troop(troopId)
          .collection('members')
          .snapshots()
          .map((snapshot) => [for (final doc in snapshot.docs) _member(doc)]);

  @override
  Future<void> setRole(String troopId, String uid, PermissionLevel role) =>
      _guard(
        () =>
            _troop(troopId)
                .collection('members')
                .doc(uid)
                .update({'role': role.name}),
      );

  @override
  Future<void> setPosition(String troopId, String uid, String position) =>
      _guard(
        () =>
            _troop(troopId)
                .collection('members')
                .doc(uid)
                .update({'position': position.trim()}),
      );

  @override
  Future<void> setRelation(
    String troopId,
    String uid,
    MemberRelation relation,
    List<String> scouts, {
    bool byAdmin = false,
  }) => _guard(
    () => _troop(troopId).collection('members').doc(uid).update({
      'relation': relation.name,
      'scouts': relation == MemberRelation.leader ? <String>[] : scouts,
      // Only an Admin confirms a leader; members can't set this themselves.
      if (byAdmin) 'approved': relation == MemberRelation.leader,
    }),
  );

  // ----------------------------------------------------- Family copies

  DocumentReference<Map<String, dynamic>> _family(String troopId, String uid) =>
      _troop(troopId).collection('family').doc(uid);

  @override
  Future<String?> readFamily(String troopId, String uid) => _guard(() async {
    final header = await _family(troopId, uid).get();
    if (!header.exists) return null;
    return _read(header);
  });

  @override
  Stream<String?> watchFamily(String troopId, String uid) =>
      _family(troopId, uid)
          .snapshots()
          .asyncMap((header) async {
            if (!header.exists) return null;
            // Half-written (parts still arriving): wait for the next change.
            return await _read(header) ?? '';
          })
          .where((text) => text != '');

  @override
  Future<void> writeFamily(String troopId, String uid, String text) =>
      _guard(() => _writeParts(_family(troopId, uid), text));

  @override
  Future<void> deleteFamily(String troopId, String uid) =>
      _guard(() => _deleteParts(_family(troopId, uid)));

  @override
  Future<List<String>> readRoster(String troopId) => _guard(() async {
    final roster = await _troop(troopId)
        .collection('roster')
        .doc('names')
        .get();
    return _names(roster.data()?['names']);
  });

  @override
  Future<void> writeRoster(String troopId, List<String> names) => _guard(
    () =>
        _troop(troopId).collection('roster').doc('names').set({'names': names}),
  );

  @override
  Future<void> removeMember(String troopId, String uid) =>
      _guard(() => _troop(troopId).collection('members').doc(uid).delete());

  // -------------------------------------------------------------------- Data

  CollectionReference<Map<String, dynamic>> _data(String troopId) =>
      _troop(troopId).collection('data');

  /// The value whose header is [header], or null if its parts aren't all
  /// there yet, as happens for a moment while another leader saves.
  Future<String?> _read(DocumentSnapshot<Map<String, dynamic>> header) async {
    final version = header.data()?['version'];
    final count = header.data()?['parts'] as int? ?? 0;
    final parts = await header.reference
        .collection('parts')
        .where('version', isEqualTo: version)
        .get();
    if (parts.docs.length != count) return null;
    final ordered = [...parts.docs]
      ..sort((a, b) => int.parse(a.id).compareTo(int.parse(b.id)));
    return ordered.map((doc) => doc.data()['text'] as String).join();
  }

  @override
  Future<Map<String, String>> readAll(String troopId) => _guard(() async {
    final headers = await _data(troopId).get();
    final values = <String, String>{};
    for (final header in headers.docs) {
      final text = await _read(header);
      if (text != null) values[Uri.decodeComponent(header.id)] = text;
    }
    return values;
  });

  /// Firestore document ids can't contain "/", so keys are encoded.
  static String _docId(String key) => Uri.encodeComponent(key);

  @override
  Future<void> write(String troopId, String key, String text) =>
      _guard(() => _writeParts(_data(troopId).doc(_docId(key)), text));

  /// Writes [text] under [header] in pieces small enough for Firestore.
  Future<void> _writeParts(
    DocumentReference<Map<String, dynamic>> header,
    String text,
  ) async {
    final version = DateTime.now().microsecondsSinceEpoch;
    final pieces = <String>[
      for (var i = 0; i < text.length; i += partSize)
        text.substring(i, min(i + partSize, text.length)),
    ];
    if (pieces.isEmpty) pieces.add('');
    // Parts first, in batches that stay under Firestore's 10 MB limit,
    // then the header that points to them, so nobody reads half a value.
    for (var start = 0; start < pieces.length; start += 20) {
      final batch = _db.batch();
      for (var i = start; i < min(start + 20, pieces.length); i++) {
        batch.set(header.collection('parts').doc('$i'), {
          'version': version,
          'text': pieces[i],
        });
      }
      await batch.commit();
    }
    final old = await header.get();
    await header.set({
      'version': version,
      'parts': pieces.length,
      'updatedBy': _uid,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    // Remove parts left over from a longer earlier version.
    final oldCount = old.data()?['parts'] as int? ?? 0;
    if (oldCount > pieces.length) {
      final batch = _db.batch();
      for (var i = pieces.length; i < oldCount; i++) {
        batch.delete(header.collection('parts').doc('$i'));
      }
      await batch.commit();
    }
  }

  @override
  Future<void> delete(String troopId, String key) =>
      _guard(() => _deleteParts(_data(troopId).doc(_docId(key))));

  Future<void> _deleteParts(
    DocumentReference<Map<String, dynamic>> header,
  ) async {
    final parts = await header.collection('parts').get();
    final batch = _db.batch();
    for (final part in parts.docs) {
      batch.delete(part.reference);
    }
    batch.delete(header);
    await batch.commit();
  }

  @override
  Stream<List<StoredValue>> watch(String troopId) {
    late StreamController<List<StoredValue>> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subscription;
    controller = StreamController<List<StoredValue>>(
      onListen: () {
        subscription = _data(troopId).snapshots().listen((snapshot) async {
          final changes = <StoredValue>[];
          for (final change in snapshot.docChanges) {
            final key = Uri.decodeComponent(change.doc.id);
            if (change.type == DocumentChangeType.removed) {
              changes.add(StoredValue(key, null));
              continue;
            }
            // Our own saves come back too; they match what's here already.
            if (change.doc.metadata.hasPendingWrites) continue;
            final text = await _read(change.doc);
            if (text != null) changes.add(StoredValue(key, text));
          }
          if (changes.isNotEmpty) controller.add(changes);
        }, onError: controller.addError);
      },
      onCancel: () => subscription?.cancel(),
    );
    return controller.stream;
  }

  // ------------------------------------------------------------- AI helper

  CollectionReference<Map<String, dynamic>> _aiJobs(String troopId) =>
      _troop(troopId).collection('aiJobs');

  static DateTime? _time(Object? value) =>
      value is Timestamp ? value.toDate() : null;

  @override
  Future<AiHelperInfo> aiHelper(String troopId) => _guard(() async {
    final troop = await _troop(troopId).get();
    final uid = troop.data()?['aiHelper'] as String?;
    if (uid == null || uid.isEmpty) return const AiHelperInfo();
    final status = await _troop(troopId)
        .collection('aiStatus')
        .doc('helper')
        .get();
    return AiHelperInfo(uid: uid, lastSeen: _time(status.data()?['lastSeen']));
  });

  @override
  Future<void> setAiHelper(String troopId, String? uid) => _guard(
    () => _troop(troopId).update({'aiHelper': uid ?? FieldValue.delete()}),
  );

  @override
  Future<String> addAiJob(
    String troopId, {
    required String kind,
    required String label,
    required String request,
  }) => _guard(() async {
    final ref = await _aiJobs(troopId).add({
      'kind': kind,
      'label': label.length > 300 ? label.substring(0, 300) : label,
      'request': request,
      'askedBy': _uid,
      'askedAt': FieldValue.serverTimestamp(),
      'status': 'waiting',
      'seen': false,
    });
    return ref.id;
  });

  @override
  Stream<List<AiJob>> watchMyAiJobs(String troopId) => _aiJobs(troopId)
      .where('askedBy', isEqualTo: _uid)
      .snapshots()
      .map((snapshot) {
        final jobs = [
          for (final doc in snapshot.docs)
            AiJob(
              id: doc.id,
              kind: doc.data()['kind'] as String? ?? '',
              label: doc.data()['label'] as String? ?? '',
              status: doc.data()['status'] as String? ?? 'waiting',
              answer: doc.data()['answer'] as String? ?? '',
              askedAt: _time(doc.data()['askedAt']),
              answeredAt: _time(doc.data()['answeredAt']),
              seen: doc.data()['seen'] == true,
            ),
        ];
        // Newest first; one just asked has no time yet, so it goes first.
        jobs.sort(
          (a, b) => (b.askedAt ?? DateTime(9999)).compareTo(
            a.askedAt ?? DateTime(9999),
          ),
        );
        return jobs;
      });

  @override
  Future<void> markAiJobSeen(String troopId, String jobId) =>
      _guard(() => _aiJobs(troopId).doc(jobId).update({'seen': true}));

  @override
  Future<void> deleteAiJob(String troopId, String jobId) =>
      _guard(() => _aiJobs(troopId).doc(jobId).delete());
}
