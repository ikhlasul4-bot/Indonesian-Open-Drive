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
* **The 3D view is sized by pixels along the screen's short side**, not by a
  fixed scale, so a phone held upright is as sharp as held sideways. On
  phones: Low 600, Medium 720, High 900, UHD 1080. Adaptive resolution lowers
  this while FPS stays under target, but never below 432 on phones or 540 on
  desktop. You can turn it off in Settings.
* **World shaders read a baked noise texture**
  (`assets/textures/noise.png`, made by `tools/generate_noise_texture.py`).
  They no longer hash procedural noise per pixel, which saves 4–28 hash
  evaluations per pixel per surface. Mipmaps also stop distant surfaces
  shimmering.
* **Overdraw is lower on the Low preset.** Rice canopy shells drop from 6 to
  3–5 depending on the preset, and the rain curtain from 3 layers to 2.
* **Physics catch-up is capped** at 3 steps per frame on the web and on
  phones.
* **Few draw calls.** In WebGL every draw call costs CPU time. Traffic cars,
  pedestrians and traffic lights are single meshes, chunk kits are merged,
  and the minimap draws its roads as one mesh and its markers as one batch.
  In a city street on the Low preset, a frame went from about 375 draw calls
  to about 210. In headless Chromium, CPU time per frame went from about 13 ms
  to 8–10 ms.
* **Silent sound loops are paused.** Godot decodes and mixes every playing
  stream, even at -80 dB. On the web build that happens on the main thread.
  Rain, wind, crickets, birds, city hum, road noise and tyre squeal now pause
  while they are inaudible. In headless Chromium this cut CPU time per frame
  from about 12 ms to about 8 ms.
* **Frame-time readout.** Tap or click the FPS counter to see the frame time,
  CPU time of the main loop, physics time, draw calls and the 3D resolution.
  If CPU time is close to the frame time, the phone is CPU-bound. If it is
  much lower, the GPU (or the browser) is the limit.
* **The gauge and minimap only redraw on change.** The gauge text is in Labels
  that reshape only when the number changes. The needle arc redraws only when
  the RPM moves visibly. The minimap road mesh is rebuilt only when the car
  crosses into new 800 m tiles.

## Hosts that serve only web file types

Some single-page hosts, such as a Claude artifact, cap each file at 32 MiB
and refuse unknown types like `.pck`. After exporting the Web preset, run:

```
python3 tools/pack_artifact.py
```

This writes `build/artifact`. The engine and game data are stored there as
gzipped bytes in base64 text (`index.wasm.txt`, `index.pck.txt`). A small
loader in `index.html` decodes them when the engine asks for them. The service
worker and web-app manifest are left out, because such hosts do not allow
them. Upload every file in the folder.
