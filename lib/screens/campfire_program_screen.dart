import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models/event_group.dart';
import '../services/branding_service.dart';
import '../services/campfire_service.dart';
import '../services/permission_service.dart';
import '../services/skit_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';
import 'skit_screen.dart';

/// Plans an event's campfire: who does which skit, song and cheer, in what
/// order, and prints the running order for the emcee.
class CampfireProgramScreen extends StatefulWidget {
  const CampfireProgramScreen({
    super.key,
    required this.group,
    required this.patrols,
  });

  final EventGroup group;

  /// The patrols going.
  final List<String> patrols;

  @override
  State<CampfireProgramScreen> createState() => _CampfireProgramScreenState();
}

class _CampfireProgramScreenState extends State<CampfireProgramScreen> {
  List<CampfireAct> _acts = [];
  bool _loading = true;

  bool get _canEdit => PermissionService.state.value.canEdit;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final saved = await CampfireService.load(widget.group.id);
    if (!mounted) return;
    setState(() {
      _acts = saved ?? CampfireService.template(widget.patrols);
      _loading = false;
    });
  }

  Future<void> _set(List<CampfireAct> acts) async {
    setState(() => _acts = acts);
    await CampfireService.save(widget.group.id, acts);
  }

  Future<void> _replace(CampfireAct act) =>
      _set([for (final other in _acts) other.id == act.id ? act : other]);

  Future<void> _edit(CampfireAct? act) async {
    final result = await showDialog<Object>(
      context: context,
      builder: (_) => _ActDialog(
        act:
            act ??
            CampfireAct(
              id: '${DateTime.now().microsecondsSinceEpoch}',
              kind: ActKind.song,
            ),
        patrols: widget.patrols,
        isNew: act == null,
      ),
    );
    if (result == 'remove' && act != null) {
      await _set([
        for (final other in _acts)
          if (other.id != act.id) other,
      ]);
      return;
    }
    if (result is! CampfireAct) return;
    final edited = result;
    if (act == null) {
      // New acts go before the Scoutmaster's Minute and the closing.
      final end = _acts.indexWhere(
        (other) =>
            other.kind == ActKind.minute || other.kind == ActKind.closing,
      );
      final at = end < 0 ? _acts.length : end;
      await _set([..._acts.take(at), edited, ..._acts.skip(at)]);
    } else {
      await _replace(edited);
    }
  }

  Future<void> _writeSkit(CampfireAct act) async {
    final skit = await Navigator.push<Skit>(
      context,
      MaterialPageRoute(builder: (_) => const SkitScreen(choosing: true)),
    );
    if (skit == null) return;
    await _replace(act.copyWith(skit: () => skit));
  }

  Future<void> _print() async {
    try {
      final logo = await BrandingService.loadTroopLogo();
      final bytes = await CampfireService.buildPdf(
        group: widget.group,
        acts: _acts,
        troopName: await BrandingService.loadTroopName() ?? '',
        logoBytes: logo?.bytes,
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'campfire_program.pdf',
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Printing failed: $error')));
    }
  }

  IconData _icon(ActKind kind) => switch (kind) {
    ActKind.opening => Icons.flag_outlined,
    ActKind.song => Icons.music_note_outlined,
    ActKind.skit => Icons.theater_comedy_outlined,
    ActKind.cheer => Icons.campaign_outlined,
    ActKind.runOn => Icons.directions_run,
    ActKind.story => Icons.auto_stories_outlined,
    ActKind.minute => Icons.record_voice_over_outlined,
    ActKind.closing => Icons.nights_stay_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final canEdit = _canEdit;
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Campfire Program'),
        actions: [
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Print for the emcee',
            onPressed: _loading ? null : _print,
          ),
          if (canEdit)
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (_) async {
                final sure = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Start over?'),
                    content: const Text(
                      'This replaces the program with the usual one, and '
                      'removes any skits written for it.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Start over'),
                      ),
                    ],
                  ),
                );
                if (sure == true) {
                  await _set(CampfireService.template(widget.patrols));
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'reset', child: Text('Start over')),
              ],
            ),
        ],
      ),
      floatingActionButton: canEdit && !_loading
          ? FloatingActionButton.extended(
              onPressed: () => _edit(null),
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Text(
                        '${widget.group.first.title}: ${_acts.length} acts, '
                        'about ${CampfireService.totalMinutes(_acts)} minutes.'
                        '${canEdit ? ' Drag to change the order; tap to edit.' : ''}',
                        style: const TextStyle(
                          color: AppTheme.scoutingWarmGray,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ReorderableListView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 4, 8, 88),
                        buildDefaultDragHandles: canEdit,
                        itemCount: _acts.length,
                        onReorderItem: (from, to) {
                          final acts = [..._acts];
                          final act = acts.removeAt(from);
                          acts.insert(to, act);
                          _set(acts);
                        },
                        itemBuilder: (context, i) {
                          final act = _acts[i];
                          return Card(
                            key: ValueKey(act.id),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: AppTheme.scoutingLightTan,
                                child: Icon(
                                  _icon(act.kind),
                                  color: AppTheme.scoutingBlue,
                                ),
                              ),
                              title: Text(
                                act.name == act.kind.label
                                    ? act.kind.label
                                    : '${act.kind.label}: ${act.name}',
                              ),
                              subtitle: Text(
                                [
                                  if (act.by.isNotEmpty) act.by,
                                  '${act.minutes} min',
                                  if (act.kind == ActKind.skit &&
                                      act.skit != null)
                                    'script ready',
                                  if (act.notes.isNotEmpty) act.notes,
                                ].join(' - '),
                              ),
                              onTap: canEdit ? () => _edit(act) : null,
                              trailing: canEdit && act.kind == ActKind.skit
                                  ? Padding(
                                      padding: const EdgeInsets.only(right: 24),
                                      child: IconButton(
                                        tooltip: act.skit == null
                                            ? 'Write a skit'
                                            : 'Write a different skit',
                                        icon: Icon(
                                          act.skit == null
                                              ? Icons.auto_awesome_outlined
                                              : Icons.autorenew,
                                        ),
                                        onPressed: () => _writeSkit(act),
                                      ),
                                    )
                                  : null,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _ActDialog extends StatefulWidget {
  const _ActDialog({
    required this.act,
    required this.patrols,
    required this.isNew,
  });

  final CampfireAct act;
  final List<String> patrols;
  final bool isNew;

  @override
  State<_ActDialog> createState() => _ActDialogState();
}

class _ActDialogState extends State<_ActDialog> {
  late ActKind _kind = widget.act.kind;
  late final TextEditingController _title = TextEditingController(
    text: widget.act.title,
  );
  late final TextEditingController _by = TextEditingController(
    text: widget.act.by,
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.act.notes,
  );
  late int _minutes = widget.act.minutes;
  late bool _keepSkit = widget.act.skit != null;

  @override
  void dispose() {
    _title.dispose();
    _by.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final whoChoices = {
      ...widget.patrols,
      'Everyone',
      'Senior Patrol Leader',
      'Scoutmaster',
    };
    return AlertDialog(
      title: Text(widget.isNew ? 'Add to the program' : 'Edit'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<ActKind>(
              initialValue: _kind,
              decoration: const InputDecoration(labelText: 'What'),
              items: [
                for (final kind in ActKind.values)
                  DropdownMenuItem(value: kind, child: Text(kind.label)),
              ],
              onChanged: (kind) => setState(() => _kind = kind ?? _kind),
            ),
            TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Name (optional)',
                hintText: widget.act.skit?.title ?? 'e.g. Princess Pat',
              ),
            ),
            TextField(
              controller: _by,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Who'),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final who in whoChoices)
                  ChoiceChip(
                    label: Text(who),
                    selected: _by.text == who,
                    onSelected: (_) => setState(() => _by.text = who),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Minutes'),
                Expanded(
                  child: Slider(
                    value: _minutes.clamp(1, 15).toDouble(),
                    min: 1,
                    max: 15,
                    divisions: 14,
                    label: '$_minutes',
                    onChanged: (value) =>
                        setState(() => _minutes = value.round()),
                  ),
                ),
                Text('$_minutes'),
              ],
            ),
            TextField(
              controller: _notes,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Notes'),
            ),
            if (widget.act.skit != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _keepSkit,
                onChanged: (value) => setState(() => _keepSkit = value ?? true),
                title: Text('Keep the script "${widget.act.skit!.title}"'),
              ),
          ],
        ),
      ),
      actions: [
        if (!widget.isNew)
          TextButton(
            onPressed: () => Navigator.pop(context, 'remove'),
            style: TextButton.styleFrom(foregroundColor: AppTheme.scoutingRed),
            child: const Text('Remove'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            widget.act.copyWith(
              kind: _kind,
              title: _title.text.trim(),
              by: _by.text.trim(),
              minutes: _minutes,
              notes: _notes.text.trim(),
              skit: () => _keepSkit ? widget.act.skit : null,
            ),
          ),
          child: Text(widget.isNew ? 'Add' : 'Save'),
        ),
      ],
    );
  }
}
