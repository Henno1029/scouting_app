{{flutter_js}}
{{flutter_build_config}}

// Starts the app without Flutter's own service worker, which only removes
// itself now and would delay start-up offline. offline_worker.js, registered
// in index.html, handles working offline instead.
_flutter.loader.load();
