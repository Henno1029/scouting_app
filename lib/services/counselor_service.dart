import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'badge_planner_service.dart';

/// An adult who counsels merit badges.
class Counselor {
  const Counselor({
    required this.id,
    required this.name,
    this.phone = '',
    this.email = '',
    this.badges = const [],
  });

  final String id;
  final String name;
  final String phone;
  final String email;

  /// The merit badges they counsel, as typed.
  final List<String> badges;

  bool counsels(String badge) {
    final wanted = BadgePlannerService.normalize(badge);
    return badges.any((own) => BadgePlannerService.normalize(own) == wanted);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'email': email,
    'badges': badges,
  };

  static Counselor? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name']?.toString().trim() ?? '';
    if (name.isEmpty) return null;
    return Counselor(
      id: json['id']?.toString() ?? name,
      name: name,
      phone: json['phone']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      badges: [
        for (final badge in (json['badges'] as List?) ?? const [])
          if (badge.toString().trim().isNotEmpty) badge.toString().trim(),
      ],
    );
  }
}

/// The troop's merit badge counselors, shared with the troop like the rest
/// of its data.
class CounselorService {
  static const String key = 'mb_counselors';

  static Future<List<Counselor>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [for (final entry in decoded) ?Counselor.fromJson(entry)]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } on FormatException {
      return [];
    }
  }

  static Future<void> _save(List<Counselor> counselors) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode([for (final counselor in counselors) counselor.toJson()]),
    );
  }

  /// Adds [counselor], or replaces the one with the same id.
  static Future<void> put(Counselor counselor) async {
    final all = await load();
    all.removeWhere((other) => other.id == counselor.id);
    all.add(counselor);
    await _save(all);
  }

  static Future<void> remove(String id) async {
    final all = await load();
    all.removeWhere((other) => other.id == id);
    await _save(all);
  }

  /// Who counsels [badge].
  static List<Counselor> forBadge(List<Counselor> all, String badge) =>
      all.where((counselor) => counselor.counsels(badge)).toList();

  /// Splits typed badges, one per line or comma.
  static List<String> parseBadges(String text) =>
      BadgePlannerService.parseList(text);
}
