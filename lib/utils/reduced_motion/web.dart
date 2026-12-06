import 'package:web/web.dart' as web;

/// The browser's "reduce motion" setting.
bool browserPrefersReducedMotion() {
  try {
    return web.window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  } catch (_) {
    return false;
  }
}
