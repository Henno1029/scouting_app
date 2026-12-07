import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'pdf_fonts.dart';
import 'pdf_style.dart';

/// What kind of block a piece of the guide is.
enum GuideBlockKind { text, steps, bullets, warning, tip }

/// A paragraph, a list or a call-out in the guide. Text marks **bold** with
/// double stars.
class GuideBlock {
  const GuideBlock.text(this.text)
    : kind = GuideBlockKind.text,
      lines = const [];
  const GuideBlock.steps(this.lines) : kind = GuideBlockKind.steps, text = '';
  const GuideBlock.bullets(this.lines)
    : kind = GuideBlockKind.bullets,
      text = '';
  const GuideBlock.warning(this.text)
    : kind = GuideBlockKind.warning,
      lines = const [];
  const GuideBlock.tip(this.text) : kind = GuideBlockKind.tip, lines = const [];

  final GuideBlockKind kind;
  final String text;
  final List<String> lines;
}

class GuideSection {
  const GuideSection(this.title, this.blocks);

  final String title;
  final List<GuideBlock> blocks;
}

/// The guide for the troop's adult leaders, shown in the app and printed
/// from it, so both always say the same thing.
class LeaderGuide {
  LeaderGuide._();

  static const String title = 'Troop Manager: Leader Guide';
  static const String address = 'troop-manager-welle.web.app';

  static const List<GuideSection> sections = [
    GuideSection('1. Getting in', [
      GuideBlock.steps([
        'Open **$address** and **create an account** with your email and a '
            'password. On a phone, add it to your home screen to open it '
            'like an app.',
        'Tap **Join a troop** and type the **join code** from the troop\'s '
            'Admin.',
        'Pick who you are: a **Parent** (and which Scouts are yours), a '
            '**Scout** (and which one you are) or an **Adult leader**. An '
            'Admin can change it later on **Troop Members**.',
        'Parents and Scouts see the calendar and only their own Scouts\' '
            'records. An adult leader sees everything once an Admin taps '
            '**Confirm** next to their name on **Troop Members**.',
        'You start as a **Viewer** (can look but not change). An Admin can '
            'make you an **Editor** (can change things and sees everything) '
            'or an **Admin** (also manages members).',
      ]),
      GuideBlock.warning(
        'Anyone with the join code can say they are a parent of any Scout. '
        'Only give it to the troop\'s own families and leaders, never post '
        'it, check **Troop Members** after people join, and remove anyone '
        'who leaves the troop.',
      ),
      GuideBlock.text(
        'A family\'s copy is updated by an Editor\'s or Admin\'s device, so '
        'new parents see their Scout the next time a leader opens the app.',
      ),
      GuideBlock.text(
        'Forgot your password? Tap **Forgot password?** on the sign-in page.',
      ),
    ]),
    GuideSection('2. At every meeting', [
      GuideBlock.bullets([
        '**Attendance on a phone:** Home > **Take Attendance**. Today\'s '
            'meeting is already picked. Tap each Scout who is there, then '
            '**Save attendance**.',
        '**On paper:** the **printer** on Take Attendance prints a sign-in '
            'sheet. Afterwards tap the **scanner** and photograph each page. '
            'Scouts with a mark get ticked; check them, then save.',
        '**Patrol Points:** Home > **Patrol Points**. Give points for '
            'uniforms, inspections and good turns; attendance counts by '
            'itself. The leading patrol\'s flag flies over the campsite.',
      ]),
    ]),
    GuideSection('3. Getting ready for a campout', [
      GuideBlock.text(
        'Home > **Event Page** > the campout (or hike). Its page has '
        'everything:',
      ),
      GuideBlock.bullets([
        '**Weather** (near the top): the forecast shows up about two weeks '
            'ahead, with warnings for cold nights, rain, wind and storms. If '
            'it finds the wrong place, tap the pin and type the nearest town '
            'and state.',
        '**Permission slips** card: **Print slips** makes one for each Scout '
            'going. Scan the signed stack and the Slip (and Paid) boxes tick '
            'themselves; it then shows who is still missing.',
        '**Health forms:** a red card warns about Scouts going whose medical '
            'form is missing or will have run out (Part C too for events '
            'over 72 hours). Keep the dates on Home > **Health Forms**; the '
            'home page also warns a month before a form runs out.',
        '**Packing list** (on **Plan and share**): made from the season, '
            'the nights and the forecast. Add your own items, then print it '
            'for families.',
        '**Meal plan:** print **blank worksheets** for each patrol, scan '
            'them back in, check what was read, then print the plan and '
            'duty roster.',
        '**Campfire program** (on **Plan and share**): put the acts in '
            'order, give each to a patrol, and let the **skit generator** '
            'write a Scout-safe skit. Print the order (with the scripts) for '
            'the emcee. The generator is also on Home > **Skit Generator**.',
      ]),
    ]),
    GuideSection('4. Gear', [
      GuideBlock.text(
        'Home > **Gear & Trailer**. **Print QR labels** and stick one on each '
        'tent, stove and box. Then **Scan a label** with a phone to check '
        'gear out, back in, or mark it for repair.',
      ),
    ]),
    GuideSection('5. Advancement and questions', [
      GuideBlock.bullets([
        '**Calculation Page:** pick an event to see which requirements each '
            'Scout there could work on.',
        '**Ask Your Troop:** ask in plain words ("Who needs a swimming '
            'requirement?").',
        '**Upload Data:** Editors bring in new Scoutbook reports, usually '
            'monthly, and **save a backup**.',
      ]),
      GuideBlock.warning(
        'Scoutbook is still the official record. This app helps plan; '
        'leaders decide what gets signed off, and sign-offs go in Scoutbook.',
      ),
    ]),
    GuideSection('6. The troop computer\'s AI', [
      GuideBlock.text(
        'Questions, scanning and skits use an AI on the troop\'s own '
        'computer, never an internet AI service. On a phone they work while '
        'that computer is on (a green dot on **Troop Members**). If it\'s off, '
        'Ask Your Troop can **put your question on queue**, and the answer '
        'comes to the **bell** on the home page.',
      ),
      GuideBlock.tip(
        '**Scanning tips:** lay the page flat in good light and shoot '
        'straight down with all four corner squares showing. Print neatly in '
        'dark pen, and keep marks inside the boxes, never on the marks around '
        'the edges. New to it? Try the **Scanner Challenge** on the Scan Meal '
        'Worksheet screen.',
      ),
    ]),
    GuideSection('7. Who to ask', [
      GuideBlock.text(
        'Something wrong, or need Editor access? Ask the troop\'s Admin: '
        '______________________________',
      ),
    ]),
  ];

  /// [text] split into plain and **bold** pieces.
  static List<(String, bool)> pieces(String text) {
    final parts = text.split('**');
    return [
      for (var i = 0; i < parts.length; i++)
        if (parts[i].isNotEmpty) (parts[i], i.isOdd),
    ];
  }

  /// The guide as a PDF.
  static Future<Uint8List> buildPdf({
    String troopName = '',
    Uint8List? logoBytes,
  }) async {
    final doc = pw.Document(theme: await PdfFonts.theme());
    final ink = PdfColor.fromInt(0xFF232528);

    pw.Widget rich(String text, {PdfColor? color, bool bold = false}) =>
        pw.RichText(
          text: pw.TextSpan(
            style: pw.TextStyle(
              fontSize: 9.6,
              color: color ?? ink,
              fontWeight: bold ? pw.FontWeight.bold : null,
            ),
            children: [
              for (final (piece, strong) in pieces(text))
                pw.TextSpan(
                  text: PdfStyle.clean(piece),
                  style: strong
                      ? pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          color: color ?? PdfStyle.darkBlue,
                        )
                      : null,
                ),
            ],
          ),
        );

    pw.Widget listRow(String marker, String text) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 1.5, left: 4),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 13,
            child: pw.Text(
              marker,
              style: pw.TextStyle(fontSize: 9.6, color: PdfStyle.blue),
            ),
          ),
          pw.Expanded(child: rich(text)),
        ],
      ),
    );

    pw.Widget block(GuideBlock block) => switch (block.kind) {
      GuideBlockKind.text => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: rich(block.text),
      ),
      GuideBlockKind.steps => pw.Column(
        children: [
          for (var i = 0; i < block.lines.length; i++)
            listRow('${i + 1}.', block.lines[i]),
        ],
      ),
      GuideBlockKind.bullets => pw.Column(
        children: [for (final line in block.lines) listRow('-', line)],
      ),
      GuideBlockKind.warning => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: rich(block.text, color: PdfStyle.red, bold: true),
      ),
      GuideBlockKind.tip => pw.Container(
        margin: const pw.EdgeInsets.only(top: 4),
        padding: const pw.EdgeInsets.all(6),
        color: PdfStyle.tan,
        child: rich(block.text),
      ),
    };

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.fromLTRB(44, 36, 44, 30),
        footer: (context) => PdfStyle.footer(context, 'Leader guide'),
        build: (context) =>
            PdfStyle.keepSections(context, width: 524, height: 690, [
              PdfStyle.header(
                troopName: troopName,
                title: title,
                detail: '$address  |  Works on phones and computers',
                logoBytes: logoBytes,
              ),
              for (final section in sections) ...[
                PdfStyle.section(section.title),
                for (final item in section.blocks) block(item),
              ],
            ]),
      ),
    );
    return doc.save();
  }
}
