import 'dart:convert';

import '../activity_progress_service.dart';
import '../advancement_service.dart';
import '../position_service.dart';

/// Builds a parent's or Scout's own copy of the troop's data: the calendar
/// and troop details as they are, and only their own Scouts' records from
/// everything else. Anything not listed here is left out, so new kinds of
/// data stay with leaders until they're added on purpose.
class FamilyData {
  FamilyData._();

  /// Shared with families as they are: the calendar, plans for events,
  /// and the troop's name, logo and patrols. No Scout's personal records.
  static const Set<String> whole = {
    'events',
    'event_edits',
    'deleted_imported_event_ids',
    'import_calendar',
    'import_calendar_meta',
    'import_program_grid',
    'import_program_grid_meta',
    'event_plans',
    'packing_lists',
    'event_weather_places',
    'campfire_programs',
    'branding_troop_logo',
    'branding_troop_name',
    'branding_troop_website',
    'branding_patrol_emblems',
    'branding_patrol_names',
  };

  /// Kept, with only the family's own Scouts in them.
  static const Set<String> filtered = {
    'scouts',
    'import_advancement',
    'import_activity',
    'attendance',
    'positions',
    'eagle_projects',
    'health_forms',
    'event_paperwork',
  };

  static String _plain(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// The Scouts' names alone, sorted, for new members to pick theirs from.
  static List<String> scoutNames(Map<String, String> troopData) => [
    for (final scout in _list(troopData['scouts']))
      if (scout is Map && '${scout['name'] ?? ''}'.trim().isNotEmpty)
        '${scout['name']}'.trim(),
  ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  /// The family's copy, from the troop's data as stored for sync (key to
  /// encoded value). [names] are the Scouts the member is linked to.
  static Map<String, String> bundle(
    Map<String, String> troopData,
    List<String> names,
  ) {
    final wanted = {for (final name in names) _plain(name)}..remove('');
    final records = <Map<String, String>>[
      for (final scout in _list(troopData['scouts']))
        if (scout is Map && wanted.contains(_plain('${scout['name'] ?? ''}')))
          {
            for (final entry in scout.entries)
              '${entry.key}': '${entry.value ?? ''}',
          },
    ];
    final scouts = _Scouts(records);
    final out = <String, String>{};
    for (final key in whole) {
      final value = troopData[key];
      if (value != null) out[key] = value;
    }
    void put(String key, Object value) => out[key] = 's:${jsonEncode(value)}';

    if (troopData.containsKey('scouts')) {
      put('scouts', records);
    }
    if (troopData.containsKey('import_advancement')) {
      put('import_advancement', [
        for (final row in _list(troopData['import_advancement']))
          if (row is Map && scouts.ownsAdvancement(row)) row,
      ]);
    }
    if (troopData.containsKey('import_activity')) {
      put('import_activity', [
        for (final row in _list(troopData['import_activity']))
          if (row is Map && scouts.ownsActivity('${row['scoutName'] ?? ''}'))
            row,
      ]);
    }
    for (final key in ['import_advancement_meta', 'import_activity_meta']) {
      if (troopData[key] != null) out[key] = troopData[key]!;
    }
    final attendance = _map(troopData['attendance']);
    if (attendance != null) {
      put('attendance', {
        for (final entry in attendance.entries)
          if (entry.value is Map)
            if ([
                  for (final name
                      in ((entry.value as Map)['scouts'] as List?) ?? const [])
                    if (scouts.isOne('$name')) '$name',
                ]
                case final mine when mine.isNotEmpty)
              entry.key: {...(entry.value as Map), 'scouts': mine},
      });
    }
    final positions = _map(troopData['positions']);
    if (positions != null) {
      final keys = {for (final scout in records) PositionService.keyFor(scout)};
      put('positions', {
        for (final entry in positions.entries)
          if (keys.contains(entry.key)) entry.key: entry.value,
      });
    }
    if (troopData.containsKey('eagle_projects')) {
      put('eagle_projects', [
        for (final project in _list(troopData['eagle_projects']))
          if (project is Map && scouts.isOne('${project['scout'] ?? ''}'))
            project,
      ]);
    }
    final health = _map(troopData['health_forms']);
    if (health != null) {
      put('health_forms', {
        for (final entry in health.entries)
          if (scouts.isOne(entry.key)) entry.key: entry.value,
      });
    }
    final paperwork = _map(troopData['event_paperwork']);
    if (paperwork != null) {
      put('event_paperwork', {
        for (final entry in paperwork.entries)
          if (entry.value is Map)
            entry.key: {
              ...(entry.value as Map),
              'scouts': {
                for (final scout
                    in (((entry.value as Map)['scouts'] as Map?) ?? const {})
                        .entries)
                  if (scouts.isOne('${scout.key}')) scout.key: scout.value,
              },
            },
      });
    }
    return out;
  }

  /// The JSON inside an encoded string value, if it is one.
  static Object? _decode(String? encoded) {
    if (encoded == null || !encoded.startsWith('s:')) return null;
    try {
      return jsonDecode(encoded.substring(2));
    } on FormatException {
      return null;
    }
  }

  static List<Object?> _list(String? encoded) =>
      _decode(encoded) is List ? _decode(encoded) as List : const [];

  static Map<String, Object?>? _map(String? encoded) {
    final decoded = _decode(encoded);
    return decoded is Map ? Map<String, Object?>.from(decoded) : null;
  }
}

/// Recognizes the family's Scouts in the different ways records name them.
class _Scouts {
  _Scouts(List<Map<String, String>> records)
    : _plainNames = {for (final scout in records) _plain(scout['name'] ?? '')}
        ..remove(''),
      _ids = {for (final scout in records) (scout['memberId'] ?? '').trim()}
        ..remove(''),
      _nameKeys = {
        for (final scout in records)
          ...AdvancementIndex.nameKeysOf(scout['name'] ?? ''),
      },
      _activityKeys = {
        for (final scout in records) ActivityLog.nameKey(scout['name'] ?? ''),
      }..remove('');

  final Set<String> _plainNames;
  final Set<String> _ids;
  final Set<String> _nameKeys;
  final Set<String> _activityKeys;

  static String _plain(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  bool isOne(String name) =>
      _plainNames.contains(_plain(name)) ||
      _activityKeys.contains(_plain(name));

  bool ownsActivity(String name) =>
      _activityKeys.contains(ActivityLog.nameKey(name));

  bool ownsAdvancement(Map<Object?, Object?> row) {
    final id = '${row['memberId'] ?? ''}'.trim();
    if (id.isNotEmpty) return _ids.contains(id);
    return AdvancementIndex.nameKeys(
      '${row['firstName'] ?? ''}',
      '${row['middleName'] ?? ''}',
      '${row['lastName'] ?? ''}',
    ).any(_nameKeys.contains);
  }
}
