import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Puts both a formatted and a plain-text copy on the clipboard. Returns false
/// if the browser refused.
Future<bool> copyFormatted(String html, String plainText) async {
  try {
    web.Blob blob(String text, String type) =>
        web.Blob([text.toJS].toJS, web.BlobPropertyBag(type: type));
    final items = JSObject()
      ..setProperty('text/html'.toJS, blob(html, 'text/html'))
      ..setProperty('text/plain'.toJS, blob(plainText, 'text/plain'));
    await web.window.navigator.clipboard
        .write([web.ClipboardItem(items)].toJS)
        .toDart;
    return true;
  } catch (_) {
    return false;
  }
}
