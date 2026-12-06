import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
    final raw = prefs.getString(_hashesKey);
    _hashes = prefs.getString(_troopKey) == troopId && raw != null
        ? Map<String, String>.from(jsonDecode(raw) as Map)
        : {};
  }

  Future<void> _saveHashes(SharedPreferences prefs) async {
    await prefs.setString(_hashesKey, jsonEncode(_hashes));
    if (_troopId != null) await prefs.setString(_troopKey, _troopId!);
  }

  /// Starts syncing with [troopId]. A device that last synced a different
  /// troop, or none, sends everything it has on the first pass.
  Future<void> start(String troopId) async {
    await stop();
    _troopId = troopId;
    final prefs = await SharedPreferences.getInstance();
    await _loadHashes(prefs, troopId);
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
    _troopId = null;
    _seen.clear();
    status.value = const SyncStatus(SyncPhase.off);
  }

  /// Replaces this device's troop data with the troop's copy, for joining a
  /// troop or signing in on a new device.
  Future<void> download(String troopId) async {
    final remote = await _cloud.readAll(troopId);
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where(shared).toList()) {
      if (!remote.containsKey(key)) await prefs.remove(key);
    }
    _hashes = {};
    for (final entry in remote.entries) {
      await _store(prefs, entry.key, entry.value);
      _hashes[entry.key] = hash(entry.value);
    }
    _troopId = troopId;
    await _saveHashes(prefs);
    revision.value++;
  }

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
    for (final key in prefs.getKeys().where(shared).toList()) {
      await prefs.remove(key);
    }
    await prefs.remove(_hashesKey);
    await prefs.remove(_troopKey);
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
      if (changed) await _saveHashes(prefs);
      status.value = SyncStatus(SyncPhase.synced, lastSynced: DateTime.now());
    } catch (error) {
      status.value = SyncStatus(SyncPhase.error, message: '$error');
    } finally {
      _busy = false;
    }
  }

  Future<void> _applyRemote(List<StoredValue> values) async {
    if (_troopId == null || values.isEmpty) return;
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
    if (applied) revision.value++;
  }
}
