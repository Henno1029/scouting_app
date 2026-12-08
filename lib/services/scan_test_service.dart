import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'cloud/ai_relay.dart';
import 'pdf_fonts.dart';
import 'pdf_style.dart';
import 'scan_sheet.dart';

/// One box on the Scanner Challenge.
class ChallengeBox {
  const ChallengeBox(this.id, this.prompt, {this.expected = '', this.mark});

  /// "1" to "10" for words to copy, "A" to "F" for tick boxes.
  final String id;

  /// What's printed by the box.
  final String prompt;

  /// The word to copy (for copy boxes).
  final String expected;

  /// For tick boxes: whether it should be marked.
  final bool? mark;

  bool get isTick => mark != null;
}

/// How one box was read.
class ChallengeResult {
  const ChallengeResult(this.box, this.read, this.right);

  final ChallengeBox box;

  /// What the AI read: the text, or "marked" / "empty".
  final String read;
  final bool right;
}

/// What the Scanner Challenge found.
class ChallengeScore {
  const ChallengeScore({required this.name, required this.results});

  /// The name written at the top, if any.
  final String name;
  final List<ChallengeResult> results;

  int get right => results.where((result) => result.right).length;
  int get percent =>
      results.isEmpty ? 0 : (right * 100 / results.length).round();

  /// A rank for the score, Scout to Eagle.
  String get rank => ScanTestService.rankFor(percent);
}

/// The Scanner Challenge: a sheet for testing how well the AI reads a
/// Scout's handwriting and tick marks before the troop relies on scanning.
/// Scouts copy camp-food words into boxes and mark tick boxes in different
/// ways; a leader scans it and the app scores it.
class ScanTestService {
  ScanTestService._();

  static const List<ChallengeBox> copyBoxes = [
    ChallengeBox('1', 'Pancakes', expected: 'Pancakes'),
    ChallengeBox('2', 'Garlic bread', expected: 'Garlic bread'),
    ChallengeBox('3', "S'mores + hot cocoa", expected: "S'mores + hot cocoa"),
    ChallengeBox('4', '2 lb ground beef', expected: '2 lb ground beef'),
    ChallengeBox('5', r'$11.50', expected: r'$11.50'),
    ChallengeBox('6', '3 boxes', expected: '3 boxes'),
    ChallengeBox('7', 'Apples & oranges', expected: 'Apples & oranges'),
    ChallengeBox('8', 'Chicken quesadillas', expected: 'Chicken quesadillas'),
    ChallengeBox('9', '1 dozen eggs', expected: '1 dozen eggs'),
    ChallengeBox('10', r'$4.25', expected: r'$4.25'),
  ];

  static const List<ChallengeBox> tickBoxes = [
    ChallengeBox('A', 'Put a check mark in this box', mark: true),
    ChallengeBox('B', 'Leave this box empty', mark: false),
    ChallengeBox('C', 'Put an X in this box', mark: true),
    ChallengeBox('D', 'Put a dot in this box', mark: true),
    ChallengeBox('E', 'Leave this box empty too', mark: false),
    ChallengeBox('F', 'Scribble in this box', mark: true),
  ];

  static List<ChallengeBox> get boxes => [...copyBoxes, ...tickBoxes];

  /// Scores to ranks, best first.
  static const List<(int, String)> ranks = [
    (100, 'Eagle'),
    (90, 'Life'),
    (80, 'Star'),
    (70, 'First Class'),
    (60, 'Second Class'),
    (50, 'Tenderfoot'),
    (0, 'Scout'),
  ];

  static String rankFor(int percent) =>
      ranks.firstWhere((rank) => percent >= rank.$1).$2;

  // ---------------------------------------------------------- the printout

  static Future<Uint8List> buildPdf({required String troopName}) async {
    final doc = pw.Document(theme: await PdfFonts.theme());
    final blue = PdfStyle.blue;

    pw.Widget label(String id, String text) => pw.Row(
      children: [
        pw.Container(
          width: 15,
          height: 15,
          alignment: pw.Alignment.center,
          decoration: pw.BoxDecoration(color: blue, shape: pw.BoxShape.circle),
          child: pw.Text(
            id,
            style: pw.TextStyle(
              fontSize: id.length > 1 ? 6.5 : 8,
              color: PdfColors.white,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ),
        pw.SizedBox(width: 5),
        pw.Text(
          PdfStyle.clean(text),
          style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
        ),
      ],
    );

    pw.Widget writeBox({double height = 30}) => pw.Container(
      height: height,
      margin: const pw.EdgeInsets.only(top: 3),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfStyle.line, width: 0.9),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
      ),
    );

    pw.Widget copyCell(ChallengeBox box) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 9),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [label(box.id, box.prompt), writeBox()],
      ),
    );

    pw.Widget tickCell(ChallengeBox box) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Row(
        children: [
          PdfStyle.tickBox(size: 18),
          pw.SizedBox(width: 8),
          label(box.id, box.prompt),
        ],
      ),
    );

    final half = (copyBoxes.length / 2).ceil();
    doc.addPage(
      pw.Page(
        pageTheme: ScanSheet.pageTheme(),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            PdfStyle.header(
              troopName: troopName,
              title: 'Scanner Challenge',
              detail: 'Can the AI read your handwriting? Earn Eagle!',
            ),
            pw.Container(
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: PdfStyle.tan,
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Copy each one into the box under it, in your normal '
                    'writing. Then mark the tick boxes the way they say. A '
                    'leader scans the page and the app scores how much it '
                    'read right.',
                    style: const pw.TextStyle(fontSize: 9.5),
                  ),
                  pw.SizedBox(height: 3),
                  ScanSheet.warning(),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            pw.Text(
              'YOUR NAME',
              style: pw.TextStyle(
                fontSize: 8,
                letterSpacing: 0.8,
                fontWeight: pw.FontWeight.bold,
                color: blue,
              ),
            ),
            writeBox(height: 28),
            PdfStyle.section('Copy these'),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    children: [
                      for (final box in copyBoxes.take(half)) copyCell(box),
                    ],
                  ),
                ),
                pw.SizedBox(width: 14),
                pw.Expanded(
                  child: pw.Column(
                    children: [
                      for (final box in copyBoxes.skip(half)) copyCell(box),
                    ],
                  ),
                ),
              ],
            ),
            PdfStyle.section('Tick boxes'),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      for (final box in tickBoxes.take(3)) tickCell(box),
                    ],
                  ),
                ),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      for (final box in tickBoxes.skip(3)) tickCell(box),
                    ],
                  ),
                ),
              ],
            ),
            pw.Spacer(),
            // The ranks to earn.
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                vertical: 6,
                horizontal: 8,
              ),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: blue, width: 1),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                children: [
                  for (final (score, rank) in ranks.reversed)
                    pw.Column(
                      children: [
                        pw.Text(
                          rank,
                          style: pw.TextStyle(
                            fontSize: 8.5,
                            fontWeight: pw.FontWeight.bold,
                            color: rank == 'Eagle' ? PdfStyle.red : blue,
                          ),
                        ),
                        pw.Text(
                          score == 0 ? 'any score' : '$score%+',
                          style: pw.TextStyle(
                            fontSize: 7.5,
                            color: PdfStyle.grey,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }

  // ------------------------------------------------------------- reading

  static Map<String, dynamic> requestBody(String photoBase64) => {
    'model': ScanSheet.model,
    'stream': false,
    'think': false,
    'keep_alive': ScanSheet.keepAlive,
    'images': [photoBase64],
    'format': {
      'type': 'object',
      'properties': {
        'name': {'type': 'string'},
        'copied': {
          'type': 'object',
          'properties': {
            for (final box in copyBoxes) box.id: {'type': 'string'},
          },
          'required': [for (final box in copyBoxes) box.id],
        },
        'marked': {
          'type': 'object',
          'properties': {
            for (final box in tickBoxes) box.id: {'type': 'boolean'},
          },
          'required': [for (final box in tickBoxes) box.id],
        },
      },
      'required': ['name', 'copied', 'marked'],
    },
    'options': ScanSheet.options(),
    'prompt':
        'This is a photo of a filled-in handwriting test page. In "name", '
        'copy the handwritten name in the YOUR NAME box.\n'
        'Under "Copy these" are numbered boxes 1 to 10, each with printed '
        'text above it and a box below where someone copied it by hand. In '
        '"copied", give exactly what is HANDWRITTEN in each box, letter for '
        'letter, even if it is spelled differently from the printed text. '
        'Use "" for a box left blank.\n'
        'Under "Tick boxes" are boxes lettered A to F. In "marked", give '
        'true if the box has any mark in it (a check, X, dot, line or '
        'scribble), or false if it is empty.'
        '${ScanSheet.noThinking}',
  };

  /// Copied text the same as the printed text, apart from capitals,
  /// spaces and punctuation.
  static bool sameText(String read, String expected) {
    String key(String text) =>
        text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return key(read).isNotEmpty && key(read) == key(expected);
  }

  /// Scores the AI's answer, or null if it isn't usable.
  static ChallengeScore? score(String? answer) {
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
    final copied = decoded['copied'] is Map ? decoded['copied'] as Map : {};
    final marked = decoded['marked'] is Map ? decoded['marked'] as Map : {};
    return ChallengeScore(
      name: '${decoded['name'] ?? ''}'.trim(),
      results: [
        for (final box in copyBoxes)
          () {
            final read = '${copied[box.id] ?? ''}'.trim();
            return ChallengeResult(box, read, sameText(read, box.expected));
          }(),
        for (final box in tickBoxes)
          () {
            final value = marked[box.id];
            final mark = value == true || '$value'.toLowerCase() == 'true';
            return ChallengeResult(
              box,
              mark ? 'marked' : 'empty',
              mark == box.mark,
            );
          }(),
      ],
    );
  }

  /// Reads and scores one photo of the sheet.
  static Future<({ChallengeScore? score, AiTrouble trouble})> read(
    Uint8List jpeg,
  ) async {
    final (:answer, :trouble) = await ScanSheet.read(
      requestBody(base64Encode(jpeg)),
      kind: 'scan',
      label: 'Read a Scanner Challenge',
    );
    if (trouble != AiTrouble.none) return (score: null, trouble: trouble);
    final result = score(answer);
    return (
      score: result,
      trouble: result == null ? AiTrouble.failed : AiTrouble.none,
    );
  }
}
