class_name PortableCoreV2Adapter
extends RefCounted

signal outgoing_message(target_slot: int, bytes: PackedByteArray)
signal core_event(type: int, slot: int, value: int, value2: int, tick: int)

const ABI_V2 := 0x00020000
const MAX_PLAYERS := 4
const MAX_ENEMIES := 24
const MAX_PROJECTILES := 48
const MAX_WEAPONS := 60
const NUM_STAGES := 4

var native: Object
var web: JavaScriptObject
var web_handle := 0
var valid := false
var local_slot := 1

func _init():
	if OS.has_feature("web"):
		web = JavaScriptBridge.get_interface("EmberCoreV2Web")
		if web != null:
			web_handle = int(web.create())
		valid = web_handle != 0
	else:
		if not ClassDB.class_exists("EmberCoreV2Native"):
			GDExtensionManager.load_extension("res://build/native/ember_v2.gdextension")
		if ClassDB.class_exists("EmberCoreV2Native"):
			native = ClassDB.instantiate("EmberCoreV2Native")
		valid = native != null
	if valid:
		valid = command(14, 0, 0) == ABI_V2

func command(operation: int, a: int = 0, b: int = 0) -> int:
	if web != null:
		return int(web.command(web_handle, operation, a, b))
	if native != null:
		return int(native.command(operation, a, b))
	return -1

func query(kind: int, index: int = 0, field: int = 0) -> int:
	if web != null:
		return int(web.query(web_handle, kind, index, field))
	if native != null:
		return int(native.query(kind, index, field))
	return -1

func configure(role: int, p_local_slot: int = 1, stage_index: int = 0) -> int:
	local_slot = p_local_slot
	var rc := command(0, role, p_local_slot)
	if rc == 0 and role == 1 and stage_index != 0:
		rc = command(1, stage_index, 0)
	drain_events()
	return rc

func select_stage(stage_index: int) -> int:
	var rc := command(1, stage_index, 0)
	drain_events()
	return rc

func restart_stage() -> int:
	var rc := command(17, 0, 0)
	drain_events()
	return rc

func set_player_active(slot: int, active: bool, hero_class: int = -1) -> int:
	var rc := command(3, slot, int(active))
	if rc == 0 and hero_class >= 0:
		rc = command(15, slot, hero_class)
	drain_events()
	return rc

func set_input(slot: int, axis: float, aim_y: float, flags: int, weapon_id: int) -> int:
	var wide := clampi(weapon_id, 0, MAX_WEAPONS - 1)
	if command(10, slot, wide) != 0:
		return -2
	var axis_m := roundi(clampf(axis, -1.0, 1.0) * 1000.0)
	var aim_m := roundi(clampf(aim_y, -1.0, 1.0) * 1000.0)
	var packed := ((aim_m + 1000) & 0xFFF) | ((flags & 0xFF) << 12)
	return command(11, axis_m, packed)

func set_local_input(axis: float, aim_y: float, flags: int, weapon_id: int) -> int:
	return set_input(local_slot, axis, aim_y, flags, weapon_id)

func step():
	command(2, 0, 0)
	while true:
		var sz := command(7, 0, 0)
		if sz <= 0:
			break
		var target := command(16, 0, 0)
		var bytes := PackedByteArray()
		bytes.resize(sz)
		for index in sz:
			bytes[index] = command(8, index, 0)
		command(9, 0, 0)
		outgoing_message.emit(target, bytes)
	drain_events()

func receive_message(sender_slot: int, bytes: PackedByteArray) -> int:
	if bytes.size() < 12 or bytes.size() > 1400:
		return -4
	if command(4, sender_slot, bytes.size()) != 0:
		return -4
	for index in bytes.size():
		command(5, index, bytes[index])
	var rc := command(6, 0, 0)
	drain_events()
	return rc

func drain_events():
	while command(12, 0, 0) > 0:
		var ev_type := command(12, 0, 0)
		var ev_slot := command(12, 1, 0)
		var ev_val := command(12, 2, 0)
		var ev_val2 := command(12, 3, 0)
		var ev_tick := command(12, 4, 0)
		command(13, 0, 0)
		core_event.emit(ev_type, ev_slot, ev_val, ev_val2, ev_tick)

func stage_info() -> Dictionary:
	var platforms: Array = []
	var pcount := query(0, 0, 17)
	for i in maxi(0, pcount):
		platforms.append({
			"x": query(4, i, 0) / 1000.0,
			"y": query(4, i, 1) / 1000.0,
			"w": query(4, i, 2) / 1000.0,
			"h": query(4, i, 3) / 1000.0,
			"kind": query(4, i, 4),
		})
	var hazards: Array = []
	var hcount := query(0, 0, 18)
	for i in maxi(0, hcount):
		hazards.append({
			"x": query(5, i, 0) / 1000.0,
			"y": query(5, i, 1) / 1000.0,
			"w": query(5, i, 2) / 1000.0,
			"h": query(5, i, 3) / 1000.0,
			"kind": query(5, i, 4),
			"damage": query(5, i, 5),
			"period_ticks": query(5, i, 6),
			"active_ticks": query(5, i, 7),
			"phase_offset": query(5, i, 8),
			"active": query(5, i, 9) != 0,
		})
	return {
		"tick": query(0, 0, 0),
		"stage_index": query(0, 0, 1),
		"game_state": query(0, 0, 2),
		"width": query(0, 0, 11) / 1000.0,
		"height": query(0, 0, 12) / 1000.0,
		"spawn": Vector2(query(0, 0, 25) / 1000.0, query(0, 0, 26) / 1000.0),
		"checkpoint": Rect2(
			query(0, 0, 3) / 1000.0 - query(0, 0, 29) / 2000.0,
			query(0, 0, 4) / 1000.0 - query(0, 0, 30) / 1000.0,
			query(0, 0, 29) / 1000.0,
			query(0, 0, 30) / 1000.0
		),
		"checkpoint_reached": query(0, 0, 5) != 0,
		"portal": Rect2(
			query(0, 0, 6) / 1000.0 - query(0, 0, 27) / 2000.0,
			query(0, 0, 7) / 1000.0,
			query(0, 0, 27) / 1000.0,
			query(0, 0, 28) / 1000.0
		),
		"portal_open": query(0, 0, 8) != 0,
		"wave_respawn_ticks": query(0, 0, 9),
		"attack_tokens_used": query(0, 0, 10),
		"snapshot_seq": query(0, 0, 13),
		"rejected_messages": query(0, 0, 14),
		"platforms": platforms,
		"hazards": hazards,
	}

func players_state() -> Array:
	var result: Array = []
	for slot in range(1, MAX_PLAYERS + 1):
		if query(1, slot, 1) == 0:
			continue
		result.append({
			"slot": query(1, slot, 0),
			"active": true,
			"hero_class": query(1, slot, 2),
			"x": query(1, slot, 3) / 1000.0,
			"y": query(1, slot, 4) / 1000.0,
			"vx": query(1, slot, 5) / 1000.0,
			"vy": query(1, slot, 6) / 1000.0,
			"facing": query(1, slot, 7),
			"hp": query(1, slot, 8),
			"max_hp": query(1, slot, 9),
			"alive": query(1, slot, 10) != 0,
			"respawn_ticks": query(1, slot, 11),
			"invuln_ticks": query(1, slot, 12),
			"attack_ticks": query(1, slot, 13),
			"attack_id": query(1, slot, 14),
			"fire_cooldown": query(1, slot, 15),
			"weapon_id": query(1, slot, 16),
			"animation": query(1, slot, 17),
			"grounded": query(1, slot, 18) != 0,
			"score": query(1, slot, 19),
			"ping_x": query(1, slot, 20) / 1000.0,
			"ping_y": query(1, slot, 21) / 1000.0,
			"ping_ticks": query(1, slot, 22),
		})
	return result

func enemies_state() -> Array:
	var result: Array = []
	for i in MAX_ENEMIES:
		if query(2, i, 0) == 0:
			continue
		result.append({
			"id": i,
			"archetype": query(2, i, 1),
			"fsm": query(2, i, 2),
			"x": query(2, i, 3) / 1000.0,
			"y": query(2, i, 4) / 1000.0,
			"vx": query(2, i, 5) / 1000.0,
			"vy": query(2, i, 6) / 1000.0,
			"facing": query(2, i, 7),
			"hp": query(2, i, 8),
			"max_hp": query(2, i, 9),
			"alive": query(2, i, 10) != 0,
			"poise": query(2, i, 11),
			"poise_max": query(2, i, 12),
			"stagger_ticks": query(2, i, 13),
			"offscreen_warn_ticks": query(2, i, 14),
			"has_attack_token": query(2, i, 15) != 0,
			"hurt_ticks": query(2, i, 16),
			"boss_tier": query(2, i, 17),
			"boss_phase": query(2, i, 18),
			"w": query(2, i, 19) / 1000.0,
			"h": query(2, i, 20) / 1000.0,
		})
	return result

func projectiles_state() -> Array:
	var result: Array = []
	for i in MAX_PROJECTILES:
		if query(3, i, 0) == 0:
			continue
		result.append({
			"id": query(3, i, 1),
			"weapon_id": query(3, i, 2),
			"owner_slot": query(3, i, 3),
			"family": query(3, i, 4),
			"x": query(3, i, 5) / 1000.0,
			"y": query(3, i, 6) / 1000.0,
			"vx": query(3, i, 7) / 1000.0,
			"vy": query(3, i, 8) / 1000.0,
			"radius": query(3, i, 9) / 1000.0,
			"life": query(3, i, 10),
			"max_life": query(3, i, 11),
			"bounces_left": query(3, i, 12),
			"armed": query(3, i, 13) != 0,
			"damage": query(3, i, 14),
		})
	return result

func close():
	if web != null and web_handle != 0:
		web.destroy(web_handle)
	web_handle = 0
	web = null
	native = null
	valid = false

func _notification(what):
	if what == NOTIFICATION_PREDELETE:
		if web != null and web_handle != 0:
			web.destroy(web_handle)
		web_handle = 0
		web = null
		native = null
		valid = false
