import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/event_group.dart';
import 'pdf_fonts.dart';
import 'pdf_style.dart';
import 'skit_service.dart';

/// The kinds of thing in a campfire program.
enum ActKind {
  opening('Opening'),
  song('Song'),
  skit('Skit'),
  cheer('Cheer'),
  runOn('Run-on'),
  story('Story'),
  minute("Scoutmaster's Minute"),
  closing('Closing');

  const ActKind(this.label);
  final String label;

  static ActKind named(String? name) =>
      values.where((kind) => kind.name == name).firstOrNull ?? song;
}

/// One thing in the program.
class CampfireAct {
  const CampfireAct({
    required this.id,
    required this.kind,
    this.title = '',
    this.by = '',
    this.minutes = 3,
    this.notes = '',
    this.skit,
  });

  final String id;
  final ActKind kind;
  final String title;

  /// Who does it: a patrol, or someone like "Senior Patrol Leader".
  final String by;
  final int minutes;
  final String notes;

  /// For a skit act: the script, if the skit generator wrote one.
  final Skit? skit;

  /// What the emcee calls it.
  String get name => title.isNotEmpty ? title : skit?.title ?? kind.label;

  CampfireAct copyWith({
    ActKind? kind,
    String? title,
    String? by,
    int? minutes,
    String? notes,
    Skit? Function()? skit,
  }) => CampfireAct(
    id: id,
    kind: kind ?? this.kind,
    title: title ?? this.title,
    by: by ?? this.by,
    minutes: minutes ?? this.minutes,
    notes: notes ?? this.notes,
    skit: skit == null ? this.skit : skit(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'title': title,
    'by': by,
    'minutes': minutes,
    'notes': notes,
    if (skit != null) 'skit': skit!.toJson(),
  };

  static CampfireAct? fromJson(Object? json) {
    if (json is! Map) return null;
    return CampfireAct(
      id: json['id']?.toString() ?? '',
      kind: ActKind.named(json['kind']?.toString()),
      title: json['title']?.toString() ?? '',
      by: json['by']?.toString() ?? '',
      minutes: int.tryParse('${json['minutes']}') ?? 3,
      notes: json['notes']?.toString() ?? '',
      skit: Skit.fromJson(json['skit']),
    );
  }
}

/// Campfire programs, one per event, shared with the troop.
class CampfireService {
  CampfireService._();

  static const String key = 'campfire_programs';

  static Future<Map<String, dynamic>> _all() async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } on FormatException {
      return {};
    }
  }

  /// The program for [eventId], or null if none has been made.
  static Future<List<CampfireAct>?> load(String eventId) async {
    final saved = (await _all())[eventId];
    if (saved is! List) return null;
    return [for (final act in saved) ?CampfireAct.fromJson(act)];
  }

  static Future<void> save(String eventId, List<CampfireAct> acts) async {
    final all = await _all();
    all[eventId] = [for (final act in acts) act.toJson()];
    await (await SharedPreferences.getInstance()).setString(
      key,
      jsonEncode(all),
    );
  }

  /// A usual campfire: the SPL opens, each patrol gets a skit, songs and
  /// cheers in between, a story, then the Scoutmaster's Minute and the
  /// closing. Patrols take turns.
  static List<CampfireAct> template(List<String> patrols) {
    // Each patrol does one skit; cheers, run-ons and songs go round the
    // patrols separately, starting with the next patrol along.
    var turn = 1;
    String next() => patrols.isEmpty ? '' : patrols[turn++ % patrols.length];
    var count = 0;
    CampfireAct act(ActKind kind, {String by = '', int minutes = 3}) =>
        CampfireAct(id: 'a${count++}', kind: kind, by: by, minutes: minutes);
    final skits = patrols.isEmpty ? 2 : patrols.length;
    return [
      act(ActKind.opening, by: 'Senior Patrol Leader', minutes: 2),
      act(ActKind.song, by: 'Everyone'),
      for (var i = 0; i < skits; i++) ...[
        act(ActKind.skit, by: patrols.isEmpty ? '' : patrols[i], minutes: 4),
        if (i.isEven)
          act(ActKind.cheer, by: next(), minutes: 1)
        else
          act(ActKind.runOn, by: next(), minutes: 1),
        if (i == skits ~/ 2) act(ActKind.song, by: next()),
      ],
      act(ActKind.story, by: next(), minutes: 5),
      act(ActKind.song, by: 'Everyone', minutes: 3),
      act(ActKind.minute, by: 'Scoutmaster', minutes: 3),
      act(ActKind.closing, by: 'Senior Patrol Leader', minutes: 2),
    ];
  }

  static int totalMinutes(List<CampfireAct> acts) =>
      acts.fold(0, (sum, act) => sum + act.minutes);

  /// The emcee's running order, then any skit scripts on their own pages
  /// so they can be handed to the patrols.
  static Future<Uint8List> buildPdf({
    required EventGroup group,
    required List<CampfireAct> acts,
    required String troopName,
    Uint8List? logoBytes,
  }) async {
    final doc = pw.Document(theme: await PdfFonts.theme());
    final clean = PdfStyle.clean;
    final total = totalMinutes(acts);
    const cellStyle = pw.TextStyle(fontSize: 10.5);
    final bold = pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold);
    // When each act starts, in minutes from the opening.
    final starts = <int>[];
    var clock = 0;
    for (final act in acts) {
      starts.add(clock);
      clock += act.minutes;
    }
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(40),
        header: (context) => context.pageNumber == 1
            ? PdfStyle.header(
                troopName: troopName,
                title: 'Campfire Program',
                detail:
                    '${group.first.title}  |  ${group.dateLabel}  |  about '
                    '$total minutes',
                logoBytes: logoBytes,
              )
            : pw.SizedBox(),
        footer: (context) => PdfStyle.footer(context, 'Campfire Program'),
        build: (context) => [
          pw.Table(
            border: pw.TableBorder(
              horizontalInside: pw.BorderSide(color: PdfStyle.line, width: 0.5),
              bottom: pw.BorderSide(color: PdfStyle.line, width: 0.5),
            ),
            columnWidths: const {
              0: pw.FixedColumnWidth(26),
              1: pw.FixedColumnWidth(44),
              2: pw.FlexColumnWidth(3),
              3: pw.FlexColumnWidth(2),
              4: pw.FixedColumnWidth(40),
            },
            children: [
              pw.TableRow(
                repeat: true,
                decoration: pw.BoxDecoration(color: PdfStyle.blue),
                children: [
                  for (final heading in ['', 'Starts', 'What', 'Who', 'Done'])
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(5),
                      child: pw.Text(
                        heading,
                        style: pw.TextStyle(
                          color: PdfColors.white,
                          fontWeight: pw.FontWeight.bold,
                          fontSize: 9.5,
                        ),
                      ),
                    ),
                ],
              ),
              for (var i = 0; i < acts.length; i++)
                pw.TableRow(
                  verticalAlignment: pw.TableCellVerticalAlignment.middle,
                  decoration: i.isOdd
                      ? pw.BoxDecoration(color: PdfStyle.tan)
                      : null,
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(5),
                      child: pw.Text('${i + 1}', style: bold),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(5),
                      child: pw.Text(
                        '+${starts[i]} min',
                        style: pw.TextStyle(fontSize: 9, color: PdfStyle.grey),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(5),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            clean(
                              acts[i].name == acts[i].kind.label
                                  ? acts[i].kind.label
                                  : '${acts[i].kind.label}: ${acts[i].name}',
                            ),
                            style: bold,
                          ),
                          if (acts[i].notes.isNotEmpty)
                            pw.Text(
                              clean(acts[i].notes),
                              style: pw.TextStyle(
                                fontSize: 9,
                                color: PdfStyle.grey,
                              ),
                            ),
                        ],
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(5),
                      child: pw.Text(clean(acts[i].by), style: cellStyle),
                    ),
                    pw.Center(child: PdfStyle.tickBox(size: 12)),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            'Emcee: keep it moving. Applause and a cheer after every act. Skits '
            'are checked by a leader beforehand.',
            style: pw.TextStyle(fontSize: 9, color: PdfStyle.grey),
          ),
          for (final act in acts)
            if (act.skit != null) ...[pw.NewPage(), ..._script(act)],
        ],
      ),
    );
    return doc.save();
  }

  static List<pw.Widget> _script(CampfireAct act) {
    final skit = act.skit!;
    final clean = PdfStyle.clean;
    return [
      pw.Text(
        clean(skit.title),
        style: pw.TextStyle(
          fontSize: 18,
          fontWeight: pw.FontWeight.bold,
          color: PdfStyle.darkBlue,
        ),
      ),
      pw.Text(
        clean(
          [
            'Skit',
            if (act.by.isNotEmpty) 'by ${act.by}',
            'about ${act.minutes} minutes',
          ].join('  |  '),
        ),
        style: pw.TextStyle(fontSize: 10, color: PdfStyle.grey),
      ),
      pw.SizedBox(height: 6),
      if (skit.cast.isNotEmpty) pw.Text(clean('Cast: ${skit.cast.join(', ')}')),
      if (skit.props.isNotEmpty)
        pw.Text(clean('Props: ${skit.props.join(', ')}')),
      if (skit.setup.isNotEmpty) ...[
        pw.SizedBox(height: 4),
        pw.Text(
          clean('Setup: ${skit.setup}'),
          style: pw.TextStyle(fontStyle: pw.FontStyle.italic),
        ),
      ],
      pw.SizedBox(height: 8),
      for (final line in skit.lines)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 4),
          child: pw.RichText(
            text: pw.TextSpan(
              children: [
                if (line.who.isNotEmpty)
                  pw.TextSpan(
                    text: '${clean(line.who).toUpperCase()}:  ',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      color: PdfStyle.blue,
                    ),
                  ),
                pw.TextSpan(text: clean(line.line)),
              ],
            ),
          ),
        ),
      if (skit.ending.isNotEmpty) ...[
        pw.SizedBox(height: 6),
        pw.Text(
          clean('Ending: ${skit.ending}'),
          style: pw.TextStyle(fontStyle: pw.FontStyle.italic),
        ),
      ],
    ];
  }
}
