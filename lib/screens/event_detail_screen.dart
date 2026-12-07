import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/event_group.dart';
import '../services/activity_progress_service.dart';
import '../services/advancement_service.dart';
import '../services/attendance_service.dart';
import '../services/branding_service.dart';
import '../services/event_share_service.dart';
import '../services/ics_service.dart';
import '../services/permission_service.dart';
import '../services/requirement_calculator.dart';
import '../services/scout_service.dart';
import '../services/sign_in_sheet_pdf_service.dart';
import '../theme/app_theme.dart';
import '../widgets/event_edit_dialog.dart';
import '../widgets/event_health_forms_warning.dart';
import '../widgets/event_paperwork_card.dart';
import '../widgets/event_weather_card.dart';
import 'campfire_program_screen.dart';
import 'packing_list_screen.dart';
import 'duty_roster_screen.dart';
import 'meal_plan_screen.dart';
import '../widgets/load_error.dart';
import '../widgets/logo_title.dart';

/// One event: its details, who came, and what they can complete there.
class EventDetailScreen extends StatefulWidget {
  const EventDetailScreen({super.key, required this.group});

  final EventGroup group;

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  bool _loading = true;
  Object? _error;
  List<ScoutProgress> _scouts = [];

  /// Roster entries by name, for patrols, member IDs and parent emails.
  Map<String, Map<String, String>> _roster = {};
  final Set<String> _present = {};
  final TextEditingController _hours = TextEditingController();
  bool _saving = false;

  EventGroup get _group => widget.group;

  bool get _isService {
    final type = _group.first.type.toLowerCase().replaceAll(' ', '');
    return type == 'service' || type == 'serviceproject';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _hours.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      await _loadData();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadData() async {
    final index = await AdvancementIndex.load();
    final log = await ActivityLog.load();
    final scouts = <ScoutProgress>[];
    final roster = <String, Map<String, String>>{};
    for (final scout in await ScoutService.load()) {
      final name = scout['name'] ?? '';
      if (name.isEmpty) continue;
      roster[name] = scout;
      scouts.add(
        RequirementCalculator.fromIndex(
          index,
          name,
          scout['rank'] ?? '',
          memberId: scout['memberId'] ?? '',
          log: log,
        ),
      );
    }
    scouts.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final attendance = await AttendanceService.load(_group.id);
    if (!mounted) return;
    setState(() {
      _scouts = scouts;
      _roster = roster;
      _present
        ..clear()
        ..addAll(attendance.scouts);
      _hours.text = attendance.hours;
      _error = null;
      _loading = false;
    });
  }

  Future<void> _saveAttendance() async {
    setState(() => _saving = true);
    await AttendanceService.save(_group, _present, hours: _hours.text);
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _present.isEmpty
              ? 'Attendance cleared'
              : 'Saved attendance for ${_present.length} '
                    '${_present.length == 1 ? 'scout' : 'scouts'}',
        ),
      ),
    );
  }

  Future<void> _edit() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => EventEditDialog(event: _group.first),
    );
    if (saved == true && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final event = _group.first;
    final canEdit = PermissionService.state.value.canEdit;
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(event.title),
        actions: [
          if (canEdit && !_group.isMultiDay)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit event',
              onPressed: _edit,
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
          : ListView(
              padding: const EdgeInsets.all(8),
              children: [
                _buildInfoCard(),
                if (!_group.first.isMeeting)
                  EventWeatherCard(group: _group, canEdit: canEdit),
                _buildAttendanceCard(canEdit),
                if (canEdit && !_group.first.isMeeting)
                  EventHealthFormsWarning(group: _group, going: _present),
                EventPaperworkCard(
                  eventId: _group.id,
                  group: _group,
                  scouts: [for (final scout in _scouts) scout.name],
                  going: _present,
                  canEdit: canEdit,
                ),
                _buildShareCard(),
                _buildRequirementsCard(),
              ],
            ),
    );
  }

  Widget _heading(String text) => Text(
    text,
    style: const TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.bold,
      color: AppTheme.scoutingDarkBlue,
    ),
  );

  Widget _note(String text) => Text(
    text,
    style: const TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
  );

  Widget _buildInfoCard() {
    final event = _group.first;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading(_group.dateLabel),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (event.type.isNotEmpty)
                  Chip(
                    label: Text(event.type),
                    backgroundColor: AppTheme.eventTypeColor(event.type),
                    visualDensity: VisualDensity.compact,
                  ),
                if (_group.isMultiDay)
                  Chip(
                    label: Text('${_group.days.length} days'),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            if (event.location.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.place_outlined, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text(event.location)),
                ],
              ),
            ],
            if (event.description.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(event.description),
            ],
            for (final note in event.activities)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _note(note),
              ),
            if (_group.isMultiDay)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _note(
                  'To edit one day, open it from the calendar\'s '
                  'day view.',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAttendanceCard(bool canEdit) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: _heading('Attendance (${_present.length})')),
                if (canEdit && _scouts.isNotEmpty) ...[
                  TextButton(
                    onPressed: () => setState(
                      () => _present
                        ..clear()
                        ..addAll(_scouts.map((s) => s.name)),
                    ),
                    child: const Text('All'),
                  ),
                  TextButton(
                    onPressed: () => setState(_present.clear),
                    child: const Text('None'),
                  ),
                ],
              ],
            ),
            if (_scouts.isEmpty)
              _note('No scouts yet. Add them on the Scout Page.')
            else
              for (final scout in _scouts)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(scout.name),
                  subtitle: scout.rank.isEmpty ? null : Text(scout.rank),
                  value: _present.contains(scout.name),
                  onChanged: canEdit
                      ? (value) => setState(() {
                          if (value == true) {
                            _present.add(scout.name);
                          } else {
                            _present.remove(scout.name);
                          }
                        })
                      : null,
                ),
            if (_isService) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _hours,
                enabled: canEdit,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Service hours for each scout',
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (canEdit)
              FilledButton.icon(
                onPressed: _saving ? null : _saveAttendance,
                icon: const Icon(Icons.how_to_reg),
                label: const Text('Save attendance'),
              ),
            const SizedBox(height: 6),
            _note(
              'Saved attendance goes into the activity report, so the '
              'Statistics printout counts these campouts, nights and service '
              'hours.',
            ),
          ],
        ),
      ),
    );
  }

  /// Everyone ticked as coming, or the whole troop if nobody is ticked yet.
  List<Map<String, String>> get _going {
    final ticked = [
      for (final name in _present)
        if (_roster[name] != null) _roster[name]!,
    ];
    return ticked.isEmpty ? _roster.values.toList() : ticked;
  }

  /// Campouts and hikes get a packing list.
  bool get _needsPacking =>
      _isCampout || _group.first.type.toLowerCase().contains('hike');

  bool get _isCampout {
    final type = _group.first.type.toLowerCase().replaceAll(' ', '');
    return _group.isMultiDay || type == 'campout' || type == 'camping';
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _saveText(
    String fileName,
    String text,
    String mime,
    String extension,
  ) async {
    try {
      final saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(text)),
        mimeType: mime,
        type: FileType.custom,
        allowedExtensions: [extension],
      );
      if (saved != null) _snack('Saved $fileName');
    } catch (error) {
      _snack('Could not save the file: $error');
    }
  }

  String get _fileStem => _group.first.title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  Future<void> _printing(Future<void> Function() print) async {
    try {
      await print();
    } catch (error) {
      _snack('Printing failed: $error');
    }
  }

  /// The scouts going, by patrol.
  Map<String, List<String>> get _patrolsGoing {
    final patrols = <String, List<String>>{};
    for (final scout in _going) {
      final patrol = (scout['patrol'] ?? '').trim();
      patrols
          .putIfAbsent(patrol.isEmpty ? 'No patrol' : patrol, () => [])
          .add(scout['name'] ?? '');
    }
    return patrols;
  }

  void _openMealPlan() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MealPlanScreen(group: _group, patrols: _patrolsGoing),
      ),
    );
  }

  void _openDutyRoster() {
    final patrols = _patrolsGoing;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DutyRosterScreen(group: _group, patrols: patrols),
      ),
    );
  }

  Future<void> _emailParents() async {
    final troopName = await BrandingService.loadTroopName() ?? '';
    if (!mounted) return;
    final found = EventShareService.parentEmails(_going);
    final subject = TextEditingController(
      text: EventShareService.emailSubject(_group),
    );
    final body = TextEditingController(
      text: EventShareService.emailBody(_group, troopName: troopName),
    );
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Email parents'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  found.emails.isEmpty
                      ? 'No parent emails are on file. Import a roster with '
                            'a Parent Email column, or copy the message below.'
                      : 'To ${found.emails.length} parent '
                            '${found.emails.length == 1 ? 'email' : 'emails'} '
                            'in BCC, so families don\'t see each other\'s '
                            'addresses.'
                            '${found.missing > 0 ? ' ${found.missing} scout(s) '
                                      'have no parent email on file.' : ''}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.scoutingWarmGray,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: subject,
                  decoration: const InputDecoration(labelText: 'Subject'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: body,
                  minLines: 6,
                  maxLines: 14,
                  decoration: const InputDecoration(labelText: 'Message'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(
                ClipboardData(text: '${subject.text}\n\n${body.text}'),
              );
              _snack('Message copied');
            },
            child: const Text('Copy'),
          ),
          FilledButton(
            onPressed: found.emails.isEmpty
                ? null
                : () async {
                    final opened = await launchUrl(
                      EventShareService.mailto(
                        found.emails,
                        subject.text,
                        body.text,
                      ),
                    );
                    if (!opened) _snack('No email app opened. Use Copy.');
                  },
            child: const Text('Open in email app'),
          ),
        ],
      ),
    );
    subject.dispose();
    body.dispose();
  }

  Widget _buildShareCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading('Plan and share'),
            const SizedBox(height: 4),
            _note(
              _present.isEmpty
                  ? 'These use the whole troop until you tick who is coming.'
                  : 'These use the ${_present.length} scouts ticked above.',
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_isCampout)
                  OutlinedButton.icon(
                    onPressed: _openMealPlan,
                    icon: const Icon(Icons.restaurant_menu),
                    label: const Text('Meal plan'),
                  ),
                if (_isCampout)
                  OutlinedButton.icon(
                    onPressed: _openDutyRoster,
                    icon: const Icon(Icons.assignment_ind_outlined),
                    label: const Text('Duty roster'),
                  ),
                if (_isCampout)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CampfireProgramScreen(
                          group: _group,
                          patrols: [
                            for (final patrol in _patrolsGoing.keys)
                              if (patrol != 'No patrol') patrol,
                          ],
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.local_fire_department_outlined),
                    label: const Text('Campfire program'),
                  ),
                if (_needsPacking)
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PackingListScreen(group: _group),
                      ),
                    ),
                    icon: const Icon(Icons.backpack_outlined),
                    label: const Text('Packing list'),
                  ),
                OutlinedButton.icon(
                  onPressed: () =>
                      _printing(() => SignInSheetPdfService.printFor(_group)),
                  icon: const Icon(Icons.checklist),
                  label: const Text('Sign-in sheet'),
                ),
                OutlinedButton.icon(
                  onPressed: _emailParents,
                  icon: const Icon(Icons.email_outlined),
                  label: const Text('Email parents'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _saveText(
                    '$_fileStem.ics',
                    IcsService.build([_group]),
                    'text/calendar',
                    'ics',
                  ),
                  icon: const Icon(Icons.event_available),
                  label: const Text('Add to calendar'),
                ),
                OutlinedButton.icon(
                  onPressed: _present.isEmpty
                      ? null
                      : () => _saveText(
                          '${_fileStem}_attendance.csv',
                          EventShareService.attendanceCsv(_group, [
                            for (final name in _present)
                              if (_roster[name] != null) _roster[name]!,
                          ], hours: _isService ? _hours.text : ''),
                          'text/csv',
                          'csv',
                        ),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Export attendance'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRequirementsCard() {
    final event = _group.first;
    final ticked = _scouts.where((s) => _present.contains(s.name)).toList();
    final shown = ticked.isEmpty ? _scouts : ticked;
    final noneTied = RequirementCalculator.settingsFor(event.type).isEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _heading('Requirements they can complete'),
            const SizedBox(height: 4),
            _note(
              noneTied
                  ? 'No rank requirements are tied to this type of event.'
                  : ticked.isEmpty
                  ? 'Showing everyone. Tick who came to narrow this down.'
                  : 'For the scouts ticked above.',
            ),
            if (!noneTied)
              for (final scout in shown)
                () {
                  final requirements = RequirementCalculator.available(
                    event,
                    scout,
                  );
                  return ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(scout.name),
                    subtitle: Text(
                      requirements.length == 1
                          ? '1 requirement'
                          : '${requirements.length} requirements',
                    ),
                    children: [
                      for (final requirement in requirements)
                        ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(left: 8),
                          title: Text('${requirement.rank} ${requirement.id}'),
                          subtitle: Text(
                            RequirementCalculator.describeFor(
                              requirement,
                              scout,
                            ),
                          ),
                        ),
                    ],
                  );
                }(),
          ],
        ),
      ),
    );
  }
}
