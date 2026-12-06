import '../widgets/notification_bell.dart';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/branding_service.dart';
import '../services/cloud/cloud_session.dart';
import '../services/permission_service.dart';
import '../theme/app_theme.dart';
import '../widgets/campsite/campsite_background.dart';

/// One place the home screen can take you.
class _Destination {
  final String title;
  final IconData icon;
  final VoidCallback onTap;

  const _Destination(this.title, this.icon, this.onTap);
}

/// The home screen: the troop's logo and name, then every page grouped by
/// what it's for.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  TroopLogo? _troopLogo;
  String? _troopName;
  String? _troopWebsite;

  @override
  void initState() {
    super.initState();
    _loadBranding();
  }

  Future<void> _loadBranding() async {
    final logo = await BrandingService.loadTroopLogo();
    final name = await BrandingService.loadTroopName();
    final website = await BrandingService.loadTroopWebsite();
    if (!mounted) return;
    setState(() {
      _troopLogo = logo;
      _troopName = name;
      _troopWebsite = website;
    });
  }

  Future<void> _open(String route) async {
    await Navigator.pushNamed(context, route);
    // Branding, uploads and other leaders' changes can all alter the header.
    if (mounted) _loadBranding();
  }

  Future<void> _openTroopWebsite() async {
    final uri = Uri.tryParse(_troopWebsite ?? '');
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the troop website.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CloudState>(
      valueListenable: CloudSession.instance.state,
      builder: (context, cloud, _) => ValueListenableBuilder<PermissionState>(
        valueListenable: PermissionService.state,
        builder: (context, permissions, _) => Scaffold(
          appBar: AppBar(
            title: const Text('Navigation Hub'),
            actions: [
              const NotificationBell(),
              IconButton(
                icon: const Icon(Icons.groups_2_outlined),
                tooltip: permissions.canAdmin
                    ? 'Troop Members & Positions'
                    : 'Troop Members',
                onPressed: () => _open('/members'),
              ),
              if (cloud.available)
                IconButton(
                  icon: Icon(
                    cloud.troop != null
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_outlined,
                  ),
                  tooltip: cloud.troop != null
                      ? 'Troop account: ${cloud.troop!.name}'
                      : 'Troop account',
                  onPressed: () => _open('/account'),
                ),
              if (cloud.troop == null)
                IconButton(
                  icon: Icon(
                    permissions.setupMode
                        ? Icons.manage_accounts_outlined
                        : Icons.account_circle,
                  ),
                  tooltip: _whoText(cloud, permissions),
                  onPressed: () => _open('/users'),
                ),
              IconButton(
                icon: const Icon(Icons.badge_outlined),
                tooltip: 'Branding & Patrols',
                onPressed: () => _open('/branding'),
              ),
            ],
          ),
          body: CampsiteBackground(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(color: Color(0x33000000), blurRadius: 16),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _logo(),
                      const SizedBox(height: 12),
                      Text(
                        _troopName == null || _troopName!.isEmpty
                            ? (cloud.troop?.name ?? 'Troop Manager')
                            : _troopName!,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: AppTheme.scoutingDarkBlue,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text(
                        'Scouting America',
                        style: TextStyle(
                          color: AppTheme.scoutingWarmGray,
                          fontSize: 14,
                        ),
                      ),
                      if (cloud.troop != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            _whoText(cloud, permissions),
                            style: const TextStyle(
                              color: AppTheme.scoutingWarmGray,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      const SizedBox(height: 8),
                      for (final section in _sections(cloud, permissions))
                        if (section.$2.isNotEmpty) ...[
                          _heading(section.$1),
                          for (final item in section.$2) _navButton(item),
                        ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _whoText(CloudState cloud, PermissionState permissions) {
    final user = cloud.user;
    if (cloud.troop != null && user != null) {
      final who = user.name.isNotEmpty ? user.name : user.email;
      return 'Signed in as $who (${permissions.level.label})';
    }
    if (permissions.setupMode) return 'Users & Permissions';
    return '${permissions.current?.name ?? 'User'} (${permissions.level.label})';
  }

  /// The buttons, grouped by what they're for.
  List<(String, List<_Destination>)> _sections(
    CloudState cloud,
    PermissionState permissions,
  ) {
    final hasWebsite = _troopWebsite != null && _troopWebsite!.isNotEmpty;
    return [
      (
        'Scouts',
        [
          _Destination(
            'Scout Page',
            Icons.groups_outlined,
            () => _open('/scoutList'),
          ),
          _Destination(
            'Merit Badge Planner',
            Icons.military_tech_outlined,
            () => _open('/badgePlanner'),
          ),
          _Destination(
            'Ready for Review',
            Icons.fact_check_outlined,
            () => _open('/reviewReady'),
          ),
          _Destination(
            'Eagle Projects',
            Icons.flag_outlined,
            () => _open('/eagle'),
          ),
        ],
      ),
      (
        'Events',
        [
          _Destination(
            'Event Page',
            Icons.event_outlined,
            () => _open('/eventList'),
          ),
          _Destination(
            'Take Attendance',
            Icons.how_to_reg_outlined,
            () => _open('/attendance'),
          ),
          _Destination(
            'Monthly Email',
            Icons.mail_outline,
            () => _open('/newsletter'),
          ),
        ],
      ),
      (
        'Troop',
        [
          _Destination(
            'Ask Your Troop',
            Icons.chat_bubble_outline,
            () => _open('/ask'),
          ),
          _Destination(
            'Calculation Page',
            Icons.calculate_outlined,
            () => _open('/calculation'),
          ),
          _Destination(
            'Gear & Trailer',
            Icons.inventory_2_outlined,
            () => _open('/gear'),
          ),
          _Destination(
            'Upload Data',
            Icons.upload_file_outlined,
            () => _open('/import'),
          ),
          if (hasWebsite)
            _Destination('Troop Website', Icons.public, _openTroopWebsite),
        ],
      ),
    ];
  }

  Widget _heading(String title) {
    return SizedBox(
      width: 240,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 2),
        child: Row(
          children: [
            Text(
              title.toUpperCase(),
              style: const TextStyle(
                fontSize: 12,
                letterSpacing: 1.2,
                fontWeight: FontWeight.bold,
                color: AppTheme.scoutingWarmGray,
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(child: Divider()),
          ],
        ),
      ),
    );
  }

  Widget _logo() {
    final logo = _troopLogo;
    return Container(
      width: 104,
      height: 104,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: logo == null ? EdgeInsets.zero : const EdgeInsets.all(10),
      child: logo == null
          ? Image.asset('assets/branding/app_icon.png', fit: BoxFit.cover)
          : Image.memory(
              logo.bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => Image.asset(
                'assets/branding/app_icon.png',
                fit: BoxFit.cover,
              ),
            ),
    );
  }

  Widget _navButton(_Destination item) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: SizedBox(
        width: 240,
        child: ElevatedButton.icon(
          onPressed: item.onTap,
          icon: Icon(item.icon, size: 20),
          label: Text(item.title),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(240, 50),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 20),
          ),
        ),
      ),
    );
  }
}
