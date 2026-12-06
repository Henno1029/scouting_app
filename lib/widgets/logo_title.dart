import 'dart:async';

import 'package:flutter/material.dart';

import '../services/branding_service.dart';
import '../services/cloud/cloud_session.dart';

/// A page title with the troop's logo beside it: the logo uploaded in
/// Branding & Patrols, or the Troop Manager tent if there isn't one.
class LogoTitle extends StatelessWidget {
  const LogoTitle(this.text, {super.key});

  final String text;

  /// The troop's logo, shared by every page so it's only read once.
  static final ValueNotifier<TroopLogo?> logo = ValueNotifier(null);
  static bool _loaded = false;
  static bool _listening = false;

  /// Reads the logo again, after it's changed in Branding or by another leader.
  static Future<void> refresh() async {
    _loaded = true;
    try {
      logo.value = await BrandingService.loadTroopLogo();
    } catch (_) {
      logo.value = null;
    }
  }

  static void _start() {
    if (!_listening) {
      _listening = true;
      CloudSession.instance.dataChanged.addListener(refresh);
    }
    if (!_loaded) unawaited(refresh());
  }

  @override
  Widget build(BuildContext context) {
    _start();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<TroopLogo?>(
          valueListenable: logo,
          builder: (context, value, _) => _badge(value),
        ),
        const SizedBox(width: 10),
        Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
      ],
    );
  }

  Widget _badge(TroopLogo? value) {
    const tent = Image(
      image: AssetImage('assets/branding/app_icon.png'),
      fit: BoxFit.cover,
    );
    return Container(
      width: 32,
      height: 32,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      padding: value == null ? EdgeInsets.zero : const EdgeInsets.all(2),
      child: value == null
          ? tent
          : Image.memory(
              value.bytes,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => tent,
            ),
    );
  }
}
