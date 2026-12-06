import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/event.dart';
import '../models/event_group.dart';
import '../theme/app_theme.dart';
import '../utils/app_dates.dart';
import 'advancement_service.dart';
import 'branding_service.dart';
import 'event_service.dart';
import 'scout_service.dart';

/// Something a scout earned last month, for the recognition section.
class Recognition {
  final String scout;
  final String title;
  final bool isRank;

  const Recognition(this.scout, this.title, {this.isRank = false});
}

/// Everything in one month's troop email.
class Newsletter {
  final DateTime month;
  final String troopName;
  final String website;
  final String note;
  final List<EventGroup> events;
  final List<EventGroup> nextMonthEvents;
  final List<Recognition> recognitions;

  /// "Alex (turns 13)", in date order.
  final List<({String name, int day, int? turning})> birthdays;

  const Newsletter({
    required this.month,
    required this.troopName,
    this.website = '',
    this.note = '',
    this.events = const [],
    this.nextMonthEvents = const [],
    this.recognitions = const [],
    this.birthdays = const [],
  });

  static const List<String> monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  String get monthName => '${monthNames[month.month - 1]} ${month.year}';

  String get previousMonthName {
    final previous = DateTime(month.year, month.month - 1);
    return monthNames[previous.month - 1];
  }

  String get subject => '$troopName: $monthName Newsletter';

  List<EventGroup> get campouts =>
      events.where(NewsletterService.isCampout).toList();
}

/// Builds the monthly troop email from the calendar and advancement records.
/// Everything stays on this device; the email is copied or saved for the
/// leader to send.
class NewsletterService {
  static const String _notesKey = 'newsletter_notes';

  /// The event's location, unless it only repeats the title, as planning
  /// grid campouts often do.
  static String _place(Event event) =>
      event.location.trim().toLowerCase() == event.title.trim().toLowerCase()
          ? ''
          : event.location.trim();

  static bool isCampout(EventGroup group) {
    final type = group.first.type.toLowerCase().replaceAll(' ', '');
    return type == 'campout' || type == 'camping';
  }

  static String _monthKey(DateTime month) =>
      '${month.year}-${month.month.toString().padLeft(2, '0')}';

  static Future<String> loadNote(DateTime month) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_notesKey);
    if (raw == null || raw.isEmpty) return '';
    final decoded = jsonDecode(raw);
    return decoded is Map ? decoded[_monthKey(month)]?.toString() ?? '' : '';
  }

  static Future<void> saveNote(DateTime month, String note) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_notesKey);
    final notes = raw == null || raw.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    if (note.trim().isEmpty) {
      notes.remove(_monthKey(month));
    } else {
      notes[_monthKey(month)] = note;
    }
    await prefs.setString(_notesKey, jsonEncode(notes));
  }

  static bool _overlaps(EventGroup group, DateTime month) {
    final start = DateTime(month.year, month.month);
    final end = DateTime(month.year, month.month + 1);
    return group.start.isBefore(end) && !group.end.isBefore(start);
  }

  /// Gathers [month]'s newsletter. [recognize] and [birthdays] say whether
  /// to name scouts for advancement and birthdays.
  static Future<Newsletter> build(
    DateTime month, {
    bool recognize = true,
    bool birthdays = true,
  }) async {
    final first = DateTime(month.year, month.month);
    final groups = EventGroup.combine(await EventService.load()).where((group) {
      final type = group.first.type.toLowerCase().replaceAll(' ', '');
      return type != 'holiday';
    }).toList();
    final scouts = await ScoutService.load();

    final recognitions = <Recognition>[];
    if (recognize) {
      final index = await AdvancementIndex.load();
      final previous = DateTime(first.year, first.month - 1);
      for (final scout in scouts) {
        final name = scout['name'] ?? '';
        if (name.isEmpty) continue;
        for (final entry in index.advancements(
          name,
          memberId: scout['memberId'] ?? '',
        )) {
          final date = AppDates.parse(entry.date);
          if (date == null ||
              date.year != previous.year ||
              date.month != previous.month) {
            continue;
          }
          final rank = entry.isRank
              ? AdvancementService.rankFromTitle(entry.title)
              : null;
          if (rank != null) {
            recognitions.add(Recognition(name, rank, isRank: true));
          } else if (entry.isMeritBadge || entry.isAward) {
            recognitions.add(Recognition(name, entry.displayTitle));
          }
        }
      }
      recognitions.sort((a, b) {
        if (a.isRank != b.isRank) return a.isRank ? -1 : 1;
        final byScout = a.scout.compareTo(b.scout);
        return byScout != 0 ? byScout : a.title.compareTo(b.title);
      });
    }

    final birthdayList = <({String name, int day, int? turning})>[];
    if (birthdays) {
      for (final scout in scouts) {
        final born = AppDates.parse(scout['birthday'] ?? '');
        if (born == null || born.month != first.month) continue;
        final firstName = (scout['name'] ?? '')
            .trim()
            .split(RegExp(r'\s+'))
            .first;
        final turning = first.year - born.year;
        birthdayList.add((
          name: firstName,
          day: born.day,
          turning: turning > 0 && turning < 30 ? turning : null,
        ));
      }
      birthdayList.sort((a, b) => a.day.compareTo(b.day));
    }

    final next = DateTime(first.year, first.month + 1);
    return Newsletter(
      month: first,
      troopName: (await BrandingService.loadTroopName() ?? '').trim().isEmpty
          ? 'Our Troop'
          : (await BrandingService.loadTroopName())!.trim(),
      website: await BrandingService.loadTroopWebsite() ?? '',
      note: await loadNote(first),
      events: groups.where((g) => _overlaps(g, first)).toList(),
      nextMonthEvents: groups.where((g) => _overlaps(g, next)).take(4).toList(),
      recognitions: recognitions,
      birthdays: birthdayList,
    );
  }

  // ----------------------------------------------------------------- Text

  static const List<String> _days = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static String dateText(EventGroup group) {
    final start = group.start;
    final day = '${_days[start.weekday - 1]} ${start.month}/${start.day}';
    if (!group.isMultiDay) return day;
    final end = group.end;
    return '$day to ${_days[end.weekday - 1]} ${end.month}/${end.day}';
  }

  /// "Alex: Tenderfoot, Swimming"
  static Map<String, List<String>> _byScout(Iterable<Recognition> items) {
    final grouped = <String, List<String>>{};
    for (final item in items) {
      grouped.putIfAbsent(item.scout, () => []).add(item.title);
    }
    return grouped;
  }

  static String plainText(Newsletter letter) {
    final lines = <String>[
      '${letter.troopName.toUpperCase()}: ${letter.monthName.toUpperCase()}',
      '',
      if (letter.note.trim().isNotEmpty) ...[letter.note.trim(), ''],
      'THIS MONTH',
      if (letter.events.isEmpty) 'Nothing on the calendar yet.',
      for (final group in letter.events)
        '- ${dateText(group)}: ${group.first.title}'
            '${_place(group.first).isEmpty ? '' : ' (${_place(group.first)})'}',
      if (letter.campouts.isNotEmpty) ...[
        '',
        'CAMPOUTS',
        for (final group in letter.campouts)
          '- ${group.first.title}, ${group.dateLabel}'
              '${_place(group.first).isEmpty ? '' : ' at ${_place(group.first)}'}',
      ],
      if (letter.recognitions.isNotEmpty) ...[
        '',
        'CONGRATULATIONS (${letter.previousMonthName.toUpperCase()})',
        for (final entry in _byScout(letter.recognitions).entries)
          '- ${entry.key}: ${entry.value.join(', ')}',
      ],
      if (letter.birthdays.isNotEmpty) ...[
        '',
        'HAPPY BIRTHDAY',
        for (final b in letter.birthdays)
          '- ${b.name}, ${letter.month.month}/${b.day}'
              '${b.turning == null ? '' : ' (turning ${b.turning})'}',
      ],
      if (letter.nextMonthEvents.isNotEmpty) ...[
        '',
        'COMING UP NEXT MONTH',
        for (final group in letter.nextMonthEvents)
          '- ${dateText(group)}: ${group.first.title}',
      ],
      '',
      'Yours in Scouting,',
      letter.troopName,
      if (letter.website.isNotEmpty) letter.website,
    ];
    return lines.join('\n');
  }

  // ----------------------------------------------------------------- HTML

  /// Escapes the characters HTML gives meaning to, leaving slashes in web
  /// addresses alone.
  static String _escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');

  static String _color(int value) =>
      '#${(value & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  static final String _blue = _color(AppTheme.scoutingBlue.toARGB32());
  static final String _darkBlue = _color(AppTheme.scoutingDarkBlue.toARGB32());
  static final String _red = _color(AppTheme.scoutingRed.toARGB32());
  static final String _tan = _color(AppTheme.scoutingLightTan.toARGB32());
  static final String _gray = _color(AppTheme.scoutingWarmGray.toARGB32());

  static String _typeColor(String type) =>
      _color(AppTheme.eventTypeColor(type).toARGB32());

  static String _section(String title, String body) =>
      '''
<tr><td style="padding:24px 32px 0 32px;">
  <h2 style="margin:0 0 12px 0;font-family:Arial,Helvetica,sans-serif;font-size:18px;color:$_darkBlue;border-bottom:2px solid $_red;padding-bottom:6px;">${_escape(title)}</h2>
  $body
</td></tr>''';

  /// A formatted email. Built from tables with styles written on each tag,
  /// because Gmail and Outlook ignore most other ways of styling email.
  static String html(Newsletter letter) {
    final events = letter.events.isEmpty
        ? '<p style="margin:0;font-family:Arial,Helvetica,sans-serif;font-size:14px;color:$_gray;">Nothing on the calendar yet.</p>'
        : '''
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border-collapse:collapse;">
${letter.events.map((group) {
            final event = group.first;
            final details = [if (_place(event).isNotEmpty) _escape(_place(event)), if (event.description.isNotEmpty) _escape(event.description).replaceAll('\n', '<br>')].join('<br>');
            return '''
  <tr>
    <td valign="top" width="118" style="padding:8px 10px 8px 0;font-family:Arial,Helvetica,sans-serif;font-size:14px;font-weight:bold;color:$_darkBlue;border-bottom:1px solid #e3e0da;">${_escape(dateText(group)).replaceAll(' to ', '<br>to ')}</td>
    <td valign="top" style="padding:8px 0;font-family:Arial,Helvetica,sans-serif;font-size:14px;color:#232528;border-bottom:1px solid #e3e0da;">
      <strong>${_escape(event.title)}</strong>
      ${event.type.isEmpty ? '' : '<span style="display:inline-block;margin-left:6px;padding:1px 8px;border-radius:10px;font-size:11px;background:${_typeColor(event.type)};color:$_darkBlue;">${_escape(event.type)}</span>'}
      ${details.isEmpty ? '' : '<div style="margin-top:3px;font-size:13px;color:$_gray;">$details</div>'}
    </td>
  </tr>''';
          }).join('\n')}
</table>''';

    final campouts = letter.campouts.isEmpty
        ? ''
        : _section(
            'Campouts',
            letter.campouts
                .map(
                  (group) =>
                      '''
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border-collapse:collapse;margin-bottom:10px;">
  <tr><td style="padding:12px 14px;background:#d9ead3;border-left:4px solid #3a7d2c;font-family:Arial,Helvetica,sans-serif;font-size:14px;color:#232528;">
    <strong style="font-size:15px;">${_escape(group.first.title)}</strong><br>
    ${_escape(group.dateLabel)}${_place(group.first).isEmpty ? '' : ' &middot; ${_escape(_place(group.first))}'}
    ${group.first.description.isEmpty ? '' : '<div style="margin-top:4px;font-size:13px;color:$_gray;">${_escape(group.first.description).replaceAll('\n', '<br>')}</div>'}
  </td></tr>
</table>''',
                )
                .join('\n'),
          );

    final recognitions = letter.recognitions.isEmpty
        ? ''
        : _section('Congratulations', '''
<p style="margin:0 0 8px 0;font-family:Arial,Helvetica,sans-serif;font-size:14px;color:#232528;">Earned in ${_escape(letter.previousMonthName)}:</p>
<ul style="margin:0;padding-left:20px;font-family:Arial,Helvetica,sans-serif;font-size:14px;color:#232528;line-height:1.6;">
${_byScout(letter.recognitions).entries.map((e) => '  <li><strong>${_escape(e.key)}</strong>: ${e.value.map(_escape).join(', ')}</li>').join('\n')}
</ul>''');

    final birthdays = letter.birthdays.isEmpty
        ? ''
        : _section('Happy Birthday', '''
<p style="margin:0;font-family:Arial,Helvetica,sans-serif;font-size:14px;color:#232528;line-height:1.6;">
${letter.birthdays.map((b) => '${_escape(b.name)} (${letter.month.month}/${b.day}${b.turning == null ? '' : ', turning ${b.turning}'})').join(' &middot; ')}
</p>''');

    final next = letter.nextMonthEvents.isEmpty
        ? ''
        : _section('Coming Up Next Month', '''
<ul style="margin:0;padding-left:20px;font-family:Arial,Helvetica,sans-serif;font-size:14px;color:#232528;line-height:1.6;">
${letter.nextMonthEvents.map((g) => '  <li><strong>${_escape(dateText(g))}</strong>: ${_escape(g.first.title)}</li>').join('\n')}
</ul>''');

    final note = letter.note.trim().isEmpty
        ? ''
        : '''
<tr><td style="padding:24px 32px 0 32px;font-family:Arial,Helvetica,sans-serif;font-size:15px;line-height:1.6;color:#232528;">
  ${_escape(letter.note.trim()).replaceAll('\n', '<br>')}
</td></tr>''';

    final website = letter.website.isEmpty
        ? ''
        : '<br><a href="${_escape(letter.website)}" style="color:$_blue;">${_escape(letter.website)}</a>';

    return '''<!DOCTYPE html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${_escape(letter.subject)}</title></head>
<body style="margin:0;padding:0;background:$_tan;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:$_tan;">
<tr><td align="center" style="padding:24px 12px;">
<table role="presentation" width="600" cellpadding="0" cellspacing="0" style="max-width:600px;width:100%;background:#ffffff;border-collapse:collapse;">
  <tr><td style="background:$_darkBlue;padding:28px 32px;">
    <div style="font-family:Arial,Helvetica,sans-serif;font-size:13px;letter-spacing:2px;text-transform:uppercase;color:#9ab3d5;">${_escape(letter.troopName)}</div>
    <div style="font-family:Arial,Helvetica,sans-serif;font-size:28px;font-weight:bold;color:#ffffff;margin-top:4px;">${_escape(letter.monthName)}</div>
  </td></tr>
  <tr><td style="height:5px;background:$_red;line-height:5px;font-size:0;">&nbsp;</td></tr>
  $note
  ${_section('This Month', events)}
  $campouts
  $recognitions
  $birthdays
  $next
  <tr><td style="padding:28px 32px;font-family:Arial,Helvetica,sans-serif;font-size:14px;color:#232528;">
    Yours in Scouting,<br><strong>${_escape(letter.troopName)}</strong>$website
  </td></tr>
</table>
</td></tr>
</table>
</body></html>''';
  }
}
