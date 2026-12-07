import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/event_group.dart';
import 'attendance_service.dart';
import 'event_service.dart';
import 'scout_service.dart';

/// Points given to a patrol, such as for a uniform inspection.
class PointsEntry {
  const PointsEntry({
    required this.id,
    required this.patrol,
    required this.points,
    required this.reason,
    required this.date,
  });

  final String id;
  final String patrol;
  final int points;
  final String reason;
  final DateTime date;

  Map<String, dynamic> toJson() => {
    'id': id,
    'patrol': patrol,
    'points': points,
    'reason': reason,
    'date': date.toIso8601String(),
  };

  static PointsEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final patrol = json['patrol']?.toString() ?? '';
    final date = DateTime.tryParse('${json['date']}');
    if (patrol.isEmpty || date == null) return null;
    return PointsEntry(
      id: json['id']?.toString() ?? '${date.microsecondsSinceEpoch}',
      patrol: patrol,
      points: int.tryParse('${json['points']}') ?? 0,
      reason: json['reason']?.toString() ?? '',
      date: date,
    );
  }
}

/// The competition: when it started, whether attendance counts, and the
/// points given.
class PatrolPoints {
  const PatrolPoints({
    this.since,
    this.countAttendance = true,
    this.entries = const [],
  });

  /// Only points and attendance from this day on count. Null: everything.
  final DateTime? since;

  /// Each Scout at an event earns their patrol a point.
  final bool countAttendance;
  final List<PointsEntry> entries;

  PatrolPoints copyWith({
    DateTime? Function()? since,
    bool? countAttendance,
    List<PointsEntry>? entries,
  }) => PatrolPoints(
    since: since == null ? this.since : since(),
    countAttendance: countAttendance ?? this.countAttendance,
    entries: entries ?? this.entries,
  );

  Map<String, dynamic> toJson() => {
    if (since != null) 'since': since!.toIso8601String(),
    'countAttendance': countAttendance,
    'entries': [for (final entry in entries) entry.toJson()],
  };

  factory PatrolPoints.fromJson(Object? json) {
    if (json is! Map) return const PatrolPoints();
    return PatrolPoints(
      since: DateTime.tryParse('${json['since']}'),
      countAttendance: json['countAttendance'] != false,
      entries: [
        for (final entry in (json['entries'] as List?) ?? const [])
          ?PointsEntry.fromJson(entry),
      ]..sort((a, b) => b.date.compareTo(a.date)),
    );
  }
}

/// One patrol's place in the competition.
class PatrolStanding {
  const PatrolStanding({
    required this.patrol,
    required this.awarded,
    required this.attendance,
  });

  final String patrol;

  /// Points given by leaders.
  final int awarded;

  /// Points from Scouts being at events.
  final int attendance;

  int get total => awarded + attendance;
}

/// The patrol competition, shared with the troop like the rest of its data.
class PatrolPointsService {
  PatrolPointsService._();

  static const String key = 'patrol_points';

  /// Common reasons, with their usual points.
  static const List<(String, int)> reasons = [
    ('Uniform inspection', 5),
    ('Campsite inspection', 10),
    ('Patrol yell', 3),
    ('Good turn', 5),
    ('Won a game', 5),
    ('Patrol spirit', 2),
  ];

  static Future<PatrolPoints> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return const PatrolPoints();
    try {
      return PatrolPoints.fromJson(jsonDecode(raw));
    } on FormatException {
      return const PatrolPoints();
    }
  }

  static Future<void> save(PatrolPoints points) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(points.toJson()));
  }

  /// The patrols in the competition: every patrol a Scout is in.
  static List<String> patrolsOf(List<Map<String, String>> scouts) {
    final patrols = {
      for (final scout in scouts)
        if ((scout['patrol'] ?? '').trim().isNotEmpty &&
            !RegExp(
              r'^no\s*patrol$',
              caseSensitive: false,
            ).hasMatch(scout['patrol']!.trim()))
          scout['patrol']!.trim(),
    }.toList();
    return patrols..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Every patrol's points, highest first.
  static List<PatrolStanding> standings({
    required PatrolPoints points,
    required List<Map<String, String>> scouts,
    required Map<String, Set<String>> attendance,
    required Map<String, DateTime> eventDays,
  }) {
    final since = points.since;
    bool counts(DateTime day) => since == null || !day.isBefore(since);
    final patrolOf = {
      for (final scout in scouts)
        if ((scout['name'] ?? '').isNotEmpty)
          scout['name']!: (scout['patrol'] ?? '').trim(),
    };
    final patrols = patrolsOf(scouts);
    final awarded = {for (final patrol in patrols) patrol: 0};
    final present = {for (final patrol in patrols) patrol: 0};
    for (final entry in points.entries) {
      if (!counts(entry.date)) continue;
      awarded[entry.patrol] = (awarded[entry.patrol] ?? 0) + entry.points;
    }
    if (points.countAttendance) {
      for (final event in attendance.entries) {
        final day = eventDays[event.key];
        if (day == null || !counts(day)) continue;
        for (final name in event.value) {
          final patrol = patrolOf[name];
          if (patrol != null && present.containsKey(patrol)) {
            present[patrol] = present[patrol]! + 1;
          }
        }
      }
    }
    return [
      for (final patrol in {...patrols, ...awarded.keys})
        PatrolStanding(
          patrol: patrol,
          awarded: awarded[patrol] ?? 0,
          attendance: present[patrol] ?? 0,
        ),
    ]..sort((a, b) {
      final byTotal = b.total.compareTo(a.total);
      return byTotal != 0
          ? byTotal
          : a.patrol.toLowerCase().compareTo(b.patrol.toLowerCase());
    });
  }

  /// The patrol in the lead, or null if nobody has points or there's a tie
  /// for first.
  static String? leaderOf(List<PatrolStanding> standings) {
    if (standings.isEmpty || standings.first.total <= 0) return null;
    if (standings.length > 1 && standings[1].total == standings.first.total) {
      return null;
    }
    return standings.first.patrol;
  }

  /// Everything the standings need, read from storage.
  static Future<List<PatrolStanding>> loadStandings() async {
    final groups = EventGroup.combine(await EventService.load());
    return standings(
      points: await load(),
      scouts: await ScoutService.load(),
      attendance: await AttendanceService.loadAll(),
      eventDays: {
        for (final group in groups)
          if (group.first.date != null) group.id: group.start,
      },
    );
  }
}
