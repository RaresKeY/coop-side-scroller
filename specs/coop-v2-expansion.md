# Co-op Expansion v2 (`ec_v2_*`, Protocol `EC02`)

Ember Bridge's 4-player platformer expansion runs side-by-side with `ec_v1_*` without modifying the v1 ABI or binaries.

## Core Contract (`core/include/ember_core_v2.h`, `core/src/ember_core_v2.cpp`)

- ABI version: `EC2_ABI_V2 = 0x00020000`
- Wire protocol: `EC2_PROTOCOL_VERSION = 2` (`EC02`)
- Freestanding C++17: zero STL, zero heap allocation, zero exceptions/RTTI, zero clocks/engine APIs, pure integer fixed-point math (milli-reference-pixels, `1/1000 px`).
- Native build + zero-import `wasm32` module (`2 MiB` fixed linear memory, `--no-entry`, reusing `core/src/wasm_memory.cpp`).
- Limits: `EC2_MAX_PLAYERS=4` (slots `1..4`), `EC2_MAX_ENEMIES=24`, `EC2_MAX_PROJECTILES=48`, `EC2_MAX_WEAPONS=60`, `EC2_NUM_STAGES=4`, `EC2_MAX_PLATFORMS=16`, `EC2_MAX_HAZARDS=8`, `EC2_WORLD_WIDTH=3200000`, `EC2_WORLD_HEIGHT=720000`.

### Players & Inputs

Each player tracks: `slot, active, hero_class (0..3), x, y, vx, vy, facing (±1), hp (0..100), max_hp (100), alive, respawn_ticks, invuln_ticks, attack_ticks, attack_id, fire_cooldown, weapon_id (0..59), animation (0=Idle,1=Run,2=Jump,3=Attack,4=Walk,5=Hurt,6=Dead,7=Cast), grounded, score, ping_x, ping_y, ping_ticks`.

`ec_v2_set_input(handle, slot, axis_milli, aim_y_milli, flags, weapon_id)` supports host driving slot 1 and multi-slot local inputs (`1..4`, for Shared Screen mode). Flags:
- bit 0 (`EC2_INPUT_JUMP`): Jump
- bit 1 (`EC2_INPUT_MELEE`): Melee
- bit 2 (`EC2_INPUT_FIRE`): Fire equipped weapon (`0..59`)
- bit 3 (`EC2_INPUT_PREV_WEAPON`): Previous weapon
- bit 4 (`EC2_INPUT_NEXT_WEAPON`): Next weapon
- bit 5 (`EC2_INPUT_PING`): Context Ping / Dash

### Movement, Grounding & Collision

- Jump velocity: `PLAYER_JUMP_VY = -11600`, `GRAVITY_RISE = 440`, `GRAVITY_FALL = 640` (~`147 px` held-jump apex). Every platform climb step across Stages `0..3` is `<= 112 px` with solid pit floors flush beneath every gap hazard (preventing void pit double-dipping).
- One-way drop-through: pressing jump edge while grounded solely on `EC2_PLAT_ONE_WAY` with `aim_y > 600` starts a `10`-tick drop-through ignore timer so feet pass cleanly below `pl.y`; never drops through `EC2_PLAT_SOLID`.
- Solid wall X push-out resolves approaching edges and falls back to center comparison (`old_x < pl.x + pl.w / 2`) for already-overlapping actors so knockback/dash cannot clip into walls. Downward landing evaluates all platforms and picks the highest crossed surface (`min pl.y`).
- Ground enemies (`WALKER`, `FIRE_BRUTE`, `NECROMANCER`, `BOSS`) apply gravity and ground onto supporting platforms; patrol bounds are clamped strictly inset by `e.width / 2` inside the supporting platform.
- Enemy projectiles (`owner_slot == 0`) collide against `EC2_PLAT_SOLID` platforms via swept segment-vs-AABB checks, emitting `EC2_EVENT_IMPACT` and terminating before reaching players behind stone walls.

### Game Design Tricks (Authoritative C++)

- **#01 Coyote time**: `5` ticks after leaving a ledge; cleared on takeoff.
- **#02 Jump buffering**: `6` ticks pre-landing; consumed once; cleared on death/hurt stun.
- **#03 Variable jump height**: releasing jump early clamps upward `vy` to `max(vy, -2400)` once per jump.
- **#05 Corner correction**: up to `3 px` (`3000` milli-px) horizontal nudge on upward solid-platform lip graze.
- **#10 Stagger/poise**: Fire Brutes (`poise_max=60`) and Bosses (`poise_max=120/140/160/200`) enter a `120`-tick stagger window (+25% damage taken) on poise break and reset poise cleanly on recovery.
- **#11 Attack tokens**: maximum `2` simultaneous melee enemy attackers; tokens are released immediately on death, stagger, windup exit, or stage reset.
- **#12 Offscreen attack delay**: ranged/flying enemies (`Drone`, `Necromancer`, ranged `Boss`) outside view bounds wait `30` ticks (`offscreen_warn_ticks`) before firing.
- **#89 Wave respawns**: defeated players revive together at the active checkpoint on a shared `480`-tick beat, or immediately upon activating a new checkpoint / advancing stages.

### Stages (`stage_index 0..3`)

- **0: Verdant Ruins** — gaps, one-way platforms, Walkers + Drones, Checkpoint, Mini-Boss Warden (`tier 0`).
- **1: Mountain Pass** — tiered bridges, elevation jumps, Drones + Fire Brutes, Checkpoint, Crag Golem Boss (`tier 1`).
- **2: Catacomb Depths** — multi-level corridors, timed spikes/flame vents, Necromancers + Fire Brutes, Checkpoint, Crypt Necromancer Boss (`tier 2`).
- **3: Ember Citadel** — gauntlet + multi-phase Citadel Boss (`tier 3`, phases 1–3 by HP threshold) opening the final Victory portal.

Exact platform rects, hazard rects (including timed hazard phase), mid-stage checkpoint (`query(0,0,3)` = `st.checkpoint_x`, `query(0,0,4)` = `st.checkpoint_y + st.checkpoint_h`, independent of respawn tracking prior to activation), portal, and bounds are exposed via `ec_v2_query`.

### 60-Weapon Authoritative Table

Weapon IDs `0..59` map directly to the 27 Projectile Workshop families (`0..26`, matching `specs/spell-baseline.md`). All damage, poise damage, cooldown, speed, gravity, bounce, pierce, homing, chain, AoE, return, and split rules run strictly in C++ using swept segment-vs-AABB checks.

### Wire Protocol (`EC02`, Little-Endian)

- **Input (type 1, exactly `32` bytes)**: `'E','C','0','2'`, `type=1`, `slot (1..4)`, `weapon_id (u16, 0..59)`, `seq (u32)`, `axis_milli (i32)`, `aim_y_milli (i32)`, `flags (u32)`, `client_tick (u32)`, `reserved (u32=0)`.
- **Snapshot (type 2, `<= 1400` bytes, max `1396` bytes at 4P / 24 enemies / 48 projectiles)**: `28`-byte header + `4 × 42`-byte player records + `N × 22`-byte active enemy records + `M × 14`-byte active projectile records.
- Malformed, truncated, oversized, unauthorized (`sender_slot != payload.slot`, non-host snapshot), and stale sequence packets reject atomically and increment `rejected_messages`.

## Adapters & Build

- `adapters/godot/native_extension_v2.cpp` registers `EmberCoreV2Native` (`command`, `query`).
- `adapters/godot/portable_core_v2.gd` (`PortableCoreV2Adapter`) wraps both native and `EmberCoreV2Web`, dividing milli-pixels by `1000.0` to return reference pixels.
- `tools/build_core_v2.py` builds `build/native/libember_core_v2.so`, `build/native/libember_godot_v2.so`, `build/native/ember_v2.gdextension`, `build/native/v2_tests`, and zero-import `build/wasm/ember_core_v2.wasm`, verifying zero Wasm imports automatically.
