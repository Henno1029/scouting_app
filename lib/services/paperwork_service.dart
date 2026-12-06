import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// One scout's paperwork for one event.
class ScoutPaperwork {
  const ScoutPaperwork({this.slip = false, this.paid = false});

  /// The signed permission slip is in.
  final bool slip;

  /// The event fee is paid.
  final bool paid;

  bool get isEmpty => !slip && !paid;

  ScoutPaperwork copyWith({bool? slip, bool? paid}) =>
      ScoutPaperwork(slip: slip ?? this.slip, paid: paid ?? this.paid);

  Map<String, dynamic> toJson() => {'slip': slip, 'paid': paid};

  factory ScoutPaperwork.fromJson(Object? json) => json is Map
      ? ScoutPaperwork(slip: json['slip'] == true, paid: json['paid'] == true)
      : const ScoutPaperwork();
}

/// Permission slips and payments for one event.
class EventPaperwork {
  const EventPaperwork({this.cost = '', this.scouts = const {}});

  /// The cost per scout, as typed ("25" or "25.50"). Blank if it's free.
  final String cost;

  /// Each scout's paperwork, by name. Scouts with nothing in yet are left out.
  final Map<String, ScoutPaperwork> scouts;

  double? get costAmount =>
      double.tryParse(cost.replaceAll(RegExp(r'[^0-9.]'), ''));

  ScoutPaperwork of(String name) => scouts[name] ?? const ScoutPaperwork();

  int get slips => scouts.values.where((scout) => scout.slip).length;
  int get paid => scouts.values.where((scout) => scout.paid).length;

  EventPaperwork withCost(String cost) =>
      EventPaperwork(cost: cost.trim(), scouts: scouts);

  EventPaperwork withScout(String name, ScoutPaperwork paperwork) {
    final next = Map<String, ScoutPaperwork>.from(scouts);
    if (paperwork.isEmpty) {
      next.remove(name);
    } else {
      next[name] = paperwork;
    }
    return EventPaperwork(cost: cost, scouts: next);
  }

  bool get isEmpty => cost.isEmpty && scouts.isEmpty;

  Map<String, dynamic> toJson() => {
    'cost': cost,
    'scouts': {
      for (final entry in scouts.entries) entry.key: entry.value.toJson(),
    },
  };

  factory EventPaperwork.fromJson(Object? json) {
    if (json is! Map) return const EventPaperwork();
    final scouts = json['scouts'];
    return EventPaperwork(
      cost: json['cost']?.toString() ?? '',
      scouts: {
        if (scouts is Map)
          for (final entry in scouts.entries)
            '${entry.key}': ScoutPaperwork.fromJson(entry.value),
      },
    );
  }
}

/// Permission slips and payments, kept per event. Shared with the troop like
/// the rest of its data.
class PaperworkService {
  static const String key = 'event_paperwork';

  static Future<Map<String, dynamic>> _all() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } on FormatException {
      return {};
    }
  }

  static Future<EventPaperwork> load(String eventId) async =>
      EventPaperwork.fromJson((await _all())[eventId]);

  static Future<void> save(String eventId, EventPaperwork paperwork) async {
    final all = await _all();
    if (paperwork.isEmpty) {
      all.remove(eventId);
    } else {
      all[eventId] = paperwork.toJson();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(all));
  }
}
