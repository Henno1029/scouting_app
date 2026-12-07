import 'package:flutter/material.dart';

import '../services/patrol_points_service.dart';
import '../services/permission_service.dart';
import '../services/scout_service.dart';
import '../theme/app_theme.dart';
import '../widgets/campsite/campsite_background.dart';
import '../widgets/logo_title.dart';

/// The patrol competition: standings, giving points, and the history.
class PatrolPointsScreen extends StatefulWidget {
  const PatrolPointsScreen({super.key});

  @override
  State<PatrolPointsScreen> createState() => _PatrolPointsScreenState();
}

class _PatrolPointsScreenState extends State<PatrolPointsScreen> {
  PatrolPoints _points = const PatrolPoints();
  List<PatrolStanding> _standings = [];
  List<String> _patrols = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final points = await PatrolPointsService.load();
    final standings = await PatrolPointsService.loadStandings();
    final patrols = PatrolPointsService.patrolsOf(await ScoutService.load());
    if (!mounted) return;
    setState(() {
      _points = points;
      _standings = standings;
      _patrols = patrols;
      _loading = false;
    });
  }

  Future<void> _save(PatrolPoints points) async {
    await PatrolPointsService.save(points);
    await _load();
    // The campsite flies the leader's flag.
    await CampsiteBackground.refreshCalendar();
  }

  Future<void> _give() async {
    final entry = await showDialog<PointsEntry>(
      context: context,
      builder: (_) => _GiveDialog(patrols: _patrols),
    );
    if (entry == null) return;
    await _save(_points.copyWith(entries: [entry, ..._points.entries]));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${entry.points > 0 ? '+' : ''}${entry.points} for ${entry.patrol}'
          '${entry.reason.isEmpty ? '' : ': ${entry.reason}'}',
        ),
      ),
    );
  }

  Future<void> _newSeason() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Start a new season?'),
        content: const Text(
          'Every patrol goes back to 0. Points and attendance from before '
          'today stay in the history but stop counting.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Start new season'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    final now = DateTime.now();
    await _save(
      _points.copyWith(since: () => DateTime(now.year, now.month, now.day)),
    );
  }

  String _date(DateTime date) => '${date.month}/${date.day}/${date.year}';

  @override
  Widget build(BuildContext context) {
    final canEdit = PermissionService.state.value.canEdit;
    final top = _standings.isEmpty ? 0 : _standings.first.total;
    final leader = PatrolPointsService.leaderOf(_standings);
    final since = _points.since;
    final history = [
      for (final entry in _points.entries)
        if (since == null || !entry.date.isBefore(since)) entry,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Patrol Points'),
        actions: [
          if (canEdit)
            PopupMenuButton<String>(
              tooltip: 'Competition settings',
              onSelected: (choice) {
                if (choice == 'season') _newSeason();
                if (choice == 'attendance') {
                  _save(
                    _points.copyWith(countAttendance: !_points.countAttendance),
                  );
                }
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(
                  value: 'attendance',
                  checked: _points.countAttendance,
                  child: const Text('Attendance earns points'),
                ),
                const PopupMenuItem(
                  value: 'season',
                  child: Text('Start a new season'),
                ),
              ],
            ),
        ],
      ),
      floatingActionButton: canEdit && _patrols.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: _give,
              icon: const Icon(Icons.add),
              label: const Text('Give points'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                  children: [
                    if (_standings.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'Put Scouts in patrols on the Scout Page to start '
                            'the competition.',
                          ),
                        ),
                      ),
                    for (var i = 0; i < _standings.length; i++)
                      _standingCard(i, _standings[i], top, leader),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                      child: Text(
                        [
                          since == null
                              ? 'Counting everything so far.'
                              : 'This season started ${_date(since)}.',
                          if (_points.countAttendance) 'Each Scout at an event earns their patrol a point.',
                          if (leader != null)
                            'The $leader flag flies over the campsite.',
                        ].join(' '),
                        style: const TextStyle(
                          color: AppTheme.scoutingWarmGray,
                        ),
                      ),
                    ),
                    if (history.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Points given',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Card(
                        child: Column(
                          children: [
                            for (final entry in history.take(50))
                              ListTile(
                                dense: true,
                                leading: CircleAvatar(
                                  radius: 18,
                                  backgroundColor: entry.points >= 0
                                      ? AppTheme.scoutingBlue
                                      : AppTheme.scoutingRed,
                                  child: Text(
                                    '${entry.points > 0 ? '+' : ''}'
                                    '${entry.points}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                title: Text(entry.patrol),
                                subtitle: Text(
                                  [
                                    if (entry.reason.isNotEmpty) entry.reason,
                                    _date(entry.date),
                                  ].join(' - '),
                                ),
                                trailing: canEdit
                                    ? IconButton(
                                        tooltip: 'Take back',
                                        icon: const Icon(Icons.undo),
                                        onPressed: () => _save(
                                          _points.copyWith(
                                            entries: [
                                              for (final other
                                                  in _points.entries)
                                                if (other.id != entry.id) other,
                                            ],
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _standingCard(
    int place,
    PatrolStanding standing,
    int top,
    String? leader,
  ) {
    const medals = [Color(0xFFD4AF37), Color(0xFFA8A9AD), Color(0xFFCD7F32)];
    final first = standing.patrol == leader;
    return Card(
      color: first ? const Color(0xFFFFF7DD) : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: place < 3 && standing.total > 0
                  ? medals[place]
                  : AppTheme.scoutingLightTan,
              child: first
                  ? const Icon(Icons.emoji_events, color: Colors.white)
                  : Text(
                      '${place + 1}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    standing.patrol,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: top <= 0 ? 0 : standing.total / top,
                      minHeight: 8,
                      color: first
                          ? const Color(0xFFD4AF37)
                          : AppTheme.scoutingBlue,
                      backgroundColor: AppTheme.scoutingLightTan,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${standing.attendance} from attendance, '
                    '${standing.awarded} given',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.scoutingWarmGray,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${standing.total}',
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: AppTheme.scoutingBlue,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GiveDialog extends StatefulWidget {
  const _GiveDialog({required this.patrols});

  final List<String> patrols;

  @override
  State<_GiveDialog> createState() => _GiveDialogState();
}

class _GiveDialogState extends State<_GiveDialog> {
  late String _patrol = widget.patrols.first;
  final TextEditingController _reason = TextEditingController();
  final TextEditingController _points = TextEditingController(text: '5');

  @override
  void dispose() {
    _reason.dispose();
    _points.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final points = int.tryParse(_points.text.trim());
    return AlertDialog(
      title: const Text('Give points'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _patrol,
              decoration: const InputDecoration(labelText: 'Patrol'),
              items: [
                for (final patrol in widget.patrols)
                  DropdownMenuItem(value: patrol, child: Text(patrol)),
              ],
              onChanged: (patrol) =>
                  setState(() => _patrol = patrol ?? _patrol),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (reason, value) in PatrolPointsService.reasons)
                  ActionChip(
                    label: Text('$reason (+$value)'),
                    onPressed: () => setState(() {
                      _reason.text = reason;
                      _points.text = '$value';
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _reason,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'What for'),
            ),
            TextField(
              controller: _points,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              decoration: const InputDecoration(
                labelText: 'Points',
                helperText: 'Use a minus sign to take points away.',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: points == null || points == 0
              ? null
              : () {
                  final now = DateTime.now();
                  Navigator.pop(
                    context,
                    PointsEntry(
                      id: '${now.microsecondsSinceEpoch}',
                      patrol: _patrol,
                      points: points,
                      reason: _reason.text.trim(),
                      date: now,
                    ),
                  );
                },
          child: const Text('Give'),
        ),
      ],
    );
  }
}
