import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/event.dart';
import '../utils/app_dates.dart';
import 'pdf_fonts.dart';

class YearCalendarPdfService {
  static final PdfColor _blue = PdfColor.fromInt(0xFF003F87);
  static final PdfColor _darkBlue = PdfColor.fromInt(0xFF003366);
  static final PdfColor _red = PdfColor.fromInt(0xFFCE1126);
  static final PdfColor _grey = PdfColor.fromInt(0xFF515354);

  // Each kind of event gets its own clearly different color, so they're
  // easy to tell apart on paper. All are light enough for dark text.
  static const Map<String, PdfColor> _typeColors = {
    'meeting': PdfColor.fromInt(0xFF6FAEFF), // blue
    'campout': PdfColor.fromInt(0xFF4CC45A), // green
    'camping': PdfColor.fromInt(0xFF4CC45A), // green
    'plc': PdfColor.fromInt(0xFFB98AE6), // purple
    'committee': PdfColor.fromInt(0xFF4FE8E8), // cyan
    'roundtable': PdfColor.fromInt(0xFFFF9033), // orange
    'councilactivity': PdfColor.fromInt(0xFFF66CEE), // magenta
    'oa': PdfColor.fromInt(0xFFFFE31A), // yellow
    'holiday': PdfColor.fromInt(0xFFFF6066), // red
    'specialevent': PdfColor.fromInt(0xFFF4F4F4), // white
    'event': PdfColor.fromInt(0xFFF4F4F4), // white
    'courtofhonor': PdfColor.fromInt(0xFFC2F51F), // lime
    'elections': PdfColor.fromInt(0xFFFFC2C2), // pink
    'nomeeting': PdfColor.fromInt(0xFFA8A8A8), // grey
    'serviceproject': PdfColor.fromInt(0xFFD4A26A), // brown
    'advancement': PdfColor.fromInt(0xFFFFDAB0), // peach
    'swim': PdfColor.fromInt(0xFFADFFC9), // mint
  };
  static final PdfColor _typeFallback = PdfColor.fromInt(0xFFEAEAE6);

  /// Splits [size] into one diagonal band per color, each color once and
  /// each band the same area, so none ends up a sliver in a corner.
  static void _stripes(
    PdfGraphics canvas,
    PdfPoint size,
    List<PdfColor> colors,
  ) {
    final w = size.x;
    final h = size.y;
    // Bands run at 45 degrees. A point (x, y) is in the band holding
    // x - y, which goes from -h (top left) to w (bottom right).
    double areaBelow(double c) {
      // Area of the box where x - y < c.
      var area = 0.0;
      const slices = 60;
      for (var i = 0; i < slices; i++) {
        final y = h * (i + 0.5) / slices;
        area += (c + y).clamp(0.0, w) * h / slices;
      }
      return area;
    }

    double cutFor(double area) {
      var low = -h;
      var high = w;
      for (var i = 0; i < 30; i++) {
        final middle = (low + high) / 2;
        if (areaBelow(middle) < area) {
          low = middle;
        } else {
          high = middle;
        }
      }
      return (low + high) / 2;
    }

    final total = w * h;
    final cuts = [
      -h - 1,
      for (var i = 1; i < colors.length; i++) cutFor(total * i / colors.length),
      w + 1,
    ];
    canvas
      ..saveContext()
      ..drawRect(0, 0, w, h)
      ..clipPath();
    for (var i = 0; i < colors.length; i++) {
      final from = cuts[i];
      final to = cuts[i + 1];
      canvas
        ..moveTo(from, 0)
        ..lineTo(to, 0)
        ..lineTo(to + h, h)
        ..lineTo(from + h, h)
        ..closePath()
        ..setFillColor(colors[i])
        ..fillPath();
    }
    canvas.restoreContext();
  }

  static PdfColor _typeColor(String type) {
    final normalized = type.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return _typeColors[normalized] ?? _typeFallback;
  }

  static const List<String> _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static const List<String> _shortMonths = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  static const List<String> _letters = ['S', 'M', 'T', 'W', 'T', 'F', 'S'];

  static Future<Uint8List> buildYearCalendar({
    required int year,
    required String troopName,
    Uint8List? logoBytes,
    List<Event> events = const [],
  }) async {
    final yearEvents =
        events.where((e) => e.date != null && e.date!.year == year).toList()
          ..sort((a, b) => a.date!.compareTo(b.date!));
    final byDay = <String, List<Event>>{};
    for (final event in yearEvents) {
      byDay
          .putIfAbsent(AppDates.dayKey(event.date!), () => <Event>[])
          .add(event);
    }

    final doc = pw.Document(theme: await PdfFonts.theme());
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(24),
        build: (_) => pw.Column(
          children: [
            _header(troopName, year, logoBytes),
            pw.SizedBox(height: 10),
            pw.Expanded(child: _yearGrid(year, byDay)),
            pw.SizedBox(height: 4),
            _legend(yearEvents),
            pw.SizedBox(height: 4),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Generated by Troop Manager · Scouting America',
                  style: pw.TextStyle(fontSize: 7, color: _grey),
                ),
                pw.Text(
                  '$year Program Calendar',
                  style: pw.TextStyle(fontSize: 7, color: _grey),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (yearEvents.isNotEmpty) {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.all(24),
          build: (_) => _eventListSections(year, yearEvents),
        ),
      );
    }

    return doc.save();
  }

  static List<pw.Widget> _eventListSections(int year, List<Event> events) {
    final widgets = <pw.Widget>[
      pw.Text(
        '$year Events List',
        style: pw.TextStyle(
          fontSize: 15,
          fontWeight: pw.FontWeight.bold,
          color: _blue,
        ),
      ),
      pw.SizedBox(height: 3),
      pw.Text(
        '${events.length} events · days colored by event type on the calendar',
        style: pw.TextStyle(fontSize: 8, color: _grey),
      ),
      pw.SizedBox(height: 8),
    ];

    for (var month = 1; month <= 12; month++) {
      final monthEvents = events.where((e) => e.date!.month == month).toList();
      if (monthEvents.isEmpty) continue;
      widgets.add(
        pw.Text(
          _months[month - 1],
          style: pw.TextStyle(
            fontSize: 11,
            fontWeight: pw.FontWeight.bold,
            color: _darkBlue,
          ),
        ),
      );
      widgets.add(pw.SizedBox(height: 3));
      widgets.add(_eventsTable(monthEvents));
      widgets.add(pw.SizedBox(height: 8));
    }
    return widgets;
  }

  static pw.Widget _eventsTable(List<Event> events) {
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.4),
      columnWidths: const {
        0: pw.FixedColumnWidth(46),
        1: pw.FlexColumnWidth(3),
        2: pw.FlexColumnWidth(1.4),
        3: pw.FlexColumnWidth(2),
      },
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          children: [
            _cell('Date', bold: true),
            _cell('Event', bold: true),
            _cell('Type', bold: true),
            _cell('Description', bold: true),
          ],
        ),
        for (final event in events)
          pw.TableRow(
            children: [
              _cell(_dateLabel(event.date!)),
              _cell(event.title, bold: true),
              _cell(event.type, background: _typeColor(event.type)),
              _cell(event.description),
            ],
          ),
      ],
    );
  }

  static pw.Widget _cell(
    String text, {
    bool bold = false,
    PdfColor? background,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
      alignment: pw.Alignment.centerLeft,
      decoration: background != null
          ? pw.BoxDecoration(color: background)
          : null,
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  static String _dateLabel(DateTime date) =>
      '${_shortMonths[date.month - 1]} ${date.day}';

  static pw.Widget _header(String troopName, int year, Uint8List? logoBytes) {
    return pw.Row(
      children: [
        if (logoBytes != null) ...[
          pw.ClipOval(
            child: pw.Image(
              pw.MemoryImage(logoBytes),
              width: 34,
              height: 34,
              fit: pw.BoxFit.cover,
            ),
          ),
          pw.SizedBox(width: 10),
        ],
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                troopName,
                style: pw.TextStyle(
                  fontSize: 19,
                  fontWeight: pw.FontWeight.bold,
                  color: _blue,
                ),
              ),
              pw.Text(
                'Troop Program Calendar',
                style: pw.TextStyle(fontSize: 9, color: _grey),
              ),
            ],
          ),
        ),
        pw.Text(
          '$year',
          style: pw.TextStyle(
            fontSize: 22,
            fontWeight: pw.FontWeight.bold,
            color: _red,
          ),
        ),
      ],
    );
  }

  static pw.Widget _legend(List<Event> events) {
    final counts = <String, int>{};
    for (final event in events) {
      final type = event.type.isEmpty ? 'Unlabeled' : event.type;
      counts[type] = (counts[type] ?? 0) + 1;
    }
    if (counts.isEmpty) return pw.SizedBox.shrink();
    final entries = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return pw.Wrap(
      spacing: 6,
      runSpacing: 3,
      children: [
        for (final entry in entries)
          pw.Row(
            mainAxisSize: pw.MainAxisSize.min,
            children: [
              pw.Container(
                width: 8,
                height: 8,
                decoration: pw.BoxDecoration(
                  color: _typeColor(entry.key),
                  border: pw.Border.all(color: PdfColors.grey600, width: 0.4),
                  borderRadius: pw.BorderRadius.all(pw.Radius.circular(2)),
                ),
              ),
              pw.SizedBox(width: 3),
              pw.Text(
                '${entry.key} (${entry.value})',
                style: pw.TextStyle(fontSize: 7, color: _grey),
              ),
            ],
          ),
      ],
    );
  }

  static pw.Widget _yearGrid(int year, Map<String, List<Event>> byDay) {
    return pw.Column(
      children: List.generate(4, (r) {
        return pw.Expanded(
          child: pw.Row(
            children: List.generate(3, (c) {
              final month = r * 3 + c + 1;
              return pw.Expanded(
                child: pw.Padding(
                  padding: const pw.EdgeInsets.all(2),
                  child: _monthColumn(year, month, byDay),
                ),
              );
            }),
          ),
        );
      }),
    );
  }

  static pw.Widget _monthColumn(
    int year,
    int month,
    Map<String, List<Event>> byDay,
  ) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Container(
          color: _blue,
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          alignment: pw.Alignment.center,
          child: pw.Text(
            _months[month - 1],
            style: pw.TextStyle(
              fontSize: 8,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
              letterSpacing: 0.4,
            ),
          ),
        ),
        pw.SizedBox(height: 1.5),
        _monthTable(year, month, byDay),
      ],
    );
  }

  static pw.Widget _monthTable(
    int year,
    int month,
    Map<String, List<Event>> byDay,
  ) {
    final first = DateTime(year, month, 1);
    final startCol = first.weekday % 7;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final weeks = ((startCol + daysInMonth) / 7).ceil();

    final cells = <int?>[...List<int?>.filled(startCol, null)];
    for (var day = 1; day <= daysInMonth; day++) {
      cells.add(day);
    }
    while (cells.length < weeks * 7) {
      cells.add(null);
    }

    final rows = <pw.TableRow>[
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: List.generate(7, (i) {
          return pw.Container(
            height: 10,
            alignment: pw.Alignment.center,
            child: pw.Text(
              _letters[i],
              style: pw.TextStyle(
                fontSize: 6,
                fontWeight: pw.FontWeight.bold,
                color: _darkBlue,
              ),
            ),
          );
        }),
      ),
    ];

    for (var w = 0; w < weeks; w++) {
      rows.add(
        pw.TableRow(
          children: List.generate(7, (col) {
            final day = cells[w * 7 + col];
            if (day == null) {
              return pw.Container(height: 14);
            }
            final date = DateTime(year, month, day);
            final dayEvents = byDay[AppDates.dayKey(date)];
            final isEvent = dayEvents != null && dayEvents.isNotEmpty;
            // Each different kind of event that day, in order.
            final colors = <PdfColor>[];
            for (final event in dayEvents ?? const <Event>[]) {
              final color = _typeColor(event.type);
              if (!colors.contains(color)) colors.add(color);
            }
            final number = pw.Text(
              '$day',
              style: pw.TextStyle(
                fontSize: 6,
                fontWeight: isEvent ? pw.FontWeight.bold : pw.FontWeight.normal,
                color: isEvent ? _darkBlue : PdfColors.black,
              ),
            );
            if (colors.length > 1) {
              // Several kinds of event: a diagonal band of each one's color.
              return pw.SizedBox(
                height: 14,
                child: pw.Stack(
                  alignment: pw.Alignment.center,
                  children: [
                    pw.Positioned.fill(
                      child: pw.CustomPaint(
                        painter: (canvas, size) =>
                            _stripes(canvas, size, colors),
                      ),
                    ),
                    // A small white patch keeps the number readable.
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: const pw.BoxDecoration(
                        color: PdfColors.white,
                        borderRadius: pw.BorderRadius.all(
                          pw.Radius.circular(2),
                        ),
                      ),
                      child: number,
                    ),
                  ],
                ),
              );
            }
            return pw.Container(
              height: 14,
              alignment: pw.Alignment.center,
              decoration: colors.isNotEmpty
                  ? pw.BoxDecoration(color: colors.single)
                  : null,
              child: number,
            );
          }),
        ),
      );
    }

    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey, width: 0.3),
      children: rows,
    );
  }
}
