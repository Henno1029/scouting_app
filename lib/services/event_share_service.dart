import 'package:csv/csv.dart';

import '../models/event_group.dart';

/// Text for sharing an event: the attendance file and parent emails.
class EventShareService {
  static String _plain(DateTime date) =>
      '${date.month}/${date.day}/${date.year}';

  /// Attendance as a spreadsheet file, one row per scout, for entering in
  /// Scoutbook or keeping a record. [scouts] are the roster entries of those
  /// who came.
  static String attendanceCsv(
    EventGroup group,
    List<Map<String, String>> scouts, {
    String hours = '',
  }) {
    final event = group.first;
    final type = event.type.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    final camping = type == 'campout' || type == 'camping';
    final nights = DateTime.utc(group.end.year, group.end.month, group.end.day)
        .difference(
          DateTime.utc(group.start.year, group.start.month, group.start.day),
        )
        .inDays;
    final rows = <List<String>>[
      [
        'BSA Member ID',
        'First Name',
        'Last Name',
        'Event',
        'Start Date',
        'End Date',
        'Type',
        'Location',
        'Nights',
        'Service Hours',
      ],
      for (final scout in scouts)
        () {
          final parts = (scout['name'] ?? '').trim().split(RegExp(r'\s+'));
          return [
            scout['memberId'] ?? '',
            parts.first,
            parts.length > 1 ? parts.last : '',
            event.title,
            _plain(group.start),
            _plain(group.end),
            event.type,
            event.location,
            camping ? '$nights' : '',
            hours.trim(),
          ];
        }(),
    ];
    return Csv().encode(rows);
  }

  static String emailSubject(EventGroup group) =>
      '${group.first.title}: ${group.dateLabel}';

  static String emailBody(EventGroup group, {String troopName = ''}) {
    final event = group.first;
    return [
      'Hello scout families,',
      '',
      'A reminder about ${event.title} on ${group.dateLabel}.',
      if (event.location.isNotEmpty) 'Where: ${event.location}',
      if (event.type.isNotEmpty) 'Type: ${event.type}',
      if (event.description.isNotEmpty) ...['', event.description],
      '',
      'Please reply if your scout can\'t make it.',
      '',
      'Thank you,',
      troopName.isEmpty ? 'Troop leaders' : troopName,
    ].join('\n');
  }

  /// Parent emails for [scouts], without repeats, and how many scouts had none.
  static ({List<String> emails, int missing}) parentEmails(
    List<Map<String, String>> scouts,
  ) {
    final emails = <String>[];
    var missing = 0;
    for (final scout in scouts) {
      final found = (scout['parentEmail'] ?? '')
          .split(RegExp(r'[;,\s]+'))
          .where((email) => email.contains('@'))
          .toList();
      if (found.isEmpty) missing++;
      for (final email in found) {
        if (!emails.contains(email)) emails.add(email);
      }
    }
    return (emails: emails, missing: missing);
  }

  /// A mailto link with parents in BCC, so families don't see each other's
  /// addresses.
  static Uri mailto(List<String> bcc, String subject, String body) {
    String encode(String text) => Uri.encodeComponent(text);
    return Uri.parse(
      'mailto:?bcc=${bcc.map(encode).join(',')}'
      '&subject=${encode(subject)}&body=${encode(body)}',
    );
  }
}
