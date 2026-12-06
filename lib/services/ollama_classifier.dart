import 'cloud/ai_relay.dart';

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'program_grid_parser.dart';

/// One keyword rule: if any pattern matches a title, the event is [type].
class _TypeRule {
  final String type;
  final List<RegExp> patterns;

  /// True for kinds a weekly meeting can turn out to be, such as a Court of
  /// Honor or a week with no meeting. Other rules (campout, service...) only
  /// apply to non-meeting events, so a "Klondike Prep" meeting stays a meeting.
  final bool appliesToMeetings;

  _TypeRule(this.type, List<String> words, {this.appliesToMeetings = false})
    : patterns = [
        for (final word in words) RegExp('\\b$word\\b', caseSensitive: false),
      ];

  bool matches(String title) => patterns.any((p) => p.hasMatch(title));
}

/// Works out what kind of event something is from keywords in its title.
class ProgramTypeClassifier {
  static const List<String> allowedTypes = [
    'Meeting',
    'Campout',
    'Court of Honor',
    'Elections',
    'Holiday',
    'Service Project',
    'Special Event',
    'Event',
    'Fundraiser',
    'Swim',
    'No Meeting',
    'Advancement',
    'PLC',
    'Committee',
    'Other',
  ];

  /// Checked in order; the first match wins. "No meeting" comes first so
  /// "No meeting - Thanksgiving" is a week off, not a holiday event.
  static final List<_TypeRule> _rules = [
    _TypeRule('No Meeting', [
      r'no (troop |scout |regular )?meetings?',
      r'cancell?ed',
      r'meeting cancell?ed',
      r'no scouts',
      r'dark',
      r'(spring|winter|fall|summer|school) break',
      r'off week',
      r'week off',
    ], appliesToMeetings: true),
    _TypeRule('Court of Honor', [
      r'court of honou?r',
      r'coh',
      r'eagle (court|ceremony)',
      r'awards? (night|ceremony|banquet)',
      r'blue and gold',
    ], appliesToMeetings: true),
    _TypeRule('Elections', [
      r'elections?',
      r'vote',
      r'voting',
      r'ballots?',
    ], appliesToMeetings: true),
    _TypeRule('Advancement', [
      r'boards? of review',
      r'bors?',
      r'scoutmaster conferences?',
      r'sm conferences?',
      r'advancement night',
      r'rank advancement',
      r'merit badge (night|day|college|university|clinic|fair)',
    ], appliesToMeetings: true),
    _TypeRule('PLC', [
      r'plc',
      r'patrol leaders.? council',
      r'green bar',
    ], appliesToMeetings: true),
    _TypeRule('Committee', [
      r'committee( meeting)?',
      r'parent meeting',
    ], appliesToMeetings: true),
    _TypeRule('Holiday', [
      r'thanksgiving',
      r'christmas',
      r'new years?',
      r'easter',
      r'fourth of july',
      r'july 4(th)?',
      r'independence day',
      r'memorial day',
      r'labor day',
      r'veterans day',
      r'mlk( day)?',
      r'martin luther king',
      r'presidents.? day',
      r'halloween',
      r'ash wednesday',
      r'good friday',
    ], appliesToMeetings: true),
    _TypeRule('Fundraiser', [
      r'fundraisers?',
      r'fund ?raising',
      r'popcorn',
      r'book sale',
      r'car wash',
      r'wreaths? sales?',
      r'pancake breakfast',
      r'spaghetti dinner',
    ]),
    _TypeRule('Swim', [r'swim(ming)?', r'swim tests?', r'pool party']),
    _TypeRule('Campout', [
      r'camping',
      r'camp ?outs?',
      r'klondike',
      r'backpack(ing)?',
      r'canoe(ing)?',
      r'kayak(ing)?',
      r'overnight',
      r'camporee',
      r'summer camp',
      r'high adventure',
      r'hike',
      r'hiking',
    ]),
    _TypeRule('Service Project', [
      r'service( project)?',
      r'clean ?up',
      r'food drive',
      r'book drive',
      r'wreaths across america',
      r'eagle project( work)?',
      r'scouting for food',
      r'flag (retirement|ceremony)',
    ]),
  ];

  /// The kind of event [title] describes, or [fallback] if no keyword
  /// matches. With [meetingKindsOnly], only kinds a weekly meeting can turn
  /// out to be are considered.
  static String keywordType(
    String title,
    String fallback, {
    bool meetingKindsOnly = false,
  }) {
    for (final rule in _rules) {
      if (meetingKindsOnly && !rule.appliesToMeetings) continue;
      if (rule.matches(title)) return rule.type;
    }
    return fallback;
  }

  /// Keeps a type someone chose on purpose, and fills in one from keywords
  /// when it's blank or a general one like Meeting or Event.
  static String classify(String title, String type) {
    final current = type.trim();
    final general =
        current.isEmpty ||
        const {
          'meeting',
          'event',
          'other',
          'special event',
        }.contains(current.toLowerCase());
    if (!general) return current;
    final found = keywordType(
      title,
      current.isEmpty ? 'Event' : current,
      meetingKindsOnly: current.toLowerCase() == 'meeting',
    );
    return current.isEmpty && found == 'Event' ? '' : found;
  }

  static List<ProgramEventDraft> applyKeywords(List<ProgramEventDraft> drafts) {
    return [
      for (final draft in drafts)
        draft.copyWith(type: classify(draft.title, draft.type)),
    ];
  }
}

class OllamaTypeClassifier {
  static const String defaultHost = 'http://localhost:11434';
  static const Duration defaultTimeout = Duration(seconds: 90);

  static const int defaultNumCtx = 16384;
  static const int defaultNumPredict = 512;
  static const double defaultTemperature = 0.0;
  static const double defaultTopP = 0.9;

  final String host;
  final String model;
  final Duration timeout;
  final int numCtx;
  final int numPredict;
  final double temperature;
  final double topP;
  final http.Client _client;

  OllamaTypeClassifier({
    this.host = defaultHost,
    this.model = 'qwen3:8b',
    this.timeout = defaultTimeout,
    this.numCtx = defaultNumCtx,
    this.numPredict = defaultNumPredict,
    this.temperature = defaultTemperature,
    this.topP = defaultTopP,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Future<Map<String, String>> classifyTitles(
    List<String> titles, {
    String? hostOverride,
  }) async {
    final unique = <String>[];
    for (final title in titles) {
      final key = title.trim();
      if (key.isNotEmpty && !unique.contains(key)) unique.add(key);
    }
    if (unique.isEmpty) return const {};

    final body = {
      'model': model,
      'prompt': _buildPrompt(unique),
      'stream': false,
      // Models that think first can spend the reply limit on it and return
      // nothing.
      'think': false,
      'format': 'json',
      'options': {
        'num_ctx': numCtx,
        'num_predict': numPredict,
        'temperature': temperature,
        'top_p': topP,
      },
    };
    // This computer's AI, or else the troop computer's.
    final text =
        await _generate(_client, hostOverride ?? host, body, timeout) ??
        (await AiRelay.run(
          kind: 'types',
          label: 'Sort ${unique.length} event types',
          body: body,
        )).text;
    if (text == null) return const {};
    try {
      final parsed = jsonDecode(text);
      if (parsed is! Map<String, dynamic>) return const {};

      final result = <String, String>{};
      for (final entry in parsed.entries) {
        final title = entry.key.toString().trim();
        final type = _cleanType(entry.value.toString());
        if (title.isNotEmpty && type != null) {
          result[title] = type;
        }
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  String _buildPrompt(List<String> titles) {
    final items = titles.map(jsonEncode).join(', ');
    return [
      'You are classifying Boy Scout troop calendar events.',
      'Return JSON where each key is the exact event title and the value is '
          'one type from this list: ${ProgramTypeClassifier.allowedTypes.join(', ')}.',
      'Use lowercase-ish short type values matching the list exactly. '
          'If unsure, use "Other".',
      'Events: [$items]',
    ].join(' ');
  }

  String? _cleanType(String raw) {
    final value = raw.trim();
    for (final allowed in ProgramTypeClassifier.allowedTypes) {
      if (value.toLowerCase() == allowed.toLowerCase()) return allowed;
    }
    for (final allowed in ProgramTypeClassifier.allowedTypes) {
      if (value.toLowerCase().contains(allowed.toLowerCase())) return allowed;
    }
    return null;
  }
}

/// Sorts a meeting agenda row written in someone's own words into a section of
/// the official Meeting Plan, using the local Ollama model only.
class OllamaSectionClassifier {
  /// Section keys, matching OfficialFormService, and what belongs in each.
  static const Map<String, String> sections = {
    'preopening': 'an activity while scouts arrive, before the meeting starts',
    'opening':
        'opening ceremony, flag presentation, Oath and Law, uniform inspection',
    'group':
        'instruction or a talk for the whole troop. The plain word '
        '"instruction" means this section',
    'essential': 'skills instruction for the newest scouts',
    'challenging': 'skills instruction for experienced scouts',
    'advanced': 'skills instruction for the most experienced scouts',
    'breakout': 'patrol meetings, patrol time, breakout groups',
    'game': 'a game, challenge, relay or competition',
    'closing':
        "announcements, leader's or Scoutmaster's minute, closing ceremony",
    'after': 'leadership review after the meeting has ended',
  };

  final String host;
  final String model;
  final Duration timeout;
  final http.Client _client;

  OllamaSectionClassifier({
    this.host = OllamaTypeClassifier.defaultHost,
    this.model = 'qwen3:8b',
    this.timeout = OllamaTypeClassifier.defaultTimeout,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// The section [text] belongs in, or null if it fits none. [reachable] is
  /// false if Ollama couldn't give a usable answer at all.
  Future<({bool reachable, String? section})> classify(String text) async {
    final body = {
      'model': model,
      'prompt': buildPrompt(text),
      'stream': false,
      // Models that think first spend the short reply limit on it and
      // return nothing.
      'think': false,
      'format': 'json',
      'options': {
        'num_ctx': 4096,
        'num_predict': 64,
        'temperature': 0.0,
        'top_p': 0.9,
      },
    };
    // This computer's AI, or else the troop computer's.
    final reply =
        await _generate(_client, host, body, timeout) ??
        (await AiRelay.run(
          kind: 'section',
          label: 'Sort a meeting plan row',
          body: body,
          wait: const Duration(seconds: 90),
        )).text;
    if (reply == null) return (reachable: false, section: null);
    try {
      final section = jsonDecode(reply)['section'];
      return (
        reachable: true,
        section: sections.containsKey(section) ? section as String : null,
      );
    } catch (_) {
      return (reachable: false, section: null);
    }
  }

  static String buildPrompt(String text) {
    final list = sections.entries
        .map((entry) => '- ${entry.key}: ${entry.value}')
        .join('\n');
    return 'You sort items from a Scouts BSA troop meeting agenda into the '
        'sections of the official Meeting Plan. The sections are:\n'
        '$list\n'
        '- none: the item fits none of these\n'
        'Reply with JSON only, in the form {"section": "<name>"}.\n'
        'Item: ${jsonEncode(text)}';
  }
}

/// Ollama's answer text from [host], or null if it couldn't be reached or
/// gave no answer.
Future<String?> _generate(
  http.Client client,
  String host,
  Map<String, dynamic> body,
  Duration timeout,
) async {
  try {
    final response = await client
        .post(
          Uri.parse('$host/api/generate'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(timeout);
    if (response.statusCode != 200) return null;
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return null;
    final text = decoded['response'];
    return text is String ? text : null;
  } catch (_) {
    return null;
  }
}
