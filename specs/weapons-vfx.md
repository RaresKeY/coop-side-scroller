# Weapons VFX (60-Weapon Projectile Workshop Port)

Self-contained port of all 60 factory weapons and 27 effect categories from `projectile-workshop` into `coop-side-scroller` with zero runtime dependency on `projectile-workshop` or skill directories.

## Provenance

- Source repository: `projectile-workshop` commit `8061b0f8c3f7398915fb39a45d0552b5a1bb50ed`
- Reference baseline: `projectile-workshop/specs/spell-baseline.md`

| Source file | Source SHA-256 | Ported destination |
| --- | --- | --- |
| `src/recipes.gd` | `bfc6a0c5d2bcddeae03665aaf6dacac83843d937f63c8e2cec9f1f212633a27c` | `src/weapons/recipes.gd` |
| `src/flow.gd` | `4fd9ea504a511353eaf4187ca1d33b068dfbbd29fff75dbb1d7b95c890ada08d` | `src/weapons/flow.gd` |
| `src/sequence.gd` | `88eb70a9f4bcc006f260b4d08890aa8d01ea6dd4f787f0d2f670eff579dadbf2` | `src/weapons/sequence.gd` |
| `src/attacks.gd` | `bedb7677275e598ee2b5d8cc471af473319f70308a2560c739579de6c0f77b42` | `src/weapons/attacks.gd` |
| `src/more_attacks.gd` | `dfbe28a4befb0ce2d73f1771dc2cb79d5af74934b7207fe345a2156757ac3d16` | `src/weapons/more_attacks.gd` |
| `src/families.gd` | `eb92f4ade8253ad7864c4348348d32b759fbdb3bde85bad17cee9a3ea1b78f44` | `src/weapons/families.gd` |
| `src/family_ground.gd` | `d5a5284a6a52497af3cd858be44794dbfa3cf3c7ee144fff52eba8a7b733334a` | `src/weapons/family_ground.gd` |
| `src/family_links.gd` | `c4244f5e2da98eab3e46a7184bc323d8bd1543ea6c4815310cebcaff3600acec` | `src/weapons/family_links.gd` |
| `src/family_streams.gd` | `fba478355f7b6a31ff1d89a3b05387145490b9aae4d5317cd7589a21e2724269` | `src/weapons/family_streams.gd` |
| `shaders/impact.gdshader` | `5f1290959f6bcfd1d45eb7394420b20a77915b4df703be389593c74d416c692a` | `shaders/weapons/impact.gdshader` |
| `shaders/plasma.gdshader` | `58a7c69b5f2931776b0c55be6ca05b8b73fcf0bcff1e2259be3ce7ae397f9373` | `shaders/weapons/plasma.gdshader` |
| `shaders/spectral_flow.gdshader` | `43631f66713206291dbaed461a95e67d6428189ea2fac11e9a7a84cdaf1fc600` | `shaders/weapons/spectral_flow.gdshader` |

## Adaptations

- All `res://src/` and `res://shaders/` references inside `src/weapons/*.gd` were rewritten to `res://src/weapons/` and `res://shaders/weapons/`.
- Zero references to `forge_*`, `workshop.gd`, `stage.gd`, `labs.gd`, or `res://assets/forge/`.
- All three shaders are pure `canvas_item` `blend_add, unshaded` GLES3/WebGL 2 shaders compatible with Godot 4.7 `gl_compatibility`.

## Public Adapters

### `WeaponCatalog` (`src/weapons/weapon_catalog.gd`)
- `count() -> int` (`60`)
- `get_weapon(id: int) -> Dictionary` (`id`, `name`, `category`, `category_name`, `colors: Array[Color]`, `summary`, `kind`, `core_kind`)
- `all_weapons() -> Array[Dictionary]` (all 60 factory weapons `0..59`)
- `categories() -> Array[Dictionary]` (all 27 categories with `id`, `name`, `weapon_ids`)
- `recipe_for(id: int) -> Dictionary` (deep copy of exact unmodified Workshop factory recipe)

### `WeaponVfxManager` (`src/weapons/weapon_vfx_manager.gd`)
- Transparent world-space gameplay overlay (`Node2D`), with no lab background, grid, guide circles or text labels.
- Visual-only contract: gameplay collision and damage remain strictly in C++ `ec_v2_*`.
- API: `spawn_weapon_effect`, `update_projectile`, `trigger_impact`, `sync_projectiles`, `set_accessibility(low_flash, reduced_motion)`, `active_effect_count`, `clear_all`, `advance(dt)`.
- Direct mode (`cast_mode == 0`) drives `Flow` + `plasma.gdshader` core directly in world coordinates; family modes (`cast_mode 1..26`) mount `Families` inside a lightweight local-frame host (`_EffectHost`) anchored to `(source_pos, floor_y)` so Workshop `WALLS`/`REGION` bounds work across the `3200x720` side-scroller world.
- Bounded for mobile WebGL 2: max **16** concurrent active effects (FIFO eviction of oldest), capped `Flow` sample limits (`160` normal / `80` reduced motion), capped emission/spark counts, restrained additive opacity/halo, and crisp `low_flash`/`reduced_motion` accessibility scaling.

## Verification

- `tests/weapons_port_test.gd` exercises `WeaponCatalog` (60 weapons, 27 categories, deep-copy isolation), loads all 3 shaders, runs all 60 weapons through launch -> flight -> impact -> drain in `WeaponVfxManager`, tests `sync_projectiles` + accessibility scaling, and checks the 16-instance FIFO cap + zero-leak `clear_all()`.
