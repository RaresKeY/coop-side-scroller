#!/usr/bin/env python3
"""Attach the tested Wasm loader and mobile viewport/safe-area shell to a Godot 4.7 export."""
from pathlib import Path
import re
import shutil
import hashlib
import json
import struct
import subprocess
from datetime import datetime, timezone


def compile_2d_asset_pack(root: Path, out_path: Path) -> bool:
    """Compile private CraftPix PNGs + clip metadata into one binary E2DP pack."""
    private = root / 'assets/private'
    clips_path = root / 'assets/craftpix-clips.json'
    if not private.is_dir() or not clips_path.is_file():
        return False

    clips = json.loads(clips_path.read_text(encoding='utf-8'))
    rel_paths: list[str] = []

    for i in range(4):
        rel_paths.append(f'portraits/hero_{i}.png')

    hero_clips = ['Idle', 'Walk', 'Run', 'Jump', 'Attack 1', 'Hurt', 'Dead']
    for i in range(4):
        for clip in hero_clips:
            rel_paths.append(f'character/hero_{i}/{clip}.png')

    enemy_rigs = ['walker', 'drone', 'brute', 'caster', 'boss_0', 'boss_1', 'boss_2']
    enemy_clips = ['Idle', 'Walk', 'Attack', 'Hurt', 'Dead']
    for rig in enemy_rigs:
        for clip in enemy_clips:
            rel_paths.append(f'enemies/{rig}/{clip}.png')
        if rig.startswith('boss_'):
            rel_paths.append(f'enemies/{rig}/Anger.png')

    stage_files = [
        'tile_top_l', 'tile_top_m', 'tile_top_r',
        'tile_fill_l', 'tile_fill_m', 'tile_fill_r',
        'tile_plat_l', 'tile_plat_m', 'tile_plat_r',
        'bg_sky', 'bg_clouds', 'bg_far', 'bg_mid',
        'portal', 'checkpoint',
        'hazard_spikes', 'hazard_liquid', 'hazard_flame',
        'prop_0', 'prop_1', 'lamp',
    ]
    for s in range(4):
        for name in stage_files:
            rel_paths.append(f'stages/stage_{s}/{name}.png')

    entries: dict[str, dict[str, int]] = {}
    blobs: list[bytes] = []
    offset = 0
    for rel in rel_paths:
        src = private / rel
        if not src.is_file():
            continue
        data = src.read_bytes()
        entries[rel] = {'off': offset, 'len': len(data)}
        blobs.append(data)
        offset += len(data)

    if not entries:
        return False

    manifest = {
        'version': 1,
        'entries': entries,
        'meta': {
            'heroes': clips.get('heroes', {}),
            'enemies': clips.get('enemies', {}),
            'stages': clips.get('stages', {}),
        },
    }
    manifest_bytes = json.dumps(manifest, separators=(',', ':'), sort_keys=True).encode('utf-8')
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open('wb') as f:
        f.write(b'E2DP')
        f.write(struct.pack('<I', len(manifest_bytes)))
        f.write(manifest_bytes)
        for blob in blobs:
            f.write(blob)
    return True


def main() -> None:
    ROOT = Path(__file__).resolve().parents[1]
    site = ROOT / 'build/web'
    html = (site / 'index.html').read_text()

    replacements = [
        ('<script src="index.js"></script>', '<script src="ember_core_bridge.js"></script>\n\t\t<script src="index.js"></script>'),
        (
            '\tif (missing.length !== 0) {',
            """\tfunction hasWebGL2() {
\t\ttry {
\t\t\tconst test = document.createElement('canvas');
\t\t\tconst gl = test.getContext('webgl2');
\t\t\tif (!gl) return false;
\t\t\tgl.getExtension('WEBGL_lose_context')?.loseContext();
\t\t\treturn true;
\t\t} catch { return false; }
\t}
\tfunction loadClassicScript(src) {
\t\treturn new Promise((resolve, reject) => {
\t\t\tconst s = document.createElement('script');
\t\t\ts.src = src;
\t\t\ts.onload = resolve;
\t\t\ts.onerror = () => reject(new Error('Failed to load ' + src));
\t\t\tdocument.head.appendChild(s);
\t\t});
\t}
\tfunction launch2DFallback(reason) {
\t\tsetStatusMode('progress');
\t\treturn Promise.resolve(globalThis.EmberCoreV2WebReady).then((core) => {
\t\t\tif (!core) throw new Error('Portable core v2 unavailable for 2D fallback.');
\t\t\treturn globalThis.EmberCanvas2DFallback ? null : loadClassicScript('ember_canvas2d_fallback.js');
\t\t}).then(() => {
\t\t\tsetStatusMode('hidden');
\t\t\tglobalThis.EmberCanvas2DFallback.start({ reason, canvas: document.getElementById('canvas') });
\t\t}).catch(displayFailureNotice);
\t}
\tconst qs = new URLSearchParams(globalThis.location?.search || '');
\tconst force2D = qs.get('fallback') === '2d' || qs.get('webgl') === '0';
\tconst onlyWebGLMissing = missing.length > 0 && missing.every((f) => /webgl/i.test(f));
\tif (force2D || onlyWebGLMissing || (!missing.length && !hasWebGL2())) {
\t\tlaunch2DFallback(force2D ? 'forced_2d' : 'no_webgl2');
\t} else if (missing.length !== 0) {"""
        ),
        ('engine.startGame({', 'Promise.all([globalThis.EmberCoreWebReady, globalThis.EmberCoreV2WebReady]).then(() => engine.startGame({'),
        ("\t\t}).then(() => {\n\t\t\tsetStatusMode('hidden');\n\t\t}, displayFailureNotice);", "\t\t})).then(() => {\n\t\t\tsetStatusMode('hidden');\n\t\t}, (err) => {\n\t\t\tif (/webgl|context|shader|graphics/i.test(String(err))) {\n\t\t\t\tconsole.warn('WebGL2 start failed, degrading to 2D fallback:', err);\n\t\t\t\tlaunch2DFallback('runtime_fallback');\n\t\t\t} else {\n\t\t\t\tdisplayFailureNotice(err);\n\t\t\t}\n\t\t});"),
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
    shutil.copyfile(ROOT / 'adapters/web/ember_canvas2d_fallback.js', site / 'ember_canvas2d_fallback.js')
    shutil.copyfile(ROOT / 'build/wasm/ember_core.wasm', site / 'ember_core.wasm')

    hashed_files = [
        'index.pck', 'index.js', 'index.wasm', 'ember_core_bridge.js',
        'ember_canvas2d_fallback.js', 'ember_core.wasm',
        'index.audio.worklet.js', 'index.audio.position.worklet.js',
    ]
    v2_wasm = ROOT / 'build/wasm/ember_core_v2.wasm'
    if v2_wasm.is_file():
        shutil.copyfile(v2_wasm, site / 'ember_core_v2.wasm')
        hashed_files.append('ember_core_v2.wasm')
        print('Copied optional ember_core_v2.wasm into web export.')

    pack_path = site / 'ember_2d_pack.bin'
    if compile_2d_asset_pack(ROOT, pack_path):
        hashed_files.append('ember_2d_pack.bin')
        print(f'Compiled optional ember_2d_pack.bin ({pack_path.stat().st_size} bytes) into web export.')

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


if __name__ == '__main__':
    main()
