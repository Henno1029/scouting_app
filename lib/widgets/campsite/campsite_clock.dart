import 'dart:async';
import 'dart:ui' show Color, lerpDouble;

import 'package:flutter/foundation.dart';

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
  );

  const CampActivity(this.label, this.description);

  final String label;
  final String description;

  bool get cooking => this == breakfast || this == lunch || this == dinner;
}

/// The campsite's clock: the device's time, unless the debug tools have
/// set a different one.
class CampsiteClock {
  CampsiteClock._();

  /// Shows the debug button that changes the campsite's time. Set to false
  /// to hide it once the background is finished.
  static const bool debugTools = true;

  /// A time chosen with the debug tools, in hours (0 to 24). Null means the
  /// real time.
  static final ValueNotifier<double?> override = ValueNotifier(_fromAddress());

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

  /// Back to the real time.
  static void reset() {
    setFastForward(false);
    override.value = null;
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
