# Web build (desktop and Android browsers)

```
godot --headless --export-release "Web" build/web/index.html
cd build/web && python3 -m http.server 8000     # any static file server works
```

Notes:

* The preset uses the **single-threaded** web build (`variant/thread_support=false`).
  You therefore need **no COOP/COEP headers** and can host it on any static
  host: GitHub Pages, itch.io, Netlify, S3 and so on.
* World generation runs **time-sliced** on the main thread on the web, and in
  a worker thread pool on native builds. Loading takes longer on the web than
  on a native build.
* Rough size: `index.wasm` is about 38 MB and `index.pck` about 7 MB. Turn on
  gzip/brotli on your server. The wasm then compresses to about 9 MB (gzip).
* **Browser autoplay rules:** music only starts after the first click, tap or
  key press. The HUD music controls work after that.
* PWA support is on, so mobile browsers can "Add to home screen" and run full
  screen.
* Requires WebGL 2. This is available in all current Chrome, Edge, Firefox and
  Safari (15+) builds, and in Chrome for Android.
* The only expected console warning is "Occlusion culling is disabled at
  build-time". The official web templates are built without it, and the game
  does not depend on it.
* Saves and settings persist in the browser's IndexedDB (`user://`).
