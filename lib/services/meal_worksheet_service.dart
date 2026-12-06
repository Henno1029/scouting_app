import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/event_group.dart';
import '../utils/patrol_name.dart';
import 'cloud/ai_relay.dart';
import 'meal_plan_service.dart';
import 'ollama_classifier.dart';
import 'pdf_fonts.dart';
import 'pdf_style.dart';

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

  /// The local Ollama model that can read pictures.
  static const String model = 'qwen3-vl:8b';

  /// Photos are shrunk to this many pixels on their long side: enough to
  /// read handwriting, and small enough to send to the troop computer.
  static const int photoSize = 1600;

  /// How long reading one page may take.
  static const Duration readTime = Duration(minutes: 5);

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
          pageTheme: pw.PageTheme(
            pageFormat: PdfPageFormat.letter,
            margin: const pw.EdgeInsets.fromLTRB(44, 40, 44, 34),
            buildForeground: (_) => pw.FullPage(
              ignoreMargins: true,
              child: pw.CustomPaint(painter: _alignmentMarks),
            ),
          ),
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
                  pw.Text(
                    'Only write inside the boxes. Do NOT draw, write, or '
                    'color on the marks around the edges of the page: the '
                    'scanner needs them clean.',
                    style: pw.TextStyle(
                      fontSize: 9.5,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfStyle.red,
                    ),
                  ),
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

  /// Scanner-style marks around the page: a square target in each corner
  /// (the bottom right one smaller, so which way is up is clear), a dashed
  /// timing strip along the top and bottom, compass targets halfway along
  /// each edge (the top one points north), and a ruler down each side. The
  /// app doesn't need them, but they help line up a photo.
  static void _alignmentMarks(PdfGraphics canvas, PdfPoint size) {
    const inset = 14.0;
    const big = 22.0;
    final ink = PdfColor.fromInt(0xFF1A1A1A);
    final blue = PdfStyle.blue;
    final red = PdfStyle.red;
    final w = size.x;
    final h = size.y;

    void box(double x, double y, double width, double height, PdfColor c) {
      canvas
        ..setFillColor(c)
        ..drawRect(x, y, width, height)
        ..fillPath();
    }

    void line(double x1, double y1, double x2, double y2, double width) {
      canvas
        ..setLineWidth(width)
        ..moveTo(x1, y1)
        ..lineTo(x2, y2)
        ..strokePath();
    }

    // Corners: a ring, a gap and a solid center, like a QR code's corners,
    // with a thin bracket around the outside.
    void finder(double x, double y, double side, {double bx = 1, by = 1}) {
      final ring = side / 7;
      box(x, y, side, side, ink);
      box(
        x + ring,
        y + ring,
        side - 2 * ring,
        side - 2 * ring,
        PdfColors.white,
      );
      box(x + 2 * ring, y + 2 * ring, side - 4 * ring, side - 4 * ring, blue);
      // The bracket opens toward the page's middle.
      final cx = bx > 0 ? x - 4 : x + side + 4;
      final cy = by > 0 ? y - 4 : y + side + 4;
      canvas.setStrokeColor(ink);
      line(cx, cy, cx + bx * (side + 12), cy, 0.8);
      line(cx, cy, cx, cy + by * (side + 12), 0.8);
    }

    finder(inset, h - inset - big, big, by: -1);
    finder(w - inset - big, h - inset - big, big, bx: -1, by: -1);
    finder(inset, inset, big);
    finder(w - inset - big * 0.6, inset, big * 0.6, bx: -1);

    // A compass target: a ring, a cross through it and a red center; the
    // top one has a north arrow.
    void target(double x, double y, {bool north = false}) {
      const r = 6.5;
      canvas
        ..setStrokeColor(ink)
        ..setLineWidth(1)
        ..drawEllipse(x, y, r, r)
        ..strokePath()
        ..setLineWidth(0.5)
        ..drawEllipse(x, y, r * 0.55, r * 0.55)
        ..strokePath();
      line(x - r * 1.7, y, x + r * 1.7, y, 0.6);
      line(x, y - r * 1.7, x, y + r * 1.7, 0.6);
      canvas
        ..setFillColor(red)
        ..drawEllipse(x, y, 1.6, 1.6)
        ..fillPath();
      if (north) {
        canvas
          ..setFillColor(red)
          ..moveTo(x - 3, y + r + 1)
          ..lineTo(x + 3, y + r + 1)
          ..lineTo(x, y + r + 8)
          ..closePath()
          ..fillPath();
      }
    }

    final top = h - inset - 7;
    final bottom = inset + 7;
    target(w / 2, top - 3, north: true);
    target(w / 2, bottom);
    target(inset + 7, h / 2);
    target(w - inset - 7, h / 2);

    // Timing strips: dashes between the corners, broken by the targets.
    void strip(double y) {
      const dash = 5.0;
      var light = false;
      for (
        var x = inset + big + 12;
        x + dash <= w - inset - big - 12;
        x += dash
      ) {
        final nearTarget = (x + dash / 2 - w / 2).abs() < 18;
        if (!nearTarget) {
          box(x, y, dash, 3, light ? PdfStyle.line : ink);
        }
        light = !light;
      }
    }

    strip(h - inset - 3);
    strip(inset);

    // A ruler down each side: a tick every quarter inch, longer each inch.
    canvas.setStrokeColor(ink);
    for (var y = inset + big + 18; y <= h - inset - big - 18; y += 18) {
      if ((y - h / 2).abs() < 18) continue;
      final inch = ((y - inset) / 18).round() % 4 == 0;
      final length = inch ? 7.0 : 3.5;
      line(inset, y, inset + length, y, inch ? 0.9 : 0.5);
      line(w - inset, y, w - inset - length, y, inch ? 0.9 : 0.5);
    }
  }

  // ----------------------------------------------------- reading a photo

  /// [photo] shrunk and saved as a JPEG, ready to send.
  static Future<Uint8List> preparePhoto(Uint8List photo) async {
    Future<Uint8List> encode(int longSide, int quality) async {
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(photo),
        getTargetSize: (width, height) {
          final scale = longSide / (width > height ? width : height);
          if (scale >= 1) return ui.TargetImageSize(width: width);
          return ui.TargetImageSize(width: (width * scale).round());
        },
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final width = image.width;
      final height = image.height;
      image.dispose();
      codec.dispose();
      return img.encodeJpg(
        img.Image.fromBytes(
          width: width,
          height: height,
          bytes: rgba!.buffer,
          numChannels: 4,
        ),
        quality: quality,
      );
    }

    var jpeg = await encode(photoSize, 80);
    // The troop computer takes requests up to about 900 KB of text.
    if (jpeg.length > 560000) jpeg = await encode(1200, 70);
    return jpeg;
  }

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
      'model': model,
      'stream': false,
      'think': false,
      'keep_alive': '10m',
      'images': [photoBase64],
      'format': {
        'type': 'object',
        'properties': {
          'patrol': {'type': 'string'},
          'meals': {'type': 'array', 'items': mealSchema},
        },
        'required': ['patrol', 'meals'],
      },
      'options': {'temperature': 0, 'num_ctx': 8192},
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
          'only the meals that are on this page, by their printed heading.',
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

  /// For tests: answers instead of Ollama.
  static http.Client? clientForTests;

  /// Reads one page with the local Ollama, or the troop computer's when
  /// this device doesn't have it.
  static Future<({WorksheetScan? scan, AiTrouble trouble})> readPage(
    Uint8List jpeg, {
    required List<String> meals,
    required List<String> patrols,
    String host = OllamaTypeClassifier.defaultHost,
  }) async {
    final body = requestBody(
      photoBase64: base64Encode(jpeg),
      meals: meals,
      patrols: patrols,
    );
    final client = clientForTests ?? http.Client();
    String? answer;
    var reached = false;
    try {
      final response = await client
          .post(
            Uri.parse('$host/api/generate'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(readTime);
      reached = true;
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['response'] is String) {
          answer = decoded['response'] as String;
        }
      }
    } catch (_) {
      // Not on this device; try the troop computer below.
    } finally {
      if (clientForTests == null) client.close();
    }
    if (!reached) {
      final relayed = await AiRelay.run(
        kind: 'scan',
        label: 'Read a meal worksheet',
        body: body,
        wait: readTime,
      );
      if (relayed.trouble != AiTrouble.none) {
        return (scan: null, trouble: relayed.trouble);
      }
      answer = relayed.text;
    }
    final scan = parse(answer, meals: meals, patrols: patrols);
    return (
      scan: scan,
      trouble: scan == null ? AiTrouble.failed : AiTrouble.none,
    );
  }
}
