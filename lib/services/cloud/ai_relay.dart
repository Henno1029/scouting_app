import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'cloud_session.dart';
import 'troop_cloud.dart';

/// Why the troop computer couldn't answer.
enum AiTrouble {
  /// It answered.
  none,

  /// Not signed in to a troop, or no Admin has set up a computer yet.
  noHelper,

  /// The computer is off or asleep.
  helperOff,

  /// It's taking a while; the answer will come as a notification.
  tooSlow,

  /// The computer tried and its AI gave an error.
  failed,
}

/// Runs AI requests on the troop's own computer for devices that can't run
/// the AI themselves, like phones.
///
/// The request goes in the troop's own Firebase (troops/{id}/aiJobs), the
/// AI helper on the troop computer (tool/ai_helper/) runs it on that
/// computer's local Ollama, and writes the answer back. Nothing goes to any
/// other service. firestore.rules lets each person see only their own
/// requests, and only the helper an Admin chose answer them.
class AiRelay {
  AiRelay._();

  /// The troop's cloud; tests can set one.
  @visibleForTesting
  static TroopCloud? cloudForTests;

  /// The troop; tests can set one.
  @visibleForTesting
  static String? troopForTests;

  static TroopCloud? get _cloud => cloudForTests ?? CloudSession.instance.cloud;
  static String? get _troopId =>
      troopForTests ?? CloudSession.instance.state.value.troop?.id;

  /// The troop's cloud and id, when signed in to a troop.
  static TroopCloud? get cloud => _cloud;
  static String? get troopId => _troopId;

  /// Signed in to a troop, so requests can go to its computer.
  static bool get available => _cloud != null && _troopId != null;

  /// Whether the troop has a computer set up, and if it's on now.
  static Future<AiHelperInfo> helper() async {
    if (!available) return const AiHelperInfo();
    try {
      return await _cloud!.aiHelper(_troopId!);
    } catch (_) {
      return const AiHelperInfo();
    }
  }

  /// The request for Ollama's /api/generate, as the helper expects it.
  static String _request(Map<String, dynamic> body) =>
      jsonEncode({'path': '/api/generate', 'body': body});

  /// Sends [body] (an Ollama /api/generate request) to the troop computer
  /// and waits up to [wait] for the answer's text.
  ///
  /// If the computer is off, nothing is sent. If it takes longer than
  /// [wait], a question ([kind] `ask`) stays waiting and its answer comes
  /// as a notification; other kinds are taken back, since the screen that
  /// wanted them will have moved on.
  static Future<({String? text, AiTrouble trouble})> run({
    required String kind,
    required String label,
    required Map<String, dynamic> body,
    Duration wait = const Duration(minutes: 3),
  }) async {
    if (!available) return (text: null, trouble: AiTrouble.noHelper);
    final info = await helper();
    if (info.uid == null) return (text: null, trouble: AiTrouble.noHelper);
    if (!info.onlineAt(DateTime.now())) {
      return (text: null, trouble: AiTrouble.helperOff);
    }
    final cloud = _cloud!;
    final troopId = _troopId!;
    final String id;
    try {
      id = await cloud.addAiJob(
        troopId,
        kind: kind,
        label: label,
        request: _request(body),
      );
    } catch (_) {
      return (text: null, trouble: AiTrouble.failed);
    }
    AiNotifications.instance.answeredHere.add(id);
    try {
      final job = await cloud
          .watchMyAiJobs(troopId)
          .map((jobs) {
            for (final job in jobs) {
              if (job.id == id) return job;
            }
            return null;
          })
          .firstWhere((job) => job != null && job.finished)
          .timeout(wait);
      // Answered while they watched, so no notification is needed.
      unawaited(cloud.markAiJobSeen(troopId, id).catchError((_) {}));
      return job!.status == 'done'
          ? (text: job.answer, trouble: AiTrouble.none)
          : (text: null, trouble: AiTrouble.failed);
    } on TimeoutException {
      AiNotifications.instance.answeredHere.remove(id);
      if (kind != 'ask') {
        unawaited(cloud.deleteAiJob(troopId, id).catchError((_) {}));
      }
      return (text: null, trouble: AiTrouble.tooSlow);
    } catch (_) {
      return (text: null, trouble: AiTrouble.failed);
    }
  }

  /// Leaves a question for when the troop computer comes back on. Its
  /// answer arrives as a notification.
  static Future<bool> queue({
    required String kind,
    required String label,
    required Map<String, dynamic> body,
  }) async {
    if (!available) return false;
    try {
      await _cloud!.addAiJob(
        _troopId!,
        kind: kind,
        label: label,
        request: _request(body),
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// The notification center: answers from the troop computer to questions
/// asked from this account, on any of its devices.
class AiNotifications {
  AiNotifications._();

  static final AiNotifications instance = AiNotifications._();

  /// This account's questions, newest first.
  final ValueNotifier<List<AiJob>> jobs = ValueNotifier(const []);

  /// Answers that arrived while the app was open, for a pop-up message.
  final StreamController<AiJob> arrived = StreamController.broadcast();

  /// Requests being answered on screen right now, which don't need a
  /// notification.
  final Set<String> answeredHere = {};

  StreamSubscription<List<AiJob>>? _subscription;
  String? _watching;
  final Set<String> _announced = {};

  /// Only questions; sorting requests answer on the screen that asked.
  static List<AiJob> _questions(List<AiJob> jobs) => [
    for (final job in jobs)
      if (job.kind == 'ask') job,
  ];

  /// How many answers haven't been looked at yet.
  int get unread => jobs.value
      .where(
        (job) => job.finished && !job.seen && !answeredHere.contains(job.id),
      )
      .length;

  /// Follows the signed-in account's questions. Call whenever the sign-in
  /// or troop changes.
  void follow(TroopCloud? cloud, String? troopId) {
    if (troopId == _watching) return;
    _subscription?.cancel();
    _subscription = null;
    _watching = troopId;
    _announced.clear();
    jobs.value = const [];
    if (cloud == null || troopId == null) return;
    var first = true;
    _subscription = cloud.watchMyAiJobs(troopId).listen((all) {
      final questions = _questions(all);
      for (final job in questions) {
        if (!job.finished || job.seen) continue;
        if (answeredHere.contains(job.id)) continue;
        // Ones already answered when the app opened just show in the
        // list; new ones also pop up.
        if (_announced.add(job.id) && !first) arrived.add(job);
      }
      first = false;
      jobs.value = questions;
    }, onError: (_) {});
  }

  /// Marks every finished answer as seen.
  Future<void> markAllSeen(TroopCloud cloud, String troopId) async {
    for (final job in jobs.value) {
      if (job.finished && !job.seen) {
        try {
          await cloud.markAiJobSeen(troopId, job.id);
        } catch (_) {}
      }
    }
  }
}
