import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/event_group.dart';

/// Where a health form stands.
enum FormStatus {
  missing('Missing'),
  expired('Expired'),
  expiring('Expires soon'),
  ok('OK');

  const FormStatus(this.label);
  final String label;

  bool get needsAttention => this != ok;
}

/// The dates on a Scout's Annual Health and Medical Record: Parts A and B
/// (filled in by parents, needed for everything) and Part C (the physical
/// exam, needed for events over 72 hours).
class HealthForms {
  const HealthForms({this.partsAB, this.partC});

  final DateTime? partsAB;
  final DateTime? partC;

  Map<String, dynamic> toJson() => {
    if (partsAB != null) 'ab': _day(partsAB!),
    if (partC != null) 'c': _day(partC!),
  };

  factory HealthForms.fromJson(Object? json) {
    if (json is! Map) return const HealthForms();
    return HealthForms(
      partsAB: DateTime.tryParse('${json['ab']}'),
      partC: DateTime.tryParse('${json['c']}'),
    );
  }

  static String _day(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

/// A Scout whose forms won't be good for an event.
typedef FormProblem = ({String scout, String part, FormStatus status});

/// Health form dates for each Scout, shared with the troop. The forms
/// themselves stay on paper with the leaders; only the dates are kept.
class HealthFormService {
  HealthFormService._();

  static const String key = 'health_forms';

  /// Warn this long before a form runs out.
  static const Duration warning = Duration(days: 30);

  /// Events longer than this need Part C.
  static const Duration partCAfter = Duration(hours: 72);

  /// When a form dated [date] stops being good: a year later.
  static DateTime expiresOn(DateTime date) {
    final next = DateTime(date.year + 1, date.month, date.day);
    // Feb 29 becomes Mar 1 in a normal year; use Feb 28.
    return next.month != date.month
        ? DateTime(date.year + 1, date.month + 1, 0)
        : next;
  }

  static FormStatus status(DateTime? date, DateTime on) {
    if (date == null) return FormStatus.missing;
    final day = DateTime(on.year, on.month, on.day);
    final ends = expiresOn(date);
    if (!ends.isAfter(day)) return FormStatus.expired;
    if (ends.difference(day) <= warning) return FormStatus.expiring;
    return FormStatus.ok;
  }

  static Future<Map<String, HealthForms>> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          '${entry.key}': HealthForms.fromJson(entry.value),
      };
    } on FormatException {
      return {};
    }
  }

  static Future<void> save(Map<String, HealthForms> forms) async {
    await (await SharedPreferences.getInstance()).setString(
      key,
      jsonEncode({
        for (final entry in forms.entries)
          if (entry.value.partsAB != null || entry.value.partC != null)
            entry.key: entry.value.toJson(),
      }),
    );
  }

  /// Whether [group] runs over 72 hours, so Part C is needed. Events are
  /// counted from the morning of the first day to the evening of the last.
  static bool needsPartC(EventGroup group) =>
      DateTime(group.end.year, group.end.month, group.end.day, 18).difference(
        DateTime(group.start.year, group.start.month, group.start.day, 8),
      ) >
      partCAfter;

  /// Scouts going to [group] whose forms are missing or won't be good on
  /// the last day.
  static List<FormProblem> problemsFor(
    EventGroup group,
    Iterable<String> scouts,
    Map<String, HealthForms> forms,
  ) {
    final partC = needsPartC(group);
    return [
      for (final scout in scouts) ...[
        if (status(forms[scout]?.partsAB, group.end) case final ab
            when ab == FormStatus.missing || ab == FormStatus.expired)
          (scout: scout, part: 'Parts A and B', status: ab),
        if (partC)
          if (status(forms[scout]?.partC, group.end) case final c
              when c == FormStatus.missing || c == FormStatus.expired)
            (scout: scout, part: 'Part C', status: c),
      ],
    ];
  }

  /// How many Scouts have a form that's expired or expiring today.
  /// Missing forms aren't counted, since not every troop tracks them.
  static ({int expired, int expiring}) counts(
    Iterable<String> scouts,
    Map<String, HealthForms> forms,
    DateTime now,
  ) {
    var expired = 0;
    var expiring = 0;
    for (final scout in scouts) {
      final both = [
        status(forms[scout]?.partsAB, now),
        status(forms[scout]?.partC, now),
      ];
      if (both.contains(FormStatus.expired)) {
        expired++;
      } else if (both.contains(FormStatus.expiring)) {
        expiring++;
      }
    }
    return (expired: expired, expiring: expiring);
  }
}
