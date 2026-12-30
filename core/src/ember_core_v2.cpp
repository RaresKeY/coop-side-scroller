// Freestanding C++17 4-player co-op core (ec_v2_*, ABI 0x00020000, EC02).
// Zero STL, zero heap allocation, zero exceptions/RTTI, zero clocks/engine APIs.
#include "ember_core_v2.h"

namespace {

constexpr uint32_t MAX_HANDLES = 8;
constexpr uint32_t OUT_QUEUE = 16;
constexpr uint32_t EVENT_QUEUE = 64;
constexpr uint32_t INPUT_QUEUE = 8;

constexpr int32_t PLAYER_HW = 16000;        // 16 ref px half-width
constexpr int32_t PLAYER_H = 56000;         // 56 ref px height
constexpr int32_t PLAYER_MAX_SPEED = 4200;  // 252 px/s
constexpr int32_t PLAYER_JUMP_VY = -11600;  // reaches ~147 px apex
constexpr int32_t PLAYER_JUMP_CUT = -2400;  // trick #03 clamp
constexpr int32_t DROP_THROUGH_TICKS = 10;  // clears one-way platform without double-drop
constexpr int32_t GRAVITY_RISE = 440;
constexpr int32_t GRAVITY_FALL = 640;
constexpr int32_t MAX_FALL_VY = 14000;
constexpr int32_t CORNER_CORRECT_MAX = 3000;  // trick #05: 3 px max nudge
constexpr int32_t MELEE_DURATION = 24;
constexpr int32_t MELEE_HIT_TICK = 10;      // active when attack_ticks == 14
constexpr int32_t MELEE_RANGE_X = 76000;
constexpr int32_t MELEE_RANGE_Y = 60000;
constexpr int32_t MELEE_DAMAGE = 22;
constexpr int32_t MELEE_POISE = 20;
constexpr int32_t DASH_SPEED = 9000;
constexpr int32_t DASH_TICKS = 8;
constexpr int32_t DASH_COOLDOWN = 45;
constexpr int32_t PING_DURATION = 180;
constexpr int32_t VIEW_HALF_W = 480000;     // 960 ref px reference viewport
constexpr int32_t ENEMY_WEAPON_ID = 255;

constexpr uint32_t SNAP_HEADER_SIZE = 28;
constexpr uint32_t SNAP_PLAYER_SIZE = 42;
constexpr uint32_t SNAP_ENEMY_SIZE = 22;
constexpr uint32_t SNAP_PROJ_SIZE = 14;
// Worst case: 28 + 4*42 + 24*22 + 48*14 = 1396 <= EC2_MAX_MESSAGE (1400).

inline int32_t clamp_i32(int32_t v, int32_t lo, int32_t hi) {
  return v < lo ? lo : (v > hi ? hi : v);
}
inline int32_t abs_i32(int32_t v) { return v < 0 ? -v : v; }
inline int32_t min_i32(int32_t a, int32_t b) { return a < b ? a : b; }
inline int32_t max_i32(int32_t a, int32_t b) { return a > b ? a : b; }
inline bool seq_newer(uint32_t incoming, uint32_t last, bool have_last) {
  if (!have_last)
    return true;
  int32_t diff = static_cast<int32_t>(incoming - last);
  return diff > 0;
}
inline void zero_mem(void *ptr, size_t n) {
  auto *b = static_cast<unsigned char *>(ptr);
  for (size_t i = 0; i < n; i++)
    b[i] = 0;
}

// Little-endian wire encoding helpers (no native struct memcpy).
inline void put_u8(uint8_t *buf, uint32_t off, uint8_t v) { buf[off] = v; }
inline void put_i8(uint8_t *buf, uint32_t off, int8_t v) {
  buf[off] = static_cast<uint8_t>(v);
}
inline void put_u16(uint8_t *buf, uint32_t off, uint16_t v) {
  buf[off] = static_cast<uint8_t>(v & 0xFFu);
  buf[off + 1] = static_cast<uint8_t>((v >> 8) & 0xFFu);
}
inline void put_i16(uint8_t *buf, uint32_t off, int16_t v) {
  put_u16(buf, off, static_cast<uint16_t>(v));
}
inline void put_u32(uint8_t *buf, uint32_t off, uint32_t v) {
  buf[off] = static_cast<uint8_t>(v & 0xFFu);
  buf[off + 1] = static_cast<uint8_t>((v >> 8) & 0xFFu);
  buf[off + 2] = static_cast<uint8_t>((v >> 16) & 0xFFu);
  buf[off + 3] = static_cast<uint8_t>((v >> 24) & 0xFFu);
}
inline void put_i32(uint8_t *buf, uint32_t off, int32_t v) {
  put_u32(buf, off, static_cast<uint32_t>(v));
}
inline uint8_t get_u8(const uint8_t *buf, uint32_t off) { return buf[off]; }
inline int8_t get_i8(const uint8_t *buf, uint32_t off) {
  return static_cast<int8_t>(buf[off]);
}
inline uint16_t get_u16(const uint8_t *buf, uint32_t off) {
  return static_cast<uint16_t>(buf[off]) |
         static_cast<uint16_t>(static_cast<uint16_t>(buf[off + 1]) << 8);
}
inline int16_t get_i16(const uint8_t *buf, uint32_t off) {
  return static_cast<int16_t>(get_u16(buf, off));
}
inline uint32_t get_u32(const uint8_t *buf, uint32_t off) {
  return static_cast<uint32_t>(buf[off]) |
         (static_cast<uint32_t>(buf[off + 1]) << 8) |
         (static_cast<uint32_t>(buf[off + 2]) << 16) |
         (static_cast<uint32_t>(buf[off + 3]) << 24);
}
inline int32_t get_i32(const uint8_t *buf, uint32_t off) {
  return static_cast<int32_t>(get_u32(buf, off));
}

// Fast integer vector normalization returning component scaled to `mag`.
inline void scale_vec(int32_t dx, int32_t dy, int32_t mag, int32_t &ox,
                      int32_t &oy) {
  int32_t ax = abs_i32(dx), ay = abs_i32(dy);
  int32_t hi = max_i32(ax, ay), lo = min_i32(ax, ay);
  // Octagonal approximation avoids floating-point/sqrt: error < 4%.
  int32_t dist = hi + (lo * 3) / 8;
  if (dist <= 0) {
    ox = mag;
    oy = 0;
    return;
  }
  ox = static_cast<int32_t>((static_cast<int64_t>(dx) * mag) / dist);
  oy = static_cast<int32_t>((static_cast<int64_t>(dy) * mag) / dist);
}

struct Rect {
  int32_t x, y, w, h;
};

inline bool aabb_overlap(int32_t ax, int32_t ay, int32_t aw, int32_t ah,
                         int32_t bx, int32_t by, int32_t bw, int32_t bh) {
  return ax < bx + bw && ax + aw > bx && ay < by + bh && ay + ah > by;
}

// Swept segment-vs-AABB overlap test (slab method, pure integer cross-checks).
inline bool segment_hits_aabb(int32_t x0, int32_t y0, int32_t x1, int32_t y1,
                              int32_t rx, int32_t ry, int32_t rw, int32_t rh) {
  int32_t minx = min_i32(x0, x1), maxx = max_i32(x0, x1);
  int32_t miny = min_i32(y0, y1), maxy = max_i32(y0, y1);
  if (maxx < rx || minx > rx + rw || maxy < ry || miny > ry + rh)
    return false;
  // Subdivide fast steps into 4 discrete samples along the segment so small
  // projectiles never tunnel through thin enemies without division/floats.
  int32_t dx = x1 - x0, dy = y1 - y0;
  for (int32_t s = 0; s <= 4; s++) {
    int32_t sx = x0 + (dx * s) / 4;
    int32_t sy = y0 + (dy * s) / 4;
    if (sx >= rx && sx <= rx + rw && sy >= ry && sy <= ry + rh)
      return true;
  }
  return false;
}

// Deterministic 60-weapon table aligned to Projectile Workshop spell-baseline.
// Families 0..26 match WeaponCatalog categories 0..26 in exact order.
struct WeaponSpec {
  uint8_t family;
  uint8_t damage;
  uint8_t poise_damage;
  uint8_t cooldown;
  int16_t speed;      // milli-px / 10 -> wait: store full milli-px in int32
  int32_t speed_mp;   // milli-px / tick
  int32_t gravity_mp; // milli-px / tick^2
  uint16_t life;      // ticks
  int32_t radius_mp;  // milli-px
  uint8_t bounces;
  uint8_t pierce;
  uint8_t homing;     // steering strength (0 = none)
  uint8_t chain;      // chain jumps (0 = none)
  int32_t aoe_mp;     // AoE radius in milli-px
  uint8_t return_mode;
  uint8_t split_count;
};

#define W(fam, dmg, poise, cd, spd, grav, life, rad, bnc, prc, hom, chn, aoe,  \
          ret, spl)                                                            \
  {                                                                            \
    fam, dmg, poise, cd, 0, spd, grav, life, rad, bnc, prc, hom, chn, aoe,     \
        ret, spl                                                               \
  }

constexpr WeaponSpec WEAPONS[EC2_MAX_WEAPONS] = {
    // 0..11: Cat 0 — Original homing
    W(0, 14, 6, 16, 9000, 0, 110, 14000, 0, 0, 7, 0, 0, 0, 1),       // 0 Original spectral
    W(0, 16, 7, 17, 9400, -15, 105, 14000, 0, 0, 7, 0, 0, 0, 1),     // 1 Solar flame
    W(0, 11, 5, 12, 9800, 40, 95, 12000, 0, 0, 6, 0, 0, 0, 1),       // 2 Ember spray
    W(0, 15, 7, 16, 9200, 0, 110, 14000, 0, 0, 8, 0, 0, 0, 1),       // 3 Plasma braid
    W(0, 14, 6, 18, 8600, 0, 120, 16000, 0, 0, 7, 0, 0, 0, 1),       // 4 Aurora veil
    W(0, 13, 6, 15, 8800, 15, 115, 14000, 0, 0, 7, 0, 0, 0, 1),      // 5 Toxic wisp
    W(0, 17, 8, 17, 9600, 0, 110, 15000, 0, 0, 8, 0, 0, 0, 1),       // 6 Prismatic pulse
    W(0, 15, 9, 15, 11200, 0, 90, 12000, 0, 0, 9, 0, 0, 0, 1),       // 7 Ion arc
    W(0, 18, 8, 18, 10800, 0, 100, 13000, 0, 1, 7, 0, 0, 0, 1),      // 8 Silk lance
    W(0, 16, 8, 18, 8900, 0, 115, 16000, 0, 0, 8, 0, 40000, 0, 1),   // 9 Vortex rings
    W(0, 19, 10, 22, 8200, 0, 125, 18000, 0, 0, 7, 0, 48000, 0, 1),  // 10 Nebula orb
    W(0, 17, 8, 19, 9500, 0, 110, 15000, 0, 0, 8, 0, 0, 0, 1),       // 11 Orbit comet
    // 12..13: Cat 1 — Split from one
    W(1, 12, 5, 22, 8800, 0, 100, 13000, 0, 0, 7, 0, 0, 0, 3),       // 12 Seeking starburst
    W(1, 13, 6, 20, 9200, 0, 100, 12000, 0, 0, 8, 0, 0, 0, 3),       // 13 Prism fork
    // 14: Cat 2 — Straight / volley
    W(2, 24, 14, 18, 15500, 0, 75, 12000, 0, 3, 0, 0, 0, 0, 1),      // 14 Rail lance
    // 15: Cat 3 — Ballistic arc
    W(3, 28, 18, 28, 8500, 320, 120, 18000, 0, 0, 0, 0, 84000, 0, 1),// 15 Cinder mortar
    // 16..17: Cat 4 — Overhead rain
    W(4, 24, 16, 26, 2000, 420, 100, 18000, 0, 0, 0, 0, 76000, 0, 1),// 16 Falling star
    W(4, 18, 11, 24, 1600, 380, 105, 16000, 0, 0, 0, 0, 68000, 0, 2),// 17 Glacial rain
    // 18..20: Cat 5 — Ground eruption
    W(5, 26, 20, 30, 0, 0, 45, 28000, 0, 4, 0, 0, 64000, 0, 1),      // 18 Earth uprising
    W(5, 22, 16, 26, 0, 0, 45, 26000, 0, 4, 0, 0, 60000, 0, 1),      // 19 Ice garden
    W(5, 20, 14, 28, 0, 0, 50, 28000, 0, 4, 0, 0, 66000, 0, 1),      // 20 Void bloom
    // 21: Cat 6 — Ground skipping
    W(6, 18, 11, 20, 9600, 340, 120, 15000, 3, 1, 0, 0, 0, 0, 1),    // 21 Skipping cinder
    // 22: Cat 7 — Returning glaive
    W(7, 20, 13, 24, 11000, 0, 96, 18000, 0, 4, 0, 0, 0, 1, 1),      // 22 Returning glaive
    // 23: Cat 8 — Seismic surge
    W(8, 25, 22, 30, 7600, 0, 85, 24000, 0, 4, 0, 0, 50000, 0, 1),   // 23 Seismic surge
    // 24: Cat 9 — Storm lattice
    W(9, 23, 16, 26, 0, 900, 70, 22000, 0, 2, 0, 2, 56000, 0, 1),    // 24 Storm lattice
    // 25: Cat 10 — Gravity snare
    W(10, 14, 12, 34, 5200, 0, 120, 28000, 0, 4, 4, 0, 96000, 0, 1), // 25 Gravity snare
    // 26: Cat 11 — Firefly swarm
    W(11, 10, 4, 18, 8600, 0, 110, 12000, 0, 0, 9, 0, 0, 0, 3),      // 26 Firefly swarm
    // 27: Cat 12 — Basalt roller
    W(12, 28, 24, 34, 7200, 380, 120, 24000, 1, 4, 0, 0, 40000, 0, 1),// 27 Basalt roller
    // 28: Cat 13 — Pressure geyser
    W(13, 21, 14, 24, 3200, 320, 95, 22000, 0, 3, 0, 0, 52000, 0, 1),// 28 Pressure geyser
    // 29: Cat 14 — Drifting flare
    W(14, 19, 10, 24, 1800, 120, 140, 20000, 0, 2, 3, 0, 62000, 0, 1),// 29 Drifting flare
    // 30: Cat 15 — Tether lash
    W(15, 22, 16, 22, 12600, 0, 64, 18000, 0, 3, 0, 0, 0, 1, 1),     // 30 Tether lash
    // 31: Cat 16 — Repulsor bloom
    W(16, 18, 18, 26, 7000, 0, 60, 28000, 0, 4, 0, 0, 96000, 0, 1),  // 31 Repulsor bloom
    // 32: Cat 17 — Magnetic braid
    W(17, 13, 6, 18, 9600, 0, 105, 13000, 0, 0, 7, 0, 0, 0, 2),      // 32 Magnetic braid
    // 33..35: Cat 18 — Flamethrower
    W(18, 10, 4, 8, 7800, -40, 38, 18000, 0, 2, 0, 0, 0, 0, 1),      // 33 Flamethrower
    W(18, 14, 6, 12, 6600, -30, 48, 24000, 0, 3, 0, 0, 36000, 0, 1), // 34 Dragon breath
    W(18, 18, 9, 18, 8600, -25, 46, 22000, 0, 2, 0, 0, 46000, 0, 1), // 35 Pulse flame
    // 36..38: Cat 19 — Water cannon
    W(19, 12, 7, 10, 9400, 180, 60, 16000, 0, 1, 0, 0, 0, 0, 1),     // 36 Water cannon
    W(19, 9, 4, 9, 8000, 90, 56, 22000, 0, 2, 0, 0, 32000, 0, 1),    // 37 Mist fan
    W(19, 19, 14, 18, 8400, 300, 78, 20000, 0, 2, 0, 0, 48000, 0, 1),// 38 Heavy slurry
    // 39..41: Cat 20 — Sweeping beam
    W(20, 20, 11, 18, 16500, 0, 42, 16000, 0, 6, 0, 0, 0, 0, 1),     // 39 Sweeping beam
    W(20, 16, 8, 20, 16000, 0, 42, 14000, 0, 5, 0, 0, 0, 0, 2),      // 40 Scissor beams
    W(20, 28, 18, 24, 18000, 0, 40, 18000, 0, 6, 0, 0, 0, 0, 1),     // 41 Pulse drill
    // 42..44: Cat 21 — Chain lightning
    W(21, 16, 9, 20, 14000, 0, 55, 14000, 0, 0, 4, 3, 0, 0, 1),      // 42 Chain lightning
    W(21, 15, 8, 22, 13800, 0, 55, 14000, 0, 0, 4, 4, 0, 0, 2),      // 43 Forked chain
    W(21, 18, 11, 24, 13500, 0, 65, 15000, 0, 0, 5, 5, 0, 0, 1),     // 44 Storm relay
    // 45..47: Cat 22 — Sticky charges
    W(22, 30, 22, 28, 8400, 280, 100, 16000, 0, 0, 0, 0, 92000, 0, 1),// 45 Sticky charges
    W(22, 22, 14, 26, 7800, 220, 120, 18000, 0, 0, 0, 0, 88000, 0, 1),// 46 Spore mines
    W(22, 26, 18, 30, 8600, 280, 105, 16000, 0, 0, 0, 0, 86000, 0, 3),// 47 Cluster charges
    // 48..50: Cat 23 — Orbit sentries
    W(23, 15, 7, 22, 9600, 0, 130, 14000, 0, 0, 8, 0, 0, 0, 2),      // 48 Orbit sentries
    W(23, 16, 8, 24, 9800, 0, 130, 14000, 0, 0, 8, 0, 0, 0, 2),      // 49 Counter orbit
    W(23, 13, 6, 26, 9400, 0, 130, 14000, 0, 0, 8, 0, 0, 0, 3),      // 50 Halo salvo
    // 51..53: Cat 24 — Ricochet shards
    W(24, 17, 10, 18, 11400, 0, 110, 13000, 3, 1, 0, 0, 0, 0, 2),    // 51 Ricochet shards
    W(24, 24, 16, 24, 9800, 220, 130, 18000, 4, 2, 0, 0, 0, 0, 1),   // 52 Pinball core
    W(24, 14, 8, 20, 11000, 0, 110, 13000, 2, 1, 0, 0, 0, 0, 3),     // 53 Scatter rebound
    // 54..56: Cat 25 — Spiral barrage
    W(25, 13, 6, 12, 9600, 0, 95, 14000, 0, 0, 4, 0, 0, 0, 1),       // 54 Spiral barrage
    W(25, 13, 6, 14, 9800, 0, 95, 14000, 0, 0, 4, 0, 0, 0, 2),       // 55 Counter spiral
    W(25, 12, 5, 15, 9200, 0, 110, 14000, 0, 0, 8, 0, 0, 0, 1),      // 56 Spiral seekers
    // 57..59: Cat 26 — Tidal wash
    W(26, 20, 14, 26, 7800, 0, 75, 24000, 0, 4, 0, 0, 56000, 0, 1),  // 57 Tidal wash
    W(26, 22, 13, 28, 7400, 0, 80, 24000, 0, 4, 0, 0, 62000, 0, 1),  // 58 Ember carpet
    W(26, 19, 15, 26, 7600, 0, 80, 24000, 0, 4, 0, 0, 58000, 0, 1),  // 59 Frost front
};
#undef W

struct PlatformDef {
  int32_t x, y, w, h;
  uint8_t kind; // 0 solid, 1 one_way
};

struct HazardDef {
  int32_t x, y, w, h;
  uint8_t kind;
  uint8_t damage;
  uint16_t period_ticks; // 0 = always on
  uint16_t active_ticks;
  uint16_t phase_offset;
};

struct EnemySpawnDef {
  uint8_t archetype;
  uint8_t boss_tier;
  int32_t x, y;
  int32_t patrol_min, patrol_max;
};

struct StageDef {
  int32_t spawn_x, spawn_y;
  int32_t checkpoint_x, checkpoint_y, checkpoint_w, checkpoint_h;
  int32_t portal_x, portal_y, portal_w, portal_h;
  uint8_t platform_count;
  uint8_t hazard_count;
  uint8_t enemy_count;
  PlatformDef platforms[EC2_MAX_PLATFORMS];
  HazardDef hazards[EC2_MAX_HAZARDS];
  EnemySpawnDef enemies[EC2_MAX_ENEMIES];
};

// Stage geometry in milli-pixels (3200 x 720 reference canvas).
// Floor top is typically y = 560000 (560 px). Player stands with feet at y.
constexpr StageDef STAGES[EC2_NUM_STAGES] = {
    // Stage 0: Verdant Ruins (platforms, gaps, Walkers + Drones, Checkpoint, Mini-Boss Warden)
    {160000, 560000,
     1600000, 480000, 48000, 80000,
     3040000, 460000, 64000, 100000,
     12, 2, 9,
     {
         {0, 560000, 920000, 160000, EC2_PLAT_SOLID},
         {1020000, 560000, 760000, 160000, EC2_PLAT_SOLID},
         {1860000, 560000, 1340000, 160000, EC2_PLAT_SOLID},
         {380000, 456000, 200000, 24000, EC2_PLAT_ONE_WAY},
         {700000, 392000, 190000, 24000, EC2_PLAT_ONE_WAY},
         {1120000, 452000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {1420000, 396000, 200000, 24000, EC2_PLAT_ONE_WAY},
         {1980000, 452000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {2320000, 384000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {2640000, 452000, 180000, 24000, EC2_PLAT_ONE_WAY},
         {920000, 640000, 100000, 80000, EC2_PLAT_SOLID},
         {1780000, 640000, 80000, 80000, EC2_PLAT_SOLID},
     },
     {
         {920000, 616000, 100000, 24000, EC2_HAZ_SPIKES, 16, 0, 0, 0},
         {1780000, 616000, 80000, 24000, EC2_HAZ_ACID, 18, 0, 0, 0},
     },
     {
         {EC2_ENEMY_WALKER, 0, 560000, 560000, 420000, 860000},
         {EC2_ENEMY_WALKER, 0, 740000, 560000, 500000, 880000},
         {EC2_ENEMY_DRONE, 0, 820000, 340000, 660000, 960000},
         {EC2_ENEMY_WALKER, 0, 1260000, 560000, 1060000, 1520000},
         {EC2_ENEMY_DRONE, 0, 1460000, 320000, 1220000, 1640000},
         {EC2_ENEMY_WALKER, 0, 2060000, 560000, 1890000, 2320000},
         {EC2_ENEMY_WALKER, 0, 2240000, 560000, 1980000, 2480000},
         {EC2_ENEMY_DRONE, 0, 2440000, 320000, 2240000, 2680000},
         {EC2_ENEMY_BOSS, 0, 2780000, 560000, 2480000, 2960000},
     }},
    // Stage 1: Mountain Pass (tiered bridges, elevation jumps, Drones + Fire Brutes, Crag Golem Boss)
    {150000, 560000,
     1620000, 420000, 48000, 80000,
     3040000, 460000, 64000, 100000,
     14, 3, 10,
     {
         {0, 560000, 680000, 160000, EC2_PLAT_SOLID},
         {780000, 500000, 540000, 220000, EC2_PLAT_SOLID},
         {1420000, 500000, 480000, 220000, EC2_PLAT_SOLID},
         {2000000, 560000, 1200000, 160000, EC2_PLAT_SOLID},
         {340000, 460000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {560000, 396000, 210000, 24000, EC2_PLAT_ONE_WAY},
         {920000, 392000, 240000, 24000, EC2_PLAT_ONE_WAY},
         {1260000, 420000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {1600000, 390000, 240000, 24000, EC2_PLAT_ONE_WAY},
         {2140000, 452000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {2480000, 380000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {680000, 650000, 100000, 70000, EC2_PLAT_SOLID},
         {1320000, 608000, 100000, 112000, EC2_PLAT_SOLID},
         {1900000, 640000, 100000, 80000, EC2_PLAT_SOLID},
     },
     {
         {680000, 626000, 100000, 24000, EC2_HAZ_SPIKES, 20, 0, 0, 0},
         {1320000, 584000, 100000, 24000, EC2_HAZ_ACID, 22, 0, 0, 0},
         {1900000, 616000, 100000, 24000, EC2_HAZ_SPIKES, 20, 0, 0, 0},
     },
     {
         {EC2_ENEMY_DRONE, 0, 520000, 330000, 380000, 740000},
         {EC2_ENEMY_FIRE_BRUTE, 0, 960000, 500000, 810000, 1280000},
         {EC2_ENEMY_DRONE, 0, 1140000, 290000, 960000, 1360000},
         {EC2_ENEMY_WALKER, 0, 1520000, 500000, 1440000, 1860000},
         {EC2_ENEMY_FIRE_BRUTE, 0, 1740000, 500000, 1460000, 1875000},
         {EC2_ENEMY_DRONE, 0, 1940000, 310000, 1760000, 2180000},
         {EC2_ENEMY_FIRE_BRUTE, 0, 2260000, 560000, 2040000, 2500000},
         {EC2_ENEMY_WALKER, 0, 2420000, 560000, 2060000, 2600000},
         {EC2_ENEMY_DRONE, 0, 2560000, 300000, 2320000, 2760000},
         {EC2_ENEMY_BOSS, 1, 2800000, 560000, 2460000, 2960000},
     }},
    // Stage 2: Catacomb Depths (multi-level corridors, timed hazards, Necromancers + Brutes, Crypt Boss)
    {150000, 560000,
     1640000, 480000, 48000, 80000,
     3040000, 460000, 64000, 100000,
     12, 4, 11,
     {
         {0, 560000, 3200000, 160000, EC2_PLAT_SOLID},
         {300000, 452000, 340000, 28000, EC2_PLAT_SOLID},
         {740000, 360000, 360000, 28000, EC2_PLAT_ONE_WAY},
         {1180000, 452000, 320000, 28000, EC2_PLAT_SOLID},
         {1560000, 360000, 340000, 28000, EC2_PLAT_ONE_WAY},
         {1980000, 452000, 320000, 28000, EC2_PLAT_SOLID},
         {2380000, 376000, 300000, 28000, EC2_PLAT_ONE_WAY},
         {440000, 280000, 240000, 24000, EC2_PLAT_ONE_WAY},
         {980000, 260000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {1740000, 268000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {2220000, 288000, 200000, 24000, EC2_PLAT_ONE_WAY},
         {2720000, 452000, 200000, 24000, EC2_PLAT_ONE_WAY},
     },
     {
         {520000, 532000, 96000, 28000, EC2_HAZ_TIMED_SPIKES, 22, 180, 75, 0},
         {1060000, 532000, 110000, 28000, EC2_HAZ_TIMED_SPIKES, 22, 180, 75, 90},
         {1820000, 532000, 110000, 28000, EC2_HAZ_FLAME_VENT, 24, 150, 60, 30},
         {2300000, 532000, 110000, 28000, EC2_HAZ_TIMED_SPIKES, 22, 180, 75, 120},
     },
     {
         {EC2_ENEMY_WALKER, 0, 480000, 560000, 300000, 780000},
         {EC2_ENEMY_NECROMANCER, 0, 880000, 360000, 760000, 1080000},
         {EC2_ENEMY_FIRE_BRUTE, 0, 1120000, 560000, 880000, 1400000},
         {EC2_ENEMY_NECROMANCER, 0, 1340000, 452000, 1200000, 1480000},
         {EC2_ENEMY_WALKER, 0, 1520000, 560000, 1300000, 1780000},
         {EC2_ENEMY_DRONE, 0, 1720000, 240000, 1500000, 1980000},
         {EC2_ENEMY_FIRE_BRUTE, 0, 2060000, 560000, 1880000, 2320000},
         {EC2_ENEMY_NECROMANCER, 0, 2140000, 452000, 2000000, 2280000},
         {EC2_ENEMY_WALKER, 0, 2380000, 560000, 2100000, 2560000},
         {EC2_ENEMY_NECROMANCER, 0, 2520000, 376000, 2400000, 2660000},
         {EC2_ENEMY_BOSS, 2, 2820000, 560000, 2460000, 2960000},
     }},
    // Stage 3: Ember Citadel (gauntlet + multi-phase Citadel Boss -> Victory)
    {150000, 560000,
     1600000, 480000, 48000, 80000,
     3040000, 460000, 64000, 100000,
     12, 4, 13,
     {
         {0, 560000, 3200000, 160000, EC2_PLAT_SOLID},
         {340000, 452000, 240000, 24000, EC2_PLAT_ONE_WAY},
         {720000, 384000, 240000, 24000, EC2_PLAT_ONE_WAY},
         {1120000, 452000, 240000, 24000, EC2_PLAT_ONE_WAY},
         {1500000, 384000, 260000, 24000, EC2_PLAT_ONE_WAY},
         {1900000, 452000, 260000, 24000, EC2_PLAT_ONE_WAY},
         {2260000, 372000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {2580000, 452000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {2840000, 356000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {920000, 292000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {1740000, 292000, 220000, 24000, EC2_PLAT_ONE_WAY},
         {2420000, 268000, 220000, 24000, EC2_PLAT_ONE_WAY},
     },
     {
         {600000, 532000, 96000, 28000, EC2_HAZ_FLAME_VENT, 24, 160, 60, 0},
         {1020000, 532000, 96000, 28000, EC2_HAZ_TIMED_SPIKES, 24, 160, 64, 80},
         {1780000, 532000, 100000, 28000, EC2_HAZ_FLAME_VENT, 26, 150, 58, 40},
         {2240000, 532000, 100000, 28000, EC2_HAZ_FLAME_VENT, 26, 150, 58, 110},
     },
     {
         {EC2_ENEMY_WALKER, 0, 460000, 560000, 280000, 760000},
         {EC2_ENEMY_FIRE_BRUTE, 0, 760000, 560000, 560000, 980000},
         {EC2_ENEMY_DRONE, 0, 860000, 300000, 640000, 1080000},
         {EC2_ENEMY_NECROMANCER, 0, 1200000, 452000, 1140000, 1340000},
         {EC2_ENEMY_WALKER, 0, 1380000, 560000, 1120000, 1580000},
         {EC2_ENEMY_FIRE_BRUTE, 0, 1800000, 560000, 1620000, 2040000},
         {EC2_ENEMY_DRONE, 0, 1980000, 280000, 1740000, 2180000},
         {EC2_ENEMY_NECROMANCER, 0, 2080000, 452000, 1920000, 2140000},
         {EC2_ENEMY_FIRE_BRUTE, 0, 2320000, 560000, 2080000, 2500000},
         {EC2_ENEMY_DRONE, 0, 2480000, 290000, 2240000, 2700000},
         {EC2_ENEMY_WALKER, 0, 2560000, 560000, 2320000, 2720000},
         {EC2_ENEMY_NECROMANCER, 0, 2660000, 452000, 2600000, 2780000},
         {EC2_ENEMY_BOSS, 3, 2840000, 560000, 2440000, 2980000},
     }},
};

struct InputState {
  int32_t axis, aim_y;
  uint32_t flags, weapon_id;
};

struct PlayerState {
  EC2_Player p;
  int32_t safe_x, safe_y;
  uint32_t coyote_ticks;
  uint32_t jump_buffer_ticks;
  uint32_t drop_through_ticks;
  uint32_t jump_cut_used;
  uint32_t held_jump;
  uint32_t held_prev;
  uint32_t held_next;
  uint32_t held_ping;
  uint32_t dash_ticks;
  uint32_t dash_cooldown;
  uint32_t hurt_ticks;
  uint32_t cast_ticks;
  uint32_t hitbox_applied_attack;
  InputState pending[INPUT_QUEUE];
  uint32_t p_head, p_tail, p_count;
  InputState local_input;
  uint32_t has_remote_seq;
  uint32_t last_remote_seq;
  uint32_t has_local_input;
};

struct EnemyState {
  uint8_t active;
  uint8_t archetype;
  uint8_t fsm;
  uint8_t alive;
  uint8_t has_token;
  uint8_t boss_tier;
  uint8_t phase;
  uint8_t attack_hit_applied;
  int32_t x, y, vx, vy, facing;
  int32_t base_y;
  int32_t patrol_min, patrol_max;
  int32_t width, height;
  uint32_t hp, max_hp;
  uint32_t poise, poise_max, poise_regen_delay;
  uint32_t stagger_ticks;
  uint32_t hurt_ticks;
  uint32_t windup_ticks;
  uint32_t attack_ticks;
  uint32_t cooldown_ticks;
  uint32_t offscreen_warn_ticks;
  uint32_t action_toggle;
};

struct ProjectileState {
  uint8_t active;
  uint8_t weapon_id; // 0..59 or ENEMY_WEAPON_ID (255)
  uint8_t owner_slot; // 0=enemy, 1..4=player
  uint8_t family;
  uint8_t bounces_left;
  uint8_t pierce_left;
  uint8_t armed;
  uint8_t split_done;
  uint8_t returning;
  uint8_t hit_mask_lo; // simple per-enemy bitmask for pierce projectiles (0..23)
  uint16_t hit_mask_hi;
  uint16_t proj_id;
  int32_t x, y, vx, vy;
  int32_t radius;
  int32_t damage;
  int32_t poise_damage;
  int32_t gravity;
  int32_t aoe_radius;
  uint16_t life;
  uint16_t max_life;
  uint16_t age;
  uint8_t homing;
  uint8_t chain;
  uint8_t return_mode;
  uint8_t split_count;
  uint32_t hit_bits;
  int32_t hit_cooldown;
};

struct OutMessage {
  uint32_t target_slot;
  uint32_t size;
  uint8_t bytes[EC2_MAX_MESSAGE];
};

inline bool hazard_active_at(const HazardDef &h, uint32_t tick) {
  if (h.period_ticks == 0)
    return true;
  uint32_t phase = (tick + h.phase_offset) % h.period_ticks;
  return phase < h.active_ticks;
}

inline void enemy_dims(uint8_t arch, uint8_t tier, int32_t &w, int32_t &h,
                       uint32_t &hp, uint32_t &poise_max) {
  switch (arch) {
  case EC2_ENEMY_WALKER:
    w = 34000; h = 52000; hp = 45; poise_max = 0; break;
  case EC2_ENEMY_DRONE:
    w = 34000; h = 34000; hp = 36; poise_max = 0; break;
  case EC2_ENEMY_FIRE_BRUTE:
    w = 50000; h = 72000; hp = 110; poise_max = 60; break;
  case EC2_ENEMY_NECROMANCER:
    w = 38000; h = 62000; hp = 68; poise_max = 0; break;
  case EC2_ENEMY_BOSS:
  default:
    w = 72000 + static_cast<int32_t>(tier) * 6000;
    h = 98000 + static_cast<int32_t>(tier) * 8000;
    if (tier == 0) { hp = 300; poise_max = 120; }
    else if (tier == 1) { hp = 420; poise_max = 140; }
    else if (tier == 2) { hp = 520; poise_max = 160; }
    else { hp = 720; poise_max = 200; }
    break;
  }
}

} // namespace

struct EC2_Handle {
  uint8_t in_use;
  uint32_t role;
  uint32_t local_slot;
  uint32_t tick;
  uint32_t stage_index;
  uint32_t game_state;
  int32_t checkpoint_x, checkpoint_y;
  uint32_t checkpoint_reached;
  uint32_t portal_open;
  uint32_t wave_respawn_ticks;
  uint32_t attack_tokens_used;
  uint32_t next_proj_id;
  uint32_t snapshot_seq;
  uint32_t input_seq;
  uint32_t has_snapshot_seq;
  uint32_t last_snapshot_seq;
  uint32_t rejected_messages;
  uint32_t dropped_events;
  uint32_t dropped_messages;

  PlayerState players[EC2_MAX_PLAYERS];
  EnemyState enemies[EC2_MAX_ENEMIES];
  ProjectileState projs[EC2_MAX_PROJECTILES];

  OutMessage out[OUT_QUEUE];
  uint32_t out_head, out_tail, out_count;

  EC2_Event events[EVENT_QUEUE];
  uint32_t ev_head, ev_tail, ev_count;

  // Numeric bridge staging state (explicitly owned per handle).
  uint32_t rx_active;
  uint32_t rx_sender;
  uint32_t rx_expected;
  uint32_t rx_written;
  uint8_t rx_buf[EC2_MAX_MESSAGE];
  uint8_t rx_mask[EC2_MAX_MESSAGE];
  uint32_t staged_slot;
  uint32_t staged_weapon;
};

namespace {

EC2_Handle handle_pool[MAX_HANDLES]{};

inline bool valid_handle(const EC2_Handle *h) {
  if (!h)
    return false;
  for (uint32_t i = 0; i < MAX_HANDLES; i++)
    if (h == &handle_pool[i])
      return h->in_use != 0;
  return false;
}

inline void push_event(EC2_Handle *h, uint32_t type, uint32_t slot,
                       int32_t value, int32_t value2) {
  if (h->ev_count >= EVENT_QUEUE) {
    h->dropped_events++;
    return;
  }
  EC2_Event &e = h->events[h->ev_tail];
  e.tick = h->tick;
  e.type = type;
  e.slot = slot;
  e.value = value;
  e.value2 = value2;
  h->ev_tail = (h->ev_tail + 1) % EVENT_QUEUE;
  h->ev_count++;
}

inline void push_message(EC2_Handle *h, uint32_t target_slot,
                         const uint8_t *bytes, uint32_t size) {
  if (size == 0 || size > EC2_MAX_MESSAGE || h->out_count >= OUT_QUEUE) {
    h->dropped_messages++;
    return;
  }
  OutMessage &m = h->out[h->out_tail];
  m.target_slot = target_slot;
  m.size = size;
  for (uint32_t i = 0; i < size; i++)
    m.bytes[i] = bytes[i];
  h->out_tail = (h->out_tail + 1) % OUT_QUEUE;
  h->out_count++;
}

inline void release_token(EC2_Handle *h, EnemyState &e) {
  if (e.has_token) {
    e.has_token = 0;
    if (h->attack_tokens_used > 0)
      h->attack_tokens_used--;
  }
}

inline bool acquire_token(EC2_Handle *h, EnemyState &e) {
  if (e.has_token)
    return true;
  if (h->attack_tokens_used >= EC2_MAX_ATTACK_TOKENS)
    return false;
  e.has_token = 1;
  h->attack_tokens_used++;
  return true;
}

inline void init_player(PlayerState &ps, uint32_t slot, uint32_t active,
                        uint32_t hero_class, int32_t sx, int32_t sy) {
  zero_mem(&ps, sizeof(ps));
  ps.p.slot = slot;
  ps.p.active = active;
  ps.p.hero_class = hero_class % 4;
  ps.p.x = sx + static_cast<int32_t>((slot - 1) * 32000);
  ps.p.y = sy;
  ps.safe_x = ps.p.x;
  ps.safe_y = sy;
  ps.p.facing = 1;
  ps.p.hp = 100;
  ps.p.max_hp = 100;
  ps.p.alive = active ? 1 : 0;
  ps.p.weapon_id = 0;
  ps.p.animation = EC2_ANIM_IDLE;
  ps.p.grounded = 1;
}

inline void load_stage_state(EC2_Handle *h, uint32_t stage_idx,
                             bool keep_players_active) {
  stage_idx %= EC2_NUM_STAGES;
  const StageDef &st = STAGES[stage_idx];
  h->stage_index = stage_idx;
  h->game_state = EC2_STATE_PLAYING;
  h->checkpoint_x = st.spawn_x;
  h->checkpoint_y = st.spawn_y;
  h->checkpoint_reached = 0;
  h->portal_open = 0;
  h->wave_respawn_ticks = 0;
  h->attack_tokens_used = 0;

  for (uint32_t i = 0; i < EC2_MAX_PROJECTILES; i++)
    zero_mem(&h->projs[i], sizeof(h->projs[i]));

  for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++) {
    zero_mem(&h->enemies[i], sizeof(h->enemies[i]));
    if (i < st.enemy_count) {
      const EnemySpawnDef &sp = st.enemies[i];
      EnemyState &e = h->enemies[i];
      e.active = 1;
      e.archetype = sp.archetype;
      e.fsm = EC2_FSM_PATROL;
      e.alive = 1;
      e.boss_tier = sp.boss_tier;
      e.phase = 1;
      e.x = sp.x;
      e.y = sp.y;
      e.base_y = sp.y;
      e.facing = -1;
      e.patrol_min = sp.patrol_min;
      e.patrol_max = sp.patrol_max;
      enemy_dims(sp.archetype, sp.boss_tier, e.width, e.height, e.max_hp,
                 e.poise_max);
      if (e.archetype != EC2_ENEMY_DRONE) {
        int32_t hw = e.width / 2;
        for (uint32_t p = 0; p < st.platform_count; p++) {
          const PlatformDef &pl = st.platforms[p];
          if (abs_i32(pl.y - e.y) <= 4000 && e.x >= pl.x &&
              e.x <= pl.x + pl.w && pl.w >= e.width) {
            e.y = pl.y;
            e.base_y = pl.y;
            e.patrol_min = max_i32(e.patrol_min, pl.x + hw);
            e.patrol_max = min_i32(e.patrol_max, pl.x + pl.w - hw);
            if (e.patrol_min > e.patrol_max)
              e.patrol_min = e.patrol_max = pl.x + pl.w / 2;
            e.x = clamp_i32(e.x, e.patrol_min, e.patrol_max);
            break;
          }
        }
      }
      e.hp = e.max_hp;
      e.cooldown_ticks = 30 + (i % 4) * 15;
    }
  }

  for (uint32_t i = 0; i < EC2_MAX_PLAYERS; i++) {
    PlayerState &ps = h->players[i];
    uint32_t was_active = keep_players_active ? ps.p.active : (i == 0 ? 1u : 0u);
    uint32_t hero = keep_players_active ? ps.p.hero_class : (i % 4);
    uint32_t weapon = keep_players_active ? ps.p.weapon_id : 0u;
    uint32_t score = keep_players_active ? ps.p.score : 0u;
    init_player(ps, i + 1, was_active, hero, st.spawn_x, st.spawn_y);
    ps.p.weapon_id = weapon;
    ps.p.score = score;
    ps.p.invuln_ticks = was_active ? 60u : 0u;
  }
}

inline void reset_handle_state(EC2_Handle *h, uint32_t role,
                               uint32_t local_slot) {
  zero_mem(h, sizeof(*h));
  h->in_use = 1;
  h->role = role;
  h->local_slot = local_slot;
  h->next_proj_id = 1;
  h->staged_slot = local_slot;
  load_stage_state(h, 0, false);
  if (role == EC2_ROLE_REPLICA) {
    // Replicas wait for host snapshot authority; keep local slot flagged active
    // only after first snapshot so unconfirmed actors never phantom-render.
    for (uint32_t i = 0; i < EC2_MAX_PLAYERS; i++) {
      h->players[i].p.active = 0;
      h->players[i].p.alive = 0;
    }
  }
}

inline void revive_defeated_players(EC2_Handle *h, uint32_t emit_event) {
  uint32_t revived = 0;
  for (uint32_t i = 0; i < EC2_MAX_PLAYERS; i++) {
    PlayerState &ps = h->players[i];
    if (ps.p.active && !ps.p.alive) {
      ps.p.alive = 1;
      ps.p.hp = ps.p.max_hp;
      ps.p.x = h->checkpoint_x + static_cast<int32_t>(i * 28000);
      ps.p.y = h->checkpoint_y;
      ps.safe_x = ps.p.x;
      ps.safe_y = ps.p.y;
      ps.p.vx = 0;
      ps.p.vy = 0;
      ps.p.grounded = 1;
      ps.p.invuln_ticks = 120;
      ps.p.respawn_ticks = 0;
      ps.p.animation = EC2_ANIM_IDLE;
      ps.coyote_ticks = 0;
      ps.jump_buffer_ticks = 0;
      ps.drop_through_ticks = 0;
      ps.hurt_ticks = 0;
      revived++;
    }
  }
  h->wave_respawn_ticks = 0;
  if (revived > 0 && emit_event)
    push_event(h, EC2_EVENT_WAVE_RESPAWN, 0, static_cast<int32_t>(revived),
               h->checkpoint_x / 1000);
}

inline void damage_player(EC2_Handle *h, uint32_t idx, uint32_t dmg,
                          int32_t knock_x) {
  PlayerState &ps = h->players[idx];
  if (!ps.p.active || !ps.p.alive || ps.p.invuln_ticks > 0)
    return;
  if (dmg >= ps.p.hp) {
    ps.p.hp = 0;
    ps.p.alive = 0;
    ps.p.animation = EC2_ANIM_DEAD;
    ps.p.vx = 0;
    ps.p.vy = 0;
    ps.jump_buffer_ticks = 0;
    ps.coyote_ticks = 0;
    if (h->wave_respawn_ticks == 0)
      h->wave_respawn_ticks = EC2_WAVE_RESPAWN_TICKS;
    ps.p.respawn_ticks = h->wave_respawn_ticks;
    push_event(h, EC2_EVENT_PLAYER_DEAD, ps.p.slot,
               static_cast<int32_t>(h->wave_respawn_ticks), 0);
  } else {
    ps.p.hp -= dmg;
    ps.p.invuln_ticks = 45;
    ps.hurt_ticks = 16;
    ps.p.vx = knock_x;
    ps.p.vy = -3200;
    ps.p.grounded = 0;
    ps.jump_buffer_ticks = 0;
    ps.p.animation = EC2_ANIM_HURT;
    push_event(h, EC2_EVENT_PLAYER_HURT, ps.p.slot, static_cast<int32_t>(dmg),
               static_cast<int32_t>(ps.p.hp));
  }
}

inline int32_t find_nearest_enemy(const EC2_Handle *h, int32_t x, int32_t y,
                                  int32_t max_range, uint32_t exclude_bits) {
  int32_t best = -1;
  int64_t best_d2 = static_cast<int64_t>(max_range) * max_range;
  for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++) {
    const EnemyState &e = h->enemies[i];
    if (!e.active || !e.alive)
      continue;
    if (exclude_bits & (1u << i))
      continue;
    int32_t ex = e.x, ey = e.y - e.height / 2;
    int64_t dx = static_cast<int64_t>(ex - x);
    int64_t dy = static_cast<int64_t>(ey - y);
    int64_t d2 = dx * dx + dy * dy;
    if (d2 <= best_d2) {
      best_d2 = d2;
      best = static_cast<int32_t>(i);
    }
  }
  return best;
}

inline int32_t find_nearest_player(const EC2_Handle *h, int32_t x, int32_t y) {
  int32_t best = -1;
  int64_t best_d2 = static_cast<int64_t>(EC2_WORLD_WIDTH) * EC2_WORLD_WIDTH;
  for (uint32_t i = 0; i < EC2_MAX_PLAYERS; i++) {
    const PlayerState &ps = h->players[i];
    if (!ps.p.active || !ps.p.alive)
      continue;
    int64_t dx = static_cast<int64_t>(ps.p.x - x);
    int64_t dy = static_cast<int64_t>(ps.p.y - PLAYER_H / 2 - y);
    int64_t d2 = dx * dx + dy * dy;
    if (d2 < best_d2) {
      best_d2 = d2;
      best = static_cast<int32_t>(i);
    }
  }
  return best;
}

inline void compute_view_bounds(const EC2_Handle *h, int32_t &left,
                                int32_t &right) {
  int64_t sum = 0;
  int32_t count = 0;
  int32_t min_x = EC2_WORLD_WIDTH, max_x = 0;
  for (uint32_t i = 0; i < EC2_MAX_PLAYERS; i++) {
    const PlayerState &ps = h->players[i];
    if (!ps.p.active || !ps.p.alive)
      continue;
    sum += ps.p.x;
    min_x = min_i32(min_x, ps.p.x);
    max_x = max_i32(max_x, ps.p.x);
    count++;
  }
  if (count == 0) {
    left = max_i32(0, h->checkpoint_x - VIEW_HALF_W);
    right = min_i32(EC2_WORLD_WIDTH, h->checkpoint_x + VIEW_HALF_W);
    return;
  }
  int32_t center = static_cast<int32_t>(sum / count);
  left = min_i32(center - VIEW_HALF_W, min_x - 200000);
  right = max_i32(center + VIEW_HALF_W, max_x + 200000);
}

inline void damage_enemy(EC2_Handle *h, uint32_t idx, uint32_t attacker_slot,
                         int32_t dmg, int32_t poise_dmg, int32_t knock_x) {
  EnemyState &e = h->enemies[idx];
  if (!e.active || !e.alive)
    return;
  if (e.fsm == EC2_FSM_STAGGER)
    dmg = (dmg * 5) / 4; // +25% bonus during stagger punish window.
  if (dmg < 1)
    dmg = 1;
  if (static_cast<uint32_t>(dmg) >= e.hp) {
    e.hp = 0;
    e.alive = 0;
    e.fsm = EC2_FSM_DEAD;
    e.offscreen_warn_ticks = 0;
    e.stagger_ticks = 0;
    release_token(h, e); // Trick #11: free attack token immediately on death.
    if (attacker_slot >= 1 && attacker_slot <= EC2_MAX_PLAYERS) {
      uint32_t pts = e.archetype == EC2_ENEMY_BOSS ? 500u
                     : e.archetype == EC2_ENEMY_FIRE_BRUTE ? 150u
                     : 75u;
      h->players[attacker_slot - 1].p.score += pts;
    }
    push_event(h, EC2_EVENT_DAMAGE, 0, static_cast<int32_t>(idx), 0);
    push_event(h, EC2_EVENT_ENEMY_KILL, attacker_slot,
               static_cast<int32_t>(idx), static_cast<int32_t>(e.archetype));
    // Unlock portal when stage boss dies.
    if (e.archetype == EC2_ENEMY_BOSS)
      h->portal_open = 1;
    return;
  }
  e.hp -= static_cast<uint32_t>(dmg);
  e.hurt_ticks = 10;
  if (e.archetype == EC2_ENEMY_BOSS) {
    uint32_t pct = (e.hp * 100u) / (e.max_hp ? e.max_hp : 1u);
    e.phase = pct > 66 ? 1 : (pct > 33 ? 2 : 3);
  }
  if (e.archetype != EC2_ENEMY_BOSS && e.fsm != EC2_FSM_STAGGER)
    e.vx = knock_x;
  // Trick #10: poise accumulation & stagger threshold on Brutes and Bosses.
  if (e.poise_max > 0 && e.fsm != EC2_FSM_STAGGER && poise_dmg > 0) {
    e.poise += static_cast<uint32_t>(poise_dmg);
    e.poise_regen_delay = 180;
    if (e.poise >= e.poise_max) {
      e.poise = e.poise_max;
      e.fsm = EC2_FSM_STAGGER;
      e.stagger_ticks = 120;
      e.windup_ticks = 0;
      e.attack_ticks = 0;
      e.offscreen_warn_ticks = 0;
      release_token(h, e); // Trick #11: stagger frees token cleanly.
      push_event(h, EC2_EVENT_STAGGER, attacker_slot, static_cast<int32_t>(idx),
                 1);
    }
  }
  push_event(h, EC2_EVENT_DAMAGE, 0, static_cast<int32_t>(idx),
             static_cast<int32_t>(e.hp));
}

inline int32_t alloc_projectile(EC2_Handle *h) {
  for (uint32_t i = 0; i < EC2_MAX_PROJECTILES; i++) {
    if (!h->projs[i].active)
      return static_cast<int32_t>(i);
  }
  return -1;
}

inline uint16_t next_proj_uid(EC2_Handle *h) {
  uint16_t id = static_cast<uint16_t>(h->next_proj_id & 0xFFFFu);
  h->next_proj_id = (h->next_proj_id + 1u);
  if (h->next_proj_id == 0 || (h->next_proj_id & 0xFFFFu) == 0)
    h->next_proj_id = 1;
  return id == 0 ? 1u : id;
}

inline void trigger_aoe(EC2_Handle *h, int32_t x, int32_t y, int32_t radius,
                        uint32_t owner_slot, int32_t dmg, int32_t poise_dmg,
                        uint32_t already_hit_bits) {
  int64_t r2 = static_cast<int64_t>(radius) * radius;
  for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++) {
    EnemyState &e = h->enemies[i];
    if (!e.active || !e.alive)
      continue;
    if (already_hit_bits & (1u << i))
      continue;
    int64_t dx = static_cast<int64_t>(e.x - x);
    int64_t dy = static_cast<int64_t>((e.y - e.height / 2) - y);
    if (dx * dx + dy * dy <= r2) {
      int32_t kx = dx >= 0 ? 3200 : -3200;
      damage_enemy(h, i, owner_slot, dmg, poise_dmg, kx);
    }
  }
}

inline void spawn_player_projectile(EC2_Handle *h, uint32_t slot_idx,
                                    uint32_t weapon_id, int32_t aim_y) {
  if (weapon_id >= EC2_MAX_WEAPONS)
    return;
  const PlayerState &ps = h->players[slot_idx];
  const WeaponSpec &w = WEAPONS[weapon_id];
  int32_t dir = ps.p.facing >= 0 ? 1 : -1;
  int32_t origin_x = ps.p.x + dir * 24000;
  int32_t origin_y = ps.p.y - 32000;
  int32_t aim_dx = dir * 1000;
  int32_t aim_dy = clamp_i32(aim_y, -1000, 1000);

  // Target point ahead (or nearest enemy within 420 px) for ground/sky families.
  int32_t near_idx = find_nearest_enemy(h, ps.p.x, ps.p.y - 28000, 460000, 0);
  int32_t tx = ps.p.x + dir * 160000;
  int32_t ty = ps.p.y;
  if (near_idx >= 0) {
    tx = h->enemies[near_idx].x;
    ty = h->enemies[near_idx].y;
    if ((tx - ps.p.x) * dir > 20000) {
      aim_dx = tx - origin_x;
      aim_dy = (ty - h->enemies[near_idx].height / 2) - origin_y;
    }
  }

  uint32_t spawn_count = 1;
  if (w.family == 11 || w.family == 17 || w.family == 23 || w.family == 24 ||
      w.family == 25 || w.family == 20 || w.family == 21 || w.family == 4) {
    spawn_count = w.split_count > 0 ? w.split_count : 1u;
  }

  for (uint32_t k = 0; k < spawn_count; k++) {
    int32_t slot = alloc_projectile(h);
    if (slot < 0)
      break;
    ProjectileState &pr = h->projs[slot];
    zero_mem(&pr, sizeof(pr));
    pr.active = 1;
    pr.proj_id = next_proj_uid(h);
    pr.weapon_id = static_cast<uint8_t>(weapon_id);
    pr.owner_slot = static_cast<uint8_t>(ps.p.slot);
    pr.family = w.family;
    pr.bounces_left = w.bounces;
    pr.pierce_left = w.pierce;
    pr.radius = w.radius_mp;
    pr.damage = w.damage;
    pr.poise_damage = w.poise_damage;
    pr.gravity = w.gravity_mp;
    pr.aoe_radius = w.aoe_mp;
    pr.life = w.life;
    pr.max_life = w.life;
    pr.homing = w.homing;
    pr.chain = w.chain;
    pr.return_mode = w.return_mode;
    pr.split_count = w.split_count;

    int32_t vx = 0, vy = 0;
    scale_vec(aim_dx, aim_dy, w.speed_mp, vx, vy);
    int32_t spread_y =
        spawn_count > 1
            ? (static_cast<int32_t>(k) * 2 -
               static_cast<int32_t>(spawn_count - 1)) *
                  1200
            : 0;

    switch (w.family) {
    case 3: // Ballistic arc
    case 22: // Sticky charges
      pr.x = origin_x;
      pr.y = origin_y;
      pr.vx = dir * w.speed_mp;
      pr.vy = -5200 + aim_dy * 2;
      break;
    case 4: // Overhead rain
    case 9: // Storm lattice
    case 14: // Drifting flare
      pr.x = clamp_i32(tx + spread_y * 12, 32000, EC2_WORLD_WIDTH - 32000);
      pr.y = max_i32(40000, ty - 260000);
      pr.vx = w.family == 14 ? dir * 1200 : 0;
      pr.vy = w.family == 9 ? 9000 : 2800;
      break;
    case 5: // Ground eruption
      pr.x = clamp_i32(tx, 32000, EC2_WORLD_WIDTH - 32000);
      pr.y = ty - 28000;
      pr.vx = 0;
      pr.vy = 0;
      pr.armed = 1;
      break;
    case 6: // Ground skipping
    case 8: // Seismic surge
    case 12: // Basalt roller
    case 26: // Tidal wash
      pr.x = origin_x;
      pr.y = ps.p.y - 20000;
      pr.vx = dir * w.speed_mp;
      pr.vy = w.family == 6 ? -2200 : 0;
      break;
    case 13: // Pressure geyser
      pr.x = clamp_i32(tx, 32000, EC2_WORLD_WIDTH - 32000);
      pr.y = ty - 16000;
      pr.vx = dir * 1000;
      pr.vy = -7800;
      break;
    case 10: // Gravity snare
    case 16: // Repulsor bloom
      pr.x = origin_x;
      pr.y = origin_y;
      pr.vx = vx;
      pr.vy = vy;
      break;
    case 23: // Orbit sentries (brief orbit around player then launch)
      pr.x = ps.p.x + (k == 0 ? 40000 : -40000);
      pr.y = ps.p.y - 44000 + spread_y * 6;
      pr.vx = dir * 2400;
      pr.vy = spread_y / 2;
      break;
    case 25: { // Spiral barrage (rotates across ticks, biased forward)
      int32_t phase = static_cast<int32_t>((h->tick + k * 2u) % 4u);
      int32_t dy_bias = (phase == 0 ? -1600 : (phase == 2 ? 1600 : 0)) + spread_y / 2;
      pr.x = origin_x;
      pr.y = origin_y;
      pr.vx = dir * w.speed_mp;
      pr.vy = dy_bias;
      break;
    }
    default:
      pr.x = origin_x;
      pr.y = origin_y;
      pr.vx = vx;
      pr.vy = vy + spread_y;
      break;
    }
    push_event(h, EC2_EVENT_FIRE, ps.p.slot, static_cast<int32_t>(pr.proj_id),
               static_cast<int32_t>(weapon_id));
  }
}

inline void spawn_enemy_bolt(EC2_Handle *h, const EnemyState &e, int32_t tx,
                             int32_t ty, int32_t speed, int32_t dmg) {
  int32_t slot = alloc_projectile(h);
  if (slot < 0)
    return;
  ProjectileState &pr = h->projs[slot];
  zero_mem(&pr, sizeof(pr));
  pr.active = 1;
  pr.proj_id = next_proj_uid(h);
  pr.weapon_id = ENEMY_WEAPON_ID;
  pr.owner_slot = 0;
  pr.family = 255;
  pr.x = e.x;
  pr.y = e.y - e.height / 2;
  scale_vec(tx - pr.x, ty - pr.y, speed, pr.vx, pr.vy);
  pr.radius = 12000;
  pr.damage = dmg;
  pr.life = 180;
  pr.max_life = 180;
  push_event(h, EC2_EVENT_FIRE, 0, static_cast<int32_t>(pr.proj_id),
             ENEMY_WEAPON_ID);
}

inline bool standing_on_only_one_way(const PlayerState &ps,
                                      const StageDef &st) {
  bool hit_one_way = false;
  for (uint32_t i = 0; i < st.platform_count; i++) {
    const PlatformDef &pl = st.platforms[i];
    if (ps.p.x + PLAYER_HW <= pl.x || ps.p.x - PLAYER_HW >= pl.x + pl.w)
      continue;
    if (abs_i32(ps.p.y - pl.y) <= 4000) {
      if (pl.kind == EC2_PLAT_SOLID)
        return false;
      hit_one_way = true;
    }
  }
  return hit_one_way;
}

inline void resolve_player_movement(EC2_Handle *h, PlayerState &ps,
                                    const StageDef &st) {
  const int32_t old_x = ps.p.x;
  const int32_t old_y = ps.p.y;
  int32_t new_x = clamp_i32(old_x + ps.p.vx, PLAYER_HW, EC2_WORLD_WIDTH - PLAYER_HW);

  // Broad/narrow solid platform X resolution (skip grazing if standing on top).
  for (uint32_t i = 0; i < st.platform_count; i++) {
    const PlatformDef &pl = st.platforms[i];
    if (pl.kind != EC2_PLAT_SOLID)
      continue;
    if (aabb_overlap(new_x - PLAYER_HW, old_y - PLAYER_H + 4000, PLAYER_HW * 2,
                     PLAYER_H - 8000, pl.x, pl.y, pl.w, pl.h)) {
      if (old_x + PLAYER_HW <= pl.x)
        new_x = pl.x - PLAYER_HW;
      else if (old_x - PLAYER_HW >= pl.x + pl.w)
        new_x = pl.x + pl.w + PLAYER_HW;
      else if (old_x < pl.x + pl.w / 2)
        new_x = pl.x - PLAYER_HW;
      else
        new_x = pl.x + pl.w + PLAYER_HW;
    }
  }
  ps.p.x = clamp_i32(new_x, PLAYER_HW, EC2_WORLD_WIDTH - PLAYER_HW);

  int32_t new_y = old_y + ps.p.vy;
  uint32_t landed = 0;
  int32_t best_y = new_y;

  // Downward landing (solid and one-way platforms); choose highest crossed surface.
  for (uint32_t i = 0; i < st.platform_count; i++) {
    const PlatformDef &pl = st.platforms[i];
    if (ps.p.x + PLAYER_HW <= pl.x || ps.p.x - PLAYER_HW >= pl.x + pl.w)
      continue;
    if (ps.p.vy >= 0 && old_y <= pl.y + 4000 && new_y >= pl.y) {
      if (pl.kind == EC2_PLAT_ONE_WAY && ps.drop_through_ticks > 0)
        continue;
      if (!landed || pl.y < best_y) {
        best_y = pl.y;
        landed = 1;
      }
    }
  }
  if (landed) {
    new_y = best_y;
    ps.p.vy = 0;
  } else if (ps.p.vy < 0) {
    // Upward ceiling hit (solid platforms only) + trick #05 corner correction.
    int32_t best_ceil_y = 0;
    int32_t best_ceil_idx = -1;
    for (uint32_t i = 0; i < st.platform_count; i++) {
      const PlatformDef &pl = st.platforms[i];
      if (pl.kind != EC2_PLAT_SOLID)
        continue;
      if (ps.p.x + PLAYER_HW <= pl.x || ps.p.x - PLAYER_HW >= pl.x + pl.w)
        continue;
      if (old_y - PLAYER_H >= pl.y + pl.h - 4000 &&
          new_y - PLAYER_H < pl.y + pl.h) {
        if (best_ceil_idx < 0 || pl.y + pl.h > best_ceil_y) {
          best_ceil_y = pl.y + pl.h;
          best_ceil_idx = static_cast<int32_t>(i);
        }
      }
    }
    if (best_ceil_idx >= 0) {
      const PlatformDef &pl = st.platforms[best_ceil_idx];
      int32_t left_over = (ps.p.x + PLAYER_HW) - pl.x;
      int32_t right_over = (pl.x + pl.w) - (ps.p.x - PLAYER_HW);
      if (left_over > 0 && left_over <= CORNER_CORRECT_MAX) {
        ps.p.x = pl.x - PLAYER_HW;
      } else if (right_over > 0 && right_over <= CORNER_CORRECT_MAX) {
        ps.p.x = pl.x + pl.w + PLAYER_HW;
      } else {
        new_y = pl.y + pl.h + PLAYER_H;
        ps.p.vy = 0;
      }
    }
  }

  ps.p.y = new_y;
  if (landed) {
    ps.p.grounded = 1;
    ps.coyote_ticks = EC2_COYOTE_TICKS; // Trick #01 refresh on ground.
    ps.jump_cut_used = 0;
    if (ps.p.y <= 564000) {
      ps.safe_x = ps.p.x;
      ps.safe_y = ps.p.y;
    }
  } else {
    ps.p.grounded = 0;
    if (ps.coyote_ticks > 0)
      ps.coyote_ticks--;
  }

  // Pit fall protection.
  if (ps.p.y > EC2_WORLD_HEIGHT + 60000) {
    damage_player(h, ps.p.slot - 1, 25, 0);
    if (ps.p.alive) {
      ps.p.x = ps.safe_x;
      ps.p.y = ps.safe_y;
      ps.p.vx = 0;
      ps.p.vy = 0;
      ps.p.grounded = 1;
    }
  }
}

inline void step_player(EC2_Handle *h, uint32_t idx, const InputState &in) {
  PlayerState &ps = h->players[idx];
  if (!ps.p.active)
    return;
  if (!ps.p.alive) {
    ps.p.respawn_ticks = h->wave_respawn_ticks;
    ps.p.animation = EC2_ANIM_DEAD;
    return;
  }

  const StageDef &st = STAGES[h->stage_index];
  if (ps.p.invuln_ticks > 0)
    ps.p.invuln_ticks--;
  if (ps.p.fire_cooldown > 0)
    ps.p.fire_cooldown--;
  if (ps.p.attack_ticks > 0)
    ps.p.attack_ticks--;
  if (ps.dash_cooldown > 0)
    ps.dash_cooldown--;
  if (ps.cast_ticks > 0)
    ps.cast_ticks--;
  if (ps.p.ping_ticks > 0)
    ps.p.ping_ticks--;
  if (ps.hurt_ticks > 0)
    ps.hurt_ticks--;
  if (ps.drop_through_ticks > 0)
    ps.drop_through_ticks--;

  // Weapon switching edges.
  uint32_t prev_w = (in.flags & EC2_INPUT_PREV_WEAPON) != 0;
  uint32_t next_w = (in.flags & EC2_INPUT_NEXT_WEAPON) != 0;
  if (prev_w && !ps.held_prev)
    ps.p.weapon_id = (ps.p.weapon_id + EC2_MAX_WEAPONS - 1u) % EC2_MAX_WEAPONS;
  else if (next_w && !ps.held_next)
    ps.p.weapon_id = (ps.p.weapon_id + 1u) % EC2_MAX_WEAPONS;
  else if (in.weapon_id < EC2_MAX_WEAPONS)
    ps.p.weapon_id = in.weapon_id;
  ps.held_prev = prev_w;
  ps.held_next = next_w;

  // Context Ping / Dash edge (bit 5).
  uint32_t ping_btn = (in.flags & EC2_INPUT_PING) != 0;
  if (ping_btn && !ps.held_ping) {
    ps.p.ping_x = clamp_i32(ps.p.x + ps.p.facing * 80000, 0, EC2_WORLD_WIDTH);
    ps.p.ping_y = clamp_i32(ps.p.y - 36000, 0, EC2_WORLD_HEIGHT);
    ps.p.ping_ticks = PING_DURATION;
    push_event(h, EC2_EVENT_PING, ps.p.slot, ps.p.ping_x / 1000,
               ps.p.ping_y / 1000);
    if (in.axis != 0 && ps.dash_cooldown == 0) {
      ps.dash_ticks = DASH_TICKS;
      ps.dash_cooldown = DASH_COOLDOWN;
    }
  }
  ps.held_ping = ping_btn;

  // Horizontal movement.
  if (ps.dash_ticks > 0) {
    ps.dash_ticks--;
    ps.p.vx = ps.p.facing * DASH_SPEED;
  } else if (ps.hurt_ticks == 0) {
    ps.p.vx = (PLAYER_MAX_SPEED * in.axis) / 1000;
    if (in.axis != 0)
      ps.p.facing = in.axis > 0 ? 1 : -1;
  } else {
    ps.p.vx = (ps.p.vx * 85) / 100;
  }

  // Tricks #01 (coyote) + #02 (jump buffer) + #03 (variable jump height)
  // + one-way platform drop-through (aim_y > 600 + jump edge).
  uint32_t jump_btn = (in.flags & EC2_INPUT_JUMP) != 0;
  if (jump_btn && !ps.held_jump && ps.hurt_ticks == 0) {
    if (in.aim_y > 600 && ps.p.grounded && standing_on_only_one_way(ps, st)) {
      ps.drop_through_ticks = DROP_THROUGH_TICKS;
      ps.p.vy = 1000;
      ps.p.grounded = 0;
      ps.coyote_ticks = 0;
      ps.jump_buffer_ticks = 0;
    } else {
      ps.jump_buffer_ticks = EC2_JUMP_BUFFER_TICKS;
    }
  }
  ps.held_jump = jump_btn;

  if (ps.jump_buffer_ticks > 0) {
    if (ps.p.grounded || ps.coyote_ticks > 0) {
      ps.p.vy = PLAYER_JUMP_VY;
      ps.p.grounded = 0;
      ps.coyote_ticks = 0; // Cleared on takeoff.
      ps.jump_buffer_ticks = 0; // Consumed once.
      ps.jump_cut_used = 0;
    } else {
      ps.jump_buffer_ticks--;
    }
  }

  if (!jump_btn && ps.p.vy < PLAYER_JUMP_CUT && !ps.jump_cut_used) {
    ps.p.vy = PLAYER_JUMP_CUT; // Trick #03: early release clamp once.
    ps.jump_cut_used = 1;
  }

  ps.p.vy += ps.p.vy < 0 ? GRAVITY_RISE : GRAVITY_FALL;
  if (ps.p.vy > MAX_FALL_VY)
    ps.p.vy = MAX_FALL_VY;

  resolve_player_movement(h, ps, st);

  // Melee attack.
  if ((in.flags & EC2_INPUT_MELEE) && ps.p.attack_ticks == 0 &&
      ps.hurt_ticks == 0) {
    ps.p.attack_ticks = MELEE_DURATION;
    ps.p.attack_id++;
    push_event(h, EC2_EVENT_ATTACK, ps.p.slot,
               static_cast<int32_t>(ps.p.attack_id),
               static_cast<int32_t>(ps.p.weapon_id));
  }
  if (ps.p.attack_ticks == MELEE_DURATION - MELEE_HIT_TICK &&
      ps.hitbox_applied_attack != ps.p.attack_id) {
    ps.hitbox_applied_attack = ps.p.attack_id;
    for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++) {
      EnemyState &e = h->enemies[i];
      if (!e.active || !e.alive)
        continue;
      int32_t dx = e.x - ps.p.x;
      int32_t dy = (e.y - e.height / 2) - (ps.p.y - PLAYER_H / 2);
      if (abs_i32(dx) <= MELEE_RANGE_X + e.width / 2 &&
          abs_i32(dy) <= MELEE_RANGE_Y + e.height / 2 &&
          (dx == 0 || (dx > 0 ? 1 : -1) == ps.p.facing)) {
        damage_enemy(h, i, ps.p.slot, MELEE_DAMAGE, MELEE_POISE,
                     ps.p.facing * 3600);
      }
    }
  }

  // Ranged weapon fire (60 authoritative Workshop-family weapons).
  if ((in.flags & EC2_INPUT_FIRE) && ps.p.fire_cooldown == 0 &&
      ps.hurt_ticks == 0) {
    const WeaponSpec &w = WEAPONS[ps.p.weapon_id];
    ps.p.fire_cooldown = w.cooldown;
    ps.cast_ticks = 12;
    spawn_player_projectile(h, idx, ps.p.weapon_id, in.aim_y);
  }

  // Hazard overlap checks.
  for (uint32_t i = 0; i < st.hazard_count; i++) {
    const HazardDef &hz = st.hazards[i];
    if (!hazard_active_at(hz, h->tick))
      continue;
    if (aabb_overlap(ps.p.x - PLAYER_HW, ps.p.y - PLAYER_H, PLAYER_HW * 2,
                     PLAYER_H, hz.x, hz.y, hz.w, hz.h)) {
      damage_player(h, idx, hz.damage, -ps.p.facing * 2600);
      break;
    }
  }

  // Checkpoint activation (also revives defeated teammates immediately).
  if (!h->checkpoint_reached &&
      aabb_overlap(ps.p.x - PLAYER_HW, ps.p.y - PLAYER_H, PLAYER_HW * 2,
                   PLAYER_H, st.checkpoint_x - st.checkpoint_w / 2,
                   st.checkpoint_y, st.checkpoint_w, st.checkpoint_h)) {
    h->checkpoint_reached = 1;
    h->checkpoint_x = st.checkpoint_x;
    h->checkpoint_y = st.checkpoint_y + st.checkpoint_h;
    push_event(h, EC2_EVENT_CHECKPOINT, ps.p.slot,
               static_cast<int32_t>(h->stage_index), h->checkpoint_x / 1000);
    revive_defeated_players(h, 1);
  }

  // Stage portal progression once boss is defeated.
  if (h->portal_open && h->game_state == EC2_STATE_PLAYING &&
      aabb_overlap(ps.p.x - PLAYER_HW, ps.p.y - PLAYER_H, PLAYER_HW * 2,
                   PLAYER_H, st.portal_x - st.portal_w / 2, st.portal_y,
                   st.portal_w, st.portal_h)) {
    if (h->stage_index + 1u < EC2_NUM_STAGES) {
      uint32_t next_stage = h->stage_index + 1u;
      load_stage_state(h, next_stage, true);
      push_event(h, EC2_EVENT_STAGE_CHANGE, 0, static_cast<int32_t>(next_stage),
                 static_cast<int32_t>(EC2_STATE_PLAYING));
    } else {
      h->game_state = EC2_STATE_VICTORY;
      push_event(h, EC2_EVENT_STAGE_CHANGE, 0,
                 static_cast<int32_t>(h->stage_index),
                 static_cast<int32_t>(EC2_STATE_VICTORY));
    }
    return;
  }

  // Logical animation state (single source of truth for adapters).
  uint32_t anim = !ps.p.alive ? EC2_ANIM_DEAD
                  : ps.hurt_ticks > 0 ? EC2_ANIM_HURT
                  : ps.p.attack_ticks > 0 ? EC2_ANIM_ATTACK
                  : ps.cast_ticks > 0 ? EC2_ANIM_CAST
                  : !ps.p.grounded ? EC2_ANIM_JUMP
                  : (in.axis != 0
                         ? (abs_i32(in.axis) < 500 ? EC2_ANIM_WALK : EC2_ANIM_RUN)
                         : EC2_ANIM_IDLE);
  if (anim != ps.p.animation) {
    ps.p.animation = anim;
    push_event(h, EC2_EVENT_ANIMATION, ps.p.slot, static_cast<int32_t>(anim), 0);
  }
}

inline void apply_enemy_grounding(EnemyState &e, const StageDef &st) {
  if (e.archetype == EC2_ENEMY_DRONE)
    return;
  int32_t old_y = e.y;
  e.vy += GRAVITY_FALL;
  if (e.vy > MAX_FALL_VY)
    e.vy = MAX_FALL_VY;
  int32_t new_y = old_y + e.vy;
  int32_t best_y = new_y;
  bool landed = false;
  int32_t hw = e.width / 2;
  for (uint32_t i = 0; i < st.platform_count; i++) {
    const PlatformDef &pl = st.platforms[i];
    if (e.x + hw <= pl.x || e.x - hw >= pl.x + pl.w)
      continue;
    if (e.vy >= 0 && old_y <= pl.y + 4000 && new_y >= pl.y) {
      if (!landed || pl.y < best_y) {
        best_y = pl.y;
        landed = true;
      }
    }
  }
  if (landed) {
    e.y = best_y;
    e.vy = 0;
  } else {
    e.y = min_i32(new_y, EC2_WORLD_HEIGHT);
  }
}

inline void step_enemy_fsm(EC2_Handle *h, uint32_t idx) {
  EnemyState &e = h->enemies[idx];
  if (!e.active || !e.alive)
    return;

  if (e.hurt_ticks > 0)
    e.hurt_ticks--;
  if (e.cooldown_ticks > 0)
    e.cooldown_ticks--;
  if (e.poise_regen_delay > 0) {
    e.poise_regen_delay--;
  } else if (e.poise > 0 && e.fsm != EC2_FSM_STAGGER) {
    e.poise--;
  }

  // Trick #10: stagger stun window then clean poise reset.
  if (e.fsm == EC2_FSM_STAGGER) {
    e.vx = 0;
    if (e.stagger_ticks > 0)
      e.stagger_ticks--;
    if (e.stagger_ticks == 0) {
      e.poise = 0;
      e.fsm = EC2_FSM_CHASE;
    }
    return;
  }

  int32_t view_l = 0, view_r = 0;
  compute_view_bounds(h, view_l, view_r);
  bool offscreen = e.x < view_l || e.x > view_r;

  int32_t p_idx = find_nearest_player(h, e.x, e.y - e.height / 2);
  if (p_idx < 0) {
    release_token(h, e);
    e.fsm = EC2_FSM_IDLE;
    e.offscreen_warn_ticks = 0;
    return;
  }
  const PlayerState &target = h->players[p_idx];
  int32_t dx = target.p.x - e.x;
  int32_t dy = target.p.y - e.y;
  int32_t adx = abs_i32(dx);
  int32_t dir = dx >= 0 ? 1 : -1;

  bool is_ranged = e.archetype == EC2_ENEMY_DRONE ||
                   e.archetype == EC2_ENEMY_NECROMANCER;
  bool boss_ranged = e.archetype == EC2_ENEMY_BOSS &&
                     (adx > 160000 || (e.action_toggle & 1u) != 0);

  // Trick #12: offscreen ranged/flying enemies warn for 30 ticks before firing.
  if ((is_ranged || boss_ranged) && e.offscreen_warn_ticks > 0) {
    e.offscreen_warn_ticks--;
    e.facing = dir;
    if (e.offscreen_warn_ticks == 0) {
      int32_t spd = e.archetype == EC2_ENEMY_BOSS ? 7400 : 6200;
      int32_t dmg = e.archetype == EC2_ENEMY_BOSS ? (12 + e.boss_tier * 3) : 10;
      spawn_enemy_bolt(h, e, target.p.x, target.p.y - PLAYER_H / 2, spd, dmg);
      if (e.archetype == EC2_ENEMY_BOSS && e.phase >= 2)
        spawn_enemy_bolt(h, e, target.p.x, target.p.y - PLAYER_H - 28000, spd,
                         dmg);
      if (e.archetype == EC2_ENEMY_BOSS && e.phase >= 3)
        spawn_enemy_bolt(h, e, target.p.x, target.p.y + 12000, spd + 600, dmg);
      e.cooldown_ticks = e.archetype == EC2_ENEMY_BOSS
                             ? static_cast<uint32_t>(max_i32(48, 96 - e.phase * 14))
                             : 95u;
      e.action_toggle++;
      e.fsm = EC2_FSM_CHASE;
    }
    return;
  }

  if (e.fsm == EC2_FSM_WINDUP) {
    e.vx = 0;
    if (e.windup_ticks > 0)
      e.windup_ticks--;
    if (e.windup_ticks == 0) {
      e.fsm = EC2_FSM_ATTACK;
      e.attack_ticks = 14;
      e.attack_hit_applied = 0;
    }
    return;
  }
  if (e.fsm == EC2_FSM_ATTACK) {
    e.vx = e.facing * (e.archetype == EC2_ENEMY_BOSS ? 3600 : 2400);
    e.x = clamp_i32(e.x + e.vx, e.patrol_min, e.patrol_max);
    if (!e.attack_hit_applied) {
      int32_t reach = e.width / 2 + 44000;
      for (uint32_t p = 0; p < EC2_MAX_PLAYERS; p++) {
        const PlayerState &ps = h->players[p];
        if (!ps.p.active || !ps.p.alive)
          continue;
        if (abs_i32(ps.p.x - e.x) <= reach &&
            abs_i32(ps.p.y - e.y) <= e.height) {
          uint32_t dmg = e.archetype == EC2_ENEMY_BOSS ? 18u + e.boss_tier * 3u
                         : e.archetype == EC2_ENEMY_FIRE_BRUTE ? 16u
                         : 10u;
          damage_player(h, p, dmg, e.facing * 4200);
          e.attack_hit_applied = 1;
        }
      }
    }
    if (e.attack_ticks > 0)
      e.attack_ticks--;
    if (e.attack_ticks == 0) {
      release_token(h, e);
      e.cooldown_ticks = e.archetype == EC2_ENEMY_BOSS ? 64u : 55u;
      e.action_toggle++;
      e.fsm = EC2_FSM_CHASE;
    }
    return;
  }

  // Hover motion for Drones.
  if (e.archetype == EC2_ENEMY_DRONE) {
    int32_t wave = static_cast<int32_t>((h->tick + idx * 17u) % 120u);
    int32_t tri = wave < 60 ? (wave - 30) : (90 - wave);
    e.y = e.base_y + tri * 700;
  }

  int32_t aggro = e.archetype == EC2_ENEMY_BOSS ? 760000 : 540000;
  if (adx > aggro) {
    release_token(h, e);
    e.fsm = EC2_FSM_PATROL;
    int32_t spd = e.archetype == EC2_ENEMY_FIRE_BRUTE ? 1000 : 1400;
    e.x += e.facing * spd;
    if (e.x <= e.patrol_min) {
      e.x = e.patrol_min;
      e.facing = 1;
    } else if (e.x >= e.patrol_max) {
      e.x = e.patrol_max;
      e.facing = -1;
    }
    return;
  }

  e.facing = dir;
  e.fsm = EC2_FSM_CHASE;

  if (is_ranged || boss_ranged) {
    if (e.cooldown_ticks == 0) {
      if (offscreen) {
        e.offscreen_warn_ticks = EC2_OFFSCREEN_WARN_TICKS;
      } else {
        int32_t spd = e.archetype == EC2_ENEMY_BOSS ? 7400 : 6200;
        int32_t dmg = e.archetype == EC2_ENEMY_BOSS ? (12 + e.boss_tier * 3) : 10;
        spawn_enemy_bolt(h, e, target.p.x, target.p.y - PLAYER_H / 2, spd, dmg);
        if (e.archetype == EC2_ENEMY_BOSS && e.phase >= 2)
          spawn_enemy_bolt(h, e, target.p.x, target.p.y - PLAYER_H - 28000, spd,
                           dmg);
        if (e.archetype == EC2_ENEMY_BOSS && e.phase >= 3)
          spawn_enemy_bolt(h, e, target.p.x, target.p.y + 12000, spd + 600,
                           dmg);
        e.cooldown_ticks = e.archetype == EC2_ENEMY_BOSS
                               ? static_cast<uint32_t>(max_i32(48, 96 - e.phase * 14))
                               : 95u;
        e.action_toggle++;
      }
    } else if (e.archetype == EC2_ENEMY_NECROMANCER && adx < 140000) {
      e.x = clamp_i32(e.x - dir * 1300, e.patrol_min, e.patrol_max);
    } else if (e.archetype == EC2_ENEMY_DRONE && adx > 220000) {
      e.x = clamp_i32(e.x + dir * 1600, e.patrol_min, e.patrol_max);
    }
    return;
  }

  // Melee enemy: move toward target, acquire attack token before winding up.
  int32_t melee_dist = e.width / 2 + 52000;
  if (adx > melee_dist) {
    int32_t spd = e.archetype == EC2_ENEMY_BOSS ? (1800 + e.phase * 350)
                  : e.archetype == EC2_ENEMY_FIRE_BRUTE ? 1500
                  : 2000;
    e.x = clamp_i32(e.x + dir * spd, e.patrol_min, e.patrol_max);
  } else if (abs_i32(dy) <= e.height + 24000 && e.cooldown_ticks == 0) {
    if (acquire_token(h, e)) {
      e.fsm = EC2_FSM_WINDUP;
      e.windup_ticks = e.archetype == EC2_ENEMY_FIRE_BRUTE ? 32u
                       : e.archetype == EC2_ENEMY_BOSS ? 26u
                       : 20u;
    }
  }
}

inline void step_enemy(EC2_Handle *h, uint32_t idx) {
  EnemyState &e = h->enemies[idx];
  if (!e.active || !e.alive)
    return;
  step_enemy_fsm(h, idx);
  if (e.active && e.alive)
    apply_enemy_grounding(e, STAGES[h->stage_index]);
}

inline void step_projectile(EC2_Handle *h, uint32_t idx) {
  ProjectileState &pr = h->projs[idx];
  if (!pr.active)
    return;

  const StageDef &st = STAGES[h->stage_index];
  int32_t old_x = pr.x, old_y = pr.y;
  pr.age++;
  if (pr.life > 0)
    pr.life--;
  if (pr.life == 0) {
    if (pr.family == 22 && pr.aoe_radius > 0) { // Sticky charge detonates at fuse end.
      trigger_aoe(h, pr.x, pr.y, pr.aoe_radius, pr.owner_slot, pr.damage,
                  pr.poise_damage, 0);
      push_event(h, EC2_EVENT_IMPACT, pr.owner_slot,
                 static_cast<int32_t>(pr.proj_id), pr.weapon_id);
    }
    pr.active = 0;
    return;
  }

  // Enemy bolt collision vs solid platforms & players.
  if (pr.owner_slot == 0) {
    pr.x += pr.vx;
    pr.y += pr.vy;
    if (pr.x < -64000 || pr.x > EC2_WORLD_WIDTH + 64000 || pr.y < -120000 ||
        pr.y > EC2_WORLD_HEIGHT + 64000) {
      pr.active = 0;
      return;
    }
    for (uint32_t i = 0; i < st.platform_count; i++) {
      const PlatformDef &pl = st.platforms[i];
      if (pl.kind != EC2_PLAT_SOLID)
        continue;
      if (segment_hits_aabb(old_x, old_y, pr.x, pr.y,
                            pl.x - pr.radius, pl.y - pr.radius,
                            pl.w + pr.radius * 2, pl.h + pr.radius * 2)) {
        push_event(h, EC2_EVENT_IMPACT, 0, static_cast<int32_t>(pr.proj_id),
                   ENEMY_WEAPON_ID);
        pr.active = 0;
        return;
      }
    }
    for (uint32_t p = 0; p < EC2_MAX_PLAYERS; p++) {
      const PlayerState &ps = h->players[p];
      if (!ps.p.active || !ps.p.alive)
        continue;
      if (segment_hits_aabb(old_x, old_y, pr.x, pr.y,
                            ps.p.x - PLAYER_HW - pr.radius,
                            ps.p.y - PLAYER_H - pr.radius,
                            PLAYER_HW * 2 + pr.radius * 2,
                            PLAYER_H + pr.radius * 2)) {
        damage_player(h, p, static_cast<uint32_t>(pr.damage),
                      pr.vx >= 0 ? 2800 : -2800);
        push_event(h, EC2_EVENT_IMPACT, 0, static_cast<int32_t>(pr.proj_id),
                   ENEMY_WEAPON_ID);
        pr.active = 0;
        return;
      }
    }
    return;
  }

  // Player-owned weapon families.
  if (pr.family == 1 && !pr.split_done && pr.age == 14) {
    pr.split_done = 1;
    uint32_t cnt = pr.split_count > 1 ? pr.split_count : 2u;
    for (uint32_t k = 0; k < cnt; k++) {
      int32_t cs = alloc_projectile(h);
      if (cs < 0)
        break;
      ProjectileState &ch = h->projs[cs];
      ch = pr;
      ch.proj_id = next_proj_uid(h);
      ch.split_done = 1;
      ch.life = 70;
      ch.vy += (static_cast<int32_t>(k) * 2 -
                static_cast<int32_t>(cnt - 1)) *
               2000;
    }
  }

  if (pr.family == 23 && pr.age < 18 && pr.owner_slot >= 1 &&
      pr.owner_slot <= EC2_MAX_PLAYERS) {
    const PlayerState &owner = h->players[pr.owner_slot - 1];
    int32_t ang = static_cast<int32_t>(pr.age % 8u);
    static constexpr int32_t OX[8] = {42000, 30000, 0, -30000, -42000, -30000, 0, 30000};
    static constexpr int32_t OY[8] = {0, -30000, -42000, -30000, 0, 30000, 42000, 30000};
    pr.x = owner.p.x + OX[ang];
    pr.y = owner.p.y - 36000 + OY[ang];
  } else if (pr.return_mode && pr.age > pr.max_life / 2 &&
             pr.owner_slot >= 1 && pr.owner_slot <= EC2_MAX_PLAYERS) {
    const PlayerState &owner = h->players[pr.owner_slot - 1];
    int32_t tx = owner.p.x, ty = owner.p.y - 32000;
    scale_vec(tx - pr.x, ty - pr.y, 12000, pr.vx, pr.vy);
    pr.x += pr.vx;
    pr.y += pr.vy;
    if (abs_i32(pr.x - tx) < 28000 && abs_i32(pr.y - ty) < 28000) {
      pr.active = 0;
      return;
    }
  } else if (pr.armed && pr.family == 22) {
    // Sticky charge stuck to floor/target waiting for fuse.
    pr.vx = 0;
    pr.vy = 0;
  } else {
    if (pr.homing > 0 && pr.age >= 2) {
      int32_t tgt = find_nearest_enemy(h, pr.x, pr.y, 560000, 0);
      if (tgt >= 0) {
        const EnemyState &e = h->enemies[tgt];
        int32_t dvx = 0, dvy = 0;
        scale_vec(e.x - pr.x, (e.y - e.height / 2) - pr.y,
                  max_i32(6000, abs_i32(pr.vx) + abs_i32(pr.vy)), dvx, dvy);
        pr.vx += clamp_i32(dvx - pr.vx, -pr.homing * 320, pr.homing * 320);
        pr.vy += clamp_i32(dvy - pr.vy, -pr.homing * 320, pr.homing * 320);
        scale_vec(pr.vx, pr.vy, WEAPONS[pr.weapon_id].speed_mp, pr.vx, pr.vy);
      }
    }
    pr.vy += pr.gravity;
    pr.x += pr.vx;
    pr.y += pr.vy;
  }

  // Gravity snare gently pulls nearby enemies toward its center.
  if (pr.family == 10 && pr.age % 6 == 0) {
    for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++) {
      EnemyState &e = h->enemies[i];
      if (!e.active || !e.alive || e.archetype == EC2_ENEMY_BOSS)
        continue;
      if (abs_i32(e.x - pr.x) < 180000 && abs_i32(e.y - pr.y) < 120000)
        e.x += (pr.x > e.x ? 2500 : -2500);
    }
  }

  // Floor & wall interactions.
  if (pr.x < 16000 || pr.x > EC2_WORLD_WIDTH - 16000) {
    if (pr.bounces_left > 0) {
      pr.x = clamp_i32(pr.x, 16000, EC2_WORLD_WIDTH - 16000);
      pr.vx = -pr.vx;
      pr.bounces_left--;
    } else if (!pr.return_mode) {
      pr.active = 0;
      return;
    }
  }

  for (uint32_t i = 0; i < st.platform_count; i++) {
    const PlatformDef &pl = st.platforms[i];
    if (pl.kind != EC2_PLAT_SOLID)
      continue;
    if (pr.x >= pl.x && pr.x <= pl.x + pl.w && old_y <= pl.y + 8000 &&
        pr.y >= pl.y) {
      if (pr.family == 6 || pr.family == 24) {
        if (pr.bounces_left > 0) {
          pr.y = pl.y - 2000;
          pr.vy = -(abs_i32(pr.vy) * 7) / 10;
          if (pr.vy > -2600)
            pr.vy = -2600;
          pr.bounces_left--;
        } else {
          pr.active = 0;
          return;
        }
      } else if (pr.family == 12 || pr.family == 8 || pr.family == 26) {
        pr.y = pl.y - 16000;
        pr.vy = 0;
      } else if (pr.family == 22) {
        pr.y = pl.y - 8000;
        pr.armed = 1;
        pr.life = min_i32(pr.life, 20);
      } else if (pr.family == 3 || pr.family == 4 || pr.family == 9 ||
                 pr.family == 14) {
        if (pr.aoe_radius > 0)
          trigger_aoe(h, pr.x, pl.y, pr.aoe_radius, pr.owner_slot, pr.damage,
                      pr.poise_damage, 0);
        push_event(h, EC2_EVENT_IMPACT, pr.owner_slot,
                   static_cast<int32_t>(pr.proj_id), pr.weapon_id);
        pr.active = 0;
        return;
      }
    }
  }

  if (pr.hit_cooldown > 0)
    pr.hit_cooldown--;

  // Swept enemy collision check.
  for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++) {
    EnemyState &e = h->enemies[i];
    if (!e.active || !e.alive)
      continue;
    if ((pr.hit_bits & (1u << i)) && pr.hit_cooldown > 0)
      continue;
    int32_t rx = e.x - e.width / 2 - pr.radius;
    int32_t ry = e.y - e.height - pr.radius;
    int32_t rw = e.width + pr.radius * 2;
    int32_t rh = e.height + pr.radius * 2;
    if (!segment_hits_aabb(old_x, old_y, pr.x, pr.y, rx, ry, rw, rh))
      continue;

    if (pr.family == 22) { // Sticky attaches and detonates quickly.
      pr.armed = 1;
      pr.vx = 0;
      pr.vy = 0;
      pr.life = min_i32(pr.life, 12);
      pr.hit_bits |= (1u << i);
      pr.hit_cooldown = 12;
      continue;
    }

    int32_t kx = pr.vx >= 0 ? 3000 : -3000;
    damage_enemy(h, i, pr.owner_slot, pr.damage, pr.poise_damage, kx);
    push_event(h, EC2_EVENT_IMPACT, pr.owner_slot,
               static_cast<int32_t>(pr.proj_id), pr.weapon_id);
    uint32_t hit_mask = (1u << i);
    pr.hit_bits |= hit_mask;
    pr.hit_cooldown = 12;

    if (pr.aoe_radius > 0)
      trigger_aoe(h, pr.x, pr.y, pr.aoe_radius, pr.owner_slot, pr.damage / 2,
                  pr.poise_damage / 2, hit_mask);

    // Chain lightning jumps (family 21 / storm lattice).
    if (pr.chain > 0) {
      int32_t cx = e.x, cy = e.y - e.height / 2;
      uint32_t visited = hit_mask;
      for (uint32_t jump = 0; jump < pr.chain; jump++) {
        int32_t nxt = find_nearest_enemy(h, cx, cy, 260000, visited);
        if (nxt < 0)
          break;
        visited |= (1u << nxt);
        damage_enemy(h, static_cast<uint32_t>(nxt), pr.owner_slot,
                     max_i32(6, (pr.damage * 3) / 4), pr.poise_damage / 2, kx);
        cx = h->enemies[nxt].x;
        cy = h->enemies[nxt].y - h->enemies[nxt].height / 2;
      }
    }

    if (pr.pierce_left > 0) {
      pr.pierce_left--;
    } else if (!pr.return_mode) {
      pr.active = 0;
      return;
    }
  }
}

inline uint32_t encode_input_packet(const EC2_Handle *h, uint32_t slot,
                                    const InputState &in, uint32_t seq,
                                    uint8_t *buf) {
  zero_mem(buf, EC2_INPUT_PACKET_SIZE);
  buf[0] = 'E'; buf[1] = 'C'; buf[2] = '0'; buf[3] = '2';
  put_u8(buf, 4, 1);
  put_u8(buf, 5, static_cast<uint8_t>(slot));
  put_u16(buf, 6, static_cast<uint16_t>(in.weapon_id));
  put_u32(buf, 8, seq);
  put_i32(buf, 12, in.axis);
  put_i32(buf, 16, in.aim_y);
  put_u32(buf, 20, in.flags);
  put_u32(buf, 24, h->tick);
  put_u32(buf, 28, 0);
  return EC2_INPUT_PACKET_SIZE;
}

inline uint32_t encode_snapshot(const EC2_Handle *h, uint32_t seq,
                                uint8_t *buf) {
  uint8_t enemy_count = 0, proj_count = 0;
  for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++)
    if (h->enemies[i].active)
      enemy_count++;
  for (uint32_t i = 0; i < EC2_MAX_PROJECTILES; i++)
    if (h->projs[i].active)
      proj_count++;

  buf[0] = 'E'; buf[1] = 'C'; buf[2] = '0'; buf[3] = '2';
  put_u8(buf, 4, 2);
  put_u8(buf, 5, static_cast<uint8_t>(h->stage_index));
  put_u8(buf, 6, static_cast<uint8_t>(h->game_state));
  put_u8(buf, 7, static_cast<uint8_t>(EC2_MAX_PLAYERS));
  put_u32(buf, 8, seq);
  put_u32(buf, 12, h->tick);
  put_i32(buf, 16, h->checkpoint_x);
  put_u16(buf, 20, static_cast<uint16_t>(min_i32(65535, static_cast<int32_t>(h->wave_respawn_ticks))));
  put_u8(buf, 22, enemy_count);
  put_u8(buf, 23, proj_count);
  put_u16(buf, 24, static_cast<uint16_t>(h->attack_tokens_used));
  put_u8(buf, 26, static_cast<uint8_t>(h->checkpoint_reached ? 1 : 0));
  put_u8(buf, 27, static_cast<uint8_t>(h->portal_open ? 1 : 0));

  uint32_t off = SNAP_HEADER_SIZE;
  for (uint32_t i = 0; i < EC2_MAX_PLAYERS; i++) {
    const EC2_Player &p = h->players[i].p;
    uint8_t fl = (p.active ? 1u : 0u) | (p.alive ? 2u : 0u) |
                 (p.grounded ? 4u : 0u);
    put_u8(buf, off + 0, static_cast<uint8_t>(p.slot));
    put_u8(buf, off + 1, fl);
    put_u8(buf, off + 2, static_cast<uint8_t>(p.hero_class));
    put_u8(buf, off + 3, static_cast<uint8_t>(p.animation));
    put_i32(buf, off + 4, p.x);
    put_i32(buf, off + 8, p.y);
    put_i16(buf, off + 12, static_cast<int16_t>(clamp_i32(p.vx, -32000, 32000)));
    put_i16(buf, off + 14, static_cast<int16_t>(clamp_i32(p.vy, -32000, 32000)));
    put_i8(buf, off + 16, static_cast<int8_t>(p.facing >= 0 ? 1 : -1));
    put_u8(buf, off + 17, static_cast<uint8_t>(p.weapon_id));
    put_u8(buf, off + 18, static_cast<uint8_t>(p.hp));
    put_u8(buf, off + 19, static_cast<uint8_t>(p.max_hp));
    put_u16(buf, off + 20, static_cast<uint16_t>(min_i32(65535, static_cast<int32_t>(p.respawn_ticks))));
    put_u16(buf, off + 22, static_cast<uint16_t>(min_i32(65535, static_cast<int32_t>(p.invuln_ticks))));
    put_u16(buf, off + 24, static_cast<uint16_t>(min_i32(65535, static_cast<int32_t>(p.attack_ticks))));
    put_u16(buf, off + 26, static_cast<uint16_t>(min_i32(65535, static_cast<int32_t>(p.fire_cooldown))));
    put_u32(buf, off + 28, p.attack_id);
    put_u32(buf, off + 32, p.score);
    put_i16(buf, off + 36, static_cast<int16_t>(clamp_i32(p.ping_x / 1000, -32000, 32000)));
    put_i16(buf, off + 38, static_cast<int16_t>(clamp_i32(p.ping_y / 1000, -32000, 32000)));
    put_u16(buf, off + 40, static_cast<uint16_t>(min_i32(65535, static_cast<int32_t>(p.ping_ticks))));
    off += SNAP_PLAYER_SIZE;
  }

  for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++) {
    const EnemyState &e = h->enemies[i];
    if (!e.active)
      continue;
    uint8_t fl = (e.alive ? 1u : 0u) | (e.has_token ? 2u : 0u) |
                 (e.facing >= 0 ? 4u : 0u) |
                 static_cast<uint8_t>((e.phase & 3u) << 3) |
                 static_cast<uint8_t>((e.boss_tier & 3u) << 5);
    put_u8(buf, off + 0, static_cast<uint8_t>(i));
    put_u8(buf, off + 1, e.archetype);
    put_u8(buf, off + 2, e.fsm);
    put_u8(buf, off + 3, fl);
    put_i32(buf, off + 4, e.x);
    put_i32(buf, off + 8, e.y);
    put_u16(buf, off + 12, static_cast<uint16_t>(min_i32(65535, static_cast<int32_t>(e.hp))));
    put_u16(buf, off + 14, static_cast<uint16_t>(min_i32(65535, static_cast<int32_t>(e.max_hp))));
    put_u8(buf, off + 16, static_cast<uint8_t>(min_i32(255, static_cast<int32_t>(e.poise))));
    put_u8(buf, off + 17, static_cast<uint8_t>(min_i32(255, static_cast<int32_t>(e.poise_max))));
    put_u16(buf, off + 18, static_cast<uint16_t>(min_i32(65535, static_cast<int32_t>(e.offscreen_warn_ticks))));
    put_u8(buf, off + 20, static_cast<uint8_t>(min_i32(255, static_cast<int32_t>(e.stagger_ticks))));
    put_u8(buf, off + 21, static_cast<uint8_t>(min_i32(255, static_cast<int32_t>(e.hurt_ticks))));
    off += SNAP_ENEMY_SIZE;
  }

  for (uint32_t i = 0; i < EC2_MAX_PROJECTILES; i++) {
    const ProjectileState &pr = h->projs[i];
    if (!pr.active)
      continue;
    put_u16(buf, off + 0, pr.proj_id);
    put_u8(buf, off + 2, pr.weapon_id);
    put_u8(buf, off + 3, pr.owner_slot);
    put_i16(buf, off + 4, static_cast<int16_t>(clamp_i32(pr.x / 125, -32700, 32700)));
    put_i16(buf, off + 6, static_cast<int16_t>(clamp_i32(pr.y / 125, -32700, 32700)));
    put_i16(buf, off + 8, static_cast<int16_t>(clamp_i32(pr.vx / 125, -32700, 32700)));
    put_i16(buf, off + 10, static_cast<int16_t>(clamp_i32(pr.vy / 125, -32700, 32700)));
    put_u8(buf, off + 12, pr.family);
    put_u8(buf, off + 13, static_cast<uint8_t>(pr.armed ? 1 : 0));
    off += SNAP_PROJ_SIZE;
  }
  return off;
}

inline int32_t apply_input_packet(EC2_Handle *h, uint32_t sender_slot,
                                  const uint8_t *bytes, uint32_t size) {
  if (h->role != EC2_ROLE_HOST)
    return EC2_ERR_AUTHORITY;
  if (size != EC2_INPUT_PACKET_SIZE)
    return EC2_ERR_MESSAGE;
  uint8_t slot = get_u8(bytes, 5);
  if (slot < 2 || slot > EC2_MAX_PLAYERS || slot != sender_slot)
    return EC2_ERR_AUTHORITY;
  uint16_t weapon_id = get_u16(bytes, 6);
  uint32_t seq = get_u32(bytes, 8);
  int32_t axis = get_i32(bytes, 12);
  int32_t aim_y = get_i32(bytes, 16);
  uint32_t flags = get_u32(bytes, 20);
  uint32_t reserved = get_u32(bytes, 28);
  if (weapon_id >= EC2_MAX_WEAPONS || axis < -1000 || axis > 1000 ||
      aim_y < -1000 || aim_y > 1000 || (flags & ~EC2_INPUT_ALL_MASK) != 0 ||
      reserved != 0)
    return EC2_ERR_MESSAGE;

  PlayerState &ps = h->players[slot - 1];
  if (!seq_newer(seq, ps.last_remote_seq, ps.has_remote_seq != 0))
    return EC2_ERR_STALE;
  if (ps.p_count >= INPUT_QUEUE)
    return EC2_ERR_CAPACITY;

  ps.has_remote_seq = 1;
  ps.last_remote_seq = seq;
  if (!ps.p.active) {
    init_player(ps, slot, 1, (slot - 1) % 4, h->checkpoint_x, h->checkpoint_y);
    ps.has_remote_seq = 1;
    ps.last_remote_seq = seq;
    push_event(h, EC2_EVENT_JOIN, slot, static_cast<int32_t>(ps.p.hero_class), 0);
  }
  InputState &dst = ps.pending[ps.p_tail];
  dst.axis = axis;
  dst.aim_y = aim_y;
  dst.flags = flags;
  dst.weapon_id = weapon_id;
  ps.p_tail = (ps.p_tail + 1) % INPUT_QUEUE;
  ps.p_count++;
  return EC2_OK;
}

inline int32_t apply_snapshot_packet(EC2_Handle *h, uint32_t sender_slot,
                                     const uint8_t *bytes, uint32_t size) {
  if (h->role != EC2_ROLE_REPLICA || sender_slot != 1)
    return EC2_ERR_AUTHORITY;
  if (size < SNAP_HEADER_SIZE + EC2_MAX_PLAYERS * SNAP_PLAYER_SIZE ||
      size > EC2_MAX_MESSAGE)
    return EC2_ERR_MESSAGE;

  uint8_t stage_idx = get_u8(bytes, 5);
  uint8_t gstate = get_u8(bytes, 6);
  uint8_t pcount = get_u8(bytes, 7);
  uint32_t seq = get_u32(bytes, 8);
  uint32_t tick = get_u32(bytes, 12);
  int32_t cp_x = get_i32(bytes, 16);
  uint16_t wave_ticks = get_u16(bytes, 20);
  uint8_t ecount = get_u8(bytes, 22);
  uint8_t prcount = get_u8(bytes, 23);
  uint16_t tokens = get_u16(bytes, 24);
  uint8_t cp_reached = get_u8(bytes, 26);
  uint8_t portal_open = get_u8(bytes, 27);

  if (stage_idx >= EC2_NUM_STAGES || gstate > EC2_STATE_VICTORY ||
      pcount != EC2_MAX_PLAYERS || ecount > EC2_MAX_ENEMIES ||
      prcount > EC2_MAX_PROJECTILES || tokens > EC2_MAX_ATTACK_TOKENS ||
      cp_reached > 1 || portal_open > 1 || cp_x < 0 || cp_x > EC2_WORLD_WIDTH)
    return EC2_ERR_MESSAGE;

  uint32_t expected = SNAP_HEADER_SIZE + pcount * SNAP_PLAYER_SIZE +
                      ecount * SNAP_ENEMY_SIZE + prcount * SNAP_PROJ_SIZE;
  if (size != expected)
    return EC2_ERR_MESSAGE;
  if (!seq_newer(seq, h->last_snapshot_seq, h->has_snapshot_seq != 0))
    return EC2_ERR_STALE;

  // Validate ALL player, enemy, and projectile records before mutating state.
  uint32_t off = SNAP_HEADER_SIZE;
  for (uint32_t i = 0; i < EC2_MAX_PLAYERS; i++) {
    uint8_t slot = get_u8(bytes, off + 0);
    uint8_t fl = get_u8(bytes, off + 1);
    uint8_t hero = get_u8(bytes, off + 2);
    uint8_t anim = get_u8(bytes, off + 3);
    int32_t x = get_i32(bytes, off + 4);
    int32_t y = get_i32(bytes, off + 8);
    int8_t facing = get_i8(bytes, off + 16);
    uint8_t wid = get_u8(bytes, off + 17);
    uint8_t hp = get_u8(bytes, off + 18);
    uint8_t mhp = get_u8(bytes, off + 19);
    if (slot != i + 1 || (fl & ~7u) != 0 || hero > 3 || anim > EC2_ANIM_CAST ||
        x < -64000 || x > EC2_WORLD_WIDTH + 64000 || y < -200000 ||
        y > EC2_WORLD_HEIGHT + 200000 || (facing != 1 && facing != -1) ||
        wid >= EC2_MAX_WEAPONS || mhp == 0 || hp > mhp)
      return EC2_ERR_MESSAGE;
    off += SNAP_PLAYER_SIZE;
  }
  for (uint32_t i = 0; i < ecount; i++) {
    uint8_t ei = get_u8(bytes, off + 0);
    uint8_t arch = get_u8(bytes, off + 1);
    uint8_t fsm = get_u8(bytes, off + 2);
    uint8_t fl = get_u8(bytes, off + 3);
    uint16_t hp = get_u16(bytes, off + 12);
    uint16_t mhp = get_u16(bytes, off + 14);
    if (ei >= EC2_MAX_ENEMIES || arch > EC2_ENEMY_BOSS || fsm > EC2_FSM_DEAD ||
        (fl & ~0x7Fu) != 0 || mhp == 0 || hp > mhp)
      return EC2_ERR_MESSAGE;
    off += SNAP_ENEMY_SIZE;
  }
  for (uint32_t i = 0; i < prcount; i++) {
    uint8_t wid = get_u8(bytes, off + 2);
    uint8_t owner = get_u8(bytes, off + 3);
    uint8_t fam = get_u8(bytes, off + 12);
    uint8_t state = get_u8(bytes, off + 13);
    if ((wid >= EC2_MAX_WEAPONS && wid != ENEMY_WEAPON_ID) ||
        owner > EC2_MAX_PLAYERS || (fam > 26 && fam != 255) || state > 1)
      return EC2_ERR_MESSAGE;
    off += SNAP_PROJ_SIZE;
  }

  // Atomic commit.
  uint32_t old_stage = h->stage_index;
  h->has_snapshot_seq = 1;
  h->last_snapshot_seq = seq;
  h->snapshot_seq = seq;
  h->tick = tick;
  h->stage_index = stage_idx;
  h->game_state = gstate;
  h->checkpoint_x = cp_x;
  h->checkpoint_y = STAGES[stage_idx].checkpoint_y + STAGES[stage_idx].checkpoint_h;
  h->checkpoint_reached = cp_reached;
  h->portal_open = portal_open;
  h->wave_respawn_ticks = wave_ticks;
  h->attack_tokens_used = tokens;
  if (old_stage != stage_idx)
    push_event(h, EC2_EVENT_STAGE_CHANGE, 0, static_cast<int32_t>(stage_idx),
               static_cast<int32_t>(gstate));

  off = SNAP_HEADER_SIZE;
  for (uint32_t i = 0; i < EC2_MAX_PLAYERS; i++) {
    EC2_Player &p = h->players[i].p;
    uint32_t prev_active = p.active;
    uint8_t fl = get_u8(bytes, off + 1);
    p.slot = get_u8(bytes, off + 0);
    p.active = (fl & 1u) ? 1u : 0u;
    p.alive = (fl & 2u) ? 1u : 0u;
    p.grounded = (fl & 4u) ? 1u : 0u;
    p.hero_class = get_u8(bytes, off + 2);
    p.animation = get_u8(bytes, off + 3);
    p.x = get_i32(bytes, off + 4);
    p.y = get_i32(bytes, off + 8);
    p.vx = get_i16(bytes, off + 12);
    p.vy = get_i16(bytes, off + 14);
    p.facing = get_i8(bytes, off + 16);
    p.weapon_id = get_u8(bytes, off + 17);
    p.hp = get_u8(bytes, off + 18);
    p.max_hp = get_u8(bytes, off + 19);
    p.respawn_ticks = get_u16(bytes, off + 20);
    p.invuln_ticks = get_u16(bytes, off + 22);
    p.attack_ticks = get_u16(bytes, off + 24);
    p.fire_cooldown = get_u16(bytes, off + 26);
    p.attack_id = get_u32(bytes, off + 28);
    p.score = get_u32(bytes, off + 32);
    p.ping_x = static_cast<int32_t>(get_i16(bytes, off + 36)) * 1000;
    p.ping_y = static_cast<int32_t>(get_i16(bytes, off + 38)) * 1000;
    p.ping_ticks = get_u16(bytes, off + 40);
    if (!prev_active && p.active)
      push_event(h, EC2_EVENT_JOIN, p.slot, static_cast<int32_t>(p.hero_class), 0);
    else if (prev_active && !p.active)
      push_event(h, EC2_EVENT_LEAVE, p.slot, 0, 0);
    off += SNAP_PLAYER_SIZE;
  }

  for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++)
    zero_mem(&h->enemies[i], sizeof(h->enemies[i]));
  for (uint32_t i = 0; i < ecount; i++) {
    uint8_t ei = get_u8(bytes, off + 0);
    EnemyState &e = h->enemies[ei];
    uint8_t fl = get_u8(bytes, off + 3);
    e.active = 1;
    e.archetype = get_u8(bytes, off + 1);
    e.fsm = get_u8(bytes, off + 2);
    e.alive = (fl & 1u) ? 1u : 0u;
    e.has_token = (fl & 2u) ? 1u : 0u;
    e.facing = (fl & 4u) ? 1 : -1;
    e.phase = static_cast<uint8_t>((fl >> 3) & 3u);
    e.boss_tier = static_cast<uint8_t>((fl >> 5) & 3u);
    e.x = get_i32(bytes, off + 4);
    e.y = get_i32(bytes, off + 8);
    e.hp = get_u16(bytes, off + 12);
    e.max_hp = get_u16(bytes, off + 14);
    e.poise = get_u8(bytes, off + 16);
    e.poise_max = get_u8(bytes, off + 17);
    e.offscreen_warn_ticks = get_u16(bytes, off + 18);
    e.stagger_ticks = get_u8(bytes, off + 20);
    e.hurt_ticks = get_u8(bytes, off + 21);
    enemy_dims(e.archetype, e.boss_tier, e.width, e.height, e.max_hp,
               e.poise_max);
    // Restore exact snapshot values over archetype defaults.
    e.max_hp = get_u16(bytes, off + 14);
    e.poise_max = get_u8(bytes, off + 17);
    off += SNAP_ENEMY_SIZE;
  }

  for (uint32_t i = 0; i < EC2_MAX_PROJECTILES; i++)
    zero_mem(&h->projs[i], sizeof(h->projs[i]));
  for (uint32_t i = 0; i < prcount; i++) {
    ProjectileState &pr = h->projs[i];
    pr.active = 1;
    pr.proj_id = get_u16(bytes, off + 0);
    pr.weapon_id = get_u8(bytes, off + 2);
    pr.owner_slot = get_u8(bytes, off + 3);
    pr.x = static_cast<int32_t>(get_i16(bytes, off + 4)) * 125;
    pr.y = static_cast<int32_t>(get_i16(bytes, off + 6)) * 125;
    pr.vx = static_cast<int32_t>(get_i16(bytes, off + 8)) * 125;
    pr.vy = static_cast<int32_t>(get_i16(bytes, off + 10)) * 125;
    pr.family = get_u8(bytes, off + 12);
    pr.armed = get_u8(bytes, off + 13);
    pr.radius = pr.weapon_id < EC2_MAX_WEAPONS ? WEAPONS[pr.weapon_id].radius_mp
                                               : 12000;
    off += SNAP_PROJ_SIZE;
  }
  return EC2_OK;
}

} // namespace

extern "C" {

EC2_API uint32_t ec_v2_abi_version(void) { return EC2_ABI_V2; }
EC2_API uint32_t ec_v2_protocol_version(void) { return EC2_PROTOCOL_VERSION; }

EC2_API EC2_Handle *ec_v2_create(uint32_t abi, uint32_t role,
                                 uint32_t local_slot) {
  if (abi != EC2_ABI_V2)
    return nullptr;
  if (role == EC2_ROLE_HOST && local_slot != 1)
    return nullptr;
  if (role == EC2_ROLE_REPLICA && (local_slot < 2 || local_slot > EC2_MAX_PLAYERS))
    return nullptr;
  if (role != EC2_ROLE_HOST && role != EC2_ROLE_REPLICA)
    return nullptr;
  for (uint32_t i = 0; i < MAX_HANDLES; i++) {
    if (!handle_pool[i].in_use) {
      reset_handle_state(&handle_pool[i], role, local_slot);
      return &handle_pool[i];
    }
  }
  return nullptr;
}

EC2_API void ec_v2_destroy(EC2_Handle *handle) {
  if (!valid_handle(handle))
    return;
  zero_mem(handle, sizeof(*handle));
}

EC2_API int32_t ec_v2_reset(EC2_Handle *handle, uint32_t role,
                            uint32_t local_slot) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  if (role == EC2_ROLE_HOST && local_slot != 1)
    return EC2_ERR_ARGUMENT;
  if (role == EC2_ROLE_REPLICA && (local_slot < 2 || local_slot > EC2_MAX_PLAYERS))
    return EC2_ERR_ARGUMENT;
  if (role != EC2_ROLE_HOST && role != EC2_ROLE_REPLICA)
    return EC2_ERR_ARGUMENT;
  reset_handle_state(handle, role, local_slot);
  return EC2_OK;
}

EC2_API int32_t ec_v2_select_stage(EC2_Handle *handle, uint32_t stage_index) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  if (handle->role != EC2_ROLE_HOST)
    return EC2_ERR_AUTHORITY;
  if (stage_index >= EC2_NUM_STAGES)
    return EC2_ERR_ARGUMENT;
  load_stage_state(handle, stage_index, true);
  push_event(handle, EC2_EVENT_STAGE_CHANGE, 0,
             static_cast<int32_t>(stage_index),
             static_cast<int32_t>(EC2_STATE_PLAYING));
  return EC2_OK;
}

EC2_API int32_t ec_v2_restart_stage(EC2_Handle *handle) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  if (handle->role != EC2_ROLE_HOST)
    return EC2_ERR_AUTHORITY;
  load_stage_state(handle, handle->stage_index, true);
  push_event(handle, EC2_EVENT_STAGE_CHANGE, 0,
             static_cast<int32_t>(handle->stage_index),
             static_cast<int32_t>(EC2_STATE_PLAYING));
  return EC2_OK;
}

EC2_API int32_t ec_v2_set_player_active(EC2_Handle *handle, uint32_t slot,
                                        uint32_t active, int32_t hero_class) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  if (handle->role != EC2_ROLE_HOST)
    return EC2_ERR_AUTHORITY;
  if (slot < 1 || slot > EC2_MAX_PLAYERS || active > 1 ||
      (hero_class < -1 || hero_class > 3))
    return EC2_ERR_ARGUMENT;
  PlayerState &ps = handle->players[slot - 1];
  uint32_t was_active = ps.p.active;
  uint32_t hero = hero_class >= 0 ? static_cast<uint32_t>(hero_class)
                                  : ps.p.hero_class;
  if (active) {
    if (!was_active) {
      init_player(ps, slot, 1, hero, handle->checkpoint_x, handle->checkpoint_y);
      push_event(handle, EC2_EVENT_JOIN, slot, static_cast<int32_t>(hero), 0);
    } else if (hero_class >= 0) {
      ps.p.hero_class = hero;
    }
  } else if (was_active) {
    ps.p.active = 0;
    ps.p.alive = 0;
    ps.p_head = ps.p_tail = ps.p_count = 0;
    ps.has_remote_seq = 0;
    push_event(handle, EC2_EVENT_LEAVE, slot, 0, 0);
  }
  return EC2_OK;
}

EC2_API int32_t ec_v2_set_input(EC2_Handle *handle, uint32_t slot,
                                int32_t axis_milli, int32_t aim_y_milli,
                                uint32_t flags, uint32_t weapon_id) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  if (slot < 1 || slot > EC2_MAX_PLAYERS)
    return EC2_ERR_ARGUMENT;
  if (axis_milli < -1000 || axis_milli > 1000 || aim_y_milli < -1000 ||
      aim_y_milli > 1000 || (flags & ~EC2_INPUT_ALL_MASK) != 0 ||
      weapon_id >= EC2_MAX_WEAPONS)
    return EC2_ERR_ARGUMENT;
  if (handle->role == EC2_ROLE_REPLICA && slot != handle->local_slot)
    return EC2_ERR_AUTHORITY;

  PlayerState &ps = handle->players[slot - 1];
  ps.local_input.axis = axis_milli;
  ps.local_input.aim_y = aim_y_milli;
  ps.local_input.flags = flags;
  ps.local_input.weapon_id = weapon_id;
  ps.has_local_input = 1;
  return EC2_OK;
}

EC2_API int32_t ec_v2_tick(EC2_Handle *handle) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;

  if (handle->role == EC2_ROLE_REPLICA) {
    handle->tick++;
    const PlayerState &local = handle->players[handle->local_slot - 1];
    handle->input_seq++;
    uint8_t pkt[EC2_INPUT_PACKET_SIZE];
    encode_input_packet(handle, handle->local_slot, local.local_input,
                        handle->input_seq, pkt);
    push_message(handle, 1, pkt, EC2_INPUT_PACKET_SIZE);
    return EC2_OK;
  }

  handle->tick++;
  if (handle->game_state == EC2_STATE_VICTORY)
    return EC2_OK;

  // Trick #89: shared wave respawn beat revives all defeated players together.
  if (handle->wave_respawn_ticks > 0) {
    handle->wave_respawn_ticks--;
    if (handle->wave_respawn_ticks == 0)
      revive_defeated_players(handle, 1);
  }

  for (uint32_t i = 0; i < EC2_MAX_PLAYERS; i++) {
    PlayerState &ps = handle->players[i];
    if (!ps.p.active)
      continue;
    InputState in = ps.local_input;
    if (ps.p_count > 0) {
      in = ps.pending[ps.p_head];
      ps.p_head = (ps.p_head + 1) % INPUT_QUEUE;
      ps.p_count--;
      // Retain remote player's selected weapon across gaps between packets
      // without re-triggering one-shot input flags.
      ps.local_input.weapon_id = in.weapon_id;
    }
    step_player(handle, i, in);
  }

  for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++)
    step_enemy(handle, i);

  for (uint32_t i = 0; i < EC2_MAX_PROJECTILES; i++)
    step_projectile(handle, i);

  // Emit 20 Hz EC02 snapshot for each active remote slot (2..4).
  if ((handle->tick % EC2_SNAPSHOT_INTERVAL) == 0) {
    handle->snapshot_seq++;
    uint8_t snap[EC2_MAX_MESSAGE];
    uint32_t len = encode_snapshot(handle, handle->snapshot_seq, snap);
    for (uint32_t slot = 2; slot <= EC2_MAX_PLAYERS; slot++) {
      if (handle->players[slot - 1].p.active)
        push_message(handle, slot, snap, len);
    }
  }
  return EC2_OK;
}

EC2_API int32_t ec_v2_receive(EC2_Handle *handle, uint32_t sender_slot,
                              const uint8_t *bytes, uint32_t size) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  if (!bytes || size < 12 || size > EC2_MAX_MESSAGE ||
      bytes[0] != 'E' || bytes[1] != 'C' || bytes[2] != '0' || bytes[3] != '2') {
    handle->rejected_messages++;
    return EC2_ERR_MESSAGE;
  }
  uint8_t type = get_u8(bytes, 4);
  int32_t rc = EC2_ERR_MESSAGE;
  if (type == 1)
    rc = apply_input_packet(handle, sender_slot, bytes, size);
  else if (type == 2)
    rc = apply_snapshot_packet(handle, sender_slot, bytes, size);
  if (rc != EC2_OK)
    handle->rejected_messages++;
  return rc;
}

EC2_API int32_t ec_v2_next_message(EC2_Handle *handle, uint32_t *target_slot,
                                   uint8_t *buffer, uint32_t capacity,
                                   uint32_t *size) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  if (!size)
    return EC2_ERR_ARGUMENT;
  if (handle->out_count == 0) {
    *size = 0;
    if (target_slot)
      *target_slot = 0;
    return EC2_EMPTY;
  }
  const OutMessage &m = handle->out[handle->out_head];
  *size = m.size;
  if (target_slot)
    *target_slot = m.target_slot;
  if (!buffer || capacity < m.size)
    return EC2_ERR_CAPACITY;
  for (uint32_t i = 0; i < m.size; i++)
    buffer[i] = m.bytes[i];
  handle->out_head = (handle->out_head + 1) % OUT_QUEUE;
  handle->out_count--;
  return EC2_OK;
}

EC2_API int32_t ec_v2_next_event(EC2_Handle *handle, EC2_Event *event) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  if (!event)
    return EC2_ERR_ARGUMENT;
  if (handle->ev_count == 0)
    return EC2_EMPTY;
  *event = handle->events[handle->ev_head];
  handle->ev_head = (handle->ev_head + 1) % EVENT_QUEUE;
  handle->ev_count--;
  return EC2_OK;
}

EC2_API int32_t ec_v2_read_player(EC2_Handle *handle, uint32_t slot,
                                  EC2_Player *out) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  if (!out || slot < 1 || slot > EC2_MAX_PLAYERS)
    return EC2_ERR_ARGUMENT;
  *out = handle->players[slot - 1].p;
  return EC2_OK;
}

EC2_API int32_t ec_v2_command(EC2_Handle *handle, int32_t op, int32_t a,
                              int32_t b) {
  if (op == 14)
    return static_cast<int32_t>(EC2_ABI_V2);
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  switch (op) {
  case 0: // reset(role, local_slot)
    return ec_v2_reset(handle, static_cast<uint32_t>(a),
                       static_cast<uint32_t>(b));
  case 1: // select_stage(stage_index)
    return ec_v2_select_stage(handle, static_cast<uint32_t>(a));
  case 2: // tick
    return ec_v2_tick(handle);
  case 3: // set_player_active(slot, active)
    return ec_v2_set_player_active(handle, static_cast<uint32_t>(a),
                                   static_cast<uint32_t>(b), -1);
  case 4: { // begin_receive(sender_slot, size)
    handle->rx_active = 0;
    handle->rx_written = 0;
    if (b < 12 || b > static_cast<int32_t>(EC2_MAX_MESSAGE) || a < 1 ||
        a > static_cast<int32_t>(EC2_MAX_PLAYERS)) {
      handle->rejected_messages++;
      return EC2_ERR_MESSAGE;
    }
    handle->rx_active = 1;
    handle->rx_sender = static_cast<uint32_t>(a);
    handle->rx_expected = static_cast<uint32_t>(b);
    zero_mem(handle->rx_mask, handle->rx_expected);
    return EC2_OK;
  }
  case 5: { // write_receive_byte(index, byte)
    if (!handle->rx_active || a < 0 ||
        static_cast<uint32_t>(a) >= handle->rx_expected || b < 0 || b > 255)
      return EC2_ERR_ARGUMENT;
    uint32_t idx = static_cast<uint32_t>(a);
    if (!handle->rx_mask[idx]) {
      handle->rx_mask[idx] = 1;
      handle->rx_written++;
    }
    handle->rx_buf[idx] = static_cast<uint8_t>(b);
    return EC2_OK;
  }
  case 6: { // finish_receive
    if (!handle->rx_active)
      return EC2_ERR_ARGUMENT;
    uint32_t expected = handle->rx_expected;
    uint32_t written = handle->rx_written;
    uint32_t sender = handle->rx_sender;
    handle->rx_active = 0;
    handle->rx_written = 0;
    handle->rx_expected = 0;
    if (written != expected) {
      handle->rejected_messages++;
      return EC2_ERR_MESSAGE;
    }
    return ec_v2_receive(handle, sender, handle->rx_buf, expected);
  }
  case 7: // peek_outgoing_size
    return handle->out_count ? static_cast<int32_t>(handle->out[handle->out_head].size)
                             : 0;
  case 8: { // read_outgoing_byte(index)
    if (!handle->out_count)
      return EC2_EMPTY;
    const OutMessage &m = handle->out[handle->out_head];
    if (a < 0 || static_cast<uint32_t>(a) >= m.size)
      return EC2_ERR_ARGUMENT;
    return m.bytes[a];
  }
  case 9: // consume_outgoing
    if (!handle->out_count)
      return EC2_EMPTY;
    handle->out_head = (handle->out_head + 1) % OUT_QUEUE;
    handle->out_count--;
    return EC2_OK;
  case 10: // stage_input_target(slot, weapon_id)
    if (a < 1 || a > static_cast<int32_t>(EC2_MAX_PLAYERS) || b < 0 ||
        b >= static_cast<int32_t>(EC2_MAX_WEAPONS))
      return EC2_ERR_ARGUMENT;
    handle->staged_slot = static_cast<uint32_t>(a);
    handle->staged_weapon = static_cast<uint32_t>(b);
    return EC2_OK;
  case 11: { // set_staged_input(axis, packed_aim_flags)
    int32_t aim_y = (b & 0xFFF) - 1000;
    uint32_t flags = static_cast<uint32_t>((b >> 12) & 0xFF);
    return ec_v2_set_input(handle, handle->staged_slot, a, aim_y, flags,
                           handle->staged_weapon);
  }
  case 12: { // peek_event(field: 0 type, 1 slot, 2 value, 3 value2, 4 tick)
    if (!handle->ev_count)
      return 0;
    const EC2_Event &e = handle->events[handle->ev_head];
    switch (a) {
    case 0: return static_cast<int32_t>(e.type);
    case 1: return static_cast<int32_t>(e.slot);
    case 2: return e.value;
    case 3: return e.value2;
    case 4: return static_cast<int32_t>(e.tick);
    default: return EC2_ERR_ARGUMENT;
    }
  }
  case 13: // consume_event
    if (!handle->ev_count)
      return EC2_EMPTY;
    handle->ev_head = (handle->ev_head + 1) % EVENT_QUEUE;
    handle->ev_count--;
    return EC2_OK;
  case 15: // set_hero_class(slot, hero_class)
    if (a < 1 || a > static_cast<int32_t>(EC2_MAX_PLAYERS) || b < 0 || b > 3)
      return EC2_ERR_ARGUMENT;
    handle->players[a - 1].p.hero_class = static_cast<uint32_t>(b);
    return EC2_OK;
  case 16: // peek_outgoing_target_slot
    return handle->out_count
               ? static_cast<int32_t>(handle->out[handle->out_head].target_slot)
               : 0;
  case 17: // restart_stage
    return ec_v2_restart_stage(handle);
  default:
    return EC2_ERR_ARGUMENT;
  }
}

EC2_API int32_t ec_v2_query(EC2_Handle *handle, int32_t kind, int32_t index,
                            int32_t field) {
  if (!valid_handle(handle))
    return EC2_ERR_HANDLE;
  const StageDef &st = STAGES[handle->stage_index];
  switch (kind) {
  case 0: { // world/stage metadata
    switch (field) {
    case 0: return static_cast<int32_t>(handle->tick);
    case 1: return static_cast<int32_t>(handle->stage_index);
    case 2: return static_cast<int32_t>(handle->game_state);
    case 3: return st.checkpoint_x;
    case 4: return st.checkpoint_y + st.checkpoint_h;
    case 5: return static_cast<int32_t>(handle->checkpoint_reached);
    case 6: return st.portal_x;
    case 7: return st.portal_y;
    case 8: return static_cast<int32_t>(handle->portal_open);
    case 9: return static_cast<int32_t>(handle->wave_respawn_ticks);
    case 10: return static_cast<int32_t>(handle->attack_tokens_used);
    case 11: return EC2_WORLD_WIDTH;
    case 12: return EC2_WORLD_HEIGHT;
    case 13: return static_cast<int32_t>(handle->snapshot_seq);
    case 14: return static_cast<int32_t>(handle->rejected_messages);
    case 15: return static_cast<int32_t>(handle->dropped_events);
    case 16: return static_cast<int32_t>(handle->dropped_messages);
    case 17: return st.platform_count;
    case 18: return st.hazard_count;
    case 19: {
      int32_t c = 0;
      for (uint32_t i = 0; i < EC2_MAX_ENEMIES; i++)
        if (handle->enemies[i].active && handle->enemies[i].alive)
          c++;
      return c;
    }
    case 20: {
      int32_t c = 0;
      for (uint32_t i = 0; i < EC2_MAX_PROJECTILES; i++)
        if (handle->projs[i].active)
          c++;
      return c;
    }
    case 21: return static_cast<int32_t>(handle->role);
    case 22: return static_cast<int32_t>(handle->local_slot);
    case 23: return static_cast<int32_t>(EC2_ABI_V2);
    case 24: return static_cast<int32_t>(EC2_PROTOCOL_VERSION);
    case 25: return st.spawn_x;
    case 26: return st.spawn_y;
    case 27: return st.portal_w;
    case 28: return st.portal_h;
    case 29: return st.checkpoint_w;
    case 30: return st.checkpoint_h;
    default: return EC2_ERR_ARGUMENT;
    }
  }
  case 1: { // player (slot 1..4)
    if (index < 1 || index > static_cast<int32_t>(EC2_MAX_PLAYERS))
      return EC2_ERR_ARGUMENT;
    const PlayerState &ps = handle->players[index - 1];
    switch (field) {
    case 0: return static_cast<int32_t>(ps.p.slot);
    case 1: return static_cast<int32_t>(ps.p.active);
    case 2: return static_cast<int32_t>(ps.p.hero_class);
    case 3: return ps.p.x;
    case 4: return ps.p.y;
    case 5: return ps.p.vx;
    case 6: return ps.p.vy;
    case 7: return ps.p.facing;
    case 8: return static_cast<int32_t>(ps.p.hp);
    case 9: return static_cast<int32_t>(ps.p.max_hp);
    case 10: return static_cast<int32_t>(ps.p.alive);
    case 11: return static_cast<int32_t>(ps.p.respawn_ticks);
    case 12: return static_cast<int32_t>(ps.p.invuln_ticks);
    case 13: return static_cast<int32_t>(ps.p.attack_ticks);
    case 14: return static_cast<int32_t>(ps.p.attack_id);
    case 15: return static_cast<int32_t>(ps.p.fire_cooldown);
    case 16: return static_cast<int32_t>(ps.p.weapon_id);
    case 17: return static_cast<int32_t>(ps.p.animation);
    case 18: return static_cast<int32_t>(ps.p.grounded);
    case 19: return static_cast<int32_t>(ps.p.score);
    case 20: return ps.p.ping_x;
    case 21: return ps.p.ping_y;
    case 22: return static_cast<int32_t>(ps.p.ping_ticks);
    case 23: return static_cast<int32_t>(ps.coyote_ticks);
    case 24: return static_cast<int32_t>(ps.jump_buffer_ticks);
    default: return EC2_ERR_ARGUMENT;
    }
  }
  case 2: { // enemy (index 0..23)
    if (index < 0 || index >= static_cast<int32_t>(EC2_MAX_ENEMIES))
      return EC2_ERR_ARGUMENT;
    const EnemyState &e = handle->enemies[index];
    switch (field) {
    case 0: return e.active;
    case 1: return e.archetype;
    case 2: return e.fsm;
    case 3: return e.x;
    case 4: return e.y;
    case 5: return e.vx;
    case 6: return e.vy;
    case 7: return e.facing;
    case 8: return static_cast<int32_t>(e.hp);
    case 9: return static_cast<int32_t>(e.max_hp);
    case 10: return e.alive;
    case 11: return static_cast<int32_t>(e.poise);
    case 12: return static_cast<int32_t>(e.poise_max);
    case 13: return static_cast<int32_t>(e.stagger_ticks);
    case 14: return static_cast<int32_t>(e.offscreen_warn_ticks);
    case 15: return e.has_token;
    case 16: return static_cast<int32_t>(e.hurt_ticks);
    case 17: return e.boss_tier;
    case 18: return e.phase;
    case 19: return e.width;
    case 20: return e.height;
    case 21: return static_cast<int32_t>(e.windup_ticks);
    default: return EC2_ERR_ARGUMENT;
    }
  }
  case 3: { // projectile (index 0..47)
    if (index < 0 || index >= static_cast<int32_t>(EC2_MAX_PROJECTILES))
      return EC2_ERR_ARGUMENT;
    const ProjectileState &pr = handle->projs[index];
    switch (field) {
    case 0: return pr.active;
    case 1: return pr.proj_id;
    case 2: return pr.weapon_id;
    case 3: return pr.owner_slot;
    case 4: return pr.family;
    case 5: return pr.x;
    case 6: return pr.y;
    case 7: return pr.vx;
    case 8: return pr.vy;
    case 9: return pr.radius;
    case 10: return pr.life;
    case 11: return pr.max_life;
    case 12: return pr.bounces_left;
    case 13: return pr.armed;
    case 14: return pr.damage;
    default: return EC2_ERR_ARGUMENT;
    }
  }
  case 4: { // stage platform rect
    if (index < 0 || index >= st.platform_count)
      return EC2_ERR_ARGUMENT;
    const PlatformDef &pl = st.platforms[index];
    switch (field) {
    case 0: return pl.x;
    case 1: return pl.y;
    case 2: return pl.w;
    case 3: return pl.h;
    case 4: return pl.kind;
    default: return EC2_ERR_ARGUMENT;
    }
  }
  case 5: { // stage hazard rect
    if (index < 0 || index >= st.hazard_count)
      return EC2_ERR_ARGUMENT;
    const HazardDef &hz = st.hazards[index];
    switch (field) {
    case 0: return hz.x;
    case 1: return hz.y;
    case 2: return hz.w;
    case 3: return hz.h;
    case 4: return hz.kind;
    case 5: return hz.damage;
    case 6: return hz.period_ticks;
    case 7: return hz.active_ticks;
    case 8: return hz.phase_offset;
    case 9: return hazard_active_at(hz, handle->tick) ? 1 : 0;
    default: return EC2_ERR_ARGUMENT;
    }
  }
  case 6: { // weapon table stats
    if (index < 0 || index >= static_cast<int32_t>(EC2_MAX_WEAPONS))
      return EC2_ERR_ARGUMENT;
    const WeaponSpec &w = WEAPONS[index];
    switch (field) {
    case 0: return w.family;
    case 1: return w.damage;
    case 2: return w.poise_damage;
    case 3: return w.cooldown;
    case 4: return w.speed_mp;
    case 5: return w.gravity_mp;
    case 6: return w.life;
    case 7: return w.radius_mp;
    case 8: return w.bounces;
    case 9: return w.pierce;
    case 10: return w.homing;
    case 11: return w.chain;
    case 12: return w.aoe_mp;
    case 13: return w.return_mode;
    case 14: return w.split_count;
    default: return EC2_ERR_ARGUMENT;
    }
  }
  default:
    return EC2_ERR_ARGUMENT;
  }
}

} // extern "C"
