import 'widgets/notification_bell.dart';

import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'models/event_group.dart';
import 'screens/health_forms_screen.dart';
import 'screens/leader_guide_screen.dart';
import 'screens/patrol_points_screen.dart';
import 'screens/skit_screen.dart';
import 'screens/account_screen.dart';
import 'screens/ask_screen.dart';
import 'screens/badge_planner_screen.dart';
import 'screens/branding_screen.dart';
import 'screens/calculation_screen.dart';
import 'screens/counselors_screen.dart';
import 'screens/eagle_projects_screen.dart';
import 'screens/event_detail_screen.dart';
import 'screens/event_list_screen.dart';
import 'screens/gear_screen.dart';
import 'screens/home_screen.dart';
import 'screens/import_screen.dart';
import 'screens/members_screen.dart';
import 'screens/newsletter_screen.dart';
import 'screens/review_ready_screen.dart';
import 'screens/scout_detail_screen.dart';
import 'screens/scout_list_screen.dart';
import 'screens/take_attendance_screen.dart';
import 'screens/troop_gate.dart';
import 'screens/users_screen.dart';
import 'services/cloud/cloud_session.dart';
import 'services/cloud/firestore_troop_cloud.dart';
import 'services/permission_service.dart';
import 'theme/app_theme.dart';
import 'widgets/campsite/campsite_background.dart';
import 'widgets/update_banner.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await PermissionService.load();
  if (kIsWeb) {
    // On the web everyone signs in and joins their troop first.
    CloudSession.instance.required = true;
    unawaited(CloudSession.instance.connect(_connectTroopAccounts));
  }
  runApp(TroopApp());
}

bool _firebaseStarted = false;

/// Connects to the troop's Firebase project for accounts and sync.
Future<FirestoreTroopCloud> _connectTroopAccounts() async {
  if (!_firebaseStarted) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.web);
    _firebaseStarted = true;
  }
  return FirestoreTroopCloud();
}

/// For messages and pop-ups from outside any one page, like a notification
/// that the troop computer answered a question.
final GlobalKey<ScaffoldMessengerState> appMessenger =
    GlobalKey<ScaffoldMessengerState>();
final GlobalKey<NavigatorState> appNavigator = GlobalKey<NavigatorState>();

class TroopApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: "Troop Manager",
      scaffoldMessengerKey: appMessenger,
      navigatorKey: appNavigator,
      theme: CampsiteBackground.behindEveryPage(AppTheme.build()),
      initialRoute: "/",
      // Sign-in and the troop code come before every page.
      // A new version published while the app is open offers a reload.
      // Answers from the troop computer pop up wherever you are.
      builder: (context, child) => UpdateBanner(
        child: NotificationPopups(
          messenger: appMessenger,
          navigator: appNavigator,
          child: TroopGate(child: child ?? const SizedBox()),
        ),
      ),
      routes: {
        "/": (context) => const HomeScreen(),
        "/scoutList": (context) => ScoutListScreen(),
        "/scoutDetail": (context) {
          final scout =
              ModalRoute.of(context)!.settings.arguments as Map<String, String>;
          return ScoutDetailScreen(scout: scout);
        },
        "/eventList": (context) => EventListScreen(),
        "/eventDetail": (context) => EventDetailScreen(
          group: ModalRoute.of(context)!.settings.arguments as EventGroup,
        ),
        "/badgePlanner": (context) => const BadgePlannerScreen(),
        "/ask": (context) => const AskScreen(),
        "/account": (context) => const AccountScreen(),
        "/members": (context) => const MembersScreen(),
        "/newsletter": (context) => const NewsletterScreen(),
        "/users": (context) => const UsersScreen(),
        "/calculation": (context) => const CalculationScreen(),
        "/attendance": (context) => const TakeAttendanceScreen(),
        "/counselors": (context) => const CounselorsScreen(),
        "/reviewReady": (context) => const ReviewReadyScreen(),
        "/eagle": (context) => const EagleProjectsScreen(),
        "/gear": (context) => const GearScreen(),
        "/leaderGuide": (context) => const LeaderGuideScreen(),
        "/patrolPoints": (context) => const PatrolPointsScreen(),
        "/healthForms": (context) => const HealthFormsScreen(),
        "/skits": (context) => const SkitScreen(),
        "/branding": (context) => BrandingScreen(),
        "/import": (context) => ImportScreen(),
      },
    );
  }
}
