import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// A tag that changes whenever a new build is published: the app code's
/// ETag (or last-modified time) on the website. Null if it can't be read,
/// such as offline or in a debug run.
Future<String?> servedBuildTag() async {
  try {
    final response = await web.window
        .fetch(
          'main.dart.js'.toJS,
          web.RequestInit(method: 'HEAD', cache: 'no-store'),
        )
        .toDart;
    if (!response.ok) return null;
    return response.headers.get('etag') ??
        response.headers.get('last-modified');
  } catch (_) {
    return null;
  }
}

/// Loads the page again, picking up the new build.
void reloadApp() => web.window.location.reload();
