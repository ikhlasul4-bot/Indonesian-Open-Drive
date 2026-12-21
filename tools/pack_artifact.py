#!/usr/bin/env python3
"""Repack the Web export (build/web) for a host that serves only web file types.

Some single-page hosts (for example a Claude artifact) cap each file at 32 MiB
and refuse files such as index.pck. This writes build/artifact with:
  * index.wasm.txt and index.pck.txt: gzipped bytes written as base64 text,
  * index.html: the exported page with a small loader that decodes them,
    no service worker and no web-app manifest.

Usage: python3 tools/pack_artifact.py   (after exporting the Web preset)
"""
import base64
import gzip
import pathlib
import re
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "build" / "web"
DST = ROOT / "build" / "artifact"
COPY = ["index.js", "index.audio.worklet.js", "index.audio.position.worklet.js",
        "index.png", "index.icon.png"]
PACK = ["index.wasm", "index.pck"]
SEARCH = ("A playable 3D open-world driving game set in a fictional Indonesia. "
          "Drive a car through rice fields, villages, suburbs and a city with traffic, "
          "pedestrians, day and night, rain and road events. Works with keyboard, gamepad "
          "or on-screen touch buttons on a phone. Similar to open-road driving and car "
          "sandbox games.")

LOADER = """		<script>
// The artifact host serves only web file types, so the engine (index.wasm)
// and the game data (index.pck) ship as gzipped bytes written out as base64
// text. They are decoded and unpacked here when the engine asks for them.
(function () {
	const realFetch = window.fetch.bind(window);
	const packed = {
		'index.wasm': ['index.wasm.txt', 'application/wasm'],
		'index.pck': ['index.pck.txt', 'application/octet-stream'],
	};
	function fromBase64(text) {
		text = text.trim();
		if (typeof Uint8Array.fromBase64 === 'function') {
			return Uint8Array.fromBase64(text);
		}
		const bin = atob(text);
		const out = new Uint8Array(bin.length);
		for (let i = 0; i < bin.length; i++) {
			out[i] = bin.charCodeAt(i);
		}
		return out;
	}
	window.fetch = function (input, init) {
		const url = typeof input === 'string' ? input : (input && input.url) || '';
		const name = url.split('?')[0].split('/').pop();
		const p = packed[name];
		if (!p) {
			return realFetch(input, init);
		}
		return realFetch(p[0], init).then(async function (res) {
			if (!res.ok) {
				return res;
			}
			const bytes = fromBase64(await res.text());
			let body = bytes;
			if (bytes.length > 1 && bytes[0] === 0x1f && bytes[1] === 0x8b) {
				if (typeof DecompressionStream === 'undefined') {
					throw new Error('This browser is too old to unpack the game. Please update it.');
				}
				body = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
			}
			return new Response(body, { status: 200, headers: { 'Content-Type': p[1] } });
		});
	};
})();
		</script>
"""


def main() -> int:
    if not (SRC / "index.html").exists():
        print("No Web export in build/web. Export the Web preset first.")
        return 1
    if DST.exists():
        shutil.rmtree(DST)
    DST.mkdir(parents=True)
    for name in COPY:
        shutil.copy2(SRC / name, DST / name)
    for name in PACK:
        raw = (SRC / name).read_bytes()
        packed = gzip.compress(raw, 9, mtime=0)
        text = base64.b64encode(packed).decode("ascii")
        (DST / (name + ".txt")).write_text(text)
        print(f"{name}: {len(raw):,} bytes -> {len(text):,} bytes of text")

    page = (SRC / "index.html").read_text()
    page = page.replace("</title>\n", "</title>\n\t\t<meta name=\"claude:search\" content=\"%s\">\n" % SEARCH, 1)
    page = re.sub(r'<link rel="apple-touch-icon"[^>]*>\n?', "", page)
    page = re.sub(r'<link rel="manifest"[^>]*>\n?', "", page)
    page = page.replace('"serviceWorker":"index.service.worker.js"', '"serviceWorker":""')
    marker = '\t\t<script src="index.js"></script>'
    if marker not in page or "claude:search" not in page:
        print("The exported page changed shape; update tools/pack_artifact.py.")
        return 1
    page = page.replace(marker, LOADER + marker, 1)
    (DST / "index.html").write_text(page)
    print(f"Wrote {DST}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
