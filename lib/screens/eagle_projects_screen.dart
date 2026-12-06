import 'package:flutter/material.dart';

import '../services/eagle_project_service.dart';
import '../services/permission_service.dart';
import '../services/scout_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

String _date(DateTime date) => '${date.month}/${date.day}/${date.year}';

/// Every Eagle candidate's project, with how far along it is.
class EagleProjectsScreen extends StatefulWidget {
  const EagleProjectsScreen({super.key});

  @override
  State<EagleProjectsScreen> createState() => _EagleProjectsScreenState();
}

class _EagleProjectsScreenState extends State<EagleProjectsScreen> {
  List<EagleProject> _projects = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final projects = await EagleProjectService.load();
    if (!mounted) return;
    setState(() {
      _projects = projects;
      _loading = false;
    });
  }

  Future<void> _open([EagleProject? project]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => EagleProjectScreen(project: project)),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = PermissionService.state.value.canEdit;
    return Scaffold(
      appBar: AppBar(title: const LogoTitle('Eagle Projects')),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: _open,
              icon: const Icon(Icons.add),
              label: const Text('Add project'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
                  children: [
                    if (_projects.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No Eagle projects yet. Add one when a Life Scout '
                          'starts planning their project.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    for (final project in _projects) _card(project),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _card(EagleProject project) {
    final next = project.next;
    final steps = project.counted;
    final finished = steps.where(project.done.containsKey).length;
    return Card(
      child: InkWell(
        onTap: () => _open(project),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    next == null ? Icons.emoji_events : Icons.flag_outlined,
                    color: next == null
                        ? const Color(0xFFB8860B)
                        : AppTheme.scoutingBlue,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      project.scout,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.scoutingDarkBlue,
                      ),
                    ),
                  ),
                  Text('$finished of ${steps.length} steps'),
                ],
              ),
              if (project.title.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(project.title),
              ],
              if (project.beneficiary.isNotEmpty)
                Text(
                  'For ${project.beneficiary}',
                  style: const TextStyle(color: AppTheme.scoutingWarmGray),
                ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: project.fraction,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 6),
              Text(
                next == null
                    ? 'Eagle Scout! Every step is done.'
                    : 'Next: ${next.label}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (project.hours > 0)
                Text(
                  '${_hours(project.hours)} hours worked',
                  style: const TextStyle(color: AppTheme.scoutingWarmGray),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _hours(double hours) => hours == hours.roundToDouble()
    ? hours.toInt().toString()
    : hours.toStringAsFixed(1);

/// One Eagle project: the scout, the project, and a dated check for each step.
class EagleProjectScreen extends StatefulWidget {
  const EagleProjectScreen({super.key, this.project});

  /// The project to edit; null to add one.
  final EagleProject? project;

  @override
  State<EagleProjectScreen> createState() => _EagleProjectScreenState();
}

class _EagleProjectScreenState extends State<EagleProjectScreen> {
  late EagleProject _project =
      widget.project ??
      EagleProject(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        scout: '',
      );
  late final TextEditingController _title = TextEditingController(
    text: _project.title,
  );
  late final TextEditingController _beneficiary = TextEditingController(
    text: _project.beneficiary,
  );
  late final TextEditingController _hoursField = TextEditingController(
    text: _project.hours == 0 ? '' : _hours(_project.hours),
  );
  late final TextEditingController _notes = TextEditingController(
    text: _project.notes,
  );
  List<String> _scouts = [];

  @override
  void initState() {
    super.initState();
    ScoutService.load().then((scouts) {
      if (!mounted) return;
      setState(() {
        _scouts = [
          for (final scout in scouts)
            if ((scout['name'] ?? '').isNotEmpty) scout['name']!,
        ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      });
    });
  }

  @override
  void dispose() {
    for (final controller in [_title, _beneficiary, _hoursField, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  EagleProject get _current => _project.copyWith(
    title: _title.text.trim(),
    beneficiary: _beneficiary.text.trim(),
    hours: double.tryParse(_hoursField.text.trim()) ?? 0,
    notes: _notes.text.trim(),
  );

  Future<void> _save() async {
    if (_project.scout.isEmpty) return;
    await EagleProjectService.put(_current);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _remove() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${_project.scout}\'s project?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await EagleProjectService.remove(_project.id);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _toggle(EagleStep step, bool done) async {
    final dates = Map<EagleStep, DateTime>.from(_project.done);
    if (!done) {
      dates.remove(step);
    } else {
      final picked = await showDatePicker(
        context: context,
        initialDate: DateTime.now(),
        firstDate: DateTime(2000),
        lastDate: DateTime.now().add(const Duration(days: 365)),
        helpText: '${step.label}: when?',
      );
      if (picked == null) return;
      dates[step] = picked;
    }
    setState(() => _project = _project.copyWith(done: dates));
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = PermissionService.state.value.canEdit;
    final scouts = {
      ..._scouts,
      if (_project.scout.isNotEmpty) _project.scout,
    }.toList();
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(
          widget.project == null ? 'New Eagle Project' : _project.scout,
        ),
        actions: [
          if (canEdit && widget.project != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Remove project',
              onPressed: _remove,
            ),
        ],
      ),
      bottomNavigationBar: canEdit
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: _project.scout.isEmpty ? null : _save,
                  icon: const Icon(Icons.check),
                  label: const Text('Save project'),
                ),
              ),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(8),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: _project.scout.isEmpty
                            ? null
                            : _project.scout,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Scout'),
                        items: [
                          for (final name in scouts)
                            DropdownMenuItem(value: name, child: Text(name)),
                        ],
                        onChanged: canEdit
                            ? (name) => setState(
                                () => _project = _project.copyWith(
                                  scout: name ?? '',
                                ),
                              )
                            : null,
                      ),
                      TextField(
                        controller: _title,
                        enabled: canEdit,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Project',
                          hintText: 'Such as "Build benches for the park"',
                        ),
                      ),
                      TextField(
                        controller: _beneficiary,
                        enabled: canEdit,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Who it helps',
                        ),
                      ),
                      TextField(
                        controller: _hoursField,
                        enabled: canEdit,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Hours worked (everyone together)',
                        ),
                      ),
                      TextField(
                        controller: _notes,
                        enabled: canEdit,
                        minLines: 2,
                        maxLines: 5,
                        decoration: const InputDecoration(labelText: 'Notes'),
                      ),
                    ],
                  ),
                ),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Text(
                          'Steps',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.scoutingDarkBlue,
                          ),
                        ),
                      ),
                      for (final step in EagleStep.values)
                        CheckboxListTile(
                          value: _project.done.containsKey(step),
                          onChanged: canEdit
                              ? (value) => _toggle(step, value ?? false)
                              : null,
                          title: Text(
                            step.optional
                                ? '${step.label} (if needed)'
                                : step.label,
                          ),
                          subtitle: Text(
                            _project.done[step] == null
                                ? step.detail
                                : 'Done ${_date(_project.done[step]!)}',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
