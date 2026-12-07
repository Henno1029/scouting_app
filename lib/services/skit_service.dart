import 'dart:convert';
import 'dart:math';

import 'cloud/ai_relay.dart';
import 'scan_sheet.dart';

/// One line of a skit.
class SkitLine {
  const SkitLine(this.who, this.line);

  final String who;
  final String line;

  Map<String, dynamic> toJson() => {'who': who, 'line': line};

  static SkitLine? fromJson(Object? json) {
    if (json is! Map) return null;
    final line = json['line']?.toString().trim() ?? '';
    if (line.isEmpty) return null;
    return SkitLine(json['who']?.toString().trim() ?? '', line);
  }
}

/// A campfire skit written by the AI.
class Skit {
  const Skit({
    required this.title,
    this.cast = const [],
    this.props = const [],
    this.setup = '',
    this.lines = const [],
    this.ending = '',
  });

  final String title;

  /// Roles, like "Scout 1" or "Camp Cook". Never Scouts' names.
  final List<String> cast;
  final List<String> props;
  final String setup;
  final List<SkitLine> lines;
  final String ending;

  Map<String, dynamic> toJson() => {
    'title': title,
    'cast': cast,
    'props': props,
    'setup': setup,
    'script': [for (final line in lines) line.toJson()],
    'ending': ending,
  };

  static Skit? fromJson(Object? json) {
    if (json is! Map) return null;
    List<String> strings(Object? list) => [
      for (final item in (list is List ? list : const []))
        if ('$item'.trim().isNotEmpty) '$item'.trim(),
    ];
    final lines = [
      for (final line in (json['script'] is List ? json['script'] : const []))
        ?SkitLine.fromJson(line),
    ];
    final title = json['title']?.toString().trim() ?? '';
    if (title.isEmpty || lines.isEmpty) return null;
    return Skit(
      title: title,
      cast: strings(json['cast']),
      props: strings(json['props']),
      setup: json['setup']?.toString().trim() ?? '',
      lines: lines,
      ending: json['ending']?.toString().trim() ?? '',
    );
  }

  /// The skit as plain text, to copy or share.
  String get asText => [
    title,
    if (cast.isNotEmpty) 'Cast: ${cast.join(', ')}',
    if (props.isNotEmpty) 'Props: ${props.join(', ')}',
    if (setup.isNotEmpty) 'Setup: $setup',
    '',
    for (final line in lines)
      line.who.isEmpty ? line.line : '${line.who}: ${line.line}',
    if (ending.isNotEmpty) ...['', 'Ending: $ending'],
  ].join('\n');
}

/// Writes Scout-safe campfire skits with the local Ollama model, or the
/// troop computer's. Only the leader's idea for the skit is sent, never
/// anything about the troop's Scouts.
class SkitService {
  SkitService._();

  static const String model = 'qwen3:8b';

  static final Random _random = Random();

  /// Ideas to start from.
  static const List<String> ideas = [
    'Lost hikers who keep walking past the same tree',
    'A camp cook whose stew comes to life',
    'The world\'s slowest emergency',
    'A bear who wants to join the patrol',
    'Inventing the first campfire',
    'Scouts who take the Scout Law a bit too literally',
  ];

  /// The rules every skit must follow, given to the AI.
  static const String rules =
      'Rules (must follow all of them):\n'
      '- Clean, kind humor that a 10-year-old and their grandparents would '
      'both enjoy at a Scout campfire.\n'
      '- No put-downs, insults or making fun of anyone (looks, size, '
      'intelligence, background, gender or any group). The joke is the '
      'situation, never a person.\n'
      '- No hazing, no tricks played on the audience or on a volunteer, '
      'and nobody is embarrassed.\n'
      '- Nothing thrown at or poured on anyone: no water, food or messy '
      'stuff.\n'
      '- No bathroom humor, no romance, no weapons, no fake injuries, '
      'blood or death, and no drugs, alcohol or smoking.\n'
      '- Safe to act out around a campfire: no running, fire or real '
      'climbing.\n'
      '- Use only role names like "Scout 1", "Narrator" or "Camp Cook", '
      'never real people\'s names.\n'
      '- Every cast member gets at least one line. Short lines that are '
      'easy to remember and loud to say.\n'
      '- Props must be things found at a campsite.';

  static Map<String, dynamic> requestBody({
    required String idea,
    int actors = 4,
    int minutes = 3,
  }) => {
    'model': model,
    'stream': false,
    'think': false,
    'keep_alive': '10m',
    'format': {
      'type': 'object',
      'properties': {
        'title': {'type': 'string'},
        'cast': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'props': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'setup': {'type': 'string'},
        'script': {
          'type': 'array',
          'items': {
            'type': 'object',
            'properties': {
              'who': {'type': 'string'},
              'line': {'type': 'string'},
            },
            'required': ['who', 'line'],
          },
        },
        'ending': {'type': 'string'},
      },
      'required': ['title', 'cast', 'props', 'setup', 'script', 'ending'],
    },
    'options': {'temperature': 0.9, 'num_ctx': 8192, 'num_predict': 3000},
    'prompt':
        'Write a funny skit for a Scouts BSA troop campfire, for a patrol '
        'of $actors Scouts to perform in about $minutes minutes.\n'
        'Idea: ${idea.trim().isEmpty ? 'anything fun about camping' : idea.trim()}\n\n'
        '$rules\n\n'
        'Give: a title; the cast (exactly $actors roles); props; "setup" '
        '(one or two sentences on where everyone stands and what the '
        'audience sees); the script as lines, each with who says it (stage '
        'directions go in the line in brackets); and "ending", how it ends '
        'with a clear punch line so the audience knows to clap.'
        '${ScanSheet.noThinking}',
  };

  static Skit? parse(String? answer) {
    if (answer == null) return null;
    final start = answer.indexOf('{');
    final end = answer.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      return Skit.fromJson(jsonDecode(answer.substring(start, end + 1)));
    } catch (_) {
      return null;
    }
  }

  /// Words that mean the AI broke the rules; such a skit is thrown away.
  static final RegExp _unsafe = RegExp(
    r'\b(stupid|idiot|dumb|fat|ugly|loser|shut up|kill|killed|dead|die|'
    r'blood|bleeding|gun|knife|beer|drunk|cigarette|poop|pee|fart|toilet|'
    r'kiss|girlfriend|boyfriend|bucket of water|throws? water|pours?)\b',
    caseSensitive: false,
  );

  /// Whether [skit] passes the word check.
  static bool looksSafe(Skit skit) => !_unsafe.hasMatch(skit.asText);

  static Future<({Skit? skit, AiTrouble trouble})> write({
    required String idea,
    int actors = 4,
    int minutes = 3,
  }) async {
    // Up to two goes: one that breaks the rules is written again.
    for (var go = 0; go < 2; go++) {
      final body = requestBody(idea: idea, actors: actors, minutes: minutes);
      final (:answer, :trouble) = await ScanSheet.read(
        body,
        kind: 'skit',
        label: 'Write a campfire skit',
        // A different skit every time.
        firstSeed: _random.nextInt(1 << 30),
      );
      if (trouble != AiTrouble.none) return (skit: null, trouble: trouble);
      final skit = parse(answer);
      if (skit != null && looksSafe(skit)) {
        return (skit: skit, trouble: AiTrouble.none);
      }
    }
    return (skit: null, trouble: AiTrouble.failed);
  }
}
