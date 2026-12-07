import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:zxing2/qrcode.dart';

import 'gear_service.dart';
import 'pdf_fonts.dart';
import 'pdf_style.dart';

/// QR stickers for the troop's gear, and reading one from a photo. The QR
/// code is read on the device itself; nothing is sent anywhere.
class GearLabelService {
  GearLabelService._();

  static const String _prefix = 'TROOPGEAR:';

  /// What a gear item's QR code says.
  static String codeFor(GearItem item) => '$_prefix${item.id}';

  /// The gear id in a scanned code, or null if it isn't one of ours.
  static String? idIn(String code) =>
      code.startsWith(_prefix) ? code.substring(_prefix.length) : null;

  /// A sheet of labels, three across and four down: a QR code, the gear's
  /// name and its category.
  static Future<Uint8List> buildPdf({
    required List<GearItem> items,
    required String troopName,
  }) async {
    final doc = pw.Document(theme: await PdfFonts.theme());
    pw.Widget label(GearItem item) => pw.Container(
      margin: const pw.EdgeInsets.all(5),
      padding: const pw.EdgeInsets.all(6),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfStyle.line, width: 0.6),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Column(
        children: [
          pw.Text(
            PdfStyle.clean(troopName.isEmpty ? 'TROOP GEAR' : troopName)
                .toUpperCase(),
            style: pw.TextStyle(
              fontSize: 6.5,
              letterSpacing: 1,
              color: PdfStyle.grey,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.BarcodeWidget(
            barcode: pw.Barcode.qrCode(),
            data: codeFor(item),
            width: 92,
            height: 92,
          ),
          pw.SizedBox(height: 5),
          pw.Text(
            PdfStyle.clean(item.name),
            textAlign: pw.TextAlign.center,
            maxLines: 2,
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: PdfStyle.darkBlue,
            ),
          ),
          if (item.category.isNotEmpty)
            pw.Text(
              PdfStyle.clean(item.category),
              style: pw.TextStyle(fontSize: 8, color: PdfStyle.grey),
            ),
          pw.Spacer(),
          pw.Text(
            'Scan in Troop Manager > Gear & Trailer',
            style: pw.TextStyle(fontSize: 6, color: PdfStyle.grey),
          ),
        ],
      ),
    );

    const perRow = 3;
    const perPage = perRow * 4;
    for (var start = 0; start < items.length; start += perPage) {
      final page = items.skip(start).take(perPage).toList();
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.all(30),
          build: (context) => pw.Column(
            children: [
              for (var row = 0; row * perRow < page.length; row++)
                pw.Expanded(
                  child: pw.Row(
                    children: [
                      for (var col = 0; col < perRow; col++)
                        pw.Expanded(
                          child: row * perRow + col < page.length
                              ? label(page[row * perRow + col])
                              : pw.SizedBox(),
                        ),
                    ],
                  ),
                ),
              // Keep the rows the same height on a part-full page.
              for (var row = (page.length / perRow).ceil(); row < 4; row++)
                pw.Expanded(child: pw.SizedBox()),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }

  /// The text of a QR code in [photo], or null if none could be read.
  static Future<String?> readCode(Uint8List photo) async {
    // Shrunk first: a QR code doesn't need a full-size photo, and it's
    // much quicker to search.
    for (final size in [1000, 1600, 700]) {
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(photo),
        getTargetSize: (width, height) {
          final scale = size / (width > height ? width : height);
          return ui.TargetImageSize(
            width: scale >= 1 ? width : (width * scale).round(),
          );
        },
      );
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final width = image.width;
      final height = image.height;
      image.dispose();
      codec.dispose();
      final text = decodePixels(rgba!.buffer.asInt32List(), width, height);
      if (text != null) return text;
    }
    return null;
  }

  /// The text of a QR code in an image's pixels (one int per pixel, as
  /// RGBA bytes), or null.
  static String? decodePixels(Int32List pixels, int width, int height) {
    final source = RGBLuminanceSource(width, height, pixels);
    for (final bitmap in [
      BinaryBitmap(HybridBinarizer(source)),
      BinaryBitmap(GlobalHistogramBinarizer(source)),
    ]) {
      try {
        return QRCodeReader()
            .decode(bitmap, hints: DecodeHints()..put(DecodeHintType.tryHarder))
            .text;
      } catch (_) {
        // Not found this way; try the next.
      }
    }
    return null;
  }
}
