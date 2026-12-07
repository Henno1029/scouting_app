import '../utils/app_dates.dart';
import 'csv_import_service.dart';

/// One troop activity a scout took part in, from the activity report or saved
/// attendance.
class LoggedActivity {
  final DateTime date;
  final String eventKey;
  final bool meeting;
  final bool outdoor;
  final bool overnight;
  final double nights;
  final double serviceHours;

  const LoggedActivity({
    required this.date,
    required this.eventKey,
    this.meeting = false,
    this.outdoor = false,
    this.overnight = false,
    this.nights = 0,
    this.serviceHours = 0,
  });
}

/// Progress toward one requirement from the activity log.
class LoggedCredit {
  final bool met;
  final String detail;

  /// The hours counted, for service hour requirements.
  final double amount;

  const LoggedCredit(this.met, this.detail, {this.amount = 0});
}

/// The activity report, read once and grouped by scout.
class ActivityLog {
  ActivityLog._(this._byScout);

  /// An empty log, for when there's nothing imported.
  static final ActivityLog empty = ActivityLog._(const {});

  final Map<String, List<LoggedActivity>> _byScout;

  static String _normalize(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Lets "Walker, Ethan" match "Ethan Walker" as well.
  static String nameKey(String name) {
    final parts = name.split(',');
    return parts.length == 2
        ? _normalize('${parts[1]} ${parts[0]}')
        : _normalize(name);
  }

  static double _number(String text, String unit) {
    final match = RegExp(
      '(\\d+(?:\\.\\d+)?)\\s*$unit',
      caseSensitive: false,
    ).firstMatch(text);
    return match == null ? 0 : double.parse(match.group(1)!);
  }

  static double _measure(Map<String, dynamic> row, String key, String unit) {
    final own = double.tryParse(row[key]?.toString().trim() ?? '');
    return own ?? _number(row['notes']?.toString() ?? '', unit);
  }

  static const List<String> _outdoorWords = [
    'camp',
    'hike',
    'hiking',
    'backpack',
    'swim',
    'canoe',
    'kayak',
    'paddl',
    'outdoor',
    'trail',
    'park',
    'klondike',
    'climb',
    'fishing',
    'orienteer',
    'snow',
    'ski',
    'bike',
    'cycling',
    'overnight',
  ];

  static Future<ActivityLog> load() async {
    final byScout = <String, Map<String, LoggedActivity>>{};
    for (final row in await CsvImportService.load('import_activity')) {
      final date = AppDates.parse(row['date']?.toString() ?? '');
      final name = row['scoutName']?.toString() ?? '';
      if (date == null || name.trim().isEmpty) continue;
      final event = row['event']?.toString() ?? '';
      final label = '${row['activity'] ?? ''} $event'.toLowerCase();
      final nights = _measure(row, 'nights', r'nights?\b');
      final overnight =
          nights > 0 || label.contains('camp') || label.contains('overnight');
      final service = label.contains('service');
      final hours = service
          ? _measure(row, 'hours', r'(?:hours?|hrs?)\b')
          : 0.0;
      final eventKey = '${AppDates.dayKey(date)}|${_normalize(event)}';
      final activity = LoggedActivity(
        date: date,
        eventKey: eventKey,
        meeting: label.contains('meeting') && !label.contains('no meeting'),
        outdoor: overnight || _outdoorWords.any(label.contains),
        overnight: overnight,
        nights: nights == 0 && overnight ? 1 : nights,
        serviceHours: hours,
      );
      final events = byScout.putIfAbsent(nameKey(name), () => {});
      // The same event imported twice, or saved as attendance and imported,
      // counts once, keeping whichever copy has more hours or nights.
      final existing = events[eventKey];
      if (existing == null ||
          activity.serviceHours + activity.nights >
              existing.serviceHours + existing.nights) {
        events[eventKey] = activity;
      }
    }
    return ActivityLog._({
      for (final entry in byScout.entries)
        entry.key: entry.value.values.toList(),
    });
  }

  List<LoggedActivity> forScout(String name) =>
      _byScout[nameKey(name)] ?? const [];
}

/// Works out the participation requirements the activity log covers.
class ActivityProgressService {
  static String _amount(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);

  static LoggedCredit _activities(
    List<LoggedActivity> log,
    int total,
    int outdoor,
    int overnight,
  ) {
    final activities = log.where((a) => !a.meeting).toList();
    final outside = activities.where((a) => a.outdoor).length;
    final nights = activities.where((a) => a.overnight).length;
    return LoggedCredit(
      activities.length >= total && outside >= outdoor && nights >= overnight,
      '${activities.length} of $total activities, $outside of $outdoor '
      'outdoors, $nights of $overnight overnight',
    );
  }

  static LoggedCredit _hours(double have, double need, {String extra = ''}) {
    final counted = have.clamp(0, need).toDouble();
    return LoggedCredit(
      have >= need,
      '${_amount(counted)} of ${_amount(need)} service hours$extra',
      amount: counted,
    );
  }

  /// Credit by requirement, as "Rank id". Service hours for Tenderfoot,
  /// Second Class and First Class must come from different projects, so they
  /// are counted together: 1 hour for Tenderfoot, 3 for Second Class and 6
  /// for First Class. Star and Life only count hours after earning the rank
  /// below, which [rankDates] gives.
  static Map<String, LoggedCredit> credit(
    List<LoggedActivity> log, {
    Map<String, DateTime> rankDates = const {},
  }) {
    if (log.isEmpty) return const {};
    final hours = log.fold<double>(0, (sum, a) => sum + a.serviceHours);
    double hoursSince(String rank) {
      final from = rankDates[rank];
      if (from == null) return 0;
      return log
          .where((a) => !a.date.isBefore(from))
          .fold<double>(0, (sum, a) => sum + a.serviceHours);
    }

    final nights = log.where((a) => a.overnight).length;
    return {
      'Tenderfoot 1b': LoggedCredit(
        nights >= 1,
        '$nights ${nights == 1 ? 'campout' : 'campouts'} logged',
      ),
      'Tenderfoot 7b': _hours(hours, 1),
      'Second Class 1a': _activities(log, 5, 3, 2),
      'Second Class 8e': _hours(hours - 1, 2),
      'First Class 1a': _activities(log, 10, 6, 3),
      'First Class 9d': _hours(hours - 3, 3),
      if (rankDates.containsKey('First Class'))
        'Star 4': _hours(hoursSince('First Class'), 6),
      if (rankDates.containsKey('Star'))
        'Life 4': _hours(
          hoursSince('Star'),
          6,
          extra: ', 3 must be conservation',
        ),
    };
  }
}
