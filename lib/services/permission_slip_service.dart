import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../models/event_group.dart';
import 'cloud/ai_relay.dart';
import 'pdf_fonts.dart';
import 'pdf_style.dart';
import 'scan_sheet.dart';

/// What was read from one signed permission slip.
typedef SlipReading = ({String scout, bool signed, bool paid});

/// Paper permission slips, one page per Scout with their name printed on
/// it, and reading the signed stack back in: whose slip it is, whether a
/// parent signed it, and whether the payment box is ticked. Nothing else
/// on the slip (like medical notes) is read.
class PermissionSlipService {
  PermissionSlipService._();

  static Future<Uint8List> buildPdf({
    required EventGroup group,
    required List<String> scouts,
    required String troopName,
    String cost = '',
    Uint8List? logoBytes,
  }) async {
    final doc = pw.Document(theme: await PdfFonts.theme());
    final clean = PdfStyle.clean;
    final event = group.first;
    final troop = troopName.isEmpty ? 'the troop' : troopName;
    final amount = cost.trim().isEmpty ? '' : '\$${cost.trim()}';

    pw.Widget label(String text) => pw.Text(
      text.toUpperCase(),
      style: pw.TextStyle(
        fontSize: 7.5,
        letterSpacing: 0.8,
        fontWeight: pw.FontWeight.bold,
        color: PdfStyle.blue,
      ),
    );

    pw.Widget box(String name, {double height = 30}) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        label(name),
        pw.Container(
          height: height,
          margin: const pw.EdgeInsets.only(top: 2, bottom: 8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfStyle.line, width: 0.9),
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
          ),
        ),
      ],
    );

    pw.TableRow detail(String name, String value) => pw.TableRow(
      children: [
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3),
          child: label(name),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          child: pw.Text(clean(value), style: const pw.TextStyle(fontSize: 11)),
        ),
      ],
    );

    for (final scout in scouts) {
      doc.addPage(
        pw.Page(
          pageTheme: ScanSheet.pageTheme(),
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              PdfStyle.header(
                troopName: troopName,
                title: 'Permission Slip',
                detail: '${event.title}  |  ${group.dateLabel}',
                logoBytes: logoBytes,
              ),
              // The Scout's name, printed, so the scan knows whose it is.
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: pw.BoxDecoration(
                  color: PdfStyle.tan,
                  border: pw.Border(
                    left: pw.BorderSide(color: PdfStyle.blue, width: 4),
                  ),
                ),
                child: pw.Row(
                  children: [
                    label('Scout'),
                    pw.SizedBox(width: 10),
                    pw.Text(
                      clean(scout),
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfStyle.darkBlue,
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 8),
              pw.Table(
                columnWidths: const {
                  0: pw.FixedColumnWidth(90),
                  1: pw.FlexColumnWidth(),
                },
                children: [
                  detail('Event', event.title),
                  detail('Dates', group.dateLabel),
                  if (event.location.trim().isNotEmpty)
                    detail('Where', event.location.trim()),
                  detail('Cost', amount.isEmpty ? 'Free' : '$amount per Scout'),
                  detail('Leave / return', '______________  /  ______________'),
                ],
              ),
              pw.SizedBox(height: 10),
              pw.Text(
                clean(
                  'I give permission for $scout to take part in '
                  '${event.title} (${group.dateLabel}) with $troop, including '
                  'travel to and from it and the activities planned. In an '
                  'emergency, I give permission for the adult leaders to get '
                  'medical care for my Scout and to contact me.',
                ),
                style: const pw.TextStyle(fontSize: 10.5, lineSpacing: 2),
              ),
              pw.SizedBox(height: 12),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    flex: 3,
                    child: box('Parent or guardian name (print)'),
                  ),
                  pw.SizedBox(width: 10),
                  pw.Expanded(flex: 2, child: box('Emergency phone')),
                ],
              ),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    flex: 3,
                    child: box('Parent or guardian signature', height: 40),
                  ),
                  pw.SizedBox(width: 10),
                  pw.Expanded(flex: 2, child: box('Date', height: 40)),
                ],
              ),
              if (amount.isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 10),
                  child: pw.Row(
                    children: [
                      PdfStyle.tickBox(size: 16),
                      pw.SizedBox(width: 8),
                      pw.Text(
                        clean(
                          'PAYMENT ENCLOSED: $amount  (cash or check to '
                          '$troop)',
                        ),
                        style: pw.TextStyle(
                          fontSize: 10.5,
                          fontWeight: pw.FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              box(
                'Anything leaders should know (medicines, allergies, other)',
                height: 54,
              ),
              pw.Spacer(),
              ScanSheet.warning(),
              pw.SizedBox(height: 4),
              pw.Text(
                'Return this page to a troop leader. Leaders scan the signed '
                'slips in Troop Manager to mark them in.',
                style: pw.TextStyle(fontSize: 8.5, color: PdfStyle.grey),
              ),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }

  // ------------------------------------------------------------- reading

  static Map<String, dynamic> requestBody({
    required String photoBase64,
    required List<String> scouts,
  }) => {
    'model': ScanSheet.model,
    'stream': false,
    'think': false,
    'keep_alive': ScanSheet.keepAlive,
    'images': [photoBase64],
    'format': {
      'type': 'object',
      'properties': {
        'scout': {'type': 'string', 'enum': scouts},
        'signed': {'type': 'boolean'},
        'paid': {'type': 'boolean'},
      },
      'required': ['scout', 'signed', 'paid'],
    },
    'options': ScanSheet.options(),
    'prompt':
        'This is a photo of a permission slip. Read only these three '
        'things, and nothing else on the page:\n'
        '1. "scout": the name printed in large type next to SCOUT near the '
        'top.\n'
        '2. "signed": true if the box labeled PARENT OR GUARDIAN SIGNATURE '
        'has a handwritten signature in it, false if it is empty.\n'
        '3. "paid": true if the small tick box next to PAYMENT ENCLOSED has '
        'any mark in it, false if it is empty or there is no such box.'
        '${ScanSheet.noThinking}',
  };

  static SlipReading? parse(String? answer, {required List<String> scouts}) {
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
    final read = key(decoded['scout']);
    final scout = scouts.where((name) => key(name) == read).firstOrNull;
    if (scout == null) return null;
    bool yes(Object? value) =>
        value == true || '$value'.toLowerCase() == 'true';
    return (
      scout: scout,
      signed: yes(decoded['signed']),
      paid: yes(decoded['paid']),
    );
  }

  static Future<({SlipReading? slip, AiTrouble trouble})> readPage(
    Uint8List jpeg, {
    required List<String> scouts,
  }) async {
    final (:answer, :trouble) = await ScanSheet.read(
      requestBody(photoBase64: base64Encode(jpeg), scouts: scouts),
      kind: 'slip',
      label: 'Read a permission slip',
    );
    if (trouble != AiTrouble.none) return (slip: null, trouble: trouble);
    final slip = parse(answer, scouts: scouts);
    return (
      slip: slip,
      trouble: slip == null ? AiTrouble.failed : AiTrouble.none,
    );
  }
}
