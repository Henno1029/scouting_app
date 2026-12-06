import 'package:flutter/material.dart';

import '../services/cloud/ai_relay.dart';
import '../services/troop_question_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';
import '../widgets/notification_bell.dart';

/// Ask a question about the troop in plain words and get an answer from the
/// local Ollama model: on this computer if it has one, or else on the
/// troop's computer through its AI helper.
class AskScreen extends StatefulWidget {
  const AskScreen({super.key, this.service});

  /// Replaces the local Ollama service, for tests.
  final TroopQuestionService? service;

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  static const List<String> _examples = [
    'Who still needs the Swimming merit badge?',
    'Who is closest to their next rank?',
    'Which Eagle-required badges are most needed?',
    'What campouts are coming up?',
  ];

  final TextEditingController _question = TextEditingController();
  late final TroopQuestionService _service =
      widget.service ?? TroopQuestionService();
  final List<({String question, String answer})> _history = [];
  bool _asking = false;

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  static const String _offMessage =
      'Sorry, unable to do that at this very moment. Would you like to put it '
      'on queue so that when it is online, it will do it then?';

  Future<void> _ask([String? text]) async {
    final question = (text ?? _question.text).trim();
    if (question.isEmpty || _asking) return;
    setState(() => _asking = true);
    final summary = await TroopQuestionService.troopSummary();
    // This computer's own AI first, then the troop computer's.
    var answer = await _service.ask(question, summary: summary);
    var trouble = AiTrouble.none;
    if (answer == null && AiRelay.available) {
      final result = await AiRelay.run(
        kind: 'ask',
        label: question,
        body: _service.requestBody(question, summary),
      );
      answer = result.text;
      trouble = result.trouble;
    } else if (answer == null) {
      trouble = AiTrouble.noHelper;
    }
    if (!mounted) return;
    setState(() => _asking = false);
    if (answer != null) {
      _show(question, answer);
      return;
    }
    switch (trouble) {
      case AiTrouble.helperOff:
        final queue = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('The troop computer is off'),
            content: const Text(_offMessage),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Yes'),
              ),
            ],
          ),
        );
        if (queue != true || !mounted) return;
        final queued = await AiRelay.queue(
          kind: 'ask',
          label: question,
          body: _service.requestBody(question, summary),
        );
        if (!mounted) return;
        _question.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              queued
                  ? "Put on queue. You'll get a notification with the answer "
                        'when the troop computer is on.'
                  : "Couldn't put it on queue. Check the internet and try "
                        'again.',
            ),
          ),
        );
      case AiTrouble.tooSlow:
        _show(
          question,
          "Still working on it. You'll get a notification with the answer "
          "when it's done.",
        );
      case AiTrouble.failed:
        _show(
          question,
          "The troop computer couldn't answer that. Make sure Ollama is "
          'running on it and try again.',
        );
      case AiTrouble.noHelper:
      case AiTrouble.none:
        _show(
          question,
          AiRelay.available
              ? "Couldn't reach Ollama on this device, and no troop computer "
                    'is set up to answer yet. An Admin can set one up from '
                    'Troop Members.'
              : "Couldn't reach Ollama. Make sure it is running on this "
                    'computer and try again.',
        );
    }
  }

  void _show(String question, String answer) {
    setState(() {
      _history.insert(0, (question: question, answer: answer));
      _question.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle('Ask Your Troop'),
        actions: const [NotificationBell()],
      ),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _question,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _ask(),
                    decoration: InputDecoration(
                      labelText: 'Ask about your troop',
                      suffixIcon: _asking
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : IconButton(
                              icon: const Icon(Icons.send),
                              tooltip: 'Ask',
                              onPressed: _ask,
                            ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final example in _examples)
                        ActionChip(
                          label: Text(example),
                          visualDensity: VisualDensity.compact,
                          onPressed: _asking ? null : () => _ask(example),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    "Answered by the AI on this computer, or on your troop's "
                    "own computer, from the troop's data. It never goes to an "
                    'AI service on the internet. The model can make mistakes, '
                    'so check anything important on the Scout Page.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.scoutingWarmGray,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_asking)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Thinking... the first question can take a minute while the '
                'model loads.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.scoutingWarmGray),
              ),
            ),
          for (final entry in _history)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.question,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppTheme.scoutingDarkBlue,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(entry.answer),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
