#!/usr/bin/env python3
"""Deterministically import a lean CraftPix selection into ignored assets/private/.

Never commits raw CraftPix PNGs. Records source/archive SHA-256 provenance and
notices in assets/craftpix-manifest.json, writes auto-detected clip metadata to
assets/craftpix-clips.json, and updates the private library usage record under
.library.lock.
"""
import argparse
import fcntl
import hashlib
import json
import re
import shutil
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
PRIVATE = ROOT / "assets/private"
MANIFEST_PATH = ROOT / "assets/craftpix-manifest.json"
CLIPS_PATH = ROOT / "assets/craftpix-clips.json"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def nat_key(path: Path):
    return [int(tok) if tok.isdigit() else tok.lower() for tok in re.split(r"(\d+)", path.name)]


def write_import_stub(dest_png: Path, mipmaps: bool = False):
    imp = dest_png.with_suffix(".png.import")
    mip = "true" if mipmaps else "false"
    imp.write_text(
        f'[remap]\nimporter="texture"\ntype="CompressedTexture2D"\n'
        f'[params]\nmipmaps/generate={mip}\n'
    )


def pack_strip(frame_paths: list[Path], cell_w: int, cell_h: int, dest: Path, crop_box=None, align_bottom=False) -> dict:
    """Pack per-frame PNGs into one compact horizontal RGBA sprite sheet."""
    frames = []
    for p in frame_paths:
        with Image.open(p).convert("RGBA") as im:
            if crop_box is not None:
                im = im.crop(crop_box)
            if im.size != (cell_w, cell_h):
                canvas = Image.new("RGBA", (cell_w, cell_h), (0, 0, 0, 0))
                ox = (cell_w - im.width) // 2
                oy = (cell_h - im.height) if align_bottom else (cell_h - im.height) // 2
                canvas.paste(im, (ox, oy))
                im = canvas
            frames.append(im.copy())
    sheet = Image.new("RGBA", (cell_w * len(frames), cell_h), (0, 0, 0, 0))
    for i, fr in enumerate(frames):
        sheet.paste(fr, (i * cell_w, 0))
    dest.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(dest, "PNG", optimize=True)
    write_import_stub(dest, mipmaps=False)
    # Detect non-empty cells and foot anchor y
    non_empty = []
    max_y = 0
    for i, fr in enumerate(frames):
        bb = fr.getbbox()
        if bb:
            non_empty.append(i)
            if bb[3] > max_y:
                max_y = bb[3]
    return {
        "frames": non_empty if non_empty else list(range(len(frames))),
        "count": len(frames),
        "cell_w": cell_w,
        "cell_h": cell_h,
        "max_y": max_y,
    }


def copy_png(src: Path, dest: Path, mipmaps: bool = False) -> tuple[int, int]:
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dest)
    write_import_stub(dest, mipmaps=mipmaps)
    with Image.open(src) as im:
        return im.size


def copy_file(src: Path, dest: Path):
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dest)


def detect_sheet_frames(path: Path, cell_w: int, cell_h: int) -> dict:
    with Image.open(path).convert("RGBA") as im:
        count = max(1, im.width // cell_w)
        frames = []
        max_y = 0
        for i in range(count):
            cell = im.crop((i * cell_w, 0, (i + 1) * cell_w, min(cell_h, im.height)))
            alpha = cell.getchannel("A")
            nonzero = sum(v > 0 for v in alpha.tobytes())
            if nonzero >= 200:
                frames.append(i)
                bb = cell.getbbox()
                if bb and bb[3] > max_y:
                    max_y = bb[3]
        return {
            "frames": frames if frames else [0],
            "count": len(frames) if frames else 1,
            "cell_w": cell_w,
            "cell_h": cell_h,
            "max_y": max_y if max_y > 0 else cell_h,
        }


def collect_prefix(folder: Path, prefix: str) -> list[Path]:
    matches = [
        p for p in folder.iterdir()
        if p.is_file() and p.suffix.lower() == ".png" and re.match(rf"^{re.escape(prefix)}\d*\.png$", p.name, re.I)
    ]
    return sorted(matches, key=nat_key)


def main():
    parser = argparse.ArgumentParser(description="Import lean CraftPix selection into assets/private/.")
    default_lib = ROOT.parent / "CraftPix"
    if not default_lib.is_dir():
        for anc in ROOT.parents:
            if (anc / "CraftPix").is_dir():
                default_lib = anc / "CraftPix"
                break
    parser.add_argument("--library", type=Path, default=default_lib)
    args = parser.parse_args()
    lib = args.library.resolve()

    fp = lib / "packs/fantasy-platformer-game-kit-pixel-art"
    fp_src = fp / "source"
    fp_prov_path = fp / "provenance/provenance.json"
    fp_prov = json.loads(fp_prov_path.read_text()) if fp_prov_path.is_file() else {}
    pc = lib / "collections/Prototype Characters"
    pc_assets = pc / "assets"
    pc_arch = pc / "archives"
    rpg_ui = lib / "packs/rpg-game-ui/source/Sliced Images/Part_1/Top Game Bar"

    saber_pack = pc_assets / "craftpix-net-949015-prototype-saber-fighter-pixel-sprite-sheet"
    verdant_pack = pc_assets / "craftpix-net-141897-free-prototype-2d-platformer-32x32-pixel-tileset"
    drone_pack = pc_assets / "craftpix-net-179018-free-prototype-drone-pixel-asset-pack"
    necro_pack = pc_assets / "craftpix-net-573981-free-necromancer-pixel-art-prototype-character-sprites"
    zombie_pack = pc_assets / "craftpix-net-834564-prototype-zombie-sprite-sheet-pixel-art-pack"
    heroes_root = fp_src / "assassin-mage-viking-free-pixel-art-game-heroes/PNG"
    bosses_root = fp_src / "bosses-pixel-art-game-assets-pack/PNG/256x256 Fixed"
    big_knight_root = fp_src / "fire-monster-game-sprites-pixel-art/PNG/Big Knight"
    traps_root = fp_src / "animated-traps-and-obstacles-pixel-art/PNG"
    mountain_root = fp_src / "mountain-platformer-pixel-art-tileset/PNG"
    dungeon_root = fp_src / "dungeon-platformer-pixel-art-tileset/PNG"
    castle_root = fp_src / "castle-platformer-pixel-art-tileset/PNG"
    fantasy_ui = fp_src / "fantasy-platformer-game-ui/PNG"
    avatars_root = fp_src / "fantasy-character-avatar-icons-pixel-art/PNG/Transperent"

    # Clean only assets/private/ before fresh deterministic rebuild? Preserve directory if exists.
    if PRIVATE.exists():
        shutil.rmtree(PRIVATE)
    PRIVATE.mkdir(parents=True, exist_ok=True)

    manifest_files = []

    def record(src: Path, dest: Path, op: str = "copy"):
        manifest_files.append({
            "source": str(src.relative_to(lib)),
            "target": str(dest.relative_to(ROOT)),
            "sha256": sha256_file(src),
            "op": op,
        })

    def record_packed(srcs: list[Path], dest: Path, op: str = "pack_strip"):
        for s in srcs:
            manifest_files.append({
                "source": str(s.relative_to(lib)),
                "target": str(dest.relative_to(ROOT)),
                "sha256": sha256_file(s),
                "op": op,
            })

    # 1. Legacy v1 assets (exact copies to keep v1 tests & pixel_sampling passing!)
    saber_clips = ["Idle", "Walk", "Run", "Jump", "Attack 1", "Hurt", "Dead"]
    legacy_clips = {}
    for clip in saber_clips:
        src = saber_pack / "Animations" / f"{clip}.png"
        dest = PRIVATE / "character" / f"{clip}.png"
        copy_png(src, dest, mipmaps=True)
        record(src, dest, "copy")
        meta = detect_sheet_frames(src, 128, 128)
        legacy_clips[clip] = meta["frames"]
    copy_file(saber_pack / "Licens.txt", PRIVATE / "character/Licens.txt")
    record(saber_pack / "Licens.txt", PRIVATE / "character/Licens.txt", "copy")

    ui_fallback = {
        "": fantasy_ui / "01main/buttons1.png",
        "-HOVER": fantasy_ui / "01main/buttons1_yellow.png",
        "-PUSHED": fantasy_ui / "14Pause/button.png",
    }
    for suffix in ["", "-HOVER", "-PUSHED"]:
        src = rpg_ui / f"tgb_menu_button{suffix}.png"
        if not src.is_file():
            src = ui_fallback[suffix]
        dest = PRIVATE / "ui" / f"button{suffix}.png"
        copy_png(src, dest, mipmaps=False)
        record(src, dest, "copy")

    src_tile = verdant_pack / "1 Tiles/Tile_02.png"
    dest_tile = PRIVATE / "tiles/Tile_02.png"
    copy_png(src_tile, dest_tile, mipmaps=False)
    record(src_tile, dest_tile, "copy")
    copy_file(verdant_pack / "Licens.txt", PRIVATE / "tiles/Licens.txt")
    record(verdant_pack / "Licens.txt", PRIVATE / "tiles/Licens.txt", "copy")

    # 2. Four playable heroes (character/hero_0..3/) + portraits/hero_0..3.png
    heroes_meta = {}
    hero_specs = [
        ("0", "Knight", heroes_root / "Knight", 64, 110, 1.2),
        ("1", "Mage", heroes_root / "Mage", 64, 110, 1.2),
        ("2", "Rogue", heroes_root / "Rogue", 64, 111, 1.2),
    ]
    clip_dir_map = {
        "Idle": "Idle",
        "Walk": "Walk",
        "Run": "Run",
        "Jump": "Jump",
        "Attack 1": "Attack",
        "Hurt": "Hurt",
        "Dead": "Death",
    }
    for hid, hname, hdir, ax, ay, dscale in hero_specs:
        hclips = {}
        for clip_name, sub_name in clip_dir_map.items():
            sub = hdir / sub_name
            frames = sorted([p for p in sub.iterdir() if p.suffix.lower() == ".png"], key=nat_key)
            if not frames:
                raise SystemExit(f"Missing hero frames: {sub}")
            # Cap idle/jump frames lightly to keep web payload compact while keeping smooth animation
            if clip_name == "Idle" and len(frames) > 8:
                frames = frames[::2][:8]
            dest = PRIVATE / f"character/hero_{hid}/{clip_name}.png"
            # Knight/Mage/Rogue Death frames are 256x256 with feet near y=156; crop to align feet at y=110.
            crop_box = (64, 46, 192, 174) if clip_name == "Dead" else None
            info = pack_strip(frames, 128, 128, dest, crop_box=crop_box)
            record_packed(frames, dest, "pack_strip_crop" if crop_box else "pack_strip")
            hclips[clip_name] = {
                "frames": list(range(info["count"])),
                "cell_w": 128,
                "cell_h": 128,
                "anchor_x": ax,
                "anchor_y": ay,
            }
        heroes_meta[hid] = {
            "name": hname,
            "cell_w": 128,
            "cell_h": 128,
            "anchor_x": ax,
            "anchor_y": ay,
            "scale": dscale,
            "clips": hclips,
        }

    # Hero 3: Saber Fighter (reuse exact animation strips)
    saber_hclips = {}
    for clip in saber_clips:
        src = saber_pack / "Animations" / f"{clip}.png"
        dest = PRIVATE / f"character/hero_3/{clip}.png"
        copy_png(src, dest, mipmaps=False)
        record(src, dest, "copy")
        saber_hclips[clip] = {
            "frames": legacy_clips[clip],
            "cell_w": 128,
            "cell_h": 128,
            "anchor_x": 64,
            "anchor_y": 128,
        }
    heroes_meta["3"] = {
        "name": "Saber Fighter",
        "cell_w": 128,
        "cell_h": 128,
        "anchor_x": 64,
        "anchor_y": 128,
        "scale": 1.0,
        "clips": saber_hclips,
    }

    # Hero portraits (4x 64x64 transparent avatars)
    for hid, pname in [("0", "con1.png"), ("1", "con2.png"), ("2", "con3.png"), ("3", "con4.png")]:
        src = avatars_root / pname
        dest = PRIVATE / f"portraits/hero_{hid}.png"
        copy_png(src, dest, mipmaps=False)
        record(src, dest, "copy")

    # 3. Five enemy/boss rigs
    enemies_meta = {}

    # Walker: Zombie (128x128 horizontal sheets)
    walker_clips = {}
    for clip_name, src_name in [
        ("Idle", "Idle.png"),
        ("Walk", "Walk.png"),
        ("Run", "Run.png"),
        ("Attack", "Attack 1.png"),
        ("Hurt", "Hurt.png"),
        ("Dead", "Dead.png"),
    ]:
        src = zombie_pack / "Animations" / src_name
        dest = PRIVATE / f"enemies/walker/{clip_name}.png"
        copy_png(src, dest, mipmaps=False)
        record(src, dest, "copy")
        meta = detect_sheet_frames(src, 128, 128)
        walker_clips[clip_name] = {"frames": meta["frames"], "cell_w": 128, "cell_h": 128, "anchor_x": 64, "anchor_y": 128}
    enemies_meta["walker"] = {"cell_w": 128, "cell_h": 128, "anchor_x": 64, "anchor_y": 128, "scale": 1.0, "clips": walker_clips}

    # Drone: Drone_1 (128x128 horizontal sheets)
    drone_clips = {}
    for clip_name, src_name in [
        ("Idle", "Idle.png"),
        ("Walk", "Move.png"),
        ("Attack", "Shot 1.png"),
        ("Hurt", "Hurt.png"),
        ("Dead", "Dead.png"),
    ]:
        src = drone_pack / "Drone_1" / src_name
        dest = PRIVATE / f"enemies/drone/{clip_name}.png"
        copy_png(src, dest, mipmaps=False)
        record(src, dest, "copy")
        meta = detect_sheet_frames(src, 128, 128)
        drone_clips[clip_name] = {"frames": meta["frames"], "cell_w": 128, "cell_h": 128, "anchor_x": 64, "anchor_y": 76}
    enemies_meta["drone"] = {"cell_w": 128, "cell_h": 128, "anchor_x": 64, "anchor_y": 76, "scale": 1.15, "clips": drone_clips}

    # Brute: Fire Big Knight (packed 256x256 -> downscaled 0.5x? Keep crisp 256x256 at scale 0.65? Actually crop/keep 160x160 if fits, or 256x256 PNG is tiny!)
    brute_clips = {}
    for clip_name, prefix in [
        ("Idle", "Knight_idle"),
        ("Walk", "Knight_walk"),
        ("Attack", "Knight_attack"),
        ("Hurt", "Knight_hurt"),
        ("Dead", "Knight_death"),
    ]:
        frames = collect_prefix(big_knight_root, prefix)
        if not frames:
            raise SystemExit(f"Missing Big Knight frames for {prefix}")
        dest = PRIVATE / f"enemies/brute/{clip_name}.png"
        info = pack_strip(frames, 256, 256, dest)
        record_packed(frames, dest, "pack_strip")
        brute_clips[clip_name] = {"frames": list(range(info["count"])), "cell_w": 256, "cell_h": 256, "anchor_x": 128, "anchor_y": info["max_y"]}
    enemies_meta["brute"] = {"cell_w": 256, "cell_h": 256, "anchor_x": 128, "anchor_y": brute_clips["Idle"]["anchor_y"], "scale": 0.65, "clips": brute_clips}

    # Caster: Necromancer (128x128 horizontal sheets)
    caster_clips = {}
    for clip_name, src_name in [
        ("Idle", "Idle.png"),
        ("Walk", "Soul - walk.png"),
        ("Attack", "Magic Arrow.png"),
        ("Hurt", "Soul - Hurt.png"),
        ("Dead", "Soul - Dead.png"),
    ]:
        src = necro_pack / "Animations" / src_name
        dest = PRIVATE / f"enemies/caster/{clip_name}.png"
        copy_png(src, dest, mipmaps=False)
        record(src, dest, "copy")
        meta = detect_sheet_frames(src, 128, 128)
        caster_clips[clip_name] = {"frames": meta["frames"], "cell_w": 128, "cell_h": 128, "anchor_x": 64, "anchor_y": 128}
    enemies_meta["caster"] = {"cell_w": 128, "cell_h": 128, "anchor_x": 64, "anchor_y": 128, "scale": 1.05, "clips": caster_clips}

    # Bosses 0..2: Boss1, Boss2, Boss3 (256x256 Fixed)
    for bidx, bname in [("0", "Boss1"), ("1", "Boss2"), ("2", "Boss3")]:
        bdir = bosses_root / bname
        bclips = {}
        for clip_name, prefix in [
            ("Idle", "Idle"),
            ("Walk", "Walk"),
            ("Attack", "Attack"),
            ("Anger", "Anger"),
            ("Hurt", "Hurt"),
            ("Dead", "Death"),
        ]:
            frames = collect_prefix(bdir, prefix)
            if not frames:
                raise SystemExit(f"Missing {bname} frames for {prefix}")
            # Keep animations crisp and lean
            if clip_name == "Attack" and len(frames) > 6:
                frames = frames[:6]
            dest = PRIVATE / f"enemies/boss_{bidx}/{clip_name}.png"
            info = pack_strip(frames, 256, 256, dest)
            record_packed(frames, dest, "pack_strip")
            bclips[clip_name] = {
                "frames": list(range(info["count"])),
                "cell_w": 256,
                "cell_h": 256,
                "anchor_x": 128,
                "anchor_y": info["max_y"] if info["max_y"] > 0 else 206,
            }
        enemies_meta[f"boss_{bidx}"] = {
            "cell_w": 256,
            "cell_h": 256,
            "anchor_x": 128,
            "anchor_y": bclips["Idle"]["anchor_y"],
            "scale": 1.0,
            "clips": bclips,
        }

    # 4. Four Stage Visual Sets (stages/stage_0..3/)
    stages_meta = {}

    def stage_copy(stage_id: int, rel_dest: str, src: Path):
        dest = PRIVATE / f"stages/stage_{stage_id}/{rel_dest}"
        copy_png(src, dest, mipmaps=False)
        record(src, dest, "copy")
        return f"res://assets/private/stages/stage_{stage_id}/{rel_dest}"

    def stage_pack(stage_id: int, rel_dest: str, srcs: list[Path], cw: int, ch: int):
        dest = PRIVATE / f"stages/stage_{stage_id}/{rel_dest}"
        info = pack_strip(srcs, cw, ch, dest)
        record_packed(srcs, dest, "pack_strip")
        return f"res://assets/private/stages/stage_{stage_id}/{rel_dest}", info["count"]

    # Stage 0: Verdant Ruins (use painted mountain ground/bridge tiles instead of the "32" prototype grid)
    stages_meta["0"] = {
        "name": "Verdant Ruins",
        "tile_size": 64,
        "tiles": {
            "top": stage_copy(0, "tile_top.png", mountain_root / "Tiles_ground/ground_tile02.png"),
            "fill": stage_copy(0, "tile_fill.png", mountain_root / "Tiles_ground/ground_tile14.png"),
            "plat": stage_copy(0, "tile_plat.png", mountain_root / "Objects/bridge1.png"),
        },
        "bg": [
            stage_copy(0, "bg_sky.png", mountain_root / "Background/pale/sky.png"),
            stage_copy(0, "bg_clouds.png", mountain_root / "Background/pale/clouds1.png"),
            stage_copy(0, "bg_far.png", mountain_root / "Background/pale/rocks.png"),
            stage_copy(0, "bg_mid.png", mountain_root / "Background/pale/rocks2.png"),
        ],
        "portal": stage_copy(0, "portal.png", mountain_root / "Objects/door1.png"),
        "hazard": stage_copy(0, "hazard.png", traps_root / "trap/trap1.png"),
        "checkpoint": stage_pack(0, "checkpoint.png", collect_prefix(castle_root / "Objects", "flag")[:6], 64, 64)[0],
    }

    # Stage 1: Mountain Pass
    stages_meta["1"] = {
        "name": "Mountain Pass",
        "tile_size": 64,
        "tiles": {
            "top": stage_copy(1, "tile_top.png", mountain_root / "Tiles_ground/ground_tile02.png"),
            "fill": stage_copy(1, "tile_fill.png", mountain_root / "Tiles_ground/ground_tile14.png"),
            "plat": stage_copy(1, "tile_plat.png", mountain_root / "Objects/bridge2.png"),
        },
        "bg": [
            stage_copy(1, "bg_sky.png", mountain_root / "Background/bright/sky.png"),
            stage_copy(1, "bg_clouds.png", mountain_root / "Background/bright/clouds2.png"),
            stage_copy(1, "bg_far.png", mountain_root / "Background/bright/rocks.png"),
            stage_copy(1, "bg_mid.png", mountain_root / "Background/bright/rocks3.png"),
        ],
        "portal": stage_copy(1, "portal.png", mountain_root / "Objects/door2.png"),
        "hazard": stage_copy(1, "hazard.png", traps_root / "fire_scull/fire1_1.png"),
        "checkpoint": stage_pack(1, "checkpoint.png", collect_prefix(castle_root / "Objects", "flag")[:6], 64, 64)[0],
    }

    # Stage 2: Catacomb Depths
    stages_meta["2"] = {
        "name": "Catacomb Depths",
        "tile_size": 64,
        "tiles": {
            "top": stage_copy(2, "tile_top.png", dungeon_root / "tiles/tile2.png"),
            "fill": stage_copy(2, "tile_fill.png", dungeon_root / "dark_tiles/dark_tile14.png"),
            "plat": stage_copy(2, "tile_plat.png", dungeon_root / "Details_Objects/bridge1.png"),
        },
        "bg": [
            stage_copy(2, "bg_sky.png", dungeon_root / "Background/Pale/Background.png"),
            stage_copy(2, "bg_clouds.png", dungeon_root / "Background/Pale/back_ruin_spots.png"),
            stage_copy(2, "bg_far.png", dungeon_root / "Background/Pale/ruins_main.png"),
            stage_copy(2, "bg_mid.png", dungeon_root / "Background/Pale/ruins_closer.png"),
        ],
        "portal": stage_copy(2, "portal.png", dungeon_root / "Details_Objects/door1.png"),
        "hazard": stage_copy(2, "hazard.png", dungeon_root / "Details_Objects/spikes_platform1.png"),
        "checkpoint": stage_pack(2, "checkpoint.png", collect_prefix(castle_root / "Objects", "flag")[:6], 64, 64)[0],
    }

    # Stage 3: Ember Citadel
    fire_trap_frames = collect_prefix(castle_root / "Objects", "fire_trap")[:6]
    lamp_frames = sorted((castle_root / "Objects").glob("lamp1_*.png"), key=nat_key)[:4]
    stages_meta["3"] = {
        "name": "Ember Citadel",
        "tile_size": 64,
        "tiles": {
            "top": stage_copy(3, "tile_top.png", castle_root / "tiles/tile2.png"),
            "fill": stage_copy(3, "tile_fill.png", castle_root / "tiles/tile14.png"),
            "plat": stage_copy(3, "tile_plat.png", castle_root / "Objects/bridge1.png"),
        },
        "bg": [
            stage_copy(3, "bg_sky.png", castle_root / "Background/Pale/sky.png"),
            stage_copy(3, "bg_clouds.png", castle_root / "Background/Pale/trees.png"),
            stage_copy(3, "bg_far.png", castle_root / "Background/Pale/wall.png"),
            stage_copy(3, "bg_mid.png", castle_root / "Background/Pale/down.png"),
        ],
        "portal": stage_copy(3, "portal.png", castle_root / "Objects/door1.png"),
        "hazard": stage_pack(3, "hazard.png", fire_trap_frames, 64, 64)[0],
        "checkpoint": stage_pack(3, "checkpoint.png", collect_prefix(castle_root / "Objects", "flag")[:6], 64, 64)[0],
        "lamp": stage_pack(3, "lamp.png", lamp_frames, 64, 64)[0] if lamp_frames else "",
    }

    # 5. Compact UI extras from fantasy-platformer-game-ui
    ui_extras = {
        "panel_border.png": fantasy_ui / "16Inner_Interface/square_border_big.png",
        "hp_bar_bg.png": fantasy_ui / "16Inner_Interface/hp_bar_bg.png",
        "hp_bar_full.png": fantasy_ui / "16Inner_Interface/hp_bar_full.png",
        "hp_bar_border.png": fantasy_ui / "16Inner_Interface/hp_bar_border.png",
        "icon_star.png": fantasy_ui / "17Icons/yellow/big_star_yellow.png",
    }
    for name, src in ui_extras.items():
        if src.is_file():
            dest = PRIVATE / "ui" / name
            copy_png(src, dest, mipmaps=False)
            record(src, dest, "copy")

    # 6. Write craftpix-clips.json (keeps top-level Saber keys for v1 CharacterView compatibility!)
    clips_json = dict(legacy_clips)
    clips_json["heroes"] = heroes_meta
    clips_json["enemies"] = enemies_meta
    clips_json["stages"] = stages_meta
    CLIPS_PATH.write_text(json.dumps(clips_json, indent=2) + "\n")

    # 7. Write craftpix-manifest.json with archive SHA-256 provenance
    manifest = {
        "source": "CraftPix",
        "license": "https://craftpix.net/file-licenses/",
        "character_product": "https://craftpix.net/product/prototype-saber-fighter-pixel-sprite-sheet/",
        "character_archive_sha256": sha256_file(pc_arch / "craftpix-net-949015-prototype-saber-fighter-pixel-sprite-sheet.zip"),
        "tiles_archive_sha256": sha256_file(pc_arch / "craftpix-net-141897-free-prototype-2d-platformer-32x32-pixel-tileset.zip"),
        "tiles_product": "https://craftpix.net/freebies/free-prototype-2d-platformer-32x32-pixel-tileset/",
        "drone_archive_sha256": sha256_file(pc_arch / "craftpix-net-179018-free-prototype-drone-pixel-asset-pack.zip"),
        "necromancer_archive_sha256": sha256_file(pc_arch / "craftpix-net-573981-free-necromancer-pixel-art-prototype-character-sprites.zip"),
        "zombie_archive_sha256": sha256_file(pc_arch / "craftpix-net-834564-prototype-zombie-sprite-sheet-pixel-art-pack.zip"),
        "fantasy_kit_product": fp_prov.get("product_url", "https://craftpix.net/product/fantasy-platformer-game-kit-pixel-art/"),
        "fantasy_kit_archive_sha256": fp_prov.get("archive_sha256", ""),
        "ui_archive_sha256": "8b670da644f1aa056e7e374e876eb100b7b284a2d3bdcbb129f43fe16dcefe71",
        "operations": "Unchanged copies for Saber Fighter, prototype enemies, tiles, parallax backgrounds, and UI; lossless horizontal RGBA sprite-sheet packing for per-frame heroes/enemies/bosses/props; Death crop (64,46,192,174) for foot alignment. No PSDs or preview sheets.",
        "files": manifest_files,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2) + "\n")

    # 8. Update CraftPix library usage record under mutation lock
    with (lib / ".library.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        rec = lib / "records/coop-side-scroller-usage.json"
        rec.parent.mkdir(parents=True, exist_ok=True)
        tmp = rec.with_suffix(".json.tmp")
        tmp.write_text(json.dumps({
            "consumer": "../coop-side-scroller",
            "usage": "Ember Bridge v2 4-hero, 5-enemy/3-boss, 4-stage platformer gameplay assets and UI",
            "manifest": "../coop-side-scroller/assets/craftpix-manifest.json",
            "character_archive_sha256": manifest["character_archive_sha256"],
            "fantasy_kit_archive_sha256": manifest["fantasy_kit_archive_sha256"],
            "files": manifest_files,
        }, indent=2) + "\n")
        tmp.replace(rec)

    total_bytes = sum(p.stat().st_size for p in PRIVATE.rglob("*") if p.is_file() and p.suffix.lower() == ".png")
    print(f"Imported {len(manifest_files)} source references into {PRIVATE} ({total_bytes / (1024*1024):.2f} MiB PNGs)")


if __name__ == "__main__":
    main()
