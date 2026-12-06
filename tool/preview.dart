// Opens the app without the sign-in step, for checking layouts locally:
//   flutter build web -t tool/preview.dart -o build/preview
import 'package:flutter/material.dart';
import 'package:scouting_app/main.dart';
import 'package:scouting_app/services/permission_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PermissionService.load();
  runApp(TroopApp());
}
