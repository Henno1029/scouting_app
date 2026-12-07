import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// One stretch of time in a leadership position.
class PositionTerm {
  final String title;
  final DateTime start;

  /// Null while still serving.
  final DateTime? end;

  const PositionTerm({required this.title, required this.start, this.end});

  Map<String, dynamic> toJson() => {
    'title': title,
    'start': start.toIso8601String(),
    if (end != null) 'end': end!.toIso8601String(),
  };

  static PositionTerm? fromJson(Map<String, dynamic> json) {
    final start = DateTime.tryParse(json['start']?.toString() ?? '');
    if (start == null) return null;
    return PositionTerm(
      title: json['title']?.toString() ?? '',
      start: start,
      end: DateTime.tryParse(json['end']?.toString() ?? ''),
    );
  }
}

/// Leadership positions held by each scout, stored on this device.
class PositionService {
  static const String _key = 'positions';

  /// Positions of responsibility. Some only count for some ranks, so check the
  /// current requirements before relying on one.
  static const List<String> titles = [
    'Senior Patrol Leader',
    'Assistant Senior Patrol Leader',
    'Patrol Leader',
    'Troop Guide',
    'Order of the Arrow Troop Representative',
    'Den Chief',
    'Scribe',
    'Historian',
    'Quartermaster',
    'Bugler',
    'Junior Assistant Scoutmaster',
    'Chaplain Aide',
    'Instructor',
    'Webmaster',
    'Outdoor Ethics Guide',
    'Librarian',
  ];

  /// Positions follow a scout's member ID, so they survive a rename.
  static String keyFor(Map<String, String> scout) {
    final id = (scout['memberId'] ?? '').trim();
    if (id.isNotEmpty) return 'id:$id';
    final name = (scout['name'] ?? '').toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    return 'name:$name';
  }

  static Future<Map<String, dynamic>> _all() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return {};
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
  }

  static Future<List<PositionTerm>> load(Map<String, String> scout) async {
    final saved = (await _all())[keyFor(scout)];
    if (saved is! List) return [];
    return [
      for (final entry in saved)
        if (entry is Map)
          if (PositionTerm.fromJson(Map<String, dynamic>.from(entry))
              case final term?)
            term,
    ]..sort((a, b) => b.start.compareTo(a.start));
  }

  static Future<void> save(
    Map<String, String> scout,
    List<PositionTerm> terms,
  ) async {
    final all = await _all();
    final prefs = await SharedPreferences.getInstance();
    all[keyFor(scout)] = terms.map((term) => term.toJson()).toList();
    await prefs.setString(_key, jsonEncode(all));
  }

  /// Whole calendar months served across [terms] from [from] through
  /// [until]. Overlapping terms count once, and the odd days left over from
  /// separate terms are added up into further whole months.
  static int monthsServed(
    List<PositionTerm> terms,
    DateTime from,
    DateTime until,
  ) {
    final spans = <(DateTime, DateTime)>[];
    for (final term in terms) {
      final start = term.start.isAfter(from) ? term.start : from;
      final termEnd = term.end ?? until;
      final end = termEnd.isBefore(until) ? termEnd : until;
      if (end.isAfter(start)) spans.add((start, end));
    }
    spans.sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(DateTime, DateTime)>[];
    for (final span in spans) {
      if (merged.isNotEmpty && !span.$1.isAfter(merged.last.$2)) {
        final last = merged.removeLast();
        merged.add((last.$1, span.$2.isAfter(last.$2) ? span.$2 : last.$2));
      } else {
        merged.add(span);
      }
    }
    var months = 0;
    var leftoverDays = 0;
    for (final (start, end) in merged) {
      var whole = (end.year - start.year) * 12 + end.month - start.month;
      if (end.day < start.day) whole--;
      months += whole;
      final afterWhole = DateTime(start.year, start.month + whole, start.day);
      leftoverDays += end.difference(afterWhole).inDays;
    }
    return months + leftoverDays ~/ 30;
  }
}
