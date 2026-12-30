#!/usr/bin/env python3
"""Deterministically import a lean CraftPix selection into ignored assets/private/.

Never commits raw CraftPix PNGs. Records source/archive SHA-256 provenance and
notices in assets/craftpix-manifest.json, writes auto-detected clip, anchor, and
stage strip metadata to assets/craftpix-clips.json, and updates the private
library usage record under .library.lock.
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


def pack_strip(
    frame_paths: list[Path],
    cell_w: int,
    cell_h: int,
    dest: Path,
    crop_box=None,
    align_bottom: bool = False,
) -> dict:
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
    non_empty = []
    max_y = 0
    min_y = cell_h
    for i, fr in enumerate(frames):
        bb = fr.getbbox()
        if bb:
            non_empty.append(i)
            if bb[3] > max_y:
                max_y = bb[3]
            if bb[1] < min_y:
                min_y = bb[1]
    return {
        "frames": non_empty if non_empty else list(range(len(frames))),
        "count": len(frames),
        "cell_w": cell_w,
        "cell_h": cell_h,
        "max_y": max_y if max_y > 0 else cell_h,
        "min_y": min_y if min_y < cell_h else 0,
    }


def save_cropped_tile(src: Path, dest: Path, crop_box=None) -> tuple[int, int]:
    """Crop a tile strictly to its solid bbox (zero transparent edge gaps)."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    with Image.open(src).convert("RGBA") as im:
        if crop_box is not None:
            im = im.crop(crop_box)
        bb = im.getbbox()
        if bb is None:
            raise SystemExit(f"Empty tile image: {src}")
        if bb != (0, 0, im.width, im.height):
            im = im.crop(bb)
        im.save(dest, "PNG", optimize=True)
        write_import_stub(dest, mipmaps=False)
        return im.size


def save_trimmed_strip(
    srcs: list[Path],
    dest: Path,
    rotate_deg: int = 0,
    fixed_crop=None,
) -> dict:
    """Trim one or more frames to their shared union bbox, bottom-aligned (bbox[3] == h)."""
    imgs = []
    for s in srcs:
        with Image.open(s).convert("RGBA") as im:
            if fixed_crop is not None:
                im = im.crop(fixed_crop)
            if rotate_deg:
                im = im.rotate(rotate_deg, expand=True)
            imgs.append(im.copy())
    union = None
    for im in imgs:
        bb = im.getbbox()
        if bb:
            union = bb if union is None else (
                min(union[0], bb[0]),
                min(union[1], bb[1]),
                max(union[2], bb[2]),
                max(union[3], bb[3]),
            )
    if union is None:
        raise SystemExit(f"All frames empty for {dest}: {srcs}")
    cropped = [im.crop(union) for im in imgs]
    fw, fh = union[2] - union[0], union[3] - union[1]
    sheet = Image.new("RGBA", (fw * len(cropped), fh), (0, 0, 0, 0))
    for i, fr in enumerate(cropped):
        sheet.paste(fr, (i * fw, 0))
    dest.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(dest, "PNG", optimize=True)
    write_import_stub(dest, mipmaps=False)
    return {
        "frame_count": len(cropped),
        "frame_w": fw,
        "frame_h": fh,
    }


def copy_png(src: Path, dest: Path, mipmaps: bool = False) -> tuple[int, int]:
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dest)
    write_import_stub(dest, mipmaps=mipmaps)
    with Image.open(src) as im:
        return im.size


def duplicate_png(src_dest: Path, dest: Path):
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src_dest, dest)
    write_import_stub(dest, mipmaps=False)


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
    heroes_root = fp_src / "assassin-mage-viking-free-pixel-art-game-heroes/PNG"
    bosses_root = fp_src / "bosses-pixel-art-game-assets-pack/PNG/256x256 Fixed"
    orc_root = fp_src / "mountain-monsters-pixel-art-pack/PNG/Orc"
    scull_root = fp_src / "fire-monster-game-sprites-pixel-art/PNG/scull"
    imp_root = fp_src / "fire-monster-game-sprites-pixel-art/PNG/Imp"
    big_knight_root = fp_src / "fire-monster-game-sprites-pixel-art/PNG/Big Knight"
    mountain_root = fp_src / "mountain-platformer-pixel-art-tileset/PNG"
    dungeon2_root = fp_src / "dungeon-platformer-pixel-art-tileset-2/PNG"
    dungeon_root = fp_src / "dungeon-platformer-pixel-art-tileset/PNG"
    castle_root = fp_src / "castle-platformer-pixel-art-tileset/PNG"
    fantasy_ui = fp_src / "fantasy-platformer-game-ui/PNG"
    avatars_root = fp_src / "fantasy-character-avatar-icons-pixel-art/PNG/Transperent"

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

    # 2. Four playable heroes (character/hero_0..3/) with EXACT per-clip foot anchor_y
    heroes_meta = {}
    hero_specs = [
        ("0", "Knight", heroes_root / "Knight", 64, 1.0),
        ("1", "Mage", heroes_root / "Mage", 64, 1.05),
        ("2", "Rogue", heroes_root / "Rogue", 64, 1.05),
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
    for hid, hname, hdir, ax, dscale in hero_specs:
        hclips = {}
        for clip_name, sub_name in clip_dir_map.items():
            sub = hdir / sub_name
            frames = sorted([p for p in sub.iterdir() if p.suffix.lower() == ".png"], key=nat_key)
            if not frames:
                raise SystemExit(f"Missing hero frames: {sub}")
            if clip_name == "Idle" and len(frames) > 8:
                frames = frames[::2][:8]
            dest = PRIVATE / f"character/hero_{hid}/{clip_name}.png"
            # Knight/Mage/Rogue Death frames are 256x256 with feet near y=173; crop to match 128x128 cell.
            crop_box = (64, 46, 192, 174) if clip_name == "Dead" else None
            info = pack_strip(frames, 128, 128, dest, crop_box=crop_box)
            record_packed(frames, dest, "pack_strip_crop" if crop_box else "pack_strip")
            hclips[clip_name] = {
                "frames": list(range(info["count"])),
                "cell_w": 128,
                "cell_h": 128,
                "anchor_x": ax,
                "anchor_y": info["max_y"],
            }
        heroes_meta[hid] = {
            "name": hname,
            "cell_w": 128,
            "cell_h": 128,
            "anchor_x": ax,
            "anchor_y": hclips["Idle"]["anchor_y"],
            "scale": dscale,
            "clips": hclips,
        }

    # Hero 3: Saber Fighter (preserve exact legacy anchors 128 & ATTACK_REGIONS/JUMP_FEET)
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

    # Hero portraits (4x transparent avatars)
    for hid, pname in [("0", "con1.png"), ("1", "con2.png"), ("2", "con3.png"), ("3", "con4.png")]:
        src = avatars_root / pname
        dest = PRIVATE / f"portraits/hero_{hid}.png"
        copy_png(src, dest, mipmaps=False)
        record(src, dest, "copy")

    # 3. Full-color multi-frame enemy & boss rigs (with exact per-clip anchor_y)
    enemies_meta = {}

    def import_enemy_rig(
        rig_key: str,
        folder: Path,
        prefix_map: dict[str, str],
        cell_w: int,
        cell_h: int,
        anchor_x: int,
        scale: float,
        crop_box=None,
        max_frames: dict[str, int] | None = None,
    ):
        clips = {}
        for clip_name, prefix in prefix_map.items():
            frames = collect_prefix(folder, prefix)
            if not frames:
                raise SystemExit(f"Missing {rig_key} frames for {prefix} in {folder}")
            if max_frames and clip_name in max_frames:
                frames = frames[: max_frames[clip_name]]
            dest = PRIVATE / f"enemies/{rig_key}/{clip_name}.png"
            info = pack_strip(frames, cell_w, cell_h, dest, crop_box=crop_box)
            record_packed(frames, dest, "pack_strip_crop" if crop_box else "pack_strip")
            clips[clip_name] = {
                "frames": list(range(info["count"])),
                "cell_w": cell_w,
                "cell_h": cell_h,
                "anchor_x": anchor_x,
                "anchor_y": info["max_y"],
            }
        enemies_meta[rig_key] = {
            "cell_w": cell_w,
            "cell_h": cell_h,
            "anchor_x": anchor_x,
            "anchor_y": clips["Idle"]["anchor_y"],
            "scale": scale,
            "clips": clips,
        }

    # Walker: Orc (mountain-monsters-pixel-art-pack, full-color green orc w/ axe, 3/6/4/2/6 frames)
    import_enemy_rig(
        "walker",
        orc_root,
        {"Idle": "Idle", "Walk": "Walk", "Attack": "Attack", "Hurt": "Hurt", "Dead": "Death"},
        cell_w=192,
        cell_h=140,
        anchor_x=74,
        scale=0.62,
        crop_box=(38, 56, 230, 196),
    )

    # Drone: Flaming Skull (fire-monster-game-sprites-pixel-art/scull, 4/4/3/3/5 frames)
    import_enemy_rig(
        "drone",
        scull_root,
        {"Idle": "Scull_idle", "Walk": "Scull_walk", "Attack": "Scull_attack", "Hurt": "Scull_hurt", "Dead": "Scull_death"},
        cell_w=152,
        cell_h=88,
        anchor_x=60,
        scale=0.85,
        crop_box=(64, 78, 216, 166),
    )

    # Brute: Big Knight (fire-monster-game-sprites-pixel-art/Big Knight, 3/6/6/3/4 frames)
    import_enemy_rig(
        "brute",
        big_knight_root,
        {"Idle": "Knight_idle", "Walk": "Knight_walk", "Attack": "Knight_attack", "Hurt": "Knight_hurt", "Dead": "Knight_death"},
        cell_w=192,
        cell_h=128,
        anchor_x=72,
        scale=0.78,
        crop_box=(36, 62, 228, 190),
    )

    # Caster: Imp (fire-monster-game-sprites-pixel-art/Imp, full-color purple demon, 3/6/4/2/4 frames)
    import_enemy_rig(
        "caster",
        imp_root,
        {"Idle": "Imp_idle", "Walk": "Imp_walk", "Attack": "Imp_attack", "Hurt": "Imp_hurt", "Dead": "Imp_death"},
        cell_w=148,
        cell_h=80,
        anchor_x=58,
        scale=0.95,
        crop_box=(60, 82, 208, 162),
    )

    # Bosses 0..2: Boss1, Boss2, Boss3 (256x256 Fixed)
    for bidx, bname in [("0", "Boss1"), ("1", "Boss2"), ("2", "Boss3")]:
        import_enemy_rig(
            f"boss_{bidx}",
            bosses_root / bname,
            {"Idle": "Idle", "Walk": "Walk", "Attack": "Attack", "Anger": "Anger", "Hurt": "Hurt", "Dead": "Death"},
            cell_w=256,
            cell_h=256,
            anchor_x=108,
            scale=1.0,
            max_frames={"Attack": 6},
        )

    # 4. Four Stage Visual Sets with full 9-slice ground, 3-slice platforms,
    #    type-specific hazards, bottom-aligned checkpoints/portals & grounded props.
    stages_meta = {}

    def stage_copy_raw(stage_id: int, rel_dest: str, src: Path) -> str:
        dest = PRIVATE / f"stages/stage_{stage_id}/{rel_dest}"
        copy_png(src, dest, mipmaps=False)
        record(src, dest, "copy")
        return f"res://assets/private/stages/stage_{stage_id}/{rel_dest}"

    def stage_tile(stage_id: int, rel_dest: str, src: Path, crop_box=None) -> str:
        dest = PRIVATE / f"stages/stage_{stage_id}/{rel_dest}"
        save_cropped_tile(src, dest, crop_box=crop_box)
        record(src, dest, "crop_tile")
        return f"res://assets/private/stages/stage_{stage_id}/{rel_dest}"

    def stage_strip(stage_id: int, rel_dest: str, srcs: list[Path], rotate_deg: int = 0, fixed_crop=None) -> dict:
        dest = PRIVATE / f"stages/stage_{stage_id}/{rel_dest}"
        info = save_trimmed_strip(srcs, dest, rotate_deg=rotate_deg, fixed_crop=fixed_crop)
        record_packed(srcs, dest, "trim_strip_rot" if rotate_deg else "trim_strip")
        info["path"] = f"res://assets/private/stages/stage_{stage_id}/{rel_dest}"
        return info

    def stage_dup(stage_id: int, src_rel: str, dst_rel: str) -> str:
        base = PRIVATE / f"stages/stage_{stage_id}"
        duplicate_png(base / src_rel, base / dst_rel)
        return f"res://assets/private/stages/stage_{stage_id}/{dst_rel}"

    flame_srcs = [castle_root / f"Objects/fire_trap{i}.png" for i in range(3, 9)]
    spikes_anim_srcs = [castle_root / "Objects/big_spikes1.png", castle_root / "Objects/big_spikes2.png"]

    stage_configs = [
        {
            "id": 0,
            "name": "Verdant Ruins",
            "tiles": {
                "top_l": (mountain_root / "Tiles_ground/ground_tile01.png", (12, 13, 64, 64)),
                "top_m": (mountain_root / "Tiles_ground/ground_tile07.png", (0, 13, 64, 64)),
                "top_r": (mountain_root / "Tiles_ground/ground_tile02.png", (0, 13, 52, 64)),
                "fill_l": (mountain_root / "Tiles_ground/ground_tile11.png", (13, 0, 64, 64)),
                "fill_m": (mountain_root / "Tiles_ground/ground_tile06.png", None),
                "fill_r": (mountain_root / "Tiles_ground/ground_tile26.png", (0, 0, 51, 64)),
                "plat_l": (mountain_root / "Objects/bridge1.png", (1, 16, 32, 32)),
                "plat_m": (mountain_root / "Objects/bridge2.png", (0, 16, 32, 32)),
                "plat_r": (mountain_root / "Objects/bridge3.png", (0, 16, 32, 32)),
            },
            "bg": [
                mountain_root / "Background/bright/sky.png",
                mountain_root / "Background/bright/clouds1.png",
                mountain_root / "Background/bright/rocks.png",
                mountain_root / "Background/bright/rocks2.png",
            ],
            "portal": [mountain_root / "Objects/door1.png"],
            "checkpoint": [mountain_root / "Objects/pointer2.png"],
            "hazard_spikes": ([mountain_root / "Objects/trap1.png"], 0, None),
            "hazard_liquid": ([mountain_root / f"Tiles_water/water_tile{i}.png" for i in range(16, 20)], 0, (0, 10, 64, 64)),
            "hazard_flame": (flame_srcs, 90, None),
            "prop_0": [mountain_root / "Objects/tree2.png"],
            "prop_1": [mountain_root / "Objects/chest.png"],
            "lamp": [dungeon2_root / f"Details/torch1_{i}.png" for i in range(1, 5)],
        },
        {
            "id": 1,
            "name": "Mountain Pass",
            "tiles": {
                "top_l": (dungeon2_root / "Tiles_rock/tile1.png", (11, 13, 64, 64)),
                "top_m": (dungeon2_root / "Tiles_rock/tile2.png", (0, 13, 64, 64)),
                "top_r": (dungeon2_root / "Tiles_rock/tile3.png", (0, 13, 53, 64)),
                "fill_l": (dungeon2_root / "Tiles_rock/tile4.png", (11, 0, 64, 64)),
                "fill_m": (dungeon2_root / "Tiles_rock/tile5.png", None),
                "fill_r": (dungeon2_root / "Tiles_rock/tile6.png", (0, 0, 53, 64)),
                "plat_l": (dungeon2_root / "Details/bridge1.png", (0, 22, 32, 31)),
                "plat_m": (dungeon2_root / "Details/bridge2.png", (0, 22, 32, 31)),
                "plat_r": (dungeon2_root / "Details/bridge3.png", (0, 22, 32, 31)),
            },
            "bg": [
                dungeon2_root / "Background/Bright/bg.png",
                dungeon2_root / "Background/Bright/myst.png",
                dungeon2_root / "Background/Bright/rock1.png",
                dungeon2_root / "Background/Bright/rock3.png",
            ],
            "portal": [dungeon2_root / "Details/door.png"],
            "checkpoint": [dungeon2_root / "Details/marker_statue2.png"],
            "hazard_spikes": (spikes_anim_srcs, 0, None),
            "hazard_liquid": ([dungeon2_root / "Tiles_lava/lava_tile3.png", dungeon2_root / "Tiles_lava/lava_tile4.png"], 0, (0, 17, 64, 64)),
            "hazard_flame": (flame_srcs, 90, None),
            "prop_0": [dungeon2_root / "Details/stalagmite3.png"],
            "prop_1": [dungeon2_root / "Details/chest.png"],
            "lamp": [dungeon2_root / f"Details/torch2_{i}.png" for i in range(1, 5)],
        },
        {
            "id": 2,
            "name": "Catacomb Depths",
            "tiles": {
                "top_l": (dungeon_root / "tiles/tile3.png", (9, 13, 64, 64)),
                "top_m": (dungeon_root / "tiles/tile29.png", (0, 13, 64, 64)),
                "top_r": (dungeon_root / "tiles/tile4.png", (0, 13, 55, 64)),
                "fill_l": (dungeon_root / "tiles/tile25.png", (13, 0, 64, 64)),
                "fill_m": (dungeon_root / "tiles/tile30.png", None),
                "fill_r": (dungeon_root / "tiles/tile11.png", (0, 0, 52, 64)),
                "plat_l": (dungeon_root / "Details_Objects/bridge1.png", (0, 8, 32, 24)),
                "plat_m": (dungeon_root / "Details_Objects/bridge2.png", (0, 8, 32, 24)),
                "plat_r": (dungeon_root / "Details_Objects/bridge3.png", (0, 8, 32, 24)),
            },
            "bg": [
                dungeon_root / "Background/Pale/Background.png",
                dungeon_root / "Background/Pale/back_ruin_spots.png",
                dungeon_root / "Background/Pale/ruins_main.png",
                dungeon_root / "Background/Pale/ruins_closer.png",
            ],
            "portal": [dungeon_root / "Details_Objects/door1.png"],
            "checkpoint": [castle_root / "Objects/flag-pointer4.png"],
            "hazard_spikes": (spikes_anim_srcs, 0, None),
            "hazard_liquid": ([dungeon_root / f"asid_tiles/asid_tile{i}.png" for i in range(6, 11)], 0, (0, 14, 64, 64)),
            "hazard_flame": (flame_srcs, 90, None),
            "prop_0": [dungeon_root / "Details_Objects/big_column1.png"],
            "prop_1": [dungeon_root / "Details_Objects/stones1.png"],
            "lamp": [dungeon_root / "Details_Objects/candle.png"],
        },
        {
            "id": 3,
            "name": "Ember Citadel",
            "tiles": {
                "top_l": (castle_root / "tiles/tile8.png", (11, 14, 64, 64)),
                "top_m": (castle_root / "tiles/tile13.png", (0, 14, 64, 64)),
                "top_r": (castle_root / "tiles/tile9.png", (0, 14, 53, 64)),
                "fill_l": (castle_root / "tiles/tile17.png", (15, 0, 64, 64)),
                "fill_m": (castle_root / "tiles/tile12.png", None),
                "fill_r": (castle_root / "tiles/tile31.png", (0, 0, 49, 64)),
                # Note: castle tile14 has sloped left & flat right (left cap); tile15 has flat left & sloped right (right cap).
                "plat_l": (castle_root / "tiles/tile14.png", (11, 14, 64, 49)),
                "plat_m": (castle_root / "tiles/tile16.png", (0, 14, 64, 49)),
                "plat_r": (castle_root / "tiles/tile15.png", (0, 14, 53, 49)),
            },
            "bg": [
                castle_root / "Background/Bright/sky.png",
                castle_root / "Background/Bright/trees.png",
                castle_root / "Background/Bright/wall.png",
                castle_root / "Background/Bright/down.png",
            ],
            "portal": [castle_root / "Objects/door1.png"],
            "checkpoint": [castle_root / "Objects/flag-pointer4.png"],
            "hazard_spikes": (spikes_anim_srcs, 0, None),
            "hazard_liquid": ([dungeon2_root / "Tiles_lava/lava_tile3.png", dungeon2_root / "Tiles_lava/lava_tile4.png"], 0, (0, 17, 64, 64)),
            "hazard_flame": (flame_srcs, 90, None),
            "prop_0": [castle_root / "Objects/barrel.png"],
            "prop_1": [castle_root / "Objects/pillar1_1.png"],
            "lamp": [castle_root / f"Objects/lamp3_{i}.png" for i in range(1, 5)],
        },
    ]

    for cfg in stage_configs:
        sid = cfg["id"]
        tile_paths = {}
        for tkey, (tsrc, tcrop) in cfg["tiles"].items():
            tile_paths[tkey] = stage_tile(sid, f"tile_{tkey}.png", tsrc, crop_box=tcrop)
        tile_paths["top"] = stage_dup(sid, "tile_top_m.png", "tile_top.png")
        tile_paths["fill"] = stage_dup(sid, "tile_fill_m.png", "tile_fill.png")
        tile_paths["plat"] = stage_dup(sid, "tile_plat_m.png", "tile_plat.png")

        bg_names = ["bg_sky.png", "bg_clouds.png", "bg_far.png", "bg_mid.png"]
        bg_paths = [stage_copy_raw(sid, bname, bsrc) for bname, bsrc in zip(bg_names, cfg["bg"])]

        portal_info = stage_strip(sid, "portal.png", cfg["portal"])
        cp_info = stage_strip(sid, "checkpoint.png", cfg["checkpoint"])
        h_sp_srcs, h_sp_rot, h_sp_crop = cfg["hazard_spikes"]
        h_sp_info = stage_strip(sid, "hazard_spikes.png", h_sp_srcs, rotate_deg=h_sp_rot, fixed_crop=h_sp_crop)
        h_lq_srcs, h_lq_rot, h_lq_crop = cfg["hazard_liquid"]
        h_lq_info = stage_strip(sid, "hazard_liquid.png", h_lq_srcs, rotate_deg=h_lq_rot, fixed_crop=h_lq_crop)
        h_fl_srcs, h_fl_rot, h_fl_crop = cfg["hazard_flame"]
        h_fl_info = stage_strip(sid, "hazard_flame.png", h_fl_srcs, rotate_deg=h_fl_rot, fixed_crop=h_fl_crop)
        legacy_haz = stage_dup(sid, "hazard_spikes.png", "hazard.png")

        prop0_info = stage_strip(sid, "prop_0.png", cfg["prop_0"])
        prop1_info = stage_strip(sid, "prop_1.png", cfg["prop_1"])
        lamp_info = stage_strip(sid, "lamp.png", cfg["lamp"])

        stages_meta[str(sid)] = {
            "name": cfg["name"],
            "tile_size": 32,
            "tiles": tile_paths,
            "bg": bg_paths,
            "portal": portal_info["path"],
            "portal_meta": portal_info,
            "checkpoint": cp_info["path"],
            "checkpoint_meta": cp_info,
            "hazard": legacy_haz,
            "hazard_spikes": h_sp_info,
            "hazard_liquid": h_lq_info,
            "hazard_flame": h_fl_info,
            "prop_0": prop0_info,
            "prop_1": prop1_info,
            "lamp": lamp_info["path"],
            "lamp_meta": lamp_info,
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
        "fantasy_kit_product": fp_prov.get("product_url", "https://craftpix.net/product/fantasy-platformer-game-kit-pixel-art/"),
        "fantasy_kit_archive_sha256": fp_prov.get("archive_sha256", ""),
        "ui_archive_sha256": "8b670da644f1aa056e7e374e876eb100b7b284a2d3bdcbb129f43fe16dcefe71",
        "operations": (
            "Unchanged copies for legacy Saber Fighter, Tile_02, parallax backgrounds, and UI; "
            "lossless horizontal RGBA sprite-sheet packing with exact per-clip foot anchor_y for "
            "Knight/Mage/Rogue, Orc (walker), Flaming Skull (drone), Big Knight (brute), Imp (caster), "
            "and Boss1..3; tight solid-bbox cropping for 9-slice ground and 3-slice platform tiles; "
            "bottom-aligned trimmed strips for hazards (spikes, liquid, rotated upward flame vents), "
            "checkpoints, portals, lamps, and decorative grounded props. No PSDs or preview sheets."
        ),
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
            "usage": "Ember Bridge v2 4-hero, 5-enemy/3-boss, 4-stage 9-slice platformer gameplay assets and UI",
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
