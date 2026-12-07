import 'package:flutter/material.dart';

import '../services/cloud/cloud_session.dart';
import '../services/cloud/troop_cloud.dart';
import '../services/permission_service.dart';
import '../services/scout_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';
import '../widgets/relation_picker.dart';

/// Everyone in the troop with their access level and troop position. Admins
/// can change both and remove members; everyone else can look.
class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key});

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  List<TroopMember>? _members;
  AiHelperInfo _helper = const AiHelperInfo();
  String _error = '';

  CloudSession get _session => CloudSession.instance;
  TroopInfo? get _troop => _session.state.value.troop;
  bool get _admin => _troop?.role == PermissionLevel.admin;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final troop = _troop;
    if (troop == null || _session.cloud == null) return;
    try {
      final members = await _session.cloud!.members(troop.id);
      AiHelperInfo helper;
      try {
        helper = await _session.cloud!.aiHelper(troop.id);
      } catch (_) {
        helper = const AiHelperInfo();
      }
      if (mounted) {
        setState(() {
          _members = members;
          _helper = helper;
        });
      }
    } on CloudException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _change(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } on CloudException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _editPosition(TroopMember member) async {
    final controller = TextEditingController(text: member.position);
    final position = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Position for ${_label(member)}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Troop position'),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final option in adultPositions)
                  ActionChip(
                    label: Text(option),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => controller.text = option,
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (position == null) return;
    await _change(
      () => _session.cloud!.setPosition(_troop!.id, member.uid, position),
    );
  }

  Future<void> _editRelation(TroopMember member) async {
    final scouts = [
      for (final scout in await ScoutService.load())
        if ((scout['name'] ?? '').trim().isNotEmpty) scout['name']!.trim(),
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (!mounted) return;
    RelationChoice choice = (relation: member.relation, scouts: member.scouts);
    final saved = await showDialog<RelationChoice>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text('Who is ${_label(member)}?'),
          content: SizedBox(
            width: 380,
            child: SingleChildScrollView(
              child: RelationPicker(
                scouts: {...scouts, ...member.scouts}.toList(),
                relation: member.relation,
                chosen: member.scouts,
                onChanged: (picked) => setDialog(() => choice = picked),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: RelationPicker.complete(choice)
                  ? () => Navigator.pop(context, choice)
                  : null,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved == null || saved.relation == null) return;
    await _change(
      () => _session.cloud!.setRelation(
        _troop!.id,
        member.uid,
        saved.relation!,
        saved.scouts,
        // An Admin saying someone is an adult leader confirms it.
        byAdmin: true,
      ),
    );
    // An Admin changing their own shows straight away.
    if (member.uid == _session.state.value.user?.uid) {
      await _session.refreshMembership();
    }
  }

  String _label(TroopMember member) =>
      member.name.isNotEmpty ? member.name : member.email;

  /// The AI helper on the troop's computer: whether it's set up and on, and
  /// for Admins, which account answers.
  Widget _aiHelperCard(TroopInfo troop, List<TroopMember> members) {
    TroopMember? current;
    for (final member in members) {
      if (member.uid == _helper.uid) current = member;
    }
    final waiting = [
      for (final member in members)
        if (member.uid != _helper.uid &&
            member.name.toLowerCase().startsWith('ai helper'))
          member,
    ];
    final on = _helper.onlineAt(DateTime.now());
    String ago(DateTime time) {
      final minutes = DateTime.now().difference(time).inMinutes;
      if (minutes < 60) return '$minutes minutes ago';
      if (minutes < 48 * 60) return '${minutes ~/ 60} hours ago';
      return '${minutes ~/ (24 * 60)} days ago';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.computer, color: AppTheme.scoutingBlue),
                SizedBox(width: 8),
                Text(
                  'Troop computer AI',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.scoutingDarkBlue,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (current != null) ...[
              Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 12,
                    color: on ? const Color(0xFF2E7D32) : AppTheme.scoutingRed,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      on
                          ? '${_label(current)} is on and answering.'
                          : '${_label(current)} is off'
                                '${_helper.lastSeen == null ? '' : ' (last on ${ago(_helper.lastSeen!)})'}. '
                                'Questions wait until it comes back on.',
                    ),
                  ),
                  if (_admin)
                    TextButton(
                      onPressed: () => _change(
                        () => _session.cloud!.setAiHelper(troop.id, null),
                      ),
                      child: const Text('Stop using it'),
                    ),
                ],
              ),
            ] else
              const Text(
                'Phones and other computers can use the AI on the troop\'s '
                'computer. On that computer, start the AI helper in '
                'tool/ai_helper (its README says how). It joins the troop '
                'as "AI helper", then an Admin picks it here.',
                style: TextStyle(color: AppTheme.scoutingWarmGray),
              ),
            if (_admin)
              for (final member in waiting)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.check),
                    label: Text('Use ${_label(member)} to answer'),
                    onPressed: () => _change(
                      () => _session.cloud!.setAiHelper(troop.id, member.uid),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final troop = _troop;
    final me = _session.cloud?.currentUser?.uid;
    final members = _members;
    final counts = <PermissionLevel, int>{};
    for (final member in members ?? const <TroopMember>[]) {
      counts[member.role] = (counts[member.role] ?? 0) + 1;
    }
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(
          troop == null ? 'Troop Members' : '${troop.name} Members',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      body: troop == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.groups_2_outlined,
                      size: 48,
                      color: AppTheme.scoutingWarmGray,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Sign in to your troop to see its members and their '
                      'positions.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    if (_session.cloud != null)
                      FilledButton(
                        onPressed: () =>
                            Navigator.pushNamed(context, '/account'),
                        child: const Text('Open Troop Account'),
                      ),
                  ],
                ),
              ),
            )
          : _error.isNotEmpty
          ? Center(child: Text(_error))
          : members == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(8),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 4,
                      children: [
                        Text(
                          '${members.length} members',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        for (final level in PermissionLevel.values.reversed)
                          Text('${counts[level] ?? 0} ${level.label}s'),
                      ],
                    ),
                  ),
                ),
                _aiHelperCard(troop, members),
                for (final member in members)
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: switch (member.role) {
                          PermissionLevel.admin => AppTheme.scoutingDarkBlue,
                          PermissionLevel.editor => AppTheme.scoutingBlue,
                          PermissionLevel.viewer => AppTheme.scoutingWarmGray,
                        },
                        child: Text(
                          _label(member).isEmpty
                              ? '?'
                              : _label(member)[0].toUpperCase(),
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      title: Text(
                        _label(member) + (member.uid == me ? ' (you)' : ''),
                      ),
                      subtitle: Text(
                        [
                          if (member.relationText.isNotEmpty)
                            member.relationText
                          else if (member.role == PermissionLevel.viewer)
                            "Hasn't said who they are yet",
                          if (member.position.isNotEmpty) member.position,
                          if (member.name.isNotEmpty) member.email,
                        ].join(' • '),
                      ),
                      trailing: !_admin
                          ? Text(member.role.label)
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                DropdownButton<PermissionLevel>(
                                  value: member.role,
                                  items: [
                                    for (final level in PermissionLevel.values)
                                      DropdownMenuItem(
                                        value: level,
                                        child: Text(level.label),
                                      ),
                                  ],
                                  // Admins can't demote themselves,
                                  // so the troop keeps an Admin.
                                  onChanged: member.uid == me
                                      ? null
                                      : (level) {
                                          if (level == null) return;
                                          _change(
                                            () => _session.cloud!.setRole(
                                              troop.id,
                                              member.uid,
                                              level,
                                            ),
                                          );
                                        },
                                ),
                                // A Viewer who says they're a leader sees
                                // everything only once an Admin confirms.
                                if (member.relation == MemberRelation.leader &&
                                    !member.seesAll)
                                  IconButton(
                                    icon: const Icon(Icons.verified_outlined),
                                    color: AppTheme.scoutingOlive,
                                    tooltip:
                                        'Confirm ${_label(member)} is an '
                                        'adult leader',
                                    onPressed: () => _change(
                                      () => _session.cloud!.setRelation(
                                        troop.id,
                                        member.uid,
                                        MemberRelation.leader,
                                        const [],
                                        byAdmin: true,
                                      ),
                                    ),
                                  ),
                                IconButton(
                                  icon: const Icon(Icons.family_restroom),
                                  tooltip: 'Parent, Scout or leader',
                                  onPressed: () => _editRelation(member),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.work_outline),
                                  tooltip: 'Set troop position',
                                  onPressed: () => _editPosition(member),
                                ),
                                if (member.uid != me)
                                  IconButton(
                                    icon: const Icon(
                                      Icons.person_remove_outlined,
                                    ),
                                    color: AppTheme.scoutingRed,
                                    tooltip: 'Remove ${_label(member)}',
                                    onPressed: () async {
                                      final ok = await showDialog<bool>(
                                        context: context,
                                        builder: (context) => AlertDialog(
                                          title: Text(
                                            'Remove ${_label(member)}?',
                                          ),
                                          content: const Text(
                                            'They will lose access to '
                                            'the troop\'s data.',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, false),
                                              child: const Text('Cancel'),
                                            ),
                                            FilledButton(
                                              onPressed: () =>
                                                  Navigator.pop(context, true),
                                              child: const Text('Remove'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (ok != true) return;
                                      await _change(
                                        () => _session.cloud!.removeMember(
                                          troop.id,
                                          member.uid,
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                    ),
                  ),
                if (_admin)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'New members join as Viewers with the troop code '
                      '${troop.joinCode}. Make leaders who update '
                      'scouts and events Editors.',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.scoutingWarmGray,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
