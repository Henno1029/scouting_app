import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../permission_service.dart';
import 'sync_service.dart';
import 'troop_cloud.dart';

/// Where the app stands with accounts.
class CloudState {
  /// Connected to the troop's Firebase project.
  final bool available;

  /// Still connecting when the app opens.
  final bool connecting;

  /// Signed in, and looking up the account's troop.
  final bool checking;

  /// Couldn't connect, usually because there's no internet.
  final bool failed;

  /// The person chose to carry on with the data on this device while offline.
  final bool offline;

  final CloudUser? user;
  final TroopInfo? troop;

  const CloudState({
    this.available = false,
    this.connecting = false,
    this.checking = false,
    this.failed = false,
    this.offline = false,
    this.user,
    this.troop,
  });
}

/// Ties together the account, its troop, its role and syncing.
class CloudSession {
  CloudSession._();

  static final CloudSession instance = CloudSession._();

  /// True when the app must be signed in before it can be used, as on the
  /// web. Tests and other builds leave it off and work on the device only.
  bool required = false;

  TroopCloud? _cloud;
  SyncService? _sync;
  StreamSubscription<CloudUser?>? _authSub;
  StreamSubscription<PermissionLevel?>? _roleSub;
  Future<TroopCloud> Function()? _connector;

  final ValueNotifier<CloudState> state = ValueNotifier(const CloudState());

  /// Goes up by one when another leader's change arrives, so open screens can
  /// reload.
  final ValueNotifier<int> dataChanged = ValueNotifier(0);

  TroopCloud? get cloud => _cloud;
  SyncService? get sync => _sync;

  void _set({
    bool? connecting,
    bool? checking,
    bool? failed,
    bool? offline,
    CloudUser? user,
    TroopInfo? troop,
    bool clearUser = false,
    bool clearTroop = false,
  }) {
    final now = state.value;
    state.value = CloudState(
      available: _cloud != null,
      connecting: connecting ?? false,
      checking: checking ?? false,
      failed: failed ?? false,
      offline: offline ?? now.offline,
      user: clearUser ? null : user ?? now.user,
      troop: clearTroop ? null : troop ?? now.troop,
    );
  }

  /// The account and troop this device was last in, while it waits to hear
  /// from Firebase that they're still right.
  (CloudUser, TroopInfo)? _remembered;

  /// Saved on this device only (keys starting `sync_` are never uploaded).
  static const String _sessionKey = 'sync_session';

  /// Connects using [connector], and again with [retry] if that failed, for
  /// example after the internet comes back.
  ///
  /// A device that was in a troop last time opens it straight away from its
  /// own copy, without waiting for Firebase to load and answer. Firebase then
  /// checks in the background: if the account was signed out or removed
  /// from the troop, the sign-in pages come back.
  Future<void> connect(Future<TroopCloud> Function() connector) async {
    _connector = connector;
    final remembered = _remembered ?? await _recall();
    _remembered = remembered;
    if (remembered != null) {
      final (user, troop) = remembered;
      _applyRole(troop.role, user: user);
      state.value = CloudState(user: user, troop: troop);
    } else {
      state.value = const CloudState(connecting: true);
    }
    try {
      await attach(await connector());
    } catch (error) {
      debugPrint('Troop accounts are unavailable: $error');
      final now = state.value;
      // Already in the troop from last time: carry on with this device's
      // copy until the connection comes back.
      state.value = _remembered != null
          ? CloudState(
              failed: true,
              offline: true,
              user: now.user,
              troop: now.troop,
            )
          : const CloudState(failed: true);
    }
  }

  /// The account and troop saved last time, if this device still has that
  /// troop's data.
  Future<(CloudUser, TroopInfo)?> _recall() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(_sessionKey);
      if (text == null) return null;
      final saved = jsonDecode(text) as Map<String, dynamic>;
      final troop = TroopInfo(
        id: saved['troopId'] as String,
        name: saved['troopName'] as String? ?? '',
        joinCode: saved['joinCode'] as String? ?? '',
        role: PermissionLevel.values.firstWhere(
          (level) => level.name == saved['role'],
          orElse: () => PermissionLevel.viewer,
        ),
      );
      if (!await SyncService.lastSynced(troop.id)) return null;
      final user = CloudUser(
        uid: saved['uid'] as String,
        email: saved['email'] as String? ?? '',
        name: saved['name'] as String? ?? '',
      );
      return (user, troop);
    } catch (_) {
      return null;
    }
  }

  Future<void> _remember(CloudUser? user, TroopInfo troop) async {
    if (user == null) return;
    _remembered = (user, troop);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _sessionKey,
      jsonEncode({
        'uid': user.uid,
        'email': user.email,
        'name': user.name,
        'troopId': troop.id,
        'troopName': troop.name,
        'joinCode': troop.joinCode,
        'role': troop.role.name,
      }),
    );
  }

  Future<void> _forget() async {
    _remembered = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
  }

  Future<void> retry() async {
    final connector = _connector;
    if (connector != null) await connect(connector);
  }

  /// Carries on with the data on this device, without signing in.
  void continueOffline() {
    state.value = const CloudState(failed: true, offline: true);
  }

  /// Connects to [cloud] and follows its sign-ins.
  Future<void> attach(TroopCloud cloud, {SyncService? sync}) async {
    await _stopListening();
    _cloud = cloud;
    _sync = sync ?? SyncService(cloud);
    _sync!.revision.addListener(() => dataChanged.value++);
    final remembered = _remembered;
    if (remembered != null) {
      // Stay in the troop from last time until Firebase says otherwise.
      _set(user: remembered.$1, troop: remembered.$2);
    } else {
      PermissionService.useTroopRole(null);
      final user = cloud.currentUser;
      _set(user: user, checking: user != null, clearTroop: true);
    }
    _authSub = cloud.authChanges().listen(_onUser);
  }

  Future<void> detach() async {
    await _stopListening();
    _remembered = null;
    PermissionService.useTroopRole(null);
    state.value = const CloudState();
  }

  /// Stops following the previous connection, leaving what's on screen.
  Future<void> _stopListening() async {
    await _authSub?.cancel();
    await _roleSub?.cancel();
    await _sync?.stop();
    _authSub = null;
    _roleSub = null;
    _cloud = null;
    _sync = null;
  }

  Future<void> _onUser(CloudUser? user) async {
    // Firebase also reports the sign-in as it was when the app connected.
    // Ignore a report that no longer matches who is signed in.
    if (user?.uid != _cloud?.currentUser?.uid) return;
    if (user == null) {
      await _leaveTroopMode();
      if (_remembered != null) await _forget();
      _set(clearUser: true, clearTroop: true);
      return;
    }
    final remembered = _remembered;
    if (remembered != null && _roleSub == null) {
      if (remembered.$1.uid == user.uid) {
        // Opened from last time: now start syncing, and follow the role,
        // which also notices if this account was removed from the troop.
        await _enterTroop(remembered.$2, download: false, user: user);
        return;
      }
      await _forget();
      _set(user: user, checking: true, clearTroop: true);
      await _findTroop(download: null);
      return;
    }
    // Already set up by signing in, creating or joining a troop just now.
    if (state.value.troop != null) return;
    _set(user: user, checking: true);
    await _findTroop(download: null);
  }

  /// Looks up the signed-in account's troop and enters it. [download] says
  /// whether to replace this device's data with the troop's; null decides by
  /// whether this device last synced that troop.
  Future<void> _findTroop({required bool? download}) async {
    TroopInfo? troop;
    try {
      troop = await _cloud!.myTroop();
    } catch (_) {
      troop = null;
    }
    if (state.value.troop != null) return;
    if (troop == null) {
      _set();
      return;
    }
    // A device that last synced another troop, or never synced, takes the
    // troop's copy rather than sending its own over everyone else's.
    await _enterTroop(
      troop,
      download: download ?? !await SyncService.lastSynced(troop.id),
    );
  }

  Future<void> _enterTroop(
    TroopInfo troop, {
    required bool download,
    CloudUser? user,
  }) async {
    final cloud = _cloud!;
    final sync = _sync!;
    if (download) await sync.download(troop.id);
    _applyRole(troop.role);
    final me = user ?? cloud.currentUser;
    _set(user: me, troop: troop);
    await _remember(me, troop);
    await _roleSub?.cancel();
    _roleSub = cloud.watchRole(troop.id).listen((role) async {
      if (role == null) {
        // Removed from the troop by an Admin.
        await _leaveTroopMode();
        await _forget();
        _set(clearTroop: true);
        return;
      }
      _applyRole(role);
      final current = state.value.troop;
      if (current != null && current.role != role) {
        final updated = TroopInfo(
          id: current.id,
          name: current.name,
          joinCode: current.joinCode,
          role: role,
        );
        _set(troop: updated);
        await _remember(state.value.user, updated);
      }
    });
    await sync.start(troop.id);
  }

  void _applyRole(PermissionLevel role, {CloudUser? user}) {
    _sync?.canUpload = role != PermissionLevel.viewer;
    user ??= _cloud?.currentUser ?? state.value.user;
    PermissionService.useTroopRole(
      role,
      name: user?.name.isNotEmpty == true ? user!.name : user?.email ?? '',
    );
  }

  Future<void> _leaveTroopMode() async {
    await _roleSub?.cancel();
    _roleSub = null;
    await _sync?.stop();
    PermissionService.useTroopRole(null);
  }

  // -------------------------------------------------------------- Actions

  /// Makes a new troop from what's on this device. Everything here becomes
  /// the troop's data.
  Future<TroopInfo> createTroop(String name) async {
    final troop = await _cloud!.createTroop(name);
    await _enterTroop(troop, download: false);
    return troop;
  }

  /// Joins a troop. This device's data is replaced with the troop's.
  Future<TroopInfo> joinTroop(String code) async {
    final troop = await _cloud!.joinTroop(code);
    await _enterTroop(troop, download: true);
    return troop;
  }

  /// Signs in, then enters the account's troop if it has one. On a device
  /// that last synced a different troop, or none, the troop's copy replaces
  /// what's here.
  Future<void> signIn(String email, String password) =>
      _signedIn(() => _cloud!.signIn(email, password));

  Future<void> signInWithGoogle() =>
      _signedIn(() => _cloud!.signInWithGoogle());

  Future<void> _signedIn(Future<CloudUser> Function() action) async {
    await _authSub?.cancel();
    try {
      final user = await action();
      _set(user: user, checking: true, clearTroop: true);
      await _findTroop(download: null);
    } finally {
      _authSub = _cloud!.authChanges().skip(1).listen(_onUser);
    }
  }

  Future<void> createAccount(String email, String password, String name) async {
    final user = await _cloud!.createAccount(email, password, name);
    _set(user: user, clearTroop: true);
  }

  Future<void> leaveTroop() async {
    final troop = state.value.troop;
    if (troop == null) return;
    await _cloud!.leaveTroop(troop.id);
    await _leaveTroopMode();
    await _forget();
    _set(clearTroop: true);
  }

  /// Signs out. With [clearDevice], the troop's data is also removed from
  /// this device, as it should be on a shared computer.
  Future<void> signOut({bool clearDevice = true}) async {
    await _sync?.syncNow();
    await _leaveTroopMode();
    await _cloud!.signOut();
    await _forget();
    if (clearDevice) await SyncService.clearDevice();
    _set(clearUser: true, clearTroop: true);
  }
}
