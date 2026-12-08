import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/event_group.dart';
import '../services/attendance_service.dart';
import '../services/cloud/ai_relay.dart';
import '../services/event_service.dart';
import '../services/ollama_classifier.dart';
import '../services/permission_service.dart';
import '../services/scan_sheet.dart';
import '../services/scout_service.dart';
import '../services/sign_in_scan_service.dart';
import '../services/sign_in_sheet_pdf_service.dart';
import '../theme/app_theme.dart';
import '../widgets/load_error.dart';
import '../widgets/logo_title.dart';

/// Taking attendance at a meeting from a phone: pick the meeting (today's,
/// if there is one), then tap each scout who is there.
class TakeAttendanceScreen extends StatefulWidget {
  const TakeAttendanceScreen({
    super.key,
    this.now,
    this.pickPhotos,
    this.readPhoto,
  });

  /// Today, for tests.
  final DateTime? now;

  /// For tests: photos instead of the file picker.
  final Future<List<Uint8List>> Function()? pickPhotos;

  /// For tests: reading a photo instead of the AI.
  final Future<({SignInScan? scan, AiTrouble trouble})> Function(
    Uint8List photo,
  )?
  readPhoto;

  @override
  State<TakeAttendanceScreen> createState() => _TakeAttendanceScreenState();
}

class _TakeAttendanceScreenState extends State<TakeAttendanceScreen> {
  bool _loading = true;
  Object? _error;
  List<EventGroup> _events = [];
  EventGroup? _event;
  List<Map<String, String>> _scouts = [];
  final Set<String> _present = {};
  String _hours = '';

  /// Whether the ticks differ from what's saved.
  bool _changed = false;
  bool _saving = false;

  /// While a paper sign-in sheet is being read: what's happening.
  String? _scanStatus;

  /// What the last scan found: scouts ticked from it, the visitors written
  /// in, and anything that went wrong.
  Set<String> _fromSheet = {};
  List<Visitor> _visitors = [];
  String? _scanNote;

  DateTime get _today {
    final now = widget.now ?? DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  static DateTime _day(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  /// Events worth taking attendance at: from two weeks ago to a week ahead,
  /// leaving out days with no meeting.
  List<EventGroup> _choices(List<EventGroup> all) {
    final from = _today.subtract(const Duration(days: 14));
    final to = _today.add(const Duration(days: 7));
    return all.where((group) {
      if (_day(group.end).isBefore(from) || _day(group.start).isAfter(to)) {
        return false;
      }
      final type = ProgramTypeClassifier.classify(
        group.first.title,
        group.first.type,
      ).toLowerCase().replaceAll(RegExp('[^a-z]'), '');
      return type != 'nomeeting' && type != 'holiday';
    }).toList();
  }

  /// Today's event, or else the most recent one, or else the next one.
  EventGroup? _bestChoice(List<EventGroup> choices) {
    bool today(EventGroup group) =>
        !_day(group.start).isAfter(_today) && !_day(group.end).isBefore(_today);
    final todays = choices.where(today).toList();
    if (todays.isNotEmpty) {
      // A meeting beats anything else on the same day.
      return todays.firstWhere(
        (group) => group.first.isMeeting,
        orElse: () => todays.first,
      );
    }
    final past = choices.where((group) => _day(group.end).isBefore(_today));
    if (past.isNotEmpty) return past.last;
    return choices.isEmpty ? null : choices.first;
  }

  Future<void> _load() async {
    try {
      final events = _choices(EventGroup.combine(await EventService.load()));
      final scouts = await ScoutService.load()
        ..sort(
          (a, b) => (a['name'] ?? '').toLowerCase().compareTo(
            (b['name'] ?? '').toLowerCase(),
          ),
        );
      if (!mounted) return;
      setState(() {
        _events = events;
        _scouts = scouts
            .where((scout) => (scout['name'] ?? '').isNotEmpty)
            .toList();
        _error = null;
      });
      await _pick(_bestChoice(events));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _pick(EventGroup? event) async {
    final saved = event == null ? null : await AttendanceService.load(event.id);
    if (!mounted) return;
    setState(() {
      _event = event;
      _present
        ..clear()
        ..addAll(saved?.scouts ?? const {});
      _hours = saved?.hours ?? '';
      _changed = false;
      _fromSheet = {};
      _visitors = [];
      _scanNote = null;
      _loading = false;
    });
  }

  Future<void> _choose(EventGroup? event) async {
    if (event == null || event.id == _event?.id) return;
    if (_changed && !await _discardChanges()) return;
    await _pick(event);
  }

  Future<bool> _discardChanges() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Attendance not saved'),
        content: const Text('Leave without saving who was here?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep taking it'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  void _set(String name, bool here) {
    setState(() {
      here ? _present.add(name) : _present.remove(name);
      _changed = true;
    });
  }

  /// Reads photos of the paper sign-in sheet and ticks the scouts whose
  /// boxes are marked, for the leader to check before saving.
  Future<void> _scanSheet() async {
    ScanSheet.warmUp();
    final List<Uint8List> photos;
    try {
      photos = widget.pickPhotos != null
          ? await widget.pickPhotos!()
          : [
              for (final file in await FilePicker.pickFiles(
                type: FileType.image,
                dialogTitle: 'Photos of the sign-in sheet',
              ))
                await file.readAsBytes(),
            ];
    } catch (error) {
      setState(() => _scanNote = "Couldn't open the photos: $error");
      return;
    }
    if (photos.isEmpty || !mounted) return;
    final names = [for (final scout in _scouts) scout['name']!];
    final pages = <SignInScan>[];
    final notes = <String>[];
    for (var i = 0; i < photos.length; i++) {
      final page = photos.length == 1 ? 'the page' : 'page ${i + 1}';
      setState(
        () => _scanStatus =
            'Reading ${photos.length == 1 ? 'the sign-in sheet' : 'page ${i + 1} of ${photos.length}'}. '
            'This takes a few seconds a page.',
      );
      Uint8List photo;
      try {
        photo = widget.pickPhotos != null
            ? photos[i]
            : await ScanSheet.preparePhoto(photos[i]);
      } catch (_) {
        notes.add("Couldn't open $page as a picture.");
        continue;
      }
      final result = widget.readPhoto != null
          ? await widget.readPhoto!(photo)
          : await SignInScanService.readPage(photo, scouts: names);
      if (!mounted) return;
      if (result.trouble == AiTrouble.helperOff ||
          result.trouble == AiTrouble.noHelper) {
        setState(() {
          _scanStatus = null;
          _scanNote = result.trouble == AiTrouble.helperOff
              ? 'This device has no AI, and the troop computer is off, so '
                    "the sheet can't be read right now. Try again when it's "
                    'on, or tick who came by hand.'
              : "This device has no AI, and the troop hasn't set up a "
                    'computer to read for it. Scan from the computer with '
                    'Ollama, or tick who came by hand.';
        });
        return;
      }
      if (result.scan != null) {
        pages.add(result.scan!);
      } else {
        notes.add(
          result.trouble == AiTrouble.tooSlow
              ? 'Reading $page took too long.'
              : "Couldn't read $page. A clearer, flatter photo may help.",
        );
      }
    }
    final scan = SignInScanService.combine(pages);
    setState(() {
      _scanStatus = null;
      final added = scan.here.difference(_present);
      _present.addAll(scan.here);
      if (added.isNotEmpty) _changed = true;
      _fromSheet = scan.here;
      _visitors = scan.visitors;
      _scanNote = [
        if (pages.isNotEmpty && scan.here.isEmpty)
          'No ticked boxes were found on the sheet.',
        ...notes,
      ].join(' ');
      if (_scanNote!.isEmpty) _scanNote = null;
    });
  }

  Future<void> _save() async {
    final event = _event;
    if (event == null) return;
    setState(() => _saving = true);
    await AttendanceService.save(event, _present, hours: _hours);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _changed = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _present.isEmpty
              ? 'Attendance cleared'
              : 'Saved: ${_present.length} '
                    '${_present.length == 1 ? 'scout' : 'scouts'} at '
                    '${event.first.title}',
        ),
      ),
    );
  }

  String _label(EventGroup group) =>
      '${group.dateLabel} - ${group.first.title}';

  @override
  Widget build(BuildContext context) {
    final canEdit = PermissionService.state.value.canEdit;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _discardChanges() && context.mounted) {
          setState(() => _changed = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const LogoTitle('Take Attendance'),
          actions: [
            if (_event != null && canEdit && _scouts.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.document_scanner_outlined),
                tooltip: 'Scan the paper sign-in sheet',
                onPressed: _scanStatus == null ? _scanSheet : null,
              ),
            if (_event != null)
              IconButton(
                icon: const Icon(Icons.print_outlined),
                tooltip: 'Print a paper sign-in sheet',
                onPressed: () async {
                  try {
                    await SignInSheetPdfService.printFor(_event!);
                  } catch (error) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Printing failed: $error')),
                    );
                  }
                },
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? LoadError(
                error: _error!,
                onRetry: () {
                  setState(() => _loading = true);
                  _load();
                },
              )
            : _body(canEdit),
        bottomNavigationBar: _loading || _event == null || !canEdit
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.check),
                    label: Text(
                      'Save attendance (${_present.length} here)',
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _body(bool canEdit) {
    if (_events.isEmpty) {
      return const _Message(
        'No events from the last two weeks or the coming week. Add the '
        'meeting on the Event Page, then take attendance here.',
      );
    }
    final event = _event!;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Material(
          color: Colors.white.withValues(alpha: 0.92),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: DropdownButtonFormField<String>(
                  initialValue: event.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Event',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final group in _events)
                      DropdownMenuItem(
                        value: group.id,
                        child: Text(
                          _label(group),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (id) =>
                      _choose(_events.firstWhere((group) => group.id == id)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_present.length} of ${_scouts.length} here',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.scoutingBlue,
                        ),
                      ),
                    ),
                    if (canEdit && _scouts.isNotEmpty) ...[
                      TextButton(
                        onPressed: () => setState(() {
                          _present.addAll(
                            _scouts.map((scout) => scout['name']!),
                          );
                          _changed = true;
                        }),
                        child: const Text('All'),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _present.clear();
                          _changed = true;
                        }),
                        child: const Text('None'),
                      ),
                    ],
                  ],
                ),
              ),
              ..._scanCards(),
              if (!canEdit)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Viewers can see attendance. An Editor or Admin takes it.',
                    style: TextStyle(color: AppTheme.scoutingWarmGray),
                  ),
                ),
              if (_scouts.isEmpty)
                const _Message(
                  'No scouts yet. Add them on the Scout Page first.',
                ),
              for (final scout in _scouts)
                CheckboxListTile(
                  value: _present.contains(scout['name']),
                  onChanged: canEdit
                      ? (here) => _set(scout['name']!, here ?? false)
                      : null,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  visualDensity: const VisualDensity(vertical: 1),
                  title: Text(
                    scout['name']!,
                    style: const TextStyle(fontSize: 17),
                  ),
                  subtitle: _subtitle(scout),
                  secondary: _fromSheet.contains(scout['name'])
                      ? const Tooltip(
                          message: 'Ticked from the sign-in sheet',
                          child: Icon(
                            Icons.document_scanner_outlined,
                            color: AppTheme.scoutingBlue,
                          ),
                        )
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget? _subtitle(Map<String, String> scout) {
    final parts = [
      if ((scout['patrol'] ?? '').isNotEmpty) scout['patrol']!,
      if ((scout['rank'] ?? '').isNotEmpty) scout['rank']!,
    ];
    return parts.isEmpty ? null : Text(parts.join(' - '));
  }

  List<Widget> _scanCards() {
    final scheme = Theme.of(context).colorScheme;
    return [
      if (_scanStatus != null)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                Text(_scanStatus!),
              ],
            ),
          ),
        ),
      if (_scanNote != null)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          color: scheme.errorContainer,
          child: ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text(_scanNote!),
          ),
        ),
      if (_fromSheet.isNotEmpty)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: ListTile(
            leading: const Icon(
              Icons.document_scanner_outlined,
              color: AppTheme.scoutingBlue,
            ),
            title: Text(
              'Ticked ${_fromSheet.length} '
              '${_fromSheet.length == 1 ? 'scout' : 'scouts'} from the '
              'sign-in sheet',
            ),
            subtitle: const Text(
              'They have the scanner mark below. Check them against the '
              'paper, then save.',
            ),
          ),
        ),
      if (_visitors.isNotEmpty)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Visitors and new scouts on the sheet',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(
                            text: [
                              for (final visitor in _visitors)
                                visitor.contact.isEmpty
                                    ? visitor.name
                                    : '${visitor.name}: ${visitor.contact}',
                            ].join('\n'),
                          ),
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied the visitors')),
                        );
                      },
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('Copy'),
                    ),
                  ],
                ),
                for (final visitor in _visitors)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      visitor.contact.isEmpty
                          ? visitor.name
                          : '${visitor.name}  (${visitor.contact})',
                    ),
                  ),
                const SizedBox(height: 4),
                const Text(
                  'Visitors aren\'t in the attendance. Add a new scout on the '
                  'Scout Page to count them next time.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.scoutingWarmGray,
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(text, textAlign: TextAlign.center),
  );
}
