/// Reads which build of the app the website is serving, and reloads the page.
library;

export 'app_version/stub.dart'
    if (dart.library.js_interop) 'app_version/web.dart';
