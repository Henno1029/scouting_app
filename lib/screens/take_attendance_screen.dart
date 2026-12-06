import 'package:flutter/material.dart';

import '../models/event_group.dart';
import '../services/attendance_service.dart';
import '../services/event_service.dart';
import '../services/ollama_classifier.dart';
import '../services/permission_service.dart';
import '../services/scout_service.dart';
import '../services/sign_in_sheet_pdf_service.dart';
import '../theme/app_theme.dart';
import '../widgets/load_error.dart';
import '../widgets/logo_title.dart';

/// Taking attendance at a meeting from a phone: pick the meeting (today's,
/// if there is one), then tap each scout who is there.
class TakeAttendanceScreen extends StatefulWidget {
  const TakeAttendanceScreen({super.key, this.now});

  /// Today, for tests.
  final DateTime? now;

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
