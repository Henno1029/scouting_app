import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'family_data.dart';
import 'troop_cloud.dart';

enum SyncPhase { off, syncing, synced, error }

class SyncStatus {
  final SyncPhase phase;
  final String message;
  final DateTime? lastSynced;

  const SyncStatus(this.phase, {this.message = '', this.lastSynced});
}

/// Keeps this device's saved data and the troop's shared copy the same.
///
/// The app reads and writes its data on the device as always. Every few
/// seconds this uploads whatever changed here, and it applies changes other
/// leaders make as they arrive. If the same thing changed in both places
/// before they met, the change made on this device wins.
class SyncService {
  SyncService(this._cloud, {this.interval = const Duration(seconds: 3)});

  final TroopCloud _cloud;
  final Duration interval;

  /// Kept on each device: who uses this device, and sync's own records.
  static const Set<String> deviceOnly = {
    'users',
    'current_user',
    'permission_password',
  };
  static const String _hashesKey = 'sync_hashes';
  static const String _troopKey = 'sync_troop';

  /// 'family' while this device holds only a parent's or Scout's own copy.
  static const String _modeKey = 'sync_mode';

  /// What this device last shared with each family member, so it isn't sent
  /// again unchanged.
  static const String _familyHashesKey = 'sync_family_hashes';

  static bool shared(String key) =>
      !deviceOnly.contains(key) && !key.startsWith('sync_');

  /// Goes up by one each time another leader's change arrives, so screens can
  /// reload.
  final ValueNotifier<int> revision = ValueNotifier(0);
  final ValueNotifier<SyncStatus> status = ValueNotifier(
    const SyncStatus(SyncPhase.off),
  );

  /// False for Viewers: they only receive changes, and the troop's copy wins
  /// over anything changed on their device.
  bool canUpload = true;

  String? _troopId;
  Map<String, String> _hashes = {};

  /// True on a parent's or Scout's device: it receives only their own copy.
  bool _familyMode = false;
  bool get familyMode => _familyMode;

  /// Members to share a copy with, and what was last sent to each.
  List<TroopMember> _families = [];
  Map<String, String> _familyHashes = {};
  bool _familiesDirty = true;
  StreamSubscription<List<TroopMember>>? _membersSub;
  StreamSubscription<String?>? _familySub;

  /// The last value object seen for each key. SharedPreferences hands back the
  /// same object until a value changes, so unchanged data isn't re-read.
  final Map<String, Object?> _seen = {};
  Timer? _timer;
  StreamSubscription<List<StoredValue>>? _subscription;
  bool _busy = false;

  String? get troopId => _troopId;

  // ------------------------------------------------------------ Encoding

  /// One saved value as text, keeping its type. Strings are stored as they
  /// are, without escaping, since they can be large.
  static String? encode(Object? value) => switch (value) {
    String() => 's:$value',
    bool() => 'b:$value',
    int() => 'i:$value',
    double() => 'd:$value',
    List() => 'l:${jsonEncode(value)}',
    _ => null,
  };

  static Future<void> _store(
    SharedPreferences prefs,
    String key,
    String text,
  ) async {
    final body = text.substring(2);
    switch (text.substring(0, 2)) {
      case 's:':
        await prefs.setString(key, body);
      case 'b:':
        await prefs.setBool(key, body == 'true');
      case 'i:':
        await prefs.setInt(key, int.parse(body));
      case 'd:':
        await prefs.setDouble(key, double.parse(body));
      case 'l:':
        await prefs.setStringList(
          key,
          (jsonDecode(body) as List).map((e) => '$e').toList(),
        );
    }
  }

  static String hash(String text) => sha1.convert(utf8.encode(text)).toString();

  // -------------------------------------------------------------- Start/stop

  Future<void> _loadHashes(SharedPreferences prefs, String troopId) async {
    final sameTroop = prefs.getString(_troopKey) == troopId;
    final raw = prefs.getString(_hashesKey);
    _hashes = sameTroop && raw != null
        ? Map<String, String>.from(jsonDecode(raw) as Map)
        : {};
    final family = prefs.getString(_familyHashesKey);
    _familyHashes = sameTroop && family != null
        ? Map<String, String>.from(jsonDecode(family) as Map)
        : {};
  }

  Future<void> _saveHashes(SharedPreferences prefs) async {
    await prefs.setString(_hashesKey, jsonEncode(_hashes));
    await prefs.setString(_familyHashesKey, jsonEncode(_familyHashes));
    if (_troopId != null) await prefs.setString(_troopKey, _troopId!);
    await prefs.setString(_modeKey, _familyMode ? 'family' : 'all');
  }

  /// Removes every piece of troop data from this device, keeping sync's own
  /// records.
  static Future<void> _clearShared(SharedPreferences prefs) async {
    for (final key in prefs.getKeys().where(shared).toList()) {
      await prefs.remove(key);
    }
  }

  /// Starts syncing with [troopId]. A device that last synced a different
  /// troop, or none, sends everything it has on the first pass.
  Future<void> start(String troopId) async {
    await stop();
    _troopId = troopId;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_modeKey) == 'family') {
      // This device held only a family's copy: take the troop's whole copy.
      // Offline, start empty; the troop's copy arrives once connected. Its
      // records of the family copy must not be taken as the troop's, or
      // they'd look deleted here and be deleted for everyone.
      try {
        await download(troopId);
      } catch (_) {
        await _clearShared(prefs);
        _hashes = {};
        _familyHashes = {};
        _familyMode = false;
        await _saveHashes(prefs);
      }
    }
    _familyMode = false;
    await _loadHashes(prefs, troopId);
    _familiesDirty = true;
    // Leaders' devices share each parent and Scout their own copy. Viewers
    // can read the list too, but only Editors and Admins write the copies.
    _membersSub = _cloud.watchMembers(troopId).listen((members) {
      _families = [
        for (final member in members)
          if (!member.seesAll && member.relation != null) member,
      ];
      _familiesDirty = true;
    }, onError: (Object _) {});
    _subscription = _cloud
        .watch(troopId)
        .listen(
          _applyRemote,
          onError: (Object error) =>
              status.value = SyncStatus(SyncPhase.error, message: '$error'),
        );
    await syncNow();
    _timer = Timer.periodic(interval, (_) => syncNow());
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await _subscription?.cancel();
    _subscription = null;
    await _membersSub?.cancel();
    _membersSub = null;
    await _familySub?.cancel();
    _familySub = null;
    _families = [];
    _troopId = null;
    _seen.clear();
    status.value = const SyncStatus(SyncPhase.off);
  }

  /// Replaces this device's troop data with the troop's copy, for joining a
  /// troop or signing in on a new device.
  Future<void> download(String troopId) async {
    final remote = await _cloud.readAll(troopId);
    final prefs = await SharedPreferences.getInstance();
    await _replaceWith(prefs, remote);
    _troopId = troopId;
    _familyMode = false;
    _familyHashes = {};
    await _saveHashes(prefs);
    revision.value++;
  }

  Future<void> _replaceWith(
    SharedPreferences prefs,
    Map<String, String> values,
  ) async {
    for (final key in prefs.getKeys().where(shared).toList()) {
      if (!values.containsKey(key)) await prefs.remove(key);
    }
    _hashes = {};
    for (final entry in values.entries) {
      if (!shared(entry.key)) continue;
      await _store(prefs, entry.key, entry.value);
      _hashes[entry.key] = hash(entry.value);
    }
  }

  // ------------------------------------------------------- Family members

  /// Starts a parent's or Scout's device: it holds only the copy of their
  /// own Scouts that a leader's device shares with them ([uid]), and never
  /// uploads. Any of the troop's data already here is removed first.
  Future<void> startFamily(String troopId, String uid) async {
    await stop();
    _troopId = troopId;
    _familyMode = true;
    canUpload = false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_modeKey) != 'family' ||
        prefs.getString(_troopKey) != troopId) {
      await _clearShared(prefs);
      _hashes = {};
      revision.value++;
    }
    _familyHashes = {};
    await _saveHashes(prefs);
    status.value = const SyncStatus(SyncPhase.syncing);
    _familySub = _cloud
        .watchFamily(troopId, uid)
        .listen(
          (text) => _applyFamily(prefs, text),
          onError: (Object error) =>
              status.value = SyncStatus(SyncPhase.error, message: '$error'),
        );
  }

  /// Message shown while a family member has nothing shared with them yet.
  static const String waitingForLeader =
      "Your Scout's information appears once a troop leader's device has "
      'shared it. That happens the next time an Editor or Admin opens the '
      'app.';

  Future<void> _applyFamily(SharedPreferences prefs, String? text) async {
    if (!_familyMode) return;
    Map<String, String> values = {};
    if (text != null) {
      try {
        values = Map<String, String>.from(jsonDecode(text) as Map);
      } on Object {
        values = {};
      }
    }
    await _replaceWith(prefs, values);
    await _saveHashes(prefs);
    revision.value++;
    status.value = text == null
        ? const SyncStatus(SyncPhase.synced, message: waitingForLeader)
        : SyncStatus(SyncPhase.synced, lastSynced: DateTime.now());
  }

  /// On an Editor's or Admin's device, shares each parent and Scout the copy
  /// of their own Scouts, and everyone the list of Scouts' names to pick
  /// from when they join. Only what changed is sent.
  Future<void> _shareWithFamilies(
    SharedPreferences prefs,
    String troopId,
  ) async {
    if (!_familiesDirty) return;
    _familiesDirty = false;
    final troopData = <String, String>{
      for (final key in prefs.getKeys().where(shared))
        if (encode(prefs.get(key)) case final text?) key: text,
    };
    var changed = false;
    final names = FamilyData.scoutNames(troopData);
    final rosterHash = hash(names.join('\n'));
    if (_familyHashes[_rosterEntry] != rosterHash) {
      await _cloud.writeRoster(troopId, names);
      _familyHashes[_rosterEntry] = rosterHash;
      changed = true;
    }
    final current = <String>{};
    for (final member in _families) {
      current.add(member.uid);
      final text = jsonEncode(FamilyData.bundle(troopData, member.scouts));
      final digest = hash(text);
      if (_familyHashes[member.uid] == digest) continue;
      await _cloud.writeFamily(troopId, member.uid, text);
      _familyHashes[member.uid] = digest;
      changed = true;
    }
    for (final uid in _familyHashes.keys.toList()) {
      if (uid == _rosterEntry || current.contains(uid)) continue;
      await _cloud.deleteFamily(troopId, uid);
      _familyHashes.remove(uid);
      changed = true;
    }
    if (changed) await _saveHashes(prefs);
  }

  static const String _rosterEntry = '#roster';

  /// True if this device's data was last synced with [troopId], so it can
  /// carry on from where it left off instead of downloading everything.
  static Future<bool> lastSynced(String troopId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_troopKey) == troopId &&
        prefs.getString(_hashesKey) != null;
  }

  /// Removes the troop's data from this device, for signing out on a shared
  /// computer.
  static Future<void> clearDevice() async {
    final prefs = await SharedPreferences.getInstance();
    await _clearShared(prefs);
    await prefs.remove(_hashesKey);
    await prefs.remove(_troopKey);
    await prefs.remove(_modeKey);
    await prefs.remove(_familyHashesKey);
  }

  // ---------------------------------------------------------------- Syncing

  /// Uploads whatever changed on this device since the last pass.
  Future<void> syncNow() async {
    final troopId = _troopId;
    if (troopId == null || _busy) return;
    _busy = true;
    try {
      // No reload: every change goes through this same storage object, and
      // reloading would make unchanged values look new and re-read them all.
      final prefs = await SharedPreferences.getInstance();
      var changed = false;
      if (!canUpload) {
        status.value = SyncStatus(SyncPhase.synced, lastSynced: DateTime.now());
        return;
      }
      final keys = prefs.getKeys().where(shared).toSet();
      for (final key in keys) {
        final value = prefs.get(key);
        if (_seen.containsKey(key) && identical(_seen[key], value)) continue;
        final text = encode(value);
        if (text == null) continue;
        final digest = hash(text);
        if (_hashes[key] != digest) {
          status.value = const SyncStatus(SyncPhase.syncing);
          await _cloud.write(troopId, key, text);
          _hashes[key] = digest;
          changed = true;
        }
        _seen[key] = value;
      }
      for (final key in _hashes.keys.toList()) {
        if (keys.contains(key)) continue;
        await _cloud.delete(troopId, key);
        _hashes.remove(key);
        _seen.remove(key);
        changed = true;
      }
      if (changed) {
        _familiesDirty = true;
        await _saveHashes(prefs);
      }
      await _shareWithFamilies(prefs, troopId);
      status.value = SyncStatus(SyncPhase.synced, lastSynced: DateTime.now());
    } catch (error) {
      // Try sharing again on the next pass.
      _familiesDirty = true;
      status.value = SyncStatus(SyncPhase.error, message: '$error');
    } finally {
      _busy = false;
    }
  }

  Future<void> _applyRemote(List<StoredValue> values) async {
    if (_troopId == null || values.isEmpty || _familyMode) return;
    final prefs = await SharedPreferences.getInstance();
    var applied = false;
    for (final value in values) {
      if (!shared(value.key)) continue;
      final localText = encode(prefs.get(value.key));
      final localChanged =
          localText != null &&
          _hashes.containsKey(value.key) &&
          hash(localText) != _hashes[value.key];
      if (localChanged && canUpload) continue;
      final text = value.text;
      if (text == null) {
        if (prefs.containsKey(value.key)) {
          await prefs.remove(value.key);
          applied = true;
        }
        _hashes.remove(value.key);
      } else {
        final digest = hash(text);
        if (localText == null || hash(localText) != digest) {
          await _store(prefs, value.key, text);
          applied = true;
        }
        _hashes[value.key] = digest;
      }
      _seen.remove(value.key);
    }
    await _saveHashes(prefs);
    if (applied) {
      _familiesDirty = true;
      revision.value++;
    }
  }
}
