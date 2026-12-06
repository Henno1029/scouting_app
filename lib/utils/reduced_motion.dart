/// Whether the device asks for less motion ("Reduce motion" on phones and
/// computers). Flutter reports this on some platforms; in the browser it's
/// read from the `prefers-reduced-motion` setting.
library;

export 'reduced_motion/stub.dart'
    if (dart.library.js_interop) 'reduced_motion/web.dart';
