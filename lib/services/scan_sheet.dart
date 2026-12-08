import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'cloud/ai_relay.dart';
import 'ollama_classifier.dart';
import 'pdf_style.dart';

/// What every printout that's filled in by hand and scanned back in shares:
/// the scanner marks around the page, the warning to keep them clean, and
/// reading a photo with the AI on this computer or the troop's computer.
class ScanSheet {
  ScanSheet._();

  /// How far the marks are from the paper's edge: far enough in that a
  /// printer doesn't cut them off (most can't print the outer quarter inch).
  static const double inset = 26;

  /// The local Ollama model that can read pictures. It's asked to answer
  /// straight away: reading a page then takes a second or two on a
  /// graphics card, where qwen3-vl:8b thought for 7 to 30 seconds first
  /// (it ignores being told not to) and read no better.
  static const String model = 'qwen3.5';

  /// How long Ollama keeps the model loaded after a page, so the next page
  /// or the next scan doesn't wait for it to load again.
  static const String keepAlive = '30m';

  /// Photos are shrunk to this many pixels on their long side: enough to
  /// read handwriting, and small enough to send to the troop computer.
  static const int photoSize = 1600;

  /// How long reading one page may take.
  static const Duration readTime = Duration(minutes: 5);

  /// Tries at reading a page: the model sometimes thinks in circles until
  /// it runs out of room, and a second try usually goes straight through.
  static const int tries = 3;

  /// Settings for the model: no randomness, room for a page and its
  /// answer, and a limit on how long it can go on.
  static Map<String, dynamic> options() => {
    'temperature': 0,
    // A photo is about 2,200 tokens; a page's answer is a few hundred.
    // More room than needed only takes graphics memory, which can push
    // part of the model onto the much slower processor.
    'num_ctx': 8192,
    'num_predict': 3000,
  };

  /// Added to each prompt, asking the model to answer without thinking it
  /// through first (it can ignore the request setting alone).
  static const String noThinking = ' /no_think';

  /// A letter page with the marks, and margins that keep clear of them.
  static pw.PageTheme pageTheme({
    pw.EdgeInsets margin = const pw.EdgeInsets.fromLTRB(58, 56, 58, 50),
  }) => pw.PageTheme(
    pageFormat: PdfPageFormat.letter,
    margin: margin,
    buildForeground: (_) =>
        pw.FullPage(ignoreMargins: true, child: pw.CustomPaint(painter: marks)),
  );

  /// The red line telling Scouts to keep off the marks.
  static pw.Widget warning() => pw.Text(
    'Only write inside the boxes. Do NOT draw, write or color on the marks '
    'around the edges of the page: the scanner needs them clean.',
    style: pw.TextStyle(
      fontSize: 9.5,
      fontWeight: pw.FontWeight.bold,
      color: PdfStyle.red,
    ),
  );

  /// Scanner-style marks around the page: a square target in each corner
  /// (the bottom right one smaller, so which way is up is clear), a dashed
  /// timing strip along the top and bottom, compass targets halfway along
  /// each edge (the top one points north), and a ruler down each side. The
  /// app doesn't need them, but they help line up a photo.
  static void marks(PdfGraphics canvas, PdfPoint size) {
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

  /// For tests: answers instead of Ollama.
  static http.Client? clientForTests;

  /// Starts loading the model on this device's Ollama, if it has one, while
  /// the leader is still taking photos. Loading can take longer than
  /// reading the page. Nothing happens without Ollama here.
  static void warmUp({String host = OllamaTypeClassifier.defaultHost}) {
    if (clientForTests != null) return;
    final client = http.Client();
    unawaited(
      client
          .post(
            Uri.parse('$host/api/generate'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'model': model, 'keep_alive': keepAlive}),
          )
          .timeout(const Duration(minutes: 2))
          .then((_) {}, onError: (Object _) {})
          .whenComplete(client.close),
    );
  }

  /// Sends [body] (an Ollama /api/generate request with a photo) to the
  /// local Ollama, or to the troop computer when this device doesn't have
  /// it, and gives back the answer's text.
  static Future<({String? answer, AiTrouble trouble})> read(
    Map<String, dynamic> body, {
    required String kind,
    required String label,
    String host = OllamaTypeClassifier.defaultHost,
    int firstSeed = 0,
  }) async {
    var result = (answer: null as String?, trouble: AiTrouble.failed);
    for (var attempt = 0; attempt < tries; attempt++) {
      final options = {
        ...?(body['options'] as Map?),
        'seed': firstSeed + attempt,
      };
      result = await _readOnce(
        {...body, 'options': options},
        kind: kind,
        label: label,
        host: host,
      );
      // Only an empty answer is worth another go; an error or an off
      // computer won't change.
      final empty =
          result.trouble == AiTrouble.none &&
          (result.answer ?? '').trim().isEmpty;
      if (!empty) return result;
    }
    return (answer: null, trouble: AiTrouble.failed);
  }

  static Future<({String? answer, AiTrouble trouble})> _readOnce(
    Map<String, dynamic> body, {
    required String kind,
    required String label,
    required String host,
  }) async {
    final client = clientForTests ?? http.Client();
    try {
      final response = await client
          .post(
            Uri.parse('$host/api/generate'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(readTime);
      if (response.statusCode != 200) {
        return (answer: null, trouble: AiTrouble.failed);
      }
      final decoded = jsonDecode(response.body);
      final text = decoded is Map ? decoded['response'] : null;
      return text is String
          ? (answer: text, trouble: AiTrouble.none)
          : (answer: null, trouble: AiTrouble.failed);
    } on TimeoutException {
      return (answer: null, trouble: AiTrouble.tooSlow);
    } catch (_) {
      // Not on this device; try the troop computer below.
    } finally {
      if (clientForTests == null) client.close();
    }
    final relayed = await AiRelay.run(
      kind: kind,
      label: label,
      body: body,
      wait: readTime,
    );
    return (answer: relayed.text, trouble: relayed.trouble);
  }
}
