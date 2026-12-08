import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/event_group.dart';
import '../utils/patrol_name.dart';
import 'cloud/ai_relay.dart';
import 'meal_plan_service.dart';
import 'pdf_fonts.dart';
import 'pdf_style.dart';
import 'scan_sheet.dart';

/// What was read from one or more photos of a filled-in worksheet.
class WorksheetScan {
  const WorksheetScan({this.patrol = '', this.meals = const []});

  /// The patrol named in the worksheet's footer, if it could be read and
  /// is one of the troop's.
  final String patrol;

  /// The meals on the pages, with what the Scouts wrote. Cracker Barrel's
  /// snack is in [PlannedMeal.main].
  final List<PlannedMeal> meals;
}

/// The paper meal planning worksheet that Scouts fill in by hand, and
/// reading a photo of it back in with the AI on this computer (or the
/// troop's computer), so a leader only has to check it.
class MealWorksheetService {
  MealWorksheetService._();

  static const int _ingredientRows = 5;
  static const int _snackRows = 3;

  // ---------------------------------------------------------- the printout

  /// A worksheet for each of [patrols] (patrol name to the scouts going),
  /// with a block to fill in for each of [meals]. No duty roster: that's
  /// made in the app.
  static Future<Uint8List> buildPdf({
    required EventGroup group,
    required Map<String, List<String>> patrols,
    required List<String> meals,
    required String troopName,
    Uint8List? logoBytes,
  }) async {
    final clean = PdfStyle.clean;
    final doc = pw.Document(theme: await PdfFonts.theme());
    final event = group.first.title;

    // A labeled box to write in.
    pw.Widget writeBox(String label, PdfColor color, {double height = 36}) =>
        pw.Container(
          height: height,
          padding: const pw.EdgeInsets.fromLTRB(5, 3, 5, 3),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfStyle.line, width: 0.9),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
          ),
          alignment: pw.Alignment.topLeft,
          child: pw.Text(
            label.toUpperCase(),
            style: pw.TextStyle(
              fontSize: 7,
              letterSpacing: 0.8,
              fontWeight: pw.FontWeight.bold,
              color: color,
            ),
          ),
        );

    pw.Widget ingredients(int rows, PdfColor color) {
      pw.Widget head(String text, {pw.TextAlign? align}) => pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(5, 3, 5, 3),
        child: pw.Text(
          text.toUpperCase(),
          textAlign: align,
          style: pw.TextStyle(
            fontSize: 7,
            letterSpacing: 0.8,
            fontWeight: pw.FontWeight.bold,
            color: color,
          ),
        ),
      );
      return pw.Table(
        border: pw.TableBorder.all(color: PdfStyle.line, width: 0.6),
        columnWidths: const {
          0: pw.FlexColumnWidth(3),
          1: pw.FlexColumnWidth(1.5),
          2: pw.FixedColumnWidth(62),
        },
        children: [
          pw.TableRow(
            decoration: pw.BoxDecoration(color: PdfStyle.tan),
            children: [
              head('Ingredient to buy'),
              head('How much'),
              head('About \$'),
            ],
          ),
          for (var i = 0; i < rows; i++)
            pw.TableRow(
              children: [
                pw.SizedBox(height: 21),
                pw.SizedBox(height: 21),
                pw.Padding(
                  padding: const pw.EdgeInsets.fromLTRB(5, 5, 5, 0),
                  child: pw.Text(
                    '\$',
                    style: pw.TextStyle(fontSize: 9, color: PdfStyle.line),
                  ),
                ),
              ],
            ),
        ],
      );
    }

    pw.Widget mealBlock(String meal) {
      final color = MealPlanService.mealColor(meal);
      final snack = meal.toLowerCase().contains('cracker barrel');
      // A meal is never split between two pages.
      return pw.Inseparable(
        child: pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 12),
          padding: const pw.EdgeInsets.fromLTRB(10, 6, 8, 8),
          decoration: pw.BoxDecoration(
            border: pw.Border(left: pw.BorderSide(color: color, width: 4)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Text(
                clean(meal),
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: color,
                ),
              ),
              pw.SizedBox(height: 4),
              if (snack)
                writeBox('Snack', color)
              else ...[
                pw.Row(
                  children: [
                    pw.Expanded(child: writeBox('Main', color)),
                    pw.SizedBox(width: 6),
                    pw.Expanded(child: writeBox('Side', color)),
                  ],
                ),
                pw.SizedBox(height: 5),
                pw.Row(
                  children: [
                    pw.Expanded(child: writeBox('Vegetables (if any)', color)),
                    pw.SizedBox(width: 6),
                    pw.Expanded(child: writeBox('Fruit', color)),
                  ],
                ),
              ],
              pw.SizedBox(height: 6),
              ingredients(snack ? _snackRows : _ingredientRows, color),
            ],
          ),
        ),
      );
    }

    for (final patrol in patrols.keys) {
      final title = patrolTitle(patrol);
      final scouts = patrols[patrol]!.length;
      // The page this patrol's sheet starts on, so each patrol's first
      // page gets the big heading and its pages count from 1.
      int? firstPage;
      int pageOf(pw.Context context) =>
          context.pageNumber - (firstPage ??= context.pageNumber) + 1;
      doc.addPage(
        pw.MultiPage(
          pageTheme: ScanSheet.pageTheme(),
          header: (context) => pageOf(context) == 1
              ? PdfStyle.header(
                  troopName: troopName,
                  title: '$title Meal Worksheet',
                  detail:
                      '$event  |  ${group.dateLabel}  |  '
                      '$scouts ${scouts == 1 ? 'scout' : 'scouts'}',
                  logoBytes: logoBytes,
                )
              : pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 10),
                  child: pw.Text(
                    clean('$title Meal Worksheet  |  $event'),
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfStyle.blue,
                    ),
                  ),
                ),
          footer: (context) => pw.Container(
            margin: const pw.EdgeInsets.only(top: 8),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  clean('Meal worksheet - $title - $event'),
                  style: pw.TextStyle(fontSize: 8, color: PdfStyle.grey),
                ),
                pw.Text(
                  clean('$title - page ${pageOf(context)}'),
                  style: pw.TextStyle(fontSize: 8, color: PdfStyle.grey),
                ),
              ],
            ),
          ),
          build: (context) => [
            pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 12),
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfStyle.tan,
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    clean(
                      'Plan each meal for '
                      '${scouts == 1 ? 'the 1 Scout' : 'all $scouts Scouts'} '
                      'in your patrol. Print '
                      'clearly, one thing per line in the ingredients, with '
                      'how much to buy and about what it costs.',
                    ),
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
                  pw.SizedBox(height: 3),
                  ScanSheet.warning(),
                ],
              ),
            ),
            for (final meal in meals) mealBlock(meal),
          ],
        ),
      );
    }
    return doc.save();
  }

  // ----------------------------------------------------- reading a photo

  /// The request for Ollama to read one page.
  static Map<String, dynamic> requestBody({
    required String photoBase64,
    required List<String> meals,
    required List<String> patrols,
  }) {
    final mealSchema = {
      'type': 'object',
      'properties': {
        'meal': {'type': 'string', 'enum': meals},
        'main': {'type': 'string'},
        'side': {'type': 'string'},
        'vegetables': {'type': 'string'},
        'fruit': {'type': 'string'},
        'ingredients': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'item': {'type': 'string'},
              'amount': {'type': 'string'},
              'cost': {'type': 'string'},
            },
            'required': ['item', 'amount', 'cost'],
          },
        },
      },
      'required': [
        'meal',
        'main',
        'side',
        'vegetables',
        'fruit',
        'ingredients',
      ],
    };
    return {
      'model': ScanSheet.model,
      'stream': false,
      'think': false,
      'keep_alive': ScanSheet.keepAlive,
      'images': [photoBase64],
      'format': {
        'type': 'object',
        'properties': {
          'patrol': {'type': 'string'},
          'meals': {'type': 'array', 'items': mealSchema},
        },
        'required': ['patrol', 'meals'],
      },
      'options': ScanSheet.options(),
      'prompt':
          'This is a photo of a paper meal planning worksheet that Scouts '
          'filled in by hand. The printed footer says which patrol it is '
          'for; the patrols are: ${patrols.join(', ')}.\n'
          'Each meal has a printed heading (one of: ${meals.join('; ')}), '
          'then handwritten boxes labeled MAIN, SIDE, VEGETABLES and FRUIT '
          '(a Cracker Barrel has only a SNACK box: put it in "main"), then a '
          'table with the columns INGREDIENT TO BUY, HOW MUCH and ABOUT \$.\n'
          'Copy exactly what is handwritten in each box and table row. Use '
          '"" for a box left blank, leave out empty rows, and do not make '
          'anything up. Give each cost as just the number, like 3.50. List '
          'only the meals that are on this page, by their printed heading.'
          '${ScanSheet.noThinking}',
    };
  }

  /// Turns Ollama's answer into a [WorksheetScan], matching meal and patrol
  /// names to the plan's own. Returns null if it isn't usable.
  static WorksheetScan? parse(
    String? answer, {
    required List<String> meals,
    required List<String> patrols,
  }) {
    if (answer == null) return null;
    final start = answer.indexOf('{');
    final end = answer.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(answer.substring(start, end + 1));
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;

    String text(Object? value) {
      final out = (value ?? '').toString().trim();
      // Models sometimes write these for an empty box.
      return RegExp(
            r'^(n/?a|none|blank|-+|\?)$',
            caseSensitive: false,
          ).hasMatch(out)
          ? ''
          : out;
    }

    String? match(String read, List<String> names) {
      final key = _key(read);
      if (key.isEmpty) return null;
      for (final name in names) {
        if (_key(name) == key) return name;
      }
      for (final name in names) {
        final other = _key(name);
        if (other.contains(key) || key.contains(other)) return name;
      }
      return null;
    }

    final found = <String, PlannedMeal>{};
    for (final raw in (decoded['meals'] as List?) ?? const []) {
      if (raw is! Map) continue;
      final name = match(text(raw['meal']), meals);
      if (name == null) continue;
      final read = PlannedMeal(
        name: name,
        main: text(raw['main']),
        side: text(raw['side']),
        vegetable: text(raw['vegetables'] ?? raw['vegetable']),
        fruit: text(raw['fruit']),
        ingredients: [
          for (final row in (raw['ingredients'] as List?) ?? const [])
            if (row is Map && text(row['item']).isNotEmpty)
              Ingredient(
                item: text(row['item']),
                amount: text(row['amount']),
                cost: parseCost(row['cost']),
              ),
        ],
      );
      found[name] = merge(found[name], read);
    }
    return WorksheetScan(
      patrol: match(text(decoded['patrol']), patrols) ?? '',
      meals: [for (final meal in meals) ?found[meal]],
    );
  }

  /// A handwritten cost, such as "\$3.50", "3.5" or "about 4", as dollars.
  static double parseCost(Object? value) {
    if (value is num) return value.toDouble();
    final number = RegExp(r'\d+(?:\.\d+)?').firstMatch('${value ?? ''}');
    return number == null ? 0 : double.parse(number.group(0)!);
  }

  /// Two readings of the same meal (from two photos) put together: a box
  /// filled in on either, and the ingredients from both.
  static PlannedMeal merge(PlannedMeal? first, PlannedMeal second) {
    if (first == null) return second;
    String pick(String a, String b) => a.isNotEmpty ? a : b;
    return first.copyWith(
      main: pick(first.main, second.main),
      side: pick(first.side, second.side),
      vegetable: pick(first.vegetable, second.vegetable),
      fruit: pick(first.fruit, second.fruit),
      ingredients: [
        ...first.ingredients,
        for (final item in second.ingredients)
          if (!first.ingredients.any(
            (have) => _key(have.item) == _key(item.item),
          ))
            item,
      ],
    );
  }

  /// Several pages read together.
  static WorksheetScan combine(List<WorksheetScan> pages) {
    final meals = <String, PlannedMeal>{};
    var patrol = '';
    for (final page in pages) {
      if (patrol.isEmpty) patrol = page.patrol;
      for (final meal in page.meals) {
        meals[meal.name] = merge(meals[meal.name], meal);
      }
    }
    return WorksheetScan(patrol: patrol, meals: meals.values.toList());
  }

  static String _key(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Reads one page with the local Ollama, or the troop computer's when
  /// this device doesn't have it.
  static Future<({WorksheetScan? scan, AiTrouble trouble})> readPage(
    Uint8List jpeg, {
    required List<String> meals,
    required List<String> patrols,
  }) async {
    final (:answer, :trouble) = await ScanSheet.read(
      requestBody(
        photoBase64: base64Encode(jpeg),
        meals: meals,
        patrols: patrols,
      ),
      kind: 'scan',
      label: 'Read a meal worksheet',
    );
    if (trouble != AiTrouble.none) return (scan: null, trouble: trouble);
    final scan = parse(answer, meals: meals, patrols: patrols);
    return (
      scan: scan,
      trouble: scan == null ? AiTrouble.failed : AiTrouble.none,
    );
  }
}
