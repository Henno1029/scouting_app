import 'dart:math';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/event_group.dart';
import 'calculation_pdf_service.dart';
import 'pdf_fonts.dart';

/// Who does which job at one meal, for one patrol.
class MealDuties {
  final String meal;

  /// Duty name to the scout doing it.
  final Map<String, String> duties;

  const MealDuties(this.meal, this.duties);
}

/// Rotates campout duties fairly within each patrol.
class DutyRosterService {
  static const List<String> defaultDuties = [
    'Cook',
    'Assistant cook',
    'Cleanup',
    'Water and fire',
  ];

  static const List<String> _days = [
    'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
  ];

  /// Meals for a campout: dinner the first day, three meals on full days,
  /// and breakfast and lunch on the last day. A one-day event gets lunch.
  static List<String> defaultMeals(EventGroup group) {
    final days = group.days.map((d) => d.date!).toList();
    if (days.length == 1) return ['${_days[days.first.weekday - 1]} lunch'];
    return [
      for (var i = 0; i < days.length; i++)
        for (final meal in i == 0
            ? const ['dinner']
            : i == days.length - 1
                ? const ['breakfast', 'lunch']
                : const ['breakfast', 'lunch', 'dinner'])
          '${_days[days[i].weekday - 1]} $meal',
    ];
  }

  /// One roster per patrol. Duties go round the patrol in turn across the
  /// meals, so each scout gets as close to the same number of jobs as the
  /// numbers allow. [seed] shuffles who starts, for a different rotation.
  static Map<String, List<MealDuties>> generate({
    required Map<String, List<String>> patrols,
    required List<String> meals,
    required List<String> duties,
    int? seed,
  }) {
    final random = seed == null ? null : Random(seed);
    return {
      for (final entry in patrols.entries)
        if (entry.value.isNotEmpty)
          entry.key: () {
            final members = [...entry.value]..sort();
            if (random != null) members.shuffle(random);
            var turn = 0;
            return [
              for (final meal in meals)
                MealDuties(meal, {
                  for (final duty in duties)
                    duty: members[turn++ % members.length],
                }),
            ];
          }(),
    };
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
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.letter,
      margin: const pw.EdgeInsets.all(36),
      build: (_) => [
        pw.Text(clean(troopName), style: const pw.TextStyle(fontSize: 11)),
        pw.Text(
          'Duty Roster: ${clean(group.first.title)}',
          style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
        ),
        pw.Text(group.dateLabel, style: const pw.TextStyle(fontSize: 10)),
        for (final entry in roster.entries) ...[
          pw.SizedBox(height: 14),
          pw.Text(
            clean(entry.key),
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  cell('Meal', bold: true),
                  for (final duty in duties) cell(duty, bold: true),
                ],
              ),
              for (final meal in entry.value)
                pw.TableRow(children: [
                  cell(meal.meal, bold: true),
                  for (final duty in duties) cell(meal.duties[duty] ?? ''),
                ]),
            ],
          ),
        ],
      ],
    ));
    return doc.save();
  }
}
