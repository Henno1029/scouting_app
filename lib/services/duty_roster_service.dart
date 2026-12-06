import 'dart:math';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'pdf_style.dart';
import '../models/event_group.dart';
import '../utils/patrol_name.dart';
import 'calculation_pdf_service.dart';
import 'pdf_fonts.dart';

/// Who does which job at one meal, for one patrol.
class MealDuties {
  final String meal;

  /// The jobs, one per spot, in order. A job can be listed more than once
  /// when it takes more than one scout, such as two on cleanup.
  final List<String> jobs;

  /// Who has each spot, in the same order as [jobs].
  final List<String> people;

  const MealDuties(this.meal, this.jobs, this.people);

  /// Each job to who does it. Two scouts on one job show as "A, B".
  Map<String, String> get duties {
    final names = <String, List<String>>{};
    for (var i = 0; i < jobs.length && i < people.length; i++) {
      names.putIfAbsent(jobs[i], () => []).add(people[i]);
    }
    return {
      for (final entry in names.entries) entry.key: entry.value.join(', '),
    };
  }
}

/// Rotates campout duties fairly within each patrol.
class DutyRosterService {
  /// The cook (the head cook, if one is picked), the assistant cook, and two
  /// scouts on cleanup.
  static const List<String> defaultDuties = [
    'Cook',
    'Assistant cook',
    'Cleanup',
    'Cleanup',
  ];

  /// Each job once, in order, for table columns: two cleanup spots make one
  /// Cleanup column.
  static List<String> jobsOf(List<String> duties) => {...duties}.toList();

  static const List<String> _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// Meals for a campout: dinner the first day, three meals on full days,
  /// and breakfast and lunch on the last day, with Cracker Barrel (the
  /// campfire snack) every night but the last. A one-day event gets lunch.
  static List<String> defaultMeals(EventGroup group) {
    final days = group.days.map((d) => d.date!).toList();
    if (days.length == 1) return ['${_days[days.first.weekday - 1]} lunch'];
    return [
      for (var i = 0; i < days.length; i++)
        for (final meal
            in i == 0
                ? const ['dinner', 'Cracker Barrel']
                : i == days.length - 1
                ? const ['breakfast', 'lunch']
                : const ['breakfast', 'lunch', 'dinner', 'Cracker Barrel'])
          '${_days[days[i].weekday - 1]} $meal',
    ];
  }

  /// One roster per patrol; see [rotate].
  static Map<String, List<MealDuties>> generate({
    required Map<String, List<String>> patrols,
    required List<String> meals,
    required List<String> duties,
    int? seed,
  }) {
    return {
      for (final entry in patrols.entries)
        if (entry.value.isNotEmpty)
          entry.key: rotate(
            members: entry.value,
            meals: meals,
            duties: duties,
            seed: seed,
          ),
    };
  }

  /// One patrol's roster. Each scout gets as close to the same number of
  /// jobs as the numbers allow, nobody does the same job two meals in a row,
  /// and nobody has two jobs at one meal unless the patrol is too small.
  /// [firstJob] picks who does the first job (the cook) at some meals, by
  /// the meal's place in [meals]; everyone else is fitted around them.
  /// Each [seed] gives a different fair roster.
  static List<MealDuties> rotate({
    required List<String> members,
    required List<String> meals,
    required List<String> duties,
    Map<int, String> firstJob = const {},
    int? seed,
  }) {
    final people = {...members}.toList()..sort();
    if (people.isEmpty || duties.isEmpty) {
      return [for (final meal in meals) MealDuties(meal, duties, const [])];
    }
    final random = Random(seed ?? 0);
    List<List<String>>? best;
    var bestScore = double.infinity;
    for (var attempt = 0; attempt < 150; attempt++) {
      final tried = _tryRoster(people, meals.length, duties, firstJob, random);
      final score = _score(tried, people, duties);
      if (score < bestScore) {
        bestScore = score;
        best = tried;
      }
    }
    return [
      for (var i = 0; i < meals.length; i++)
        MealDuties(meals[i], duties, best![i]),
    ];
  }

  /// Fills the roster meal by meal, giving each spot to whoever it suits
  /// best so far, with a little chance mixed in.
  static List<List<String>> _tryRoster(
    List<String> people,
    int meals,
    List<String> duties,
    Map<int, String> firstJob,
    Random random,
  ) {
    final total = {for (final name in people) name: 0};
    final perJob = {for (final name in people) name: <String, int>{}};
    var lastJobs = {for (final name in people) name: <String>{}};
    final roster = <List<String>>[];
    for (var meal = 0; meal < meals; meal++) {
      final spots = List<String?>.filled(duties.length, null);
      final busy = <String>{};
      final jobsNow = {for (final name in people) name: <String>{}};
      void give(int spot, String name) {
        spots[spot] = name;
        busy.add(name);
        total[name] = total[name]! + 1;
        perJob[name]![duties[spot]] = (perJob[name]![duties[spot]] ?? 0) + 1;
        jobsNow[name]!.add(duties[spot]);
      }

      final chosen = firstJob[meal];
      if (chosen != null && people.contains(chosen)) give(0, chosen);
      final order = [
        for (var spot = 0; spot < duties.length; spot++)
          if (spots[spot] == null) spot,
      ]..shuffle(random);
      for (final spot in order) {
        final job = duties[spot];
        String? pick;
        var pickCost = double.infinity;
        for (final name in people) {
          final cost =
              (busy.contains(name) ? 1000 : 0) +
              (lastJobs[name]!.contains(job) ? 60 : 0) +
              10.0 * total[name]! +
              4.0 * (perJob[name]![job] ?? 0) +
              random.nextDouble() * 6;
          if (cost < pickCost) {
            pickCost = cost;
            pick = name;
          }
        }
        give(spot, pick!);
      }
      roster.add([for (final name in spots) name!]);
      lastJobs = jobsNow;
    }
    return roster;
  }

  /// Lower is fairer: two jobs at once, the same job two meals running, and
  /// uneven totals all count against a roster.
  static double _score(
    List<List<String>> roster,
    List<String> people,
    List<String> duties,
  ) {
    var score = 0.0;
    final total = {for (final name in people) name: 0};
    final perJob = <String, Map<String, int>>{
      for (final job in duties) job: {for (final name in people) name: 0},
    };
    Map<String, Set<String>> last = {};
    for (final meal in roster) {
      final now = <String, Set<String>>{};
      for (var spot = 0; spot < meal.length; spot++) {
        final name = meal[spot];
        final job = duties[spot];
        if (now.containsKey(name)) score += 1000;
        if (last[name]?.contains(job) ?? false) score += 60;
        now.putIfAbsent(name, () => {}).add(job);
        total[name] = total[name]! + 1;
        perJob[job]![name] = perJob[job]![name]! + 1;
      }
      last = now;
    }
    int spread(Iterable<int> counts) => counts.reduce(max) - counts.reduce(min);
    score += 40.0 * spread(total.values);
    for (final counts in perJob.values) {
      score += 8.0 * spread(counts.values);
    }
    return score;
  }

  static Future<Uint8List> buildPdf({
    required EventGroup group,
    required Map<String, List<MealDuties>> roster,
    required List<String> duties,
    required String troopName,
  }) async {
    String clean(String text) => CalculationPdfService.printable(text);
    pw.Widget cell(String text, {bool bold = false}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: pw.Text(
        clean(text),
        style: pw.TextStyle(
          fontSize: 9.5,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );

    final doc = pw.Document(theme: await PdfFonts.theme());
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(36),
        build: (context) => PdfStyle.keepSections(
          context,
          width: 540,
          height: 700,
          [
            pw.Text(clean(troopName), style: const pw.TextStyle(fontSize: 11)),
            pw.Text(
              'Duty Roster: ${clean(group.first.title)}',
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
            ),
            pw.Text(group.dateLabel, style: const pw.TextStyle(fontSize: 10)),
            for (final entry in roster.entries) ...[
              PdfSectionStart(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 14),
                  child: pw.Text(
                    clean(patrolTitle(entry.key)),
                    style: pw.TextStyle(
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Table(
                border: pw.TableBorder.all(
                  color: PdfColors.grey400,
                  width: 0.4,
                ),
                children: [
                  pw.TableRow(
                    repeat: true,
                    decoration: const pw.BoxDecoration(
                      color: PdfColors.grey200,
                    ),
                    children: [
                      cell('Meal', bold: true),
                      for (final duty in DutyRosterService.jobsOf(duties))
                        cell(duty, bold: true),
                    ],
                  ),
                  for (final meal in entry.value)
                    pw.TableRow(
                      children: [
                        cell(meal.meal, bold: true),
                        for (final duty in DutyRosterService.jobsOf(duties))
                          cell(meal.duties[duty] ?? ''),
                      ],
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
    return doc.save();
  }
}
