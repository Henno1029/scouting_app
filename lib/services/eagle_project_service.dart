import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The steps of an Eagle Scout service project, in order.
enum EagleStep {
  proposal(
    'Proposal approved',
    'By the unit leader, committee, beneficiary '
        'and council',
  ),
  fundraising('Fundraising approved', 'Only if the project raises money'),
  started('Work started', 'First work day'),
  finished('Project finished', 'All work done'),
  report('Final report signed', 'By the beneficiary and unit leader'),
  application('Eagle application sent', 'Turned in to the council'),
  board('Eagle board of review', 'Passed');

  const EagleStep(this.label, this.detail);

  final String label;
  final String detail;

  /// Steps that not every project needs.
  bool get optional => this == fundraising;
}

/// One scout's Eagle project.
class EagleProject {
  const EagleProject({
    required this.id,
    required this.scout,
    this.title = '',
    this.beneficiary = '',
    this.done = const {},
    this.hours = 0,
    this.notes = '',
  });

  final String id;
  final String scout;
  final String title;

  /// Who the project helps, such as a church, school or park.
  final String beneficiary;

  /// When each finished step was done.
  final Map<EagleStep, DateTime> done;

  /// Total hours worked by everyone on the project.
  final double hours;
  final String notes;

  /// Steps that count toward progress: all of them, but fundraising only if
  /// it was done.
  List<EagleStep> get counted => [
    for (final step in EagleStep.values)
      if (!step.optional || done.containsKey(step)) step,
  ];

  double get fraction {
    final steps = counted;
    return steps.where(done.containsKey).length / steps.length;
  }

  /// The first required step not done yet, or null when it's all done.
  EagleStep? get next {
    for (final step in EagleStep.values) {
      if (!step.optional && !done.containsKey(step)) return step;
    }
    return null;
  }

  EagleProject copyWith({
    String? scout,
    String? title,
    String? beneficiary,
    Map<EagleStep, DateTime>? done,
    double? hours,
    String? notes,
  }) => EagleProject(
    id: id,
    scout: scout ?? this.scout,
    title: title ?? this.title,
    beneficiary: beneficiary ?? this.beneficiary,
    done: done ?? this.done,
    hours: hours ?? this.hours,
    notes: notes ?? this.notes,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'scout': scout,
    'title': title,
    'beneficiary': beneficiary,
    'done': {
      for (final entry in done.entries)
        entry.key.name: entry.value.toIso8601String(),
    },
    'hours': hours,
    'notes': notes,
  };

  static EagleProject? fromJson(Object? json) {
    if (json is! Map) return null;
    final scout = json['scout']?.toString().trim() ?? '';
    if (scout.isEmpty) return null;
    final done = <EagleStep, DateTime>{};
    final raw = json['done'];
    if (raw is Map) {
      for (final step in EagleStep.values) {
        final date = DateTime.tryParse('${raw[step.name]}');
        if (date != null) done[step] = date;
      }
    }
    return EagleProject(
      id: json['id']?.toString() ?? scout,
      scout: scout,
      title: json['title']?.toString() ?? '',
      beneficiary: json['beneficiary']?.toString() ?? '',
      done: done,
      hours: double.tryParse('${json['hours']}') ?? 0,
      notes: json['notes']?.toString() ?? '',
    );
  }
}

/// Eagle projects, shared with the troop like the rest of its data.
class EagleProjectService {
  static const String key = 'eagle_projects';

  static Future<List<EagleProject>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final entry in decoded) ?EagleProject.fromJson(entry),
      ]..sort((a, b) => a.scout.toLowerCase().compareTo(b.scout.toLowerCase()));
    } on FormatException {
      return [];
    }
  }

  static Future<void> _save(List<EagleProject> projects) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode([for (final project in projects) project.toJson()]),
    );
  }

  static Future<void> put(EagleProject project) async {
    final all = await load();
    all.removeWhere((other) => other.id == project.id);
    all.add(project);
    await _save(all);
  }

  static Future<void> remove(String id) async {
    final all = await load();
    all.removeWhere((other) => other.id == id);
    await _save(all);
  }
}
