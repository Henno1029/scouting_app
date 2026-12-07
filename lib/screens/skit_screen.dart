import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/cloud/ai_relay.dart';
import '../services/skit_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

/// Writes Scout-safe campfire skits with the troop's AI. Opened from a
/// campfire program, it gives back the skit chosen.
class SkitScreen extends StatefulWidget {
  const SkitScreen({super.key, this.choosing = false, this.write});

  /// Opened to pick a skit for a program: shows "Use this skit".
  final bool choosing;

  /// For tests: writes a skit instead of the AI.
  final Future<({Skit? skit, AiTrouble trouble})> Function(
    String idea,
    int actors,
  )?
  write;

  @override
  State<SkitScreen> createState() => _SkitScreenState();
}

class _SkitScreenState extends State<SkitScreen> {
  final TextEditingController _idea = TextEditingController();
  int _actors = 4;
  bool _writing = false;
  Skit? _skit;
  String? _problem;

  @override
  void dispose() {
    _idea.dispose();
    super.dispose();
  }

  Future<void> _write() async {
    setState(() {
      _writing = true;
      _problem = null;
    });
    final result = widget.write != null
        ? await widget.write!(_idea.text, _actors)
        : await SkitService.write(idea: _idea.text, actors: _actors);
    if (!mounted) return;
    setState(() {
      _writing = false;
      if (result.skit != null) _skit = result.skit;
      _problem = switch (result.trouble) {
        AiTrouble.none => null,
        AiTrouble.helperOff =>
          "This device has no AI and the troop computer is off. Try again "
              "when it's on.",
        AiTrouble.noHelper =>
          "This device has no AI and the troop hasn't set up a computer for "
              'it yet.',
        AiTrouble.tooSlow =>
          "It's taking a while. You'll get a notification when it's done.",
        _ => "The AI couldn't write one that passed the rules. Try again.",
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final skit = _skit;
    return Scaffold(
      appBar: AppBar(title: const LogoTitle('Skit Generator')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _idea,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'What is the skit about?',
                          hintText: 'Leave empty for a surprise',
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final idea in SkitService.ideas)
                            ActionChip(
                              label: Text(idea),
                              onPressed: () =>
                                  setState(() => _idea.text = idea),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          const Text('Actors'),
                          Expanded(
                            child: Slider(
                              value: _actors.toDouble(),
                              min: 2,
                              max: 8,
                              divisions: 6,
                              label: '$_actors',
                              onChanged: (value) =>
                                  setState(() => _actors = value.round()),
                            ),
                          ),
                          Text('$_actors'),
                        ],
                      ),
                      FilledButton.icon(
                        onPressed: _writing ? null : _write,
                        icon: const Icon(Icons.theater_comedy_outlined),
                        label: Text(
                          skit == null ? 'Write a skit' : 'Write another',
                        ),
                      ),
                      if (_writing) ...[
                        const SizedBox(height: 10),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 4),
                        const Text(
                          'Writing... about 10 seconds, or a minute the first '
                          'time.',
                        ),
                      ],
                      if (_problem != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          _problem!,
                          style: const TextStyle(color: AppTheme.scoutingRed),
                        ),
                      ],
                      const SizedBox(height: 8),
                      const Text(
                        'Skits are written to be kind: no put-downs, no '
                        'hazing, nothing thrown at anyone, no bathroom humor '
                        'or fake injuries. Only your idea is sent to the '
                        "troop's AI, never anything about your Scouts.",
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.scoutingWarmGray,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (skit != null) _skitCard(skit),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skitCard(Skit skit) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              skit.title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: AppTheme.scoutingBlue,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            if (skit.cast.isNotEmpty) Text('Cast: ${skit.cast.join(', ')}'),
            if (skit.props.isNotEmpty) Text('Props: ${skit.props.join(', ')}'),
            if (skit.setup.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                skit.setup,
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
            ],
            const Divider(height: 20),
            for (final line in skit.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (line.who.isNotEmpty)
                        TextSpan(
                          text: '${line.who}:  ',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.scoutingBlue,
                          ),
                        ),
                      TextSpan(text: line.line),
                    ],
                  ),
                ),
              ),
            if (skit.ending.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                skit.ending,
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
            ],
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.scoutingLightTan,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                children: [
                  Icon(Icons.visibility_outlined, size: 18),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Leaders: read it through before the campfire. The AI '
                      'can still get things wrong.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: skit.asText));
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied the skit')),
                    );
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy'),
                ),
                if (widget.choosing)
                  FilledButton.icon(
                    onPressed: () => Navigator.pop(context, skit),
                    icon: const Icon(Icons.check),
                    label: const Text('Use this skit'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
