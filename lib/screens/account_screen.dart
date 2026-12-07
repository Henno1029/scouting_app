import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/cloud/cloud_session.dart';
import '../services/cloud/sync_service.dart';
import '../services/cloud/troop_cloud.dart';
import '../services/permission_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

/// Signing in, and creating or joining a troop, so every leader in the troop
/// sees the same scouts on their own account.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _troopName = TextEditingController();
  final TextEditingController _code = TextEditingController();
  bool _creatingAccount = false;
  bool _working = false;
  List<TroopMember>? _members;

  CloudSession get _session => CloudSession.instance;

  @override
  void dispose() {
    for (final controller in [_email, _password, _name, _troopName, _code]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _working = true);
    try {
      await action();
    } on CloudException catch (error) {
      _show(error.message);
    } catch (error) {
      _show('Something went wrong: $error');
    }
    if (mounted) setState(() => _working = false);
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return answer == true;
  }

  Future<void> _loadMembers(String troopId) async {
    final members = await _session.cloud!.members(troopId);
    if (mounted) setState(() => _members = members);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CloudState>(
      valueListenable: _session.state,
      builder: (context, cloud, _) => Scaffold(
        appBar: AppBar(title: LogoTitle('Troop Account')),
        body: AbsorbPointer(
          absorbing: _working,
          child: ListView(
            padding: const EdgeInsets.all(8),
            children: [
              if (_working) const LinearProgressIndicator(),
              if (!cloud.available)
                _card('Not connected', [
                  const Text(
                    'Troop accounts need an internet connection when the app '
                    'opens. Everything still works on this device.',
                  ),
                ])
              else if (cloud.user == null)
                _buildSignIn()
              else if (cloud.troop == null)
                ..._buildNoTroop(cloud.user!)
              else
                ..._buildTroop(cloud),
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  'Signed in to a troop, every leader sees the same scouts and '
                  'events. The troop\'s data is kept in its Firebase project '
                  'and only its members can see it. Without an account, '
                  'everything stays on this device.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.scoutingWarmGray,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(String title, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppTheme.scoutingDarkBlue,
            ),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );

  Widget _buildSignIn() {
    return _card(_creatingAccount ? 'Create an account' : 'Sign in', [
      if (_creatingAccount) ...[
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: 'Your name'),
        ),
        const SizedBox(height: 8),
      ],
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        decoration: const InputDecoration(labelText: 'Email'),
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _password,
        obscureText: true,
        decoration: InputDecoration(
          labelText: 'Password',
          helperText: _creatingAccount ? 'At least 6 characters' : null,
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton(
            onPressed: () => _run(() async {
              if (_creatingAccount) {
                if (_name.text.trim().isEmpty) {
                  throw const CloudException('Please enter your name.');
                }
                await _session.createAccount(
                  _email.text,
                  _password.text,
                  _name.text,
                );
              } else {
                await _session.signIn(_email.text, _password.text);
              }
              _password.clear();
            }),
            child: Text(_creatingAccount ? 'Create account' : 'Sign in'),
          ),
          TextButton(
            onPressed: () =>
                setState(() => _creatingAccount = !_creatingAccount),
            child: Text(
              _creatingAccount
                  ? 'I already have an account'
                  : 'Create an account',
            ),
          ),
          if (!_creatingAccount)
            TextButton(
              onPressed: () => _run(() async {
                if (_email.text.trim().isEmpty) {
                  throw const CloudException(
                    'Type your email first, then press this again.',
                  );
                }
                await _session.cloud!.sendPasswordReset(_email.text);
                _show('A password reset email is on its way.');
              }),
              child: const Text('Forgot password'),
            ),
        ],
      ),
    ]);
  }

  List<Widget> _buildNoTroop(CloudUser user) {
    return [
      _card('Signed in as ${user.name.isEmpty ? user.email : user.name}', [
        const Text(
          'Join your troop with the code an Admin gives you, or '
          'start a new troop.',
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: () => _run(() => _session.signOut(clearDevice: false)),
          child: const Text('Sign out'),
        ),
      ]),
      _card('Join a troop', [
        TextField(
          controller: _code,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Join code'),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () async {
            if (_code.text.trim().isEmpty) return;
            final ok = await _confirm(
              'Join this troop?',
              'The troop\'s scouts, events and plans will replace what is on '
                  'this device. Save a backup on Upload Data first if you '
                  'want to keep anything.',
              'Join',
            );
            if (!ok) return;
            await _run(() async {
              final troop = await _session.joinTroop(_code.text);
              _show(
                'Joined ${troop.name} as a Viewer. An Admin can give you '
                'more access.',
              );
            });
          },
          icon: const Icon(Icons.group_add_outlined),
          label: const Text('Join'),
        ),
      ]),
      _card('Start a new troop', [
        TextField(
          controller: _troopName,
          decoration: const InputDecoration(labelText: 'Troop name'),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () async {
            if (_troopName.text.trim().isEmpty) return;
            final ok = await _confirm(
              'Start a troop from this device?',
              'Everything on this device, including scouts, imports and '
                  'events, becomes the troop\'s shared data. You\'ll be its '
                  'Admin and get a code for other leaders to join.',
              'Start troop',
            );
            if (!ok) return;
            await _run(() async {
              await _session.createTroop(_troopName.text);
              _show('Troop created. Share the join code with your leaders.');
            });
          },
          icon: const Icon(Icons.add_home_work_outlined),
          label: const Text('Start troop'),
        ),
      ]),
    ];
  }

  List<Widget> _buildTroop(CloudState cloud) {
    final troop = cloud.troop!;
    final user = cloud.user!;
    final admin = troop.role == PermissionLevel.admin;
    final sync = _session.sync;
    if (admin && _members == null) _loadMembers(troop.id);
    return [
      _card(troop.name, [
        Text(
          'Signed in as ${user.name.isEmpty ? user.email : user.name} '
          '(${troop.role.label})',
        ),
        const SizedBox(height: 6),
        if (sync != null)
          ValueListenableBuilder<SyncStatus>(
            valueListenable: sync.status,
            builder: (context, status, _) => Row(
              children: [
                Icon(
                  switch (status.phase) {
                    SyncPhase.synced => Icons.cloud_done_outlined,
                    SyncPhase.syncing => Icons.cloud_sync_outlined,
                    SyncPhase.error => Icons.cloud_off_outlined,
                    SyncPhase.off => Icons.cloud_outlined,
                  },
                  size: 18,
                  color: status.phase == SyncPhase.error
                      ? AppTheme.scoutingRed
                      : AppTheme.scoutingBlue,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(switch (status.phase) {
                    SyncPhase.synced when status.message.isNotEmpty =>
                      status.message,
                    SyncPhase.synced => 'Up to date',
                    SyncPhase.syncing when sync.familyMode => 'Loading...',
                    SyncPhase.syncing => 'Saving changes...',
                    SyncPhase.error => 'Couldn\'t sync: ${status.message}',
                    SyncPhase.off => 'Not syncing',
                  }, style: const TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
        if (troop.role == PermissionLevel.viewer && troop.seesAll)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'As a Viewer you can see everything but not change it. Ask an '
              'Admin for Editor access.',
              style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
            ),
          ),
        if (!troop.seesAll)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              troop.relation == MemberRelation.leader
                  ? 'You see only the calendar until an Admin confirms '
                        "you're an adult leader."
                  : 'You see the calendar and only your own '
                        "${troop.scouts.length == 1 ? "Scout's" : "Scouts'"} "
                        'records. Ask an Admin if a Scout is missing.',
              style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () async {
                final clear = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Sign out?'),
                    content: const Text(
                      'On a shared or school computer, remove the troop\'s '
                      'scouts from this device too. They come back when you '
                      'sign in again.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Keep data here'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Remove data and sign out'),
                      ),
                    ],
                  ),
                );
                if (clear == null) return;
                await _run(() => _session.signOut(clearDevice: clear));
              },
              icon: const Icon(Icons.logout),
              label: const Text('Sign out'),
            ),
            TextButton(
              onPressed: () async {
                final ok = await _confirm(
                  'Leave ${troop.name}?',
                  'You\'ll stop seeing the troop\'s data on your account. An '
                      'Admin can let you back in with the join code.',
                  'Leave',
                );
                if (ok) await _run(_session.leaveTroop);
              },
              child: const Text('Leave troop'),
            ),
          ],
        ),
      ]),
      if (admin) ...[
        _card('Join code', [
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  troop.joinCode,
                  style: const TextStyle(
                    fontSize: 22,
                    letterSpacing: 3,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy),
                tooltip: 'Copy join code',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: troop.joinCode));
                  _show('Join code copied');
                },
              ),
            ],
          ),
          const Text(
            'Share it only with your troop\'s adult leaders. New members join '
            'as Viewers until you give them more access below.',
            style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
          ),
        ]),
        _card('Members', [
          if (_members == null)
            const LinearProgressIndicator()
          else
            for (final member in _members!)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(member.name.isEmpty ? member.email : member.name),
                subtitle: Text(member.email),
                trailing: Row(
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
                      onChanged: member.uid == user.uid
                          ? null
                          : (level) {
                              if (level == null) return;
                              _run(() async {
                                await _session.cloud!.setRole(
                                  troop.id,
                                  member.uid,
                                  level,
                                );
                                await _loadMembers(troop.id);
                              });
                            },
                    ),
                    if (member.uid != user.uid)
                      IconButton(
                        icon: const Icon(Icons.person_remove_outlined),
                        color: AppTheme.scoutingRed,
                        tooltip: 'Remove ${member.name}',
                        onPressed: () async {
                          final ok = await _confirm(
                            'Remove ${member.name.isEmpty ? member.email : member.name}?',
                            'They will lose access to the troop\'s data.',
                            'Remove',
                          );
                          if (!ok) return;
                          await _run(() async {
                            await _session.cloud!.removeMember(
                              troop.id,
                              member.uid,
                            );
                            await _loadMembers(troop.id);
                          });
                        },
                      ),
                  ],
                ),
              ),
        ]),
      ],
    ];
  }
}
