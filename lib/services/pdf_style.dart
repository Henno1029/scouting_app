import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'calculation_pdf_service.dart';

/// Colors, a page header and a footer shared by the printouts, so they all
/// look like they belong together.
class PdfStyle {
  static final PdfColor blue = PdfColor.fromInt(0xFF003F87);
  static final PdfColor darkBlue = PdfColor.fromInt(0xFF003366);
  static final PdfColor red = PdfColor.fromInt(0xFFCE1126);
  static final PdfColor grey = PdfColor.fromInt(0xFF515354);
  static final PdfColor lightGrey = PdfColor.fromInt(0xFFE9E9E4);
  static final PdfColor tan = PdfColor.fromInt(0xFFF4F1EA);
  static final PdfColor line = PdfColor.fromInt(0xFFB8B8B2);

  /// Text the PDF font can draw.
  static String clean(String text) => CalculationPdfService.printable(text);

  static String date(DateTime date) => '${date.month}/${date.day}/${date.year}';

  /// Logo, troop name, a big title and a line of detail, over a blue rule.
  static pw.Widget header({
    required String troopName,
    required String title,
    String detail = '',
    Uint8List? logoBytes,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            if (logoBytes != null) ...[
              pw.Image(pw.MemoryImage(logoBytes), width: 46, height: 46),
              pw.SizedBox(width: 12),
            ],
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (troopName.isNotEmpty)
                    pw.Text(
                      clean(troopName).toUpperCase(),
                      style: pw.TextStyle(
                        fontSize: 9,
                        letterSpacing: 1.2,
                        color: grey,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  pw.Text(
                    clean(title),
                    style: pw.TextStyle(
                      fontSize: 22,
                      fontWeight: pw.FontWeight.bold,
                      color: blue,
                    ),
                  ),
                  if (detail.isNotEmpty)
                    pw.Text(
                      clean(detail),
                      style: pw.TextStyle(fontSize: 10.5, color: grey),
                    ),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Container(height: 2.5, color: blue),
        pw.Container(height: 1, color: red),
        pw.SizedBox(height: 10),
      ],
    );
  }

  /// "Page 1 of 3" with the printout's name.
  static pw.Widget footer(pw.Context context, String name) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(clean(name), style: pw.TextStyle(fontSize: 8, color: grey)),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: pw.TextStyle(fontSize: 8, color: grey),
          ),
        ],
      ),
    );
  }

  /// A section heading with a short rule under it.
  static pw.Widget section(String title, {PdfColor? color}) {
    return PdfSectionStart(
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 12, bottom: 5),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              clean(title),
              style: pw.TextStyle(
                fontSize: 13.5,
                fontWeight: pw.FontWeight.bold,
                color: color ?? darkBlue,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Container(width: 40, height: 2, color: color ?? red),
          ],
        ),
      ),
    );
  }

  /// Keeps each section of a printout on one page. A section runs from a
  /// [PdfSectionStart] (such as [section]) to the next one. If a section
  /// won't fit in the space left on a page, it starts on a new page. One too
  /// long for any page is left to run on, so nothing is lost.
  ///
  /// [width] and [height] are the room for content on a page: the page less
  /// its margins, header and footer. Use it in a MultiPage's build:
  /// `build: (context) => PdfStyle.keepSections(context, [...], ...)`.
  static List<pw.Widget> keepSections(
    pw.Context context,
    List<pw.Widget> items, {
    required double width,
    required double height,
  }) {
    final out = <pw.Widget>[];
    var group = <pw.Widget>[];
    void flush() {
      if (group.isEmpty) return;
      if (group.first is! PdfSectionStart) {
        out.addAll(group);
      } else {
        double? measured;
        try {
          final trial = pw.Column(
            mainAxisSize: pw.MainAxisSize.min,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: group,
          );
          trial.layout(
            context,
            pw.BoxConstraints(maxWidth: width),
            parentUsesSize: false,
          );
          measured = trial.box?.height;
        } catch (_) {
          measured = null;
        }
        if (measured != null && measured <= height) {
          out.add(
            pw.Inseparable(
              child: pw.Column(
                mainAxisSize: pw.MainAxisSize.min,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: group,
              ),
            ),
          );
        } else {
          out.addAll(group);
        }
      }
      group = [];
    }

    for (final item in items) {
      if (item is PdfSectionStart) flush();
      group.add(item);
    }
    flush();
    return out;
  }

  /// An empty square to tick by hand.
  static pw.Widget tickBox({double size = 11}) => pw.Container(
    width: size,
    height: size,
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: darkBlue, width: 0.9),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(1.5)),
    ),
  );

  /// A table cell.
  static pw.Widget cell(
    String text, {
    bool bold = false,
    double size = 10,
    PdfColor? color,
    pw.TextAlign align = pw.TextAlign.left,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
    child: pw.Text(
      clean(text),
      textAlign: align,
      style: pw.TextStyle(
        fontSize: size,
        fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: color,
      ),
    ),
  );

  /// A table's header row: white text on blue.
  static pw.TableRow headerRow(List<String> labels, {double size = 9.5}) =>
      pw.TableRow(
        // Shown again at the top of the next page if the table runs on.
        repeat: true,
        decoration: pw.BoxDecoration(color: blue),
        children: [
          for (final label in labels)
            cell(label, bold: true, size: size, color: PdfColors.white),
        ],
      );
}

/// Marks where a section of a printout starts, for [PdfStyle.keepSections].
class PdfSectionStart extends pw.StatelessWidget {
  PdfSectionStart(this.child);

  final pw.Widget child;

  @override
  pw.Widget build(pw.Context context) => child;
}
