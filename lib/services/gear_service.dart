import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// What shape a piece of gear is in.
enum GearCondition {
  good('Good'),
  needsRepair('Needs repair'),
  retired('Retired');

  const GearCondition(this.label);

  final String label;

  static GearCondition from(Object? value) => GearCondition.values.firstWhere(
    (condition) => condition.name == value,
    orElse: () => good,
  );
}

/// One piece of troop gear, or a set of the same thing.
class GearItem {
  const GearItem({
    required this.id,
    required this.name,
    this.category = '',
    this.quantity = 1,
    this.condition = GearCondition.good,
    this.checkedOutTo = '',
    this.notes = '',
  });

  final String id;
  final String name;

  /// Such as Tents, Cooking or Lighting.
  final String category;
  final int quantity;
  final GearCondition condition;

  /// Who has it now; blank if it's in the trailer.
  final String checkedOutTo;
  final String notes;

  bool get isOut => checkedOutTo.trim().isNotEmpty;

  GearItem copyWith({
    String? name,
    String? category,
    int? quantity,
    GearCondition? condition,
    String? checkedOutTo,
    String? notes,
  }) => GearItem(
    id: id,
    name: name ?? this.name,
    category: category ?? this.category,
    quantity: quantity ?? this.quantity,
    condition: condition ?? this.condition,
    checkedOutTo: checkedOutTo ?? this.checkedOutTo,
    notes: notes ?? this.notes,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'quantity': quantity,
    'condition': condition.name,
    'checkedOutTo': checkedOutTo,
    'notes': notes,
  };

  static GearItem? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name']?.toString().trim() ?? '';
    if (name.isEmpty) return null;
    return GearItem(
      id: json['id']?.toString() ?? name,
      name: name,
      category: json['category']?.toString().trim() ?? '',
      quantity: int.tryParse('${json['quantity']}') ?? 1,
      condition: GearCondition.from(json['condition']),
      checkedOutTo: json['checkedOutTo']?.toString() ?? '',
      notes: json['notes']?.toString() ?? '',
    );
  }
}

/// The troop's gear and trailer inventory, shared with the troop like the
/// rest of its data.
class GearService {
  static const String key = 'gear_inventory';

  /// Categories offered when adding gear; any other can be typed.
  static const List<String> categories = [
    'Tents',
    'Cooking',
    'Lighting',
    'Water',
    'Tools',
    'First aid',
    'Flags and ceremony',
    'Games',
    'Other',
  ];

  static Future<List<GearItem>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [for (final entry in decoded) ?GearItem.fromJson(entry)]..sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    } on FormatException {
      return [];
    }
  }

  static Future<void> _save(List<GearItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode([for (final item in items) item.toJson()]),
    );
  }

  /// Adds [item], or replaces the one with the same id.
  static Future<void> put(GearItem item) async {
    final all = await load();
    all.removeWhere((other) => other.id == item.id);
    all.add(item);
    await _save(all);
  }

  static Future<void> remove(String id) async {
    final all = await load();
    all.removeWhere((other) => other.id == id);
    await _save(all);
  }
}
