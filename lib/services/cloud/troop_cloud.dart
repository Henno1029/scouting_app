import '../permission_service.dart';

/// A signed-in account.
class CloudUser {
  final String uid;
  final String email;
  final String name;

  const CloudUser({required this.uid, this.email = '', this.name = ''});
}

/// The troop an account belongs to, and its role there.
class TroopInfo {
  final String id;
  final String name;
  final String joinCode;
  final PermissionLevel role;

  const TroopInfo({
    required this.id,
    required this.name,
    required this.joinCode,
    required this.role,
  });
}

class TroopMember {
  final String uid;
  final String name;
  final String email;
  final PermissionLevel role;

  /// Their job in the troop, such as Scoutmaster or Committee Chair.
  final String position;

  const TroopMember({
    required this.uid,
    this.name = '',
    this.email = '',
    required this.role,
    this.position = '',
  });
}

/// Adult positions a troop member might hold. Admins can also type others.
const List<String> adultPositions = [
  'Scoutmaster',
  'Assistant Scoutmaster',
  'Committee Chair',
  'Committee Member',
  'Advancement Chair',
  'Treasurer',
  'Secretary',
  'Chartered Organization Representative',
  'Merit Badge Counselor',
  'Parent',
];

/// One saved value as the troop's copy holds it. [text] is null when it was
/// deleted.
class StoredValue {
  final String key;
  final String? text;

  const StoredValue(this.key, this.text);
}

/// A request for the AI on the troop's computer, and its answer once there
/// is one. Kinds: `ask` (Ask Your Troop), `types` (sorting event types) and
/// `section` (sorting a meeting plan row).
class AiJob {
  final String id;
  final String kind;

  /// What was asked, in words: the question, for Ask Your Troop.
  final String label;

  /// `waiting`, `working`, `done` or `failed`.
  final String status;
  final String answer;
  final DateTime? askedAt;
  final DateTime? answeredAt;

  /// The asker has seen the answer.
  final bool seen;

  const AiJob({
    required this.id,
    required this.kind,
    this.label = '',
    this.status = 'waiting',
    this.answer = '',
    this.askedAt,
    this.answeredAt,
    this.seen = false,
  });

  bool get finished => status == 'done' || status == 'failed';
}

/// The AI helper on the troop's computer: which member account it is, and
/// when it last checked in.
class AiHelperInfo {
  final String? uid;
  final DateTime? lastSeen;

  const AiHelperInfo({this.uid, this.lastSeen});

  /// It checks in every 30 seconds, so a few minutes without one means the
  /// computer is off or asleep.
  bool onlineAt(DateTime now) =>
      uid != null &&
      lastSeen != null &&
      now.difference(lastSeen!).abs() < const Duration(minutes: 2);
}

/// A problem a person can act on, such as a wrong password or join code.
class CloudException implements Exception {
  final String message;

  const CloudException(this.message);

  @override
  String toString() => message;
}

/// Accounts and the troop's shared copy of the app's data. The app talks to
/// Firebase through this, so the rest of the code, and its tests, don't
/// depend on Firebase directly.
abstract class TroopCloud {
  CloudUser? get currentUser;
  Stream<CloudUser?> authChanges();

  Future<CloudUser> signIn(String email, String password);
  Future<CloudUser> signInWithGoogle();
  Future<CloudUser> createAccount(String email, String password, String name);
  Future<void> sendPasswordReset(String email);
  Future<void> signOut();

  /// The troop this account belongs to, if any.
  Future<TroopInfo?> myTroop();
  Future<TroopInfo> createTroop(String name);
  Future<TroopInfo> joinTroop(String joinCode);
  Future<void> leaveTroop(String troopId);

  /// This account's role in [troopId] as it changes, or null once removed.
  Stream<PermissionLevel?> watchRole(String troopId);

  Future<List<TroopMember>> members(String troopId);
  Future<void> setRole(String troopId, String uid, PermissionLevel role);
  Future<void> setPosition(String troopId, String uid, String position);
  Future<void> removeMember(String troopId, String uid);

  Future<Map<String, String>> readAll(String troopId);
  Future<void> write(String troopId, String key, String text);
  Future<void> delete(String troopId, String key);

  /// Values other leaders change, as they change.
  Stream<List<StoredValue>> watch(String troopId);

  /// The troop computer's AI helper, if an Admin has chosen one.
  Future<AiHelperInfo> aiHelper(String troopId);

  /// Admins choose which member account is the AI helper; null for none.
  Future<void> setAiHelper(String troopId, String? uid);

  /// Leaves a request for the AI helper. [request] is the request for the
  /// AI, as JSON. Returns its id.
  Future<String> addAiJob(
    String troopId, {
    required String kind,
    required String label,
    required String request,
  });

  /// This account's requests and their answers, as they change.
  Stream<List<AiJob>> watchMyAiJobs(String troopId);

  Future<void> markAiJobSeen(String troopId, String jobId);
  Future<void> deleteAiJob(String troopId, String jobId);
}
