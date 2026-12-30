#ifndef EMBER_CORE_V2_H
#define EMBER_CORE_V2_H
#include <stddef.h>
#include <stdint.h>

#if defined(EC2_STATIC)
#define EC2_API
#elif defined(_WIN32)
#if defined(EMBER_V2_BUILD)
#define EC2_API __declspec(dllexport)
#else
#define EC2_API __declspec(dllimport)
#endif
#else
#define EC2_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

#define EC2_ABI_V2 UINT32_C(0x00020000)
#define EC2_PROTOCOL_VERSION UINT32_C(2)
#define EC2_TICK_HZ UINT32_C(60)
#define EC2_MAX_PLAYERS UINT32_C(4)
#define EC2_MAX_ENEMIES UINT32_C(24)
#define EC2_MAX_PROJECTILES UINT32_C(48)
#define EC2_MAX_WEAPONS UINT32_C(60)
#define EC2_NUM_STAGES UINT32_C(4)
#define EC2_MAX_PLATFORMS UINT32_C(16)
#define EC2_MAX_HAZARDS UINT32_C(8)
#define EC2_MAX_ATTACK_TOKENS UINT32_C(2)
#define EC2_MAX_MESSAGE UINT32_C(1400)
#define EC2_INPUT_PACKET_SIZE UINT32_C(32)
#define EC2_WORLD_WIDTH INT32_C(3200000)
#define EC2_WORLD_HEIGHT INT32_C(720000)

#define EC2_COYOTE_TICKS UINT32_C(5)
#define EC2_JUMP_BUFFER_TICKS UINT32_C(6)
#define EC2_OFFSCREEN_WARN_TICKS UINT32_C(30)
#define EC2_WAVE_RESPAWN_TICKS UINT32_C(480)
#define EC2_SNAPSHOT_INTERVAL UINT32_C(3)

#define EC2_ROLE_HOST UINT32_C(1)
#define EC2_ROLE_REPLICA UINT32_C(2)

#define EC2_STATE_PLAYING UINT32_C(0)
#define EC2_STATE_STAGE_CLEAR UINT32_C(1)
#define EC2_STATE_VICTORY UINT32_C(2)

#define EC2_INPUT_JUMP UINT32_C(1u << 0)
#define EC2_INPUT_MELEE UINT32_C(1u << 1)
#define EC2_INPUT_FIRE UINT32_C(1u << 2)
#define EC2_INPUT_PREV_WEAPON UINT32_C(1u << 3)
#define EC2_INPUT_NEXT_WEAPON UINT32_C(1u << 4)
#define EC2_INPUT_PING UINT32_C(1u << 5)
#define EC2_INPUT_ALL_MASK UINT32_C(0x3F)

#define EC2_ANIM_IDLE UINT32_C(0)
#define EC2_ANIM_RUN UINT32_C(1)
#define EC2_ANIM_JUMP UINT32_C(2)
#define EC2_ANIM_ATTACK UINT32_C(3)
#define EC2_ANIM_WALK UINT32_C(4)
#define EC2_ANIM_HURT UINT32_C(5)
#define EC2_ANIM_DEAD UINT32_C(6)
#define EC2_ANIM_CAST UINT32_C(7)

#define EC2_ENEMY_WALKER UINT32_C(0)
#define EC2_ENEMY_DRONE UINT32_C(1)
#define EC2_ENEMY_FIRE_BRUTE UINT32_C(2)
#define EC2_ENEMY_NECROMANCER UINT32_C(3)
#define EC2_ENEMY_BOSS UINT32_C(4)

#define EC2_FSM_IDLE UINT32_C(0)
#define EC2_FSM_PATROL UINT32_C(1)
#define EC2_FSM_CHASE UINT32_C(2)
#define EC2_FSM_WINDUP UINT32_C(3)
#define EC2_FSM_ATTACK UINT32_C(4)
#define EC2_FSM_STAGGER UINT32_C(5)
#define EC2_FSM_HURT UINT32_C(6)
#define EC2_FSM_DEAD UINT32_C(7)

#define EC2_PLAT_SOLID UINT32_C(0)
#define EC2_PLAT_ONE_WAY UINT32_C(1)

#define EC2_HAZ_SPIKES UINT32_C(0)
#define EC2_HAZ_ACID UINT32_C(1)
#define EC2_HAZ_TIMED_SPIKES UINT32_C(2)
#define EC2_HAZ_FLAME_VENT UINT32_C(3)

#define EC2_EVENT_JOIN UINT32_C(1)
#define EC2_EVENT_LEAVE UINT32_C(2)
#define EC2_EVENT_ATTACK UINT32_C(3)
#define EC2_EVENT_FIRE UINT32_C(4)
#define EC2_EVENT_DAMAGE UINT32_C(5)
#define EC2_EVENT_ANIMATION UINT32_C(6)
#define EC2_EVENT_ENEMY_KILL UINT32_C(7)
#define EC2_EVENT_STAGGER UINT32_C(8)
#define EC2_EVENT_PLAYER_DEAD UINT32_C(9)
#define EC2_EVENT_WAVE_RESPAWN UINT32_C(10)
#define EC2_EVENT_CHECKPOINT UINT32_C(11)
#define EC2_EVENT_STAGE_CHANGE UINT32_C(12)
#define EC2_EVENT_PING UINT32_C(13)
#define EC2_EVENT_IMPACT UINT32_C(14)
#define EC2_EVENT_PLAYER_HURT UINT32_C(15)

#define EC2_OK INT32_C(0)
#define EC2_EMPTY INT32_C(1)
#define EC2_ERR_HANDLE (-INT32_C(1))
#define EC2_ERR_ARGUMENT (-INT32_C(2))
#define EC2_ERR_AUTHORITY (-INT32_C(3))
#define EC2_ERR_MESSAGE (-INT32_C(4))
#define EC2_ERR_STALE (-INT32_C(5))
#define EC2_ERR_CAPACITY (-INT32_C(6))

typedef struct EC2_Handle EC2_Handle;

/* Native C ABI views only; never transmit raw structs on the wire.
   Units: signed milli-reference-pixels (1/1000 px), origin top-left, +x right,
   +y down. Velocities are milli-pixels per 60 Hz fixed tick. */
typedef struct EC2_Event {
  uint32_t tick, type, slot;
  int32_t value, value2;
} EC2_Event;

typedef struct EC2_Player {
  uint32_t slot, active, hero_class;
  int32_t x, y, vx, vy, facing;
  uint32_t hp, max_hp, alive, respawn_ticks, invuln_ticks;
  uint32_t attack_ticks, attack_id, fire_cooldown, weapon_id;
  uint32_t animation, grounded, score;
  int32_t ping_x, ping_y;
  uint32_t ping_ticks;
} EC2_Player;

EC2_API uint32_t ec_v2_abi_version(void);
EC2_API uint32_t ec_v2_protocol_version(void);
EC2_API EC2_Handle *ec_v2_create(uint32_t abi, uint32_t role,
                                 uint32_t local_slot);
EC2_API void ec_v2_destroy(EC2_Handle *handle);
EC2_API int32_t ec_v2_reset(EC2_Handle *handle, uint32_t role,
                            uint32_t local_slot);
EC2_API int32_t ec_v2_select_stage(EC2_Handle *handle, uint32_t stage_index);
EC2_API int32_t ec_v2_restart_stage(EC2_Handle *handle);
EC2_API int32_t ec_v2_set_player_active(EC2_Handle *handle, uint32_t slot,
                                        uint32_t active, int32_t hero_class);
EC2_API int32_t ec_v2_set_input(EC2_Handle *handle, uint32_t slot,
                                int32_t axis_milli, int32_t aim_y_milli,
                                uint32_t flags, uint32_t weapon_id);
EC2_API int32_t ec_v2_tick(EC2_Handle *handle);
/* sender_slot is authenticated by the transport adapter, never trusted from
   packet payload. */
EC2_API int32_t ec_v2_receive(EC2_Handle *handle, uint32_t sender_slot,
                              const uint8_t *bytes, uint32_t size);
EC2_API int32_t ec_v2_next_message(EC2_Handle *handle, uint32_t *target_slot,
                                   uint8_t *buffer, uint32_t capacity,
                                   uint32_t *size);
EC2_API int32_t ec_v2_next_event(EC2_Handle *handle, EC2_Event *event);
EC2_API int32_t ec_v2_read_player(EC2_Handle *handle, uint32_t slot,
                                  EC2_Player *out);
/* Numeric GDExtension + Wasm bridges (int32-safe, zero BigInt/i64 interop). */
EC2_API int32_t ec_v2_command(EC2_Handle *handle, int32_t op, int32_t a,
                              int32_t b);
EC2_API int32_t ec_v2_query(EC2_Handle *handle, int32_t kind, int32_t index,
                            int32_t field);

#ifdef __cplusplus
}
#endif
#endif
