import 'dart:convert';

import '../models/event_group.dart';

/// Writes events as an .ics calendar file, which Google Calendar, Outlook and
/// Apple Calendar can import. Each event is all-day, and a multi-day campout
/// is one event spanning its days.
class IcsService {
  static String _two(int value) => value.toString().padLeft(2, '0');

  static String _date(DateTime date) =>
      '${date.year}${_two(date.month)}${_two(date.day)}';

  static String _stamp(DateTime now) {
    final utc = now.toUtc();
    return '${_date(utc)}T${_two(utc.hour)}${_two(utc.minute)}${_two(utc.second)}Z';
  }

  /// Escapes text the way the calendar format requires.
  static String escape(String text) => text
      .replaceAll('\\', '\\\\')
      .replaceAll(';', '\\;')
      .replaceAll(',', '\\,')
      .replaceAll(RegExp(r'\r\n|\r|\n'), '\\n');

  /// Splits lines longer than 75 bytes, as the format requires, without
  /// breaking a character in half.
  static String fold(String line) {
    final out = StringBuffer();
    var width = 0;
    for (final rune in line.runes) {
      final char = String.fromCharCode(rune);
      final size = utf8.encode(char).length;
      if (width + size > 75) {
        out.write('\r\n ');
        width = 1;
      }
      out.write(char);
      width += size;
    }
    return out.toString();
  }

  static String build(List<EventGroup> groups, {DateTime? now}) {
    final stamp = _stamp(now ?? DateTime.now());
    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//Troop Manager//Scouting App//EN',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
    ];
    for (final group in groups) {
      final event = group.first;
      final end = DateTime(group.end.year, group.end.month, group.end.day + 1);
      final details = [
        if (event.type.isNotEmpty) event.type,
        if (event.description.isNotEmpty) event.description,
      ].join('\n');
      lines.addAll([
        'BEGIN:VEVENT',
        'UID:${base64Url.encode(utf8.encode(group.id)).replaceAll('=', '')}@troop-manager',
        'DTSTAMP:$stamp',
        'DTSTART;VALUE=DATE:${_date(group.start)}',
        'DTEND;VALUE=DATE:${_date(end)}',
        'SUMMARY:${escape(event.title)}',
        if (event.location.isNotEmpty) 'LOCATION:${escape(event.location)}',
        if (details.isNotEmpty) 'DESCRIPTION:${escape(details)}',
        'END:VEVENT',
      ]);
    }
    lines.add('END:VCALENDAR');
    return '${lines.map(fold).join('\r\n')}\r\n';
  }
}
