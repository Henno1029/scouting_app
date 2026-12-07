'use strict';
// Lets the installed app open without an internet connection. Files come from
// the network when it's there, so updates show up right away, and from this
// cache when it isn't. Scout data is not here: it stays in the browser's own
// storage.
const CACHE = 'troop-manager-v2';
// Change the version above when the list below changes, so old copies clear.

// Fetched when the worker installs, so the app works offline after the first
// visit. Builds include only some of these, so missing ones are skipped.
const CORE = [
  './',
  'index.html',
  'flutter_bootstrap.js',
  'flutter.js',
  'main.dart.js',
  'manifest.json',
  'favicon.png',
  'icons/Icon-192.png',
  'canvaskit/canvaskit.js',
  'canvaskit/canvaskit.wasm',
  'canvaskit/chromium/canvaskit.js',
  'canvaskit/chromium/canvaskit.wasm',
  'assets/AssetManifest.bin.json',
  'assets/FontManifest.json',
  'assets/fonts/MaterialIcons-Regular.otf',
  'assets/assets/fonts/Roboto-Regular.ttf',
  'assets/assets/fonts/Roboto-Bold.ttf',
  'assets/packages/cupertino_icons/assets/CupertinoIcons.ttf',
  'assets/assets/forms/meeting_plan.jpg',
  'assets/assets/forms/scout_planning_worksheet_1.jpg',
  'assets/assets/forms/scout_planning_worksheet_2.jpg',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE).then((cache) =>
      Promise.allSettled(CORE.map((path) => cache.add(path))),
    ).then(() => self.skipWaiting()),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((names) => Promise.all(
        names.filter((name) => name !== CACHE).map((name) => caches.delete(name)),
      ))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET' || new URL(request.url).origin !== self.location.origin) {
    return;
  }
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    try {
      // Always ask the website whether a file changed (a quick "no" when it
      // hasn't), so an update never mixes new code with an old copy of a
      // font or image kept by the browser.
      const response = await fetch(request, { cache: 'no-cache' });
      if (response.ok) cache.put(request, response.clone());
      return response;
    } catch (error) {
      const cached = await cache.match(request, { ignoreSearch: true });
      if (cached) return cached;
      throw error;
    }
  })());
});
