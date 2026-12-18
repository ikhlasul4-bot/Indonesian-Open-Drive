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

## Performance on phones

* Browsers on Android and iOS render the canvas at **CSS pixel size**
  (`display/window/dpi/allow_hidpi.web_android/web_ios = false`).
  Phone screens are 2–3× denser than their CSS size. Rendering at full density
  meant drawing 4–9× more pixels. In a phone emulation with a 3× density screen
  this change took the game from 3 to 8–10 FPS. The UI is a little softer as a
  result.
* On phones the 3D view is limited by **pixel rows**, not by a fixed scale:
  Low 440, Medium 540, High 660, UHD 800 rows. Adaptive resolution can lower it
  to about 300 rows when FPS stays under 30.
* Physics catch-up is capped at 3 steps per frame on the web and on phones. A
  slow frame therefore cannot snowball into slower and slower frames.
