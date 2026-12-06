import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../utils/app_version.dart';

/// Notices when a newer version of the app has been published while this
/// one is open, so a tab or installed window left open for days can offer to
/// reload. It only asks the app's own website which build it serves.
class UpdateService with WidgetsBindingObserver {
  UpdateService._();

  static final UpdateService instance = UpdateService._();

  /// Whether a newer version is ready.
  final ValueNotifier<bool> available = ValueNotifier(false);

  String? _running;
  Timer? _timer;
  bool _started = false;

  /// How often to check while the app is open.
  static const Duration every = Duration(minutes: 5);

  /// Starts watching. Only on the web; tests and other platforms skip it.
  void start() {
    if (_started || !kIsWeb) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    servedBuildTag().then((tag) => _running = tag);
    _timer = Timer.periodic(every, (_) => check());
  }

  /// Checks now whether the website has a different build than this one.
  Future<void> check() async {
    if (available.value) return;
    final served = await servedBuildTag();
    if (served == null) return;
    if (_running == null) {
      _running = served;
    } else if (served != _running) {
      available.value = true;
      _timer?.cancel();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back to the tab or window is a good moment to look.
    if (state == AppLifecycleState.resumed) check();
  }

  void reload() => reloadApp();
}
