import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Color, lerpDouble;

import 'package:flutter/foundation.dart';

import '../../models/event.dart';
import '../../models/event_group.dart';
import '../../services/ollama_classifier.dart';

/// What's happening at camp at a given time of day.
enum CampActivity {
  night(
    'Late night',
    'Everyone is in their tents and the fire is down to embers.',
  ),
  sunrise('Sunrise', 'The sun is coming up over the trees.'),
  breakfast('Breakfast', 'Breakfast is cooking in the camp kitchen.'),
  morning('Morning', 'Scouts are out around camp.'),
  lunch('Lunch', 'Lunch is cooking in the camp kitchen.'),
  afternoon('Afternoon', 'Scouts are playing in the afternoon sun.'),
  dinner('Dinner', 'Dinner is cooking in the camp kitchen.'),
  sunset('Sunset', 'The sun is going down and firewood is being brought in.'),
  bonfire(
    'Bonfire',
    'The bonfire is going and Scouts are roasting marshmallows.',
  ),

  /// A No Meeting day: nobody at camp. The clock never gives this; the
  /// calendar does.
  quiet('No meeting', 'There is no meeting today, so camp is empty.');

  const CampActivity(this.label, this.description);

  final String label;
  final String description;

  bool get cooking => this == breakfast || this == lunch || this == dinner;
}

/// The time of year, which changes the ground, trees and weather.
enum CampSeason {
  spring('Spring'),
  summer('Summer'),
  fall('Fall'),
  winter('Winter');

  const CampSeason(this.label);

  final String label;

  /// The season at [date] (northern hemisphere): spring from the March
  /// equinox, summer from the June solstice, fall from the September
  /// equinox and winter from the December solstice, at the exact moment
  /// for that year.
  static CampSeason of(DateTime date) {
    final starts = SeasonDates.of(date.year);
    final at = date.toUtc();
    if (at.isBefore(starts.spring)) return winter;
    if (at.isBefore(starts.summer)) return spring;
    if (at.isBefore(starts.fall)) return summer;
    if (at.isBefore(starts.winter)) return fall;
    return winter;
  }
}

/// When each season starts in one year: the equinoxes and solstices, in UTC.
///
/// Worked out with Jean Meeus's formulas (Astronomical Algorithms, chapter
/// 27), which are good to about a minute for years 1951 to 2050 and within a
/// few minutes for centuries either side. Nothing is looked up online.
class SeasonDates {
  const SeasonDates({
    required this.spring,
    required this.summer,
    required this.fall,
    required this.winter,
  });

  /// The March equinox.
  final DateTime spring;

  /// The June solstice.
  final DateTime summer;

  /// The September equinox.
  final DateTime fall;

  /// The December solstice.
  final DateTime winter;

  static final Map<int, SeasonDates> _cache = {};

  static SeasonDates of(int year) => _cache.putIfAbsent(
    year,
    () => SeasonDates(
      spring: _moment(year, 0),
      summer: _moment(year, 1),
      fall: _moment(year, 2),
      winter: _moment(year, 3),
    ),
  );

  /// The start of [season] in [year], in UTC.
  DateTime start(CampSeason season) => switch (season) {
    CampSeason.spring => spring,
    CampSeason.summer => summer,
    CampSeason.fall => fall,
    CampSeason.winter => winter,
  };

  // Mean equinox and solstice dates (Meeus table 27.B, years 1000 to 3000),
  // as Julian days: a constant and powers of (year - 2000) / 1000.
  static const _mean = [
    [2451623.80984, 365242.37404, 0.05169, -0.00411, -0.00057],
    [2451716.56767, 365241.62603, 0.00325, 0.00888, -0.00030],
    [2451810.21715, 365242.01767, -0.11575, 0.00337, 0.00078],
    [2451900.05952, 365242.74049, -0.06223, -0.00823, 0.00032],
  ];

  // Periodic terms (Meeus table 27.C): A, B (degrees), C (degrees/century).
  static const _terms = [
    [485, 324.96, 1934.136],
    [203, 337.23, 32964.467],
    [199, 342.08, 20.186],
    [182, 27.85, 445267.112],
    [156, 73.14, 45036.886],
    [136, 171.52, 22518.443],
    [77, 222.54, 65928.934],
    [74, 296.72, 3034.906],
    [70, 243.58, 9037.513],
    [58, 119.81, 33718.147],
    [52, 297.17, 150.678],
    [50, 21.02, 2281.226],
    [45, 247.54, 29929.562],
    [44, 325.15, 31555.956],
    [29, 60.93, 4443.417],
    [18, 155.12, 67555.328],
    [17, 288.79, 4562.452],
    [16, 198.04, 62894.029],
    [14, 199.76, 31436.921],
    [12, 95.39, 14577.848],
    [12, 287.11, 31931.756],
    [12, 320.81, 34777.259],
    [9, 227.73, 1222.114],
    [8, 15.45, 16859.074],
  ];

  static double _cos(double degrees) => math.cos(degrees * math.pi / 180);

  /// Equinox or solstice [which] (0 March, 1 June, 2 September, 3 December).
  static DateTime _moment(int year, int which) {
    final y = (year - 2000) / 1000;
    final m = _mean[which];
    final mean = m[0] + y * (m[1] + y * (m[2] + y * (m[3] + y * m[4])));
    final t = (mean - 2451545.0) / 36525;
    final w = 35999.373 * t - 2.47;
    final lambda = 1 + 0.0334 * _cos(w) + 0.0007 * _cos(2 * w);
    var sum = 0.0;
    for (final term in _terms) {
      sum += term[0] * _cos(term[1] + term[2] * t);
    }
    final julianDay = mean + 0.00001 * sum / lambda;
    // Julian day 2440587.5 is 1970-01-01 00:00 UTC. The about one minute
    // between dynamical time and UTC doesn't matter here.
    final milliseconds = ((julianDay - 2440587.5) * Duration.millisecondsPerDay)
        .round();
    return DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);
  }
}

/// Something on the troop calendar today that changes the campsite.
enum CampOccasion {
  none('Normal day'),
  campout('Campout'),
  courtOfHonor('Court of Honor'),
  noMeeting('No Meeting'),
  committee('Committee'),
  councilActivity('Council Activity'),
  oa('OA'),
  holiday('Holiday'),
  elections('Elections'),
  serviceProject('Service Project'),
  advancement('Advancement'),
  swim('Swim'),
  fundraiser('Fundraiser'),
  hike('Hike');

  const CampOccasion(this.label);

  final String label;

  /// Each kind of event, as the classifier names it with only letters, to
  /// what the campsite shows for it.
  static const Map<String, CampOccasion> _byType = {
    'committee': committee,
    'councilactivity': councilActivity,
    'oa': oa,
    'orderofthearrow': oa,
    'holiday': holiday,
    'elections': elections,
    'serviceproject': serviceProject,
    'advancement': advancement,
    'swim': swim,
    'fundraiser': fundraiser,
    'hike': hike,
  };

  /// What today's calendar means for the campsite. A No Meeting day wins
  /// over everything, then a Court of Honor, then a campout (any campout
  /// that includes today, or any event running over several days), then
  /// the first other kind of event today that has its own scene. A hike is
  /// found by its name too.
  static CampOccasion today(List<Event> events, DateTime now) {
    final day = DateTime.utc(now.year, now.month, now.day);
    bool covers(EventGroup group) {
      final start = DateTime.utc(
        group.start.year,
        group.start.month,
        group.start.day,
      );
      final end = DateTime.utc(group.end.year, group.end.month, group.end.day);
      return !day.isBefore(start) && !day.isAfter(end);
    }

    String kind(Event event) => ProgramTypeClassifier.classify(
      event.title,
      event.type,
    ).toLowerCase().replaceAll(RegExp('[^a-z]'), '');

    var found = none;
    for (final group in EventGroup.combine(events)) {
      if (!covers(group)) continue;
      final type = kind(group.first);
      if (type == 'nomeeting') return noMeeting;
      if (type == 'courtofhonor') {
        found = courtOfHonor;
        continue;
      }
      // A one-day hike can be sorted as a campout; it's still a hike.
      final hiking =
          !group.isMultiDay &&
          RegExp(
            r'\bhik(e|es|ing)\b',
            caseSensitive: false,
          ).hasMatch(group.first.title);
      if (found != courtOfHonor &&
          !hiking &&
          (type == 'campout' || type == 'camping' || group.isMultiDay)) {
        found = campout;
      } else if (found == none) {
        found = hiking ? hike : _byType[type] ?? none;
      }
    }
    return found;
  }
}

/// The campsite's clock: the device's time, unless the debug tools have
/// set a different one.
class CampsiteClock {
  CampsiteClock._();

  /// Shows the debug button that changes the campsite's time. Set to false
  /// to hide it once the background is finished.
  static const bool debugTools = false;

  /// A time chosen with the debug tools, in hours (0 to 24). Null means the
  /// real time.
  static final ValueNotifier<double?> override = ValueNotifier(_fromAddress());

  /// A season chosen with the debug tools. Null means today's date.
  static final ValueNotifier<CampSeason?> seasonOverride = ValueNotifier(
    _enumFromAddress('camp_season', CampSeason.values),
  );

  /// A calendar day chosen with the debug tools. Null means the calendar.
  static final ValueNotifier<CampOccasion?> occasionOverride = ValueNotifier(
    _enumFromAddress('camp_day', CampOccasion.values),
  );

  static CampSeason get season =>
      seasonOverride.value ?? CampSeason.of(DateTime.now());

  /// `?camp_season=winter` or `?camp_day=campout` in the address, for trying
  /// them out. Only while the debug tools are on.
  static T? _enumFromAddress<T extends Enum>(String name, List<T> values) {
    if (!debugTools) return null;
    final wanted = Uri.base.queryParameters[name]?.toLowerCase();
    for (final value in values) {
      if (value.name.toLowerCase() == wanted) return value;
    }
    return null;
  }

  /// Whether the debug tools are running the day fast.
  static final ValueNotifier<bool> fastForward = ValueNotifier(false);
  static Timer? _fastTimer;

  /// How long a whole day takes when fast-forwarding.
  static const Duration fastDay = Duration(minutes: 2);

  /// The hour of day, from 0 up to 24, with minutes as a fraction.
  static double hourOf(DateTime time) =>
      time.hour + time.minute / 60 + time.second / 3600;

  static double get hour => override.value ?? hourOf(DateTime.now());

  /// `?camp_hour=21` in the address starts the campsite at that hour, for
  /// trying out a time of day. Only while the debug tools are on.
  static double? _fromAddress() {
    if (!debugTools) return null;
    final value = double.tryParse(Uri.base.queryParameters['camp_hour'] ?? '');
    if (value == null || value < 0 || value >= 24) return null;
    return value;
  }

  static void setHour(double? hour) {
    override.value = hour == null ? null : hour % 24;
  }

  static void setFastForward(bool on) {
    _fastTimer?.cancel();
    _fastTimer = null;
    fastForward.value = on;
    if (!on) return;
    const step = Duration(milliseconds: 100);
    final hoursPerStep = 24 * step.inMilliseconds / fastDay.inMilliseconds;
    override.value ??= hourOf(DateTime.now());
    _fastTimer = Timer.periodic(step, (_) {
      override.value = ((override.value ?? 0) + hoursPerStep) % 24;
    });
  }

  /// Back to the real time, date and calendar.
  static void reset() {
    setFastForward(false);
    override.value = null;
    seasonOverride.value = null;
    occasionOverride.value = null;
  }

  /// What's happening at [hour]. Each meal lasts exactly one hour.
  static CampActivity activityAt(double hour) {
    final h = hour % 24;
    if (h < 6) return CampActivity.night;
    if (h < 7) return CampActivity.sunrise;
    if (h < 8) return CampActivity.breakfast;
    if (h < 12) return CampActivity.morning;
    if (h < 13) return CampActivity.lunch;
    if (h < 18) return CampActivity.afternoon;
    if (h < 19) return CampActivity.dinner;
    if (h < 20) return CampActivity.sunset;
    if (h < 22) return CampActivity.bonfire;
    return CampActivity.night;
  }

  /// When each of the five tents' lights goes out at night: one by one,
  /// the last at midnight.
  static const List<double> tentLightsOut = [23.6, 22.4, 23.15, 22.8, 24.0];

  /// Whether tent number [tent] has its light on at [hour].
  static bool tentLit(double hour, int tent) {
    final h = hour % 24;
    return h >= 22 && h < tentLightsOut[tent];
  }

  /// "7:30 AM", for the debug tools.
  static String format(double hour) {
    final total = ((hour % 24) * 60).round() % (24 * 60);
    final h = total ~/ 60;
    final m = total % 60;
    final twelve = h % 12 == 0 ? 12 : h % 12;
    return '$twelve:${m.toString().padLeft(2, '0')} ${h < 12 ? 'AM' : 'PM'}';
  }

  /// How far the sun is across the sky, 0 rising to 1 setting, or null
  /// when it's below the horizon. It rises at 6 AM and sets at 8 PM.
  static double? sunProgress(double hour) {
    final h = hour % 24;
    if (h < 5.8 || h > 20.2) return null;
    return (h - 6) / 14;
  }

  /// How far the moon is across the sky, from 8 PM to 6 AM, or null.
  static double? moonProgress(double hour) {
    var h = hour % 24;
    if (h < 12) h += 24;
    if (h < 19.8 || h > 30.2) return null;
    return (h - 20) / 10;
  }

  /// How dark it is, from 0 (full day) to 1 (full night).
  static double darkness(double hour) => _value(_darkness, hour);

  /// How orange the light is at sunrise and sunset, 0 to 1.
  static double warmth(double hour) => _value(_warmth, hour);

  static Color skyTop(double hour) => _color(_skyTop, hour);
  static Color skyBottom(double hour) => _color(_skyBottom, hour);

  static const List<(double, double)> _darkness = [
    (0, 1),
    (5.5, 1),
    (6.5, 0.35),
    (7.5, 0),
    (18.5, 0),
    (19.5, 0.35),
    (20.5, 0.85),
    (21, 1),
    (24, 1),
  ];

  static const List<(double, double)> _warmth = [
    (0, 0),
    (5.5, 0),
    (6.25, 0.4),
    (7.5, 0),
    (18, 0),
    (19.25, 0.45),
    (20.25, 0.1),
    (21, 0),
    (24, 0),
  ];

  static const _night = Color(0xFF0B1026);
  static const _nightLow = Color(0xFF1B2340);
  static const _day = Color(0xFF4A90D9);
  static const _dayLow = Color(0xFFBFE3FF);

  static const List<(double, Color)> _skyTop = [
    (0, _night),
    (5.5, _night),
    (6, Color(0xFF3A3F7A)),
    (6.75, Color(0xFF7FB2E5)),
    (8, _day),
    (17, _day),
    (18.5, Color(0xFF5A7FC0)),
    (19.5, Color(0xFF3B3A78)),
    (20.25, Color(0xFF1A1E45)),
    (21, _night),
    (24, _night),
  ];

  static const List<(double, Color)> _skyBottom = [
    (0, _nightLow),
    (5.5, _nightLow),
    (6, Color(0xFFF29E7A)),
    (6.75, Color(0xFFFFD3A5)),
    (8, _dayLow),
    (17, _dayLow),
    (18.5, Color(0xFFFFC48A)),
    (19.5, Color(0xFFF08A5D)),
    (20.25, Color(0xFF46365F)),
    (21, _nightLow),
    (24, _nightLow),
  ];

  static double _value(List<(double, double)> keys, double hour) {
    final h = hour % 24;
    for (var i = 1; i < keys.length; i++) {
      if (h <= keys[i].$1) {
        final (h0, v0) = keys[i - 1];
        final (h1, v1) = keys[i];
        return lerpDouble(v0, v1, (h - h0) / (h1 - h0))!;
      }
    }
    return keys.last.$2;
  }

  static Color _color(List<(double, Color)> keys, double hour) {
    final h = hour % 24;
    for (var i = 1; i < keys.length; i++) {
      if (h <= keys[i].$1) {
        final (h0, c0) = keys[i - 1];
        final (h1, c1) = keys[i];
        return Color.lerp(c0, c1, (h - h0) / (h1 - h0))!;
      }
    }
    return keys.last.$2;
  }
}
