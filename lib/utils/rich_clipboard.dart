/// Copies an email to the clipboard with its formatting, so it pastes into
/// Gmail or Outlook looking the same. Only the web build can do this; on other
/// platforms [copyFormatted] returns false and callers copy plain text.
library;

export 'rich_clipboard/stub.dart'
    if (dart.library.js_interop) 'rich_clipboard/web.dart';
