import 'package:flutter/material.dart';

import '../services/cloud/cloud_session.dart';
import '../services/cloud/troop_cloud.dart';
import '../services/scout_service.dart';
import '../theme/app_theme.dart';
import '../widgets/campsite/campsite_background.dart';
import '../widgets/relation_picker.dart';

/// What everyone sees first: sign in, then enter the troop code, then the
/// troop. Without a connection, it offers this device's own copy instead.
class TroopGate extends StatelessWidget {
  const TroopGate({super.key, required this.child});

  /// The app itself, shown once signed in to a troop.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final session = CloudSession.instance;
    if (!session.required) return child;
    return ValueListenableBuilder<CloudState>(
      valueListenable: session.state,
      builder: (context, cloud, _) {
        if (cloud.offline) return child;
        // In the troop, including straight away from last time while
        // Firebase is still loading.
        if (cloud.user != null && cloud.troop != null) {
          // New Viewers say whether they're a parent, a Scout or a leader.
          if (cloud.troop!.needsRelation) return _alone(const WhoAreYouPage());
          return child;
        }
        if (cloud.connecting || cloud.checking) return _alone(const _Waiting());
        if (cloud.failed || !cloud.available) return _alone(const _Offline());
        if (cloud.user == null) return _alone(const SignInPage());
        if (cloud.troop == null) {
          return _alone(JoinTroopPage(user: cloud.user!));
        }
        return child;
      },
    );
  }

  /// These pages sit above the app's own navigator, so each gets one of its
  /// own for text field menus and messages.
  Widget _alone(Widget page) => Navigator(
    key: ValueKey(page.runtimeType),
    pages: [MaterialPage(child: page)],
    onDidRemovePage: (_) {},
  );
}

/// The app's mark and name, at the top of each sign-in step.
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Image.asset(
            'assets/branding/app_icon.png',
            width: 96,
            height: 96,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Troop Manager',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: AppTheme.scoutingDarkBlue,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Plan your troop\'s year and track advancement together.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.scoutingWarmGray),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

/// A centered, narrow page, so the sign-in steps look right on any screen.
class _Page extends StatelessWidget {
  const _Page({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CampsiteBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(color: Color(0x33000000), blurRadius: 16),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [const _Brand(), ...children],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) {
    return const _Page(
      children: [
        Center(child: CircularProgressIndicator()),
        SizedBox(height: 12),
        Text('Connecting to your troop...', textAlign: TextAlign.center),
      ],
    );
  }
}

class _Offline extends StatelessWidget {
  const _Offline();

  @override
  Widget build(BuildContext context) {
    final session = CloudSession.instance;
    return _Page(
      children: [
        const Icon(
          Icons.cloud_off_outlined,
          size: 40,
          color: AppTheme.scoutingWarmGray,
        ),
        const SizedBox(height: 8),
        const Text(
          'Can\'t reach the troop right now',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        const Text(
          'Signing in needs an internet connection. You can use the copy of '
          'the troop saved on this device, and it catches up next time you '
          'sign in.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: session.retry,
          icon: const Icon(Icons.refresh),
          label: const Text('Try again'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: session.continueOffline,
          child: const Text('Use this device\'s copy'),
        ),
      ],
    );
  }
}

/// Signing in with Google, or with an email and password.
class SignInPage extends StatefulWidget {
  const SignInPage({super.key});

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _creating = false;
  bool _working = false;
  String _error = '';

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _working = true;
      _error = '';
    });
    try {
      await action();
    } on CloudException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Something went wrong: $error');
    }
    if (mounted) setState(() => _working = false);
  }

  Future<void> _submit() => _run(() async {
    final session = CloudSession.instance;
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      throw const CloudException('Enter your email and password.');
    }
    if (_creating) {
      if (_name.text.trim().isEmpty) {
        throw const CloudException('Enter your name.');
      }
      await session.createAccount(_email.text, _password.text, _name.text);
    } else {
      await session.signIn(_email.text, _password.text);
    }
  });

  @override
  Widget build(BuildContext context) {
    final session = CloudSession.instance;
    return _Page(
      children: [
        FilledButton.icon(
          onPressed: _working ? null : () => _run(session.signInWithGoogle),
          icon: const Icon(Icons.account_circle_outlined),
          label: const Text('Sign in with Google'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Row(
            children: [
              Expanded(child: Divider()),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'or use email',
                  style: TextStyle(color: AppTheme.scoutingWarmGray),
                ),
              ),
              Expanded(child: Divider()),
            ],
          ),
        ),
        if (_creating) ...[
          TextField(
            controller: _name,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Your name'),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _password,
          obscureText: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Password',
            helperText: _creating ? 'At least 6 characters' : null,
          ),
        ),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _error,
              style: const TextStyle(color: AppTheme.scoutingRed),
            ),
          ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _working ? null : _submit,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: _working
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(_creating ? 'Create account' : 'Sign in'),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => setState(() {
            _creating = !_creating;
            _error = '';
          }),
          child: Text(
            _creating
                ? 'Already have an account? Sign in'
                : 'New here? Create an account',
          ),
        ),
        if (!_creating)
          TextButton(
            onPressed: _working
                ? null
                : () => _run(() async {
                    if (_email.text.trim().isEmpty) {
                      throw const CloudException(
                        'Type your email first, then press this again.',
                      );
                    }
                    await session.cloud!.sendPasswordReset(_email.text);
                    if (mounted) {
                      setState(
                        () => _error = 'A password reset email is on its way.',
                      );
                    }
                  }),
            child: const Text('Forgot password?'),
          ),
      ],
    );
  }
}

/// After signing in: enter the troop code, or start a new troop.
class JoinTroopPage extends StatefulWidget {
  const JoinTroopPage({super.key, required this.user});

  final CloudUser user;

  @override
  State<JoinTroopPage> createState() => _JoinTroopPageState();
}

class _JoinTroopPageState extends State<JoinTroopPage> {
  final TextEditingController _code = TextEditingController();
  final TextEditingController _troopName = TextEditingController();
  bool _starting = false;
  bool _working = false;
  String _error = '';

  @override
  void dispose() {
    _code.dispose();
    _troopName.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _working = true;
      _error = '';
    });
    try {
      await action();
    } on CloudException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Something went wrong: $error');
    }
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    final session = CloudSession.instance;
    final who = widget.user.name.isNotEmpty
        ? widget.user.name
        : widget.user.email;
    return _Page(
      children: [
        Text(
          'Welcome, $who',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        Text(
          _starting
              ? 'Name your troop. You\'ll be its Admin and get a code for your '
                    'other leaders.'
              : 'Enter the troop code your Scoutmaster or troop Admin gave you.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        if (_starting)
          TextField(
            controller: _troopName,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: 'Troop name',
              hintText: 'Troop 123',
            ),
          )
        else
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, letterSpacing: 4),
            decoration: const InputDecoration(labelText: 'Troop code'),
            onSubmitted: (_) => _join(),
          ),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _error,
              style: const TextStyle(color: AppTheme.scoutingRed),
            ),
          ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _working ? null : (_starting ? _start : _join),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: _working
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(_starting ? 'Start troop' : 'Join troop'),
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => setState(() {
            _starting = !_starting;
            _error = '';
          }),
          child: Text(
            _starting
                ? 'I have a troop code'
                : 'Starting a new troop? Set it up here',
          ),
        ),
        TextButton(
          onPressed: _working
              ? null
              : () => _run(() => session.signOut(clearDevice: false)),
          child: const Text('Use a different account'),
        ),
      ],
    );
  }

  Future<void> _join() => _run(() async {
    if (_code.text.trim().isEmpty) {
      throw const CloudException('Enter your troop code.');
    }
    await CloudSession.instance.joinTroop(_code.text);
  });

  Future<void> _start() => _run(() async {
    if (_troopName.text.trim().isEmpty) {
      throw const CloudException('Enter your troop\'s name.');
    }
    await CloudSession.instance.createTroop(_troopName.text);
  });
}

/// After joining: is this person a parent (of which Scouts), a Scout
/// (which one) or an adult leader? Asked once; Admins can change it later
/// on Troop Members.
class WhoAreYouPage extends StatefulWidget {
  const WhoAreYouPage({super.key});

  @override
  State<WhoAreYouPage> createState() => _WhoAreYouPageState();
}

class _WhoAreYouPageState extends State<WhoAreYouPage> {
  List<String>? _scouts;
  RelationChoice _choice = (relation: null, scouts: const []);
  bool _working = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // It may already have been answered on another device.
    final session = CloudSession.instance;
    await session.refreshMembership();
    // New members can't see the troop's data yet, only the list of names
    // that leaders' devices share for this.
    final troopId = session.state.value.troop?.id;
    var scouts = <String>[];
    try {
      if (session.cloud != null && troopId != null) {
        scouts = await session.cloud!.readRoster(troopId);
      }
    } catch (_) {
      scouts = [];
    }
    if (scouts.isEmpty) {
      scouts = [
        for (final scout in await ScoutService.load())
          if ((scout['name'] ?? '').trim().isNotEmpty) scout['name']!.trim(),
      ];
    }
    scouts.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (mounted) setState(() => _scouts = scouts);
  }

  Future<void> _save() async {
    final relation = _choice.relation;
    if (relation == null) return;
    setState(() {
      _working = true;
      _error = '';
    });
    try {
      await CloudSession.instance.setMyRelation(relation, _choice.scouts);
    } on CloudException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              "Couldn't save that. Check the internet and try "
              'again.',
        );
      }
    }
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    final troop = CloudSession.instance.state.value.troop;
    final scouts = _scouts;
    return _Page(
      children: [
        Text(
          'Welcome to ${troop?.name.isNotEmpty == true ? troop!.name : 'the troop'}!',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 6),
        const Text('Who are you in the troop?', textAlign: TextAlign.center),
        const SizedBox(height: 16),
        if (scouts == null)
          const Center(child: CircularProgressIndicator())
        else
          RelationPicker(
            scouts: scouts,
            onChanged: (choice) => setState(() => _choice = choice),
          ),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _error,
              style: const TextStyle(color: AppTheme.scoutingRed),
            ),
          ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _working || !RelationPicker.complete(_choice)
              ? null
              : _save,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          child: _working
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Continue'),
        ),
        const SizedBox(height: 6),
        const Text(
          "Picked the wrong one? A troop Admin can change it.",
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
        ),
        TextButton(
          onPressed: _working
              ? null
              : () => CloudSession.instance.signOut(clearDevice: false),
          child: const Text('Use a different account'),
        ),
      ],
    );
  }
}
