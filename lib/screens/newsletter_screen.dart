import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/event_share_service.dart';
import '../services/newsletter_service.dart';
import '../services/scout_service.dart';
import '../theme/app_theme.dart';
import '../utils/rich_clipboard.dart';
import '../widgets/load_error.dart';
import '../widgets/logo_title.dart';

/// Builds the troop's monthly email from the calendar and advancement.
class NewsletterScreen extends StatefulWidget {
  const NewsletterScreen({super.key});

  @override
  State<NewsletterScreen> createState() => _NewsletterScreenState();
}

class _NewsletterScreenState extends State<NewsletterScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _recognize = true;
  bool _birthdays = true;
  Newsletter? _letter;
  Object? _error;
  final TextEditingController _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load({bool reloadNote = true}) async {
    try {
      final letter = await NewsletterService.build(
        _month,
        recognize: _recognize,
        birthdays: _birthdays,
      );
      if (!mounted) return;
      setState(() {
        _letter = letter;
        _error = null;
        if (reloadNote) _note.text = letter.note;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _changeMonth(int by) {
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _letter = null;
    });
    _load();
  }

  /// The letter with the note as typed, without waiting for a reload.
  Newsletter get _current {
    final letter = _letter!;
    return Newsletter(
      month: letter.month,
      troopName: letter.troopName,
      website: letter.website,
      note: _note.text,
      events: letter.events,
      nextMonthEvents: letter.nextMonthEvents,
      recognitions: letter.recognitions,
      birthdays: letter.birthdays,
    );
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copy() async {
    final letter = _current;
    final formatted = await copyFormatted(
      NewsletterService.html(letter),
      NewsletterService.plainText(letter),
    );
    if (formatted) {
      _show('Copied. Paste it into a new email in Gmail or Outlook.');
    } else {
      await Clipboard.setData(
        ClipboardData(text: NewsletterService.plainText(letter)),
      );
      _show(
        'Copied as plain text. Use "Save as web page" for the formatted '
        'version.',
      );
    }
  }

  Future<void> _openEmail() async {
    final letter = _current;
    final scouts = await ScoutService.load();
    final found = EventShareService.parentEmails(scouts);
    final plain = NewsletterService.plainText(letter);
    // Very long links can fail, so the body is left for pasting when it's big.
    final body = plain.length < 1500
        ? plain
        : 'Paste the newsletter here (press Ctrl+V).';
    final opened = await launchUrl(
      EventShareService.mailto(found.emails, letter.subject, body),
    );
    if (!opened) {
      _show('No email app opened. Copy the email and paste it into one.');
    } else if (found.emails.isEmpty) {
      _show('No parent emails are on file, so add the addresses yourself.');
    }
  }

  Future<void> _saveHtml() async {
    final letter = _current;
    try {
      await FilePicker.saveFile(
        fileName:
            'newsletter_${letter.month.year}_'
            '${letter.month.month.toString().padLeft(2, '0')}.html',
        bytes: Uint8List.fromList(utf8.encode(NewsletterService.html(letter))),
        mimeType: 'text/html',
        type: FileType.custom,
        allowedExtensions: ['html'],
      );
    } catch (error) {
      _show('Could not save the file: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final letter = _letter;
    return Scaffold(
      appBar: AppBar(title: LogoTitle('Monthly Email')),
      body: _error != null
          ? LoadError(error: _error!, onRetry: _load)
          : ListView(
              padding: const EdgeInsets.all(8),
              children: [
                _buildControls(),
                if (letter == null)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  _buildActions(),
                  _buildPreview(letter),
                ],
              ],
            ),
    );
  }

  Widget _buildControls() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  tooltip: 'Previous month',
                  onPressed: () => _changeMonth(-1),
                ),
                Expanded(
                  child: Text(
                    '${Newsletter.monthNames[_month.month - 1]} ${_month.year}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.scoutingDarkBlue,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  tooltip: 'Next month',
                  onPressed: () => _changeMonth(1),
                ),
              ],
            ),
            TextField(
              controller: _note,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Message from the Scoutmaster',
                hintText:
                    'A few lines to open the email. Saved for this month.',
              ),
              onChanged: (text) {
                NewsletterService.saveNote(_month, text);
                setState(() {});
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Congratulate scouts by name'),
              subtitle: const Text('Ranks and merit badges earned last month'),
              value: _recognize,
              onChanged: (value) {
                setState(() => _recognize = value);
                _load(reloadNote: false);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Include birthdays'),
              subtitle: const Text('First names and dates only'),
              value: _birthdays,
              onChanged: (value) {
                setState(() => _birthdays = value);
                _load(reloadNote: false);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActions() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _copy,
                  icon: const Icon(Icons.copy),
                  label: const Text('Copy formatted email'),
                ),
                OutlinedButton.icon(
                  onPressed: _openEmail,
                  icon: const Icon(Icons.email_outlined),
                  label: const Text('Open email app'),
                ),
                OutlinedButton.icon(
                  onPressed: _saveHtml,
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Save as web page'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Copy the email, then open your email app (parents go in BCC) '
              'and paste it in with Ctrl+V. The colors and layout come along.',
              style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 6),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: AppTheme.scoutingDarkBlue,
      ),
    ),
  );

  /// A quick look at what's in the email. The email itself is formatted.
  Widget _buildPreview(Newsletter letter) {
    final note = _note.text.trim();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: AppTheme.scoutingDarkBlue,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  letter.troopName.toUpperCase(),
                  style: const TextStyle(
                    color: AppTheme.scoutingPaleBlue,
                    letterSpacing: 2,
                    fontSize: 12,
                  ),
                ),
                Text(
                  letter.monthName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          Container(height: 4, color: AppTheme.scoutingRed),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(note),
                  ),
                _heading('This Month'),
                if (letter.events.isEmpty)
                  const Text(
                    'Nothing on the calendar yet.',
                    style: TextStyle(color: AppTheme.scoutingWarmGray),
                  ),
                for (final group in letter.events)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: CircleAvatar(
                      radius: 6,
                      backgroundColor: AppTheme.eventTypeColor(
                        group.first.type,
                      ),
                    ),
                    title: Text(group.first.title),
                    subtitle: Text(
                      [
                        NewsletterService.dateText(group),
                        if (group.first.location.isNotEmpty)
                          group.first.location,
                      ].join(' • '),
                    ),
                  ),
                if (letter.campouts.isNotEmpty) ...[
                  _heading('Campouts'),
                  for (final group in letter.campouts)
                    Text('${group.first.title}, ${group.dateLabel}'),
                ],
                if (letter.recognitions.isNotEmpty) ...[
                  _heading('Congratulations'),
                  Text('Earned in ${letter.previousMonthName}:'),
                  for (final item in letter.recognitions)
                    Text('• ${item.scout}: ${item.title}'),
                ],
                if (letter.birthdays.isNotEmpty) ...[
                  _heading('Happy Birthday'),
                  Text(
                    letter.birthdays
                        .map(
                          (b) => '${b.name} (${letter.month.month}/${b.day})',
                        )
                        .join(', '),
                  ),
                ],
                if (letter.nextMonthEvents.isNotEmpty) ...[
                  _heading('Coming Up Next Month'),
                  for (final group in letter.nextMonthEvents)
                    Text(
                      '• ${NewsletterService.dateText(group)}: '
                      '${group.first.title}',
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
