import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/event_group.dart';
import 'pdf_fonts.dart';
import 'pdf_style.dart';
import 'weather_service.dart';

/// One thing to pack.
typedef PackItem = ({String category, String name});

/// A leader's changes to an event's list: things added, and suggested
/// things taken off.
class PackingChanges {
  const PackingChanges({this.added = const [], this.removed = const {}});

  final List<PackItem> added;
  final Set<String> removed;

  Map<String, dynamic> toJson() => {
    'added': [
      for (final item in added) {'category': item.category, 'name': item.name},
    ],
    'removed': removed.toList(),
  };

  factory PackingChanges.fromJson(Object? json) {
    if (json is! Map) return const PackingChanges();
    return PackingChanges(
      added: [
        for (final item in (json['added'] as List?) ?? const [])
          if (item is Map && '${item['name'] ?? ''}'.trim().isNotEmpty)
            (
              category: '${item['category'] ?? PackingListService.extras}',
              name: '${item['name']}'.trim(),
            ),
      ],
      removed: {
        for (final name in (json['removed'] as List?) ?? const []) '$name',
      },
    );
  }
}

/// What each Scout should bring, worked out from the kind of event, the
/// number of nights, the time of year and the forecast.
class PackingListService {
  PackingListService._();

  static const String key = 'packing_lists';
  static const String extras = 'Also bring';

  /// Categories in the order they're printed.
  static const List<String> categories = [
    'Wear',
    'Clothing',
    'Sleeping',
    'Eating',
    'Ten Essentials',
    'Personal',
    'Weather',
    extras,
  ];

  /// Nights away: 0 for a day trip.
  static int nightsOf(EventGroup group) =>
      DateTime.utc(group.end.year, group.end.month, group.end.day)
          .difference(
            DateTime.utc(group.start.year, group.start.month, group.start.day),
          )
          .inDays;

  static bool _overnight(EventGroup group) {
    final type = group.first.type.toLowerCase().replaceAll(' ', '');
    return nightsOf(group) > 0 || type == 'campout' || type == 'camping';
  }

  /// The suggested list.
  static List<PackItem> suggested(
    EventGroup group, {
    List<DayForecast> forecast = const [],
  }) {
    final overnight = _overnight(group);
    final nights = nightsOf(group) < 1 && overnight ? 1 : nightsOf(group);
    final days = nights + 1;
    final month = group.start.month;
    final low = forecast.isEmpty
        ? null
        : forecast.map((day) => day.low).reduce((a, b) => a < b ? a : b);
    final high = forecast.isEmpty
        ? null
        : forecast.map((day) => day.high).reduce((a, b) => a > b ? a : b);
    final rainy = forecast.any((day) => day.rainChance >= 40 || day.storms);
    final snowy = forecast.any((day) => day.snow);
    // Without a forecast, guess from the month.
    final cold = low != null ? low < 40 : (month >= 11 || month <= 3);
    final freezing = low != null ? low < 32 : (month == 12 || month <= 2);
    final hot = high != null ? high >= 85 : (month >= 6 && month <= 8);
    final wet = forecast.isEmpty ? (month >= 3 && month <= 5) : rainy;

    PackItem item(String category, String name) =>
        (category: category, name: name);
    return [
      item('Wear', 'Class A uniform (for travel)'),
      item('Wear', 'Sturdy closed-toe shoes or hiking boots'),
      if (overnight) ...[
        item(
          'Clothing',
          '${days.clamp(1, 7)} pairs of socks (wool or synthetic)',
        ),
        item('Clothing', '${days.clamp(1, 7)} sets of underwear'),
        item(
          'Clothing',
          '${(days / 2).ceil().clamp(1, 4)} T-shirts (troop shirt)',
        ),
        item('Clothing', 'Pants or shorts'),
        item('Clothing', 'Sleepwear'),
        item('Clothing', 'Camp shoes'),
      ],
      item('Clothing', cold ? 'Warm jacket' : 'Light jacket or fleece'),
      if (cold) ...[
        item('Clothing', 'Warm hat (beanie)'),
        item('Clothing', 'Gloves'),
        item('Clothing', 'Long underwear'),
      ],
      if (overnight) ...[
        item(
          'Sleeping',
          freezing
              ? 'Sleeping bag rated to 0°F to 15°F'
              : cold
              ? 'Sleeping bag rated to 20°F to 30°F'
              : 'Sleeping bag',
        ),
        item(
          'Sleeping',
          'Sleeping pad${freezing ? ' (foam plus inflatable)' : ''}',
        ),
        item('Sleeping', 'Pillow (small)'),
        if (freezing) item('Sleeping', 'Fresh, dry clothes just for sleeping'),
        item('Eating', 'Mess kit: plate, bowl, cup'),
        item('Eating', 'Spoon and fork'),
      ],
      item('Eating', 'Water bottle (1 quart or more)'),
      item('Ten Essentials', 'Pocketknife (with Totin\' Chip)'),
      item('Ten Essentials', 'First aid kit (personal)'),
      item('Ten Essentials', 'Extra clothing'),
      item('Ten Essentials', 'Rain gear'),
      item('Ten Essentials', 'Flashlight or headlamp, extra batteries'),
      item('Ten Essentials', 'Trail food'),
      item('Ten Essentials', 'Matches or fire starters'),
      item('Ten Essentials', 'Sun protection: sunscreen, hat, sunglasses'),
      item('Ten Essentials', 'Map and compass'),
      item('Ten Essentials', 'Whistle'),
      if (overnight) ...[
        item('Personal', 'Toothbrush and toothpaste'),
        item('Personal', 'Soap, comb, deodorant'),
        item('Personal', 'Towel and washcloth'),
      ],
      item('Personal', 'Any medicines (given to a leader)'),
      item('Personal', 'Scout handbook and a pencil'),
      if (wet) ...[
        item('Weather', 'Extra plastic bags to keep clothes dry'),
        item('Weather', 'Extra pair of shoes or boots'),
      ],
      if (snowy) item('Weather', 'Waterproof boots and gaiters'),
      if (hot) ...[
        item('Weather', 'Extra water bottle'),
        item('Weather', 'Wide-brimmed hat'),
        item('Weather', 'Bug spray'),
      ],
    ];
  }

  /// The suggested list, less what leaders took off, plus what they added.
  static List<PackItem> listFor(
    EventGroup group,
    PackingChanges changes, {
    List<DayForecast> forecast = const [],
  }) => [
    for (final item in suggested(group, forecast: forecast))
      if (!changes.removed.contains(item.name)) item,
    ...changes.added,
  ];

  static Future<PackingChanges> load(String eventId) async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null) return const PackingChanges();
    try {
      final decoded = jsonDecode(raw);
      return PackingChanges.fromJson(decoded is Map ? decoded[eventId] : null);
    } on FormatException {
      return const PackingChanges();
    }
  }

  static Future<void> save(String eventId, PackingChanges changes) async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> all = {};
    try {
      final decoded = jsonDecode(prefs.getString(key) ?? '{}');
      if (decoded is Map) all = Map<String, dynamic>.from(decoded);
    } on FormatException {
      // Start again.
    }
    all[eventId] = changes.toJson();
    await prefs.setString(key, jsonEncode(all));
  }

  /// A checklist to hand out, in two columns, with a box to tick for each.
  static Future<Uint8List> buildPdf({
    required EventGroup group,
    required List<PackItem> items,
    required String troopName,
    List<WeatherWarning> warnings = const [],
    Uint8List? logoBytes,
  }) async {
    final doc = pw.Document(theme: await PdfFonts.theme());
    final clean = PdfStyle.clean;
    final nights = nightsOf(group);
    final byCategory = {
      for (final category in categories)
        category: [
          for (final item in items)
            if (item.category == category) item.name,
        ],
      for (final item in items)
        if (!categories.contains(item.category))
          item.category: [
            for (final other in items)
              if (other.category == item.category) other.name,
          ],
    }..removeWhere((_, names) => names.isEmpty);

    pw.Widget block(String category, List<String> names) => pw.Inseparable(
      child: pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 10),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              clean(category).toUpperCase(),
              style: pw.TextStyle(
                fontSize: 9,
                letterSpacing: 1,
                fontWeight: pw.FontWeight.bold,
                color: PdfStyle.blue,
              ),
            ),
            pw.Container(
              width: 30,
              height: 1.5,
              margin: const pw.EdgeInsets.only(top: 2, bottom: 4),
              color: PdfStyle.red,
            ),
            for (final name in names)
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
                child: pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    PdfStyle.tickBox(size: 11),
                    pw.SizedBox(width: 7),
                    pw.Expanded(
                      child: pw.Text(
                        clean(name),
                        style: const pw.TextStyle(fontSize: 10.5),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );

    final blocks = [
      for (final entry in byCategory.entries) block(entry.key, entry.value),
    ];
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(40),
        header: (context) => context.pageNumber == 1
            ? PdfStyle.header(
                troopName: troopName,
                title: 'Packing List',
                detail:
                    '${group.first.title}  |  ${group.dateLabel}  |  '
                    '${nights == 0
                        ? 'day trip'
                        : nights == 1
                        ? '1 night'
                        : '$nights nights'}',
                logoBytes: logoBytes,
              )
            : pw.SizedBox(),
        footer: (context) => PdfStyle.footer(context, 'Packing List'),
        build: (context) => [
          for (final warning in warnings)
            pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 6),
              padding: const pw.EdgeInsets.all(6),
              decoration: pw.BoxDecoration(color: PdfStyle.tan),
              child: pw.Text(
                clean('Weather: ${warning.text}'),
                style: pw.TextStyle(
                  fontSize: 9.5,
                  color: warning.serious ? PdfStyle.red : PdfStyle.darkBlue,
                ),
              ),
            ),
          pw.Text(
            'Put your name on everything. Pack it yourself, so you know '
            'where it is. Tick each box as it goes in your pack.',
            style: pw.TextStyle(fontSize: 9.5, color: PdfStyle.grey),
          ),
          pw.SizedBox(height: 10),
          pw.Partitions(
            children: [
              pw.Partition(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < blocks.length; i++)
                      if (i.isEven) blocks[i],
                  ],
                ),
              ),
              pw.Partition(width: 20, child: pw.SizedBox()),
              pw.Partition(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < blocks.length; i++)
                      if (i.isOdd) blocks[i],
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Text(
            'Leave at home: electronics and valuables, unless a leader says '
            'otherwise.',
            style: pw.TextStyle(fontSize: 9.5, color: PdfStyle.grey),
          ),
        ],
      ),
    );
    return doc.save();
  }
}
