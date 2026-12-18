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

* **Canvas density is capped at 2× on phones.** A small script in the export's
  `html/head_include` makes Android and iOS browsers report at most 2× as
  `devicePixelRatio` (desktop browsers: at most 3×). Phones with 3× screens
  would otherwise make the canvas 2.25× bigger again. Text and UI stay sharp.
* **The 3D view is sized by pixel rows**, not by a fixed scale. On phones:
  Low 600, Medium 720, High 900, UHD 1080 rows. Adaptive resolution lowers
  this while FPS stays under target, but never below 432 rows on phones or
  540 on desktop. You can turn it off in Settings.
* **World shaders read a baked noise texture**
  (`assets/textures/noise.png`, made by `tools/generate_noise_texture.py`).
  They no longer hash procedural noise per pixel, which saves 4–28 hash
  evaluations per pixel per surface. Mipmaps also stop distant surfaces
  shimmering.
* **Overdraw is lower on the Low preset.** Rice canopy shells drop from 6 to
  3–5 depending on the preset, and the rain curtain from 3 layers to 2.
* **Physics catch-up is capped** at 3 steps per frame on the web and on
  phones. The minimap and gauge redraw at 20/30 Hz.
