#!/usr/bin/env python3
"""Attach the tested Wasm loader and mobile viewport/safe-area shell to a Godot 4.7 export."""
from pathlib import Path
import re
import shutil
import hashlib
import json
import subprocess
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[1]
site = ROOT / 'build/web'
html = (site / 'index.html').read_text()

replacements = [
    ('<script src="index.js"></script>', '<script src="ember_core_bridge.js"></script>\n\t\t<script src="index.js"></script>'),
    ('engine.startGame({', 'Promise.all([globalThis.EmberCoreWebReady, globalThis.EmberCoreV2WebReady]).then(() => engine.startGame({'),
    ("\t\t}).then(() => {\n\t\t\tsetStatusMode('hidden');", "\t\t})).then(() => {\n\t\t\tsetStatusMode('hidden');"),
]
for old, new in replacements:
    if html.count(old) != 1:
        raise SystemExit('Unexpected Godot export shell; review the Wasm boot attachment')
    html = html.replace(old, new, 1)

# Mobile viewport meta with safe-area support (viewport-fit=cover).
MOBILE_META = '<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">'
if re.search(r'<meta\s+name="viewport"[^>]*>', html):
    html = re.sub(r'<meta\s+name="viewport"[^>]*>', MOBILE_META, html, count=1)
elif '</head>' in html:
    html = html.replace('</head>', f'\t\t{MOBILE_META}\n\t</head>', 1)
else:
    raise SystemExit('Unexpected Godot export shell; missing viewport meta or </head>')

# Touch-friendly CSS & safe-area custom properties read by EmberMobile.
MOBILE_CSS = """<style id="ember-mobile-style">
:root {
  --sat: env(safe-area-inset-top, 0px);
  --sar: env(safe-area-inset-right, 0px);
  --sab: env(safe-area-inset-bottom, 0px);
  --sal: env(safe-area-inset-left, 0px);
}
html, body, #canvas {
  touch-action: none;
  user-select: none;
  -webkit-user-select: none;
  -webkit-touch-callout: none;
  overscroll-behavior: none;
}
</style>"""
if '</head>' in html and 'id="ember-mobile-style"' not in html:
    html = html.replace('</head>', MOBILE_CSS + '\n\t</head>', 1)

(site / 'index.html').write_text(html)
shutil.copyfile(ROOT / 'adapters/web/ember_core_bridge.js', site / 'ember_core_bridge.js')
shutil.copyfile(ROOT / 'build/wasm/ember_core.wasm', site / 'ember_core.wasm')

hashed_files = [
    'index.pck', 'index.js', 'index.wasm', 'ember_core_bridge.js', 'ember_core.wasm',
    'index.audio.worklet.js', 'index.audio.position.worklet.js',
]
v2_wasm = ROOT / 'build/wasm/ember_core_v2.wasm'
if v2_wasm.is_file():
    shutil.copyfile(v2_wasm, site / 'ember_core_v2.wasm')
    hashed_files.append('ember_core_v2.wasm')
    print('Copied optional ember_core_v2.wasm into web export.')

print('Web export awaits portable core Wasm before engine startup (mobile shell attached).')

# Identify the bytes players actually receive, even for a dirty local candidate.
files = {name: hashlib.sha256((site / name).read_bytes()).hexdigest() for name in hashed_files if (site / name).is_file()}
metadata = {
    "commit": subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
    "dirty": bool(subprocess.check_output(['git', 'status', '--porcelain', '--untracked-files=normal'], cwd=ROOT, text=True).strip()),
    "built": datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
    "payload": hashlib.sha256(json.dumps(files, sort_keys=True, separators=(',', ':')).encode()).hexdigest(),
}
(site / 'build-info.json').write_text(json.dumps({**metadata, "files": files}, indent=2) + '\n')
html = (site / 'index.html').read_text()
html = html.replace(
    '<script src="ember_core_bridge.js"></script>',
    '<script>globalThis.EmberBuildInfo=Object.freeze(' + json.dumps(metadata) + ');</script>\n\t\t<script src="ember_core_bridge.js"></script>',
    1,
)
(site / 'index.html').write_text(html)
