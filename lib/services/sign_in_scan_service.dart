import 'dart:convert';
import 'dart:typed_data';

import 'cloud/ai_relay.dart';
import 'scan_sheet.dart';

/// Someone who wrote their name in the sign-in sheet's visitor lines.
typedef Visitor = ({String name, String contact});

/// What was read from photos of a filled-in sign-in sheet.
class SignInScan {
  const SignInScan({this.here = const {}, this.visitors = const []});

  /// Scouts whose box was marked, by their names in the app.
  final Set<String> here;

  /// Names written in at the end, with a parent's phone or email if given.
  final List<Visitor> visitors;
}

/// Reads a photo of the paper sign-in sheet (SignInSheetPdfService) with
/// the AI on this computer or the troop's computer: which scouts' boxes are
/// ticked, and who wrote their name in as a visitor.
class SignInScanService {
  SignInScanService._();

  /// The request for Ollama to read one page. [scouts] are the names
  /// printed on the sheet.
  static Map<String, dynamic> requestBody({
    required String photoBase64,
    required List<String> scouts,
  }) => {
    'model': ScanSheet.model,
    'stream': false,
    'think': false,
    'keep_alive': '10m',
    'images': [photoBase64],
    'format': {
      'type': 'object',
      'properties': {
        'here': {
          'type': 'array',
          'items': {'type': 'string', 'enum': scouts},
        },
        'visitors': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'name': {'type': 'string'},
              'contact': {'type': 'string'},
            },
            'required': ['name', 'contact'],
          },
        },
      },
      'required': ['here', 'visitors'],
    },
    'options': ScanSheet.options(),
    'prompt':
        'This is a photo of a page of a paper sign-in sheet. Each row has a '
        'number, a HERE box, and a printed scout name. A scout who came has '
        'a mark in their HERE box: a check, an X, a dot, a line or a '
        'scribble. Look at each row in turn.\n'
        'In "here", list the printed name of every row whose HERE box has '
        'any mark in it. Leave out rows whose box is empty. Only use names '
        'printed on this page.\n'
        'If this page has a "Visitors and new scouts" table, it has blank '
        'lines where people wrote their own name and a parent phone or '
        'email. In "visitors", copy each handwritten name and its contact '
        'exactly ("" if none). Leave out empty lines; if this page has no '
        'such table, "visitors" is []. Do not make anything up.'
        '${ScanSheet.noThinking}',
  };

  /// Turns Ollama's answer into a [SignInScan], matching names to the
  /// app's. Returns null if it isn't usable.
  static SignInScan? parse(String? answer, {required List<String> scouts}) {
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
    String key(Object? text) =>
        '${text ?? ''}'.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    final byKey = {for (final name in scouts) key(name): name};
    return SignInScan(
      here: {
        for (final name in (decoded['here'] as List?) ?? const [])
          ?byKey[key(name)],
      },
      visitors: [
        for (final row in (decoded['visitors'] as List?) ?? const [])
          if (row is Map && '${row['name'] ?? ''}'.trim().isNotEmpty)
            (
              name: '${row['name']}'.trim(),
              contact: '${row['contact'] ?? ''}'.trim(),
            ),
      ],
    );
  }

  /// Several pages read together.
  static SignInScan combine(List<SignInScan> pages) {
    final seen = <String>{};
    return SignInScan(
      here: {for (final page in pages) ...page.here},
      visitors: [
        for (final page in pages)
          for (final visitor in page.visitors)
            if (seen.add(visitor.name.toLowerCase())) visitor,
      ],
    );
  }

  /// Reads one page.
  static Future<({SignInScan? scan, AiTrouble trouble})> readPage(
    Uint8List jpeg, {
    required List<String> scouts,
  }) async {
    final (:answer, :trouble) = await ScanSheet.read(
      requestBody(photoBase64: base64Encode(jpeg), scouts: scouts),
      kind: 'signin',
      label: 'Read a sign-in sheet',
    );
    if (trouble != AiTrouble.none) return (scan: null, trouble: trouble);
    final scan = parse(answer, scouts: scouts);
    return (
      scan: scan,
      trouble: scan == null ? AiTrouble.failed : AiTrouble.none,
    );
  }
}
