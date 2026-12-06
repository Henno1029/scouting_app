import 'package:flutter/material.dart';

import '../services/update_service.dart';
import '../theme/app_theme.dart';

/// A bar along the bottom saying a new version is ready, with Reload.
class UpdateBanner extends StatefulWidget {
  const UpdateBanner({super.key, required this.child, this.service});

  final Widget child;

  /// For tests; the app's own watcher otherwise.
  final UpdateService? service;

  @override
  State<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends State<UpdateBanner> {
  bool _dismissed = false;

  UpdateService get _service => widget.service ?? UpdateService.instance;

  @override
  void initState() {
    super.initState();
    _service.start();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        ValueListenableBuilder<bool>(
          valueListenable: _service.available,
          builder: (context, available, _) {
            if (!available || _dismissed) return const SizedBox.shrink();
            return Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Material(
                      color: AppTheme.scoutingDarkBlue,
                      elevation: 6,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.system_update_alt,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Text(
                                'A new version of Troop Manager is ready.',
                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                            TextButton(
                              onPressed: () =>
                                  setState(() => _dismissed = true),
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white70,
                              ),
                              child: const Text('Later'),
                            ),
                            FilledButton(
                              onPressed: _service.reload,
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: AppTheme.scoutingDarkBlue,
                              ),
                              child: const Text('Reload'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
