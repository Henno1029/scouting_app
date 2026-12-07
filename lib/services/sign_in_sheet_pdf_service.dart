import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/event_group.dart';
import 'branding_service.dart';
import 'scout_service.dart';

import 'pdf_fonts.dart';
import 'pdf_style.dart';
import 'scan_sheet.dart';

/// A paper sign-in sheet for a meeting or event: every scout by patrol with
/// a box to tick, and blank lines for visitors.
class SignInSheetPdfService {
  /// Opens the print dialog with a sign-in sheet listing the whole troop.
  static Future<void> printFor(EventGroup group) async {
    final logo = await BrandingService.loadTroopLogo();
    final bytes = await build(
      eventTitle: group.first.title,
      dateLabel: group.dateLabel,
      scouts: await ScoutService.load(),
      troopName: await BrandingService.loadTroopName() ?? '',
      logoBytes: logo?.bytes,
    );
    await Printing.layoutPdf(
      onLayout: (_) async => bytes,
      name: 'sign_in_sheet.pdf',
    );
  }

  /// Blank lines at the end for visitors and new scouts.
  static const int blankLines = 6;

  static Future<Uint8List> build({
    required String eventTitle,
    required String dateLabel,
    required List<Map<String, String>> scouts,
    required String troopName,
    Uint8List? logoBytes,
  }) async {
    // Patrols in order, with scouts by name inside each.
    final patrols = <String, List<String>>{};
    for (final scout in scouts) {
      final name = (scout['name'] ?? '').trim();
      if (name.isEmpty) continue;
      final patrol = (scout['patrol'] ?? '').trim();
      patrols
          .putIfAbsent(patrol.isEmpty ? 'No patrol' : patrol, () => [])
          .add(name);
    }
    final names = patrols.keys.toList()
      ..sort((a, b) {
        if (a == 'No patrol') return 1;
        if (b == 'No patrol') return -1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    for (final list in patrols.values) {
      list.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    final total = patrols.values.fold<int>(0, (sum, list) => sum + list.length);

    pw.TableRow row(int number, String name, {bool shaded = false}) =>
        pw.TableRow(
          decoration: shaded ? pw.BoxDecoration(color: PdfStyle.tan) : null,
          verticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            PdfStyle.cell(
              number == 0 ? '' : '$number',
              size: 9,
              color: PdfStyle.grey,
              align: pw.TextAlign.right,
            ),
            pw.Center(child: PdfStyle.tickBox(size: 13)),
            pw.Container(
              height: 22,
              alignment: pw.Alignment.centerLeft,
              child: PdfStyle.cell(name, size: 11),
            ),
            pw.SizedBox(),
          ],
        );

    var number = 0;
    final doc = pw.Document(theme: await PdfFonts.theme());
    doc.addPage(
      pw.MultiPage(
        pageTheme: ScanSheet.pageTheme(),
        header: (context) => context.pageNumber == 1
            ? PdfStyle.header(
                troopName: troopName,
                title: 'Sign-in Sheet',
                detail: '$eventTitle  |  $dateLabel',
                logoBytes: logoBytes,
              )
            : pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Text(
                  PdfStyle.clean('Sign-in Sheet: $eventTitle (continued)'),
                  style: pw.TextStyle(fontSize: 10, color: PdfStyle.grey),
                ),
              ),
        footer: (context) =>
            PdfStyle.footer(context, 'Sign-in sheet - $eventTitle'),
        build: (context) => PdfStyle.keepSections(
          context,
          width: 496,
          height: 560,
          [
            pw.Text(
              'Tick the box next to each scout who is here. Visitors and new '
              'scouts write their name at the end.',
              style: pw.TextStyle(fontSize: 10, color: PdfStyle.grey),
            ),
            pw.SizedBox(height: 2),
            ScanSheet.warning(),
            pw.SizedBox(height: 4),
            for (final patrol in names) ...[
              PdfStyle.section('$patrol  (${patrols[patrol]!.length})'),
              pw.Table(
                border: pw.TableBorder(
                  horizontalInside: pw.BorderSide(
                    color: PdfStyle.line,
                    width: 0.5,
                  ),
                  bottom: pw.BorderSide(color: PdfStyle.line, width: 0.5),
                ),
                columnWidths: const {
                  0: pw.FixedColumnWidth(24),
                  1: pw.FixedColumnWidth(30),
                  2: pw.FlexColumnWidth(3),
                  3: pw.FlexColumnWidth(2),
                },
                children: [
                  PdfStyle.headerRow(['#', 'Here', 'Scout', 'Notes']),
                  for (var i = 0; i < patrols[patrol]!.length; i++)
                    row(++number, patrols[patrol]![i], shaded: i.isOdd),
                ],
              ),
            ],
            PdfStyle.section('Visitors and new scouts'),
            pw.Table(
              border: pw.TableBorder(
                horizontalInside: pw.BorderSide(
                  color: PdfStyle.line,
                  width: 0.5,
                ),
                bottom: pw.BorderSide(color: PdfStyle.line, width: 0.5),
              ),
              columnWidths: const {
                0: pw.FixedColumnWidth(24),
                1: pw.FixedColumnWidth(30),
                2: pw.FlexColumnWidth(3),
                3: pw.FlexColumnWidth(2),
              },
              children: [
                PdfStyle.headerRow([
                  '',
                  'Here',
                  'Name',
                  'Parent phone or email',
                ]),
                for (var i = 0; i < blankLines; i++)
                  row(0, '', shaded: i.isOdd),
              ],
            ),
            pw.SizedBox(height: 18),
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfStyle.tan,
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              ),
              child: pw.Row(
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      'Scouts here: _______ of $total',
                      style: const pw.TextStyle(fontSize: 11),
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Text(
                      'Leader: _____________________',
                      style: const pw.TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Text(
              'Afterwards, scan this sheet with the scanner button on Take '
              'Attendance in Troop Manager, or tick who came there by hand.',
              style: pw.TextStyle(fontSize: 8.5, color: PdfStyle.grey),
            ),
          ],
        ),
      ),
    );
    return doc.save();
  }
}
