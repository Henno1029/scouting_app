import 'dart:async';

import 'package:scouting_app/widgets/campsite/campsite_background.dart';

/// Runs before every test file: the campsite background stays still, so
/// pages can finish settling.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  CampsiteBackground.animate = false;
  await testMain();
}
