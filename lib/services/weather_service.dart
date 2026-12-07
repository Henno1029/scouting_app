import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/event_group.dart';

import 'package:shared_preferences/shared_preferences.dart';

/// A place found for an event's location.
typedef WeatherPlace = ({String name, double latitude, double longitude});

/// One day's forecast.
class DayForecast {
  const DayForecast({
    required this.date,
    required this.code,
    required this.high,
    required this.low,
    required this.rainChance,
    required this.wind,
    required this.gusts,
  });

  final DateTime date;

  /// The WMO weather code.
  final int code;

  /// Degrees Fahrenheit.
  final double high;
  final double low;

  /// Percent.
  final int rainChance;

  /// Miles per hour.
  final double wind;
  final double gusts;

  String get summary => WeatherService.describe(code);

  bool get storms => code >= 95;
  bool get snow => (code >= 71 && code <= 77) || code == 85 || code == 86;
}

/// A warning for leaders, like freezing nights or storms.
typedef WeatherWarning = ({String text, bool serious});

/// Forecasts from Open-Meteo (free, no account). Only the event's location
/// is sent, never anything about Scouts.
class WeatherService {
  WeatherService._();

  /// Leaders' corrections to where an event is, by event id: a place name
  /// that the forecast can find, like "Three Rivers, CA".
  static const String placesKey = 'event_weather_places';

  /// How far ahead forecasts go.
  static const int daysAhead = 16;

  /// For tests: answers instead of Open-Meteo.
  static http.Client? clientForTests;

  static Future<String?> placeFor(String eventId) async {
    final raw = (await SharedPreferences.getInstance()).getString(placesKey);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      final place = decoded is Map ? decoded[eventId] : null;
      return place is String && place.trim().isNotEmpty ? place : null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> setPlace(String eventId, String? place) async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> all = {};
    try {
      final decoded = jsonDecode(prefs.getString(placesKey) ?? '{}');
      if (decoded is Map) all = Map<String, dynamic>.from(decoded);
    } on FormatException {
      // Start again.
    }
    if (place == null || place.trim().isEmpty) {
      all.remove(eventId);
    } else {
      all[eventId] = place.trim();
    }
    await prefs.setString(placesKey, jsonEncode(all));
  }

  /// The names to look up for [location], best first: the whole thing,
  /// then each part between commas, as "Camp X, Town, ST" often only
  /// finds the town.
  static List<String> searchNames(String location) {
    final whole = location.trim();
    if (whole.isEmpty) return const [];
    final parts = [
      for (final part in whole.split(RegExp(r'[,\n]')))
        if (part.trim().length > 2 &&
            !RegExp(r'^\d').hasMatch(part.trim()) &&
            !RegExp(r'^[A-Z]{2}( \d{5})?$').hasMatch(part.trim()))
          part.trim(),
    ];
    return {whole, ...parts.skip(1), ...parts.take(1)}.toList();
  }

  static Future<Object?> _get(Uri uri) async {
    final client = clientForTests ?? http.Client();
    try {
      final response = await client
          .get(uri)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      return jsonDecode(response.body);
    } catch (_) {
      return null;
    } finally {
      if (clientForTests == null) client.close();
    }
  }

  static const Map<String, String> _states = {
    'AL': 'Alabama',
    'AK': 'Alaska',
    'AZ': 'Arizona',
    'AR': 'Arkansas',
    'CA': 'California',
    'CO': 'Colorado',
    'CT': 'Connecticut',
    'DE': 'Delaware',
    'FL': 'Florida',
    'GA': 'Georgia',
    'HI': 'Hawaii',
    'ID': 'Idaho',
    'IL': 'Illinois',
    'IN': 'Indiana',
    'IA': 'Iowa',
    'KS': 'Kansas',
    'KY': 'Kentucky',
    'LA': 'Louisiana',
    'ME': 'Maine',
    'MD': 'Maryland',
    'MA': 'Massachusetts',
    'MI': 'Michigan',
    'MN': 'Minnesota',
    'MS': 'Mississippi',
    'MO': 'Missouri',
    'MT': 'Montana',
    'NE': 'Nebraska',
    'NV': 'Nevada',
    'NH': 'New Hampshire',
    'NJ': 'New Jersey',
    'NM': 'New Mexico',
    'NY': 'New York',
    'NC': 'North Carolina',
    'ND': 'North Dakota',
    'OH': 'Ohio',
    'OK': 'Oklahoma',
    'OR': 'Oregon',
    'PA': 'Pennsylvania',
    'RI': 'Rhode Island',
    'SC': 'South Carolina',
    'SD': 'South Dakota',
    'TN': 'Tennessee',
    'TX': 'Texas',
    'UT': 'Utah',
    'VT': 'Vermont',
    'VA': 'Virginia',
    'WA': 'Washington',
    'WV': 'West Virginia',
    'WI': 'Wisconsin',
    'WY': 'Wyoming',
    'DC': 'District of Columbia',
  };

  /// The US state named in [location] ("..., CA 93265" or "..., California"),
  /// or null.
  static String? stateIn(String location) {
    for (final part in location.split(RegExp(r'[,\n]')).reversed) {
      final words = part.trim();
      final code = RegExp(r'^([A-Za-z]{2})(\s+\d{5}(-\d{4})?)?$')
          .firstMatch(words);
      if (code != null && _states.containsKey(code[1]!.toUpperCase())) {
        return _states[code[1]!.toUpperCase()];
      }
      for (final name in _states.values) {
        if (words.toLowerCase().replaceAll(RegExp(r'\s+\d{5}.*$'), '') ==
            name.toLowerCase()) {
          return name;
        }
      }
    }
    return null;
  }

  /// Finds where [location] is, or null.
  static Future<WeatherPlace?> find(String location) async {
    final coordinates = RegExp(
      r'^\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*$',
    ).firstMatch(location);
    if (coordinates != null) {
      return (
        name: location.trim(),
        latitude: double.parse(coordinates[1]!),
        longitude: double.parse(coordinates[2]!),
      );
    }
    final state = stateIn(location);
    for (final name in searchNames(location)) {
      final decoded = await _get(
        Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
          'name': name,
          'count': state == null ? '1' : '10',
          'language': 'en',
          'format': 'json',
        }),
      );
      final results = [
        if (decoded is Map && decoded['results'] is List)
          for (final result in decoded['results'] as List)
            if (result is Map) result,
      ];
      // In the state the location names, when it names one.
      final found = state == null
          ? results.firstOrNull
          : results.where((result) => result['admin1'] == state).firstOrNull;
      if (found != null) {
        final latitude = (found['latitude'] as num?)?.toDouble();
        final longitude = (found['longitude'] as num?)?.toDouble();
        if (latitude == null || longitude == null) continue;
        return (
          name: [
            found['name'],
            found['admin1'],
          ].whereType<String>().where((part) => part.isNotEmpty).join(', '),
          latitude: latitude,
          longitude: longitude,
        );
      }
    }
    return null;
  }

  /// The forecast for [start] to [end] at [place], or null if it couldn't
  /// be fetched. Days too far ahead are left out.
  static Future<List<DayForecast>?> forecast(
    WeatherPlace place,
    DateTime start,
    DateTime end,
  ) async {
    String day(DateTime date) =>
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final decoded = await _get(
      Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '${place.latitude}',
        'longitude': '${place.longitude}',
        'daily': [
          'weather_code',
          'temperature_2m_max',
          'temperature_2m_min',
          'precipitation_probability_max',
          'wind_speed_10m_max',
          'wind_gusts_10m_max',
        ].join(','),
        'temperature_unit': 'fahrenheit',
        'wind_speed_unit': 'mph',
        'timezone': 'auto',
        'start_date': day(start),
        'end_date': day(end),
      }),
    );
    return decoded == null ? null : parse(decoded);
  }

  /// The days in an Open-Meteo daily forecast.
  static List<DayForecast>? parse(Object? decoded) {
    final daily = decoded is Map ? decoded['daily'] : null;
    if (daily is! Map || daily['time'] is! List) return null;
    final times = daily['time'] as List;
    num? at(String key, int i) {
      final list = daily[key];
      return list is List && i < list.length && list[i] is num
          ? list[i] as num
          : null;
    }

    return [
      for (var i = 0; i < times.length; i++)
        if (DateTime.tryParse('${times[i]}') != null &&
            at('temperature_2m_max', i) != null)
          DayForecast(
            date: DateTime.parse('${times[i]}'),
            code: at('weather_code', i)?.toInt() ?? 0,
            high: at('temperature_2m_max', i)!.toDouble(),
            low: at('temperature_2m_min', i)?.toDouble() ?? 0,
            rainChance: at('precipitation_probability_max', i)?.toInt() ?? 0,
            wind: at('wind_speed_10m_max', i)?.toDouble() ?? 0,
            gusts: at('wind_gusts_10m_max', i)?.toDouble() ?? 0,
          ),
    ];
  }

  /// What leaders should know about these days.
  static List<WeatherWarning> warnings(List<DayForecast> days) {
    if (days.isEmpty) return const [];
    final low = days.map((day) => day.low).reduce((a, b) => a < b ? a : b);
    final high = days.map((day) => day.high).reduce((a, b) => a > b ? a : b);
    final rain = days
        .map((day) => day.rainChance)
        .reduce((a, b) => a > b ? a : b);
    final wind = days
        .map((day) => day.gusts > day.wind ? day.gusts : day.wind)
        .reduce((a, b) => a > b ? a : b);
    return [
      if (days.any((day) => day.storms))
        (
          text:
              'Thunderstorms forecast: plan where to shelter, and stay off '
              'ridges and out of the water when you hear thunder.',
          serious: true,
        ),
      if (low < 32)
        (
          text:
              'Below freezing at night (${low.round()}°F): winter sleeping '
              'bags, pads under them, and warm layers and hats.',
          serious: true,
        )
      else if (low < 40)
        (
          text:
              'Cold nights (${low.round()}°F): warm sleeping bags and extra '
              'layers.',
          serious: false,
        ),
      if (days.any((day) => day.snow))
        (text: 'Snow forecast: waterproof boots and gloves.', serious: false),
      if (rain >= 60)
        (
          text:
              'Likely rain ($rain%): rain gear, tarps and dry clothes in '
              'plastic bags.',
          serious: false,
        ),
      if (wind >= 25)
        (
          text:
              'Windy (gusts to ${wind.round()} mph): stake tents well and '
              'watch campfires.',
          serious: wind >= 40,
        ),
      if (high >= 90)
        (
          text:
              'Hot (${high.round()}°F): plenty of water, shade, sun hats and '
              'sunscreen.',
          serious: high >= 100,
        ),
    ];
  }

  static final Map<String, ({DateTime at, EventWeather weather})> _cache = {};

  /// Forgets fetched forecasts, as when a leader changes the place.
  static void clearCache() => _cache.clear();

  /// The forecast for an event, from its location or the place a leader
  /// set for it. Kept for half an hour.
  static Future<EventWeather> forEvent(
    EventGroup group, {
    DateTime? now,
  }) async {
    final today = now ?? DateTime.now();
    final midnight = DateTime(today.year, today.month, today.day);
    if (group.end.isBefore(midnight)) {
      return const EventWeather(status: WeatherStatus.past);
    }
    if (group.start.difference(midnight).inDays >= daysAhead) {
      return const EventWeather(status: WeatherStatus.tooFar);
    }
    final override = await placeFor(group.id);
    final location = override ?? group.first.location;
    if (location.trim().isEmpty) {
      return const EventWeather(status: WeatherStatus.noPlace);
    }
    final key = '$location|${group.start}|${group.end}';
    final cached = _cache[key];
    if (cached != null &&
        today.difference(cached.at) < const Duration(minutes: 30)) {
      return cached.weather;
    }
    final place = await find(location);
    if (place == null) {
      return EventWeather(status: WeatherStatus.notFound, searched: location);
    }
    final first = group.start.isBefore(midnight) ? midnight : group.start;
    final last =
        group.end.isAfter(midnight.add(const Duration(days: daysAhead - 1)))
        ? midnight.add(const Duration(days: daysAhead - 1))
        : group.end;
    final days = await forecast(place, first, last);
    final weather = days == null
        ? EventWeather(status: WeatherStatus.offline, place: place)
        : EventWeather(status: WeatherStatus.ready, place: place, days: days);
    if (days != null) _cache[key] = (at: today, weather: weather);
    return weather;
  }

  /// A short description of a WMO weather code.
  static String describe(int code) => switch (code) {
    0 => 'Clear',
    1 => 'Mostly clear',
    2 => 'Partly cloudy',
    3 => 'Cloudy',
    45 || 48 => 'Fog',
    51 || 53 || 55 || 56 || 57 => 'Drizzle',
    61 || 63 || 66 => 'Rain',
    65 || 67 => 'Heavy rain',
    71 || 73 || 77 => 'Snow',
    75 => 'Heavy snow',
    80 || 81 => 'Showers',
    82 => 'Heavy showers',
    85 || 86 => 'Snow showers',
    95 => 'Thunderstorms',
    96 || 99 => 'Storms with hail',
    _ => 'Mixed',
  };
}

enum WeatherStatus { ready, past, tooFar, noPlace, notFound, offline }

/// An event's forecast, or why there isn't one.
class EventWeather {
  const EventWeather({
    required this.status,
    this.place,
    this.days = const [],
    this.searched = '',
  });

  final WeatherStatus status;
  final WeatherPlace? place;
  final List<DayForecast> days;

  /// The location looked up, when it wasn't found.
  final String searched;

  List<WeatherWarning> get warnings => WeatherService.warnings(days);
}
