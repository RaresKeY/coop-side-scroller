extends Node2D
## Thin Godot 4.7 presentation & transport adapter for the portable C++ ec_v2_* core.
## Supports up to 4 players, 4 CraftPix stages, 5 enemy archetypes + bosses,
## 60 Projectile Workshop weapons, Direct-on-Device default UI and optional
## Shared-Screen Host (QR banner) / Phone-Controller (world render suppressed) modes.

const PortableCoreV2 := preload("res://adapters/godot/portable_core_v2.gd")
const WorldRendererScript := preload("res://src/world_renderer.gd")
const CharacterView := preload("res://src/character_view.gd")
const EnemyViewScript := preload("res://src/enemy_view.gd")
const WeaponCatalogScript := preload("res://src/weapons/weapon_catalog.gd")
const WeaponVfxScript := preload("res://src/weapons/weapon_vfx_manager.gd")
const GameUIScript := preload("res://src/ui/game_ui.gd")
const NetworkSessionScript := preload("res://src/network_session.gd")
const PlayerChatScript := preload("res://src/player_chat.gd")
const Diagnostics := preload("res://src/diagnostics.gd")

const STAGE_NAMES := ["Verdant Ruins", "Mountain Pass", "Catacomb Depths", "Ember Citadel"]
const BOSS_NAMES := ["Verdant Warden", "Iron Peak Colossus", "Crypt Sovereign", "Ember Archon"]
const FSM_TO_CLIP := [0, 1, 1, 2, 3, 4, 5, 6]

const FLAG_JUMP := 1 << 0
const FLAG_MELEE := 1 << 1
const FLAG_FIRE := 1 << 2
const FLAG_PREV_WEAPON := 1 << 3
const FLAG_NEXT_WEAPON := 1 << 4
const FLAG_PING := 1 << 5

const EV_ENEMY_KILL := 7
const EV_STAGGER := 8
const EV_CHECKPOINT := 11
const EV_STAGE_CHANGE := 12
const EV_PLAYER_HURT := 15

# Simulation + presentation state
var core
var world_root: Node2D
var world_renderer: Node2D
var actors_layer: Node2D
var weapon_vfx: Node2D
var camera: Camera2D
var ui_layer: CanvasLayer
var game_ui: Control
var edge_warnings: Control
var network_session: Node
var chat: Node
var diagnostics

# Compatibility properties read by PlayerChat
var mode := "solo" # "solo" | "host" | "client"
var local_slot := 1
var player_name := "Adventurer"
var local_signal := {}
var sprites: Dictionary = {} # slot (1..4) -> CharacterView
var enemy_views: Dictionary = {} # enemy_id (0..23) -> EnemyView

var _hero_class := 0
var _stage_index := 0
var _equipped_weapon_id := 0
var _prev_cycle_flag := 0
var _pending_ping := false
var _last_stage_info: Dictionary = {}
var _active_warnings: Array = []
var _last_viewport_px := Vector2i.ZERO
var _weapons_list: Array = []
var _low_flash := false
var _shake_enabled := true
var _world_preview_age := 0.0
var _hud_tick := 0
var _native_entries: Dictionary = {} # instance_id -> entry config + JS callbacks
var _active_native_id := 0
var _clipboard_read_cb = null
var _paste_fallback_cb = null


class EdgeWarningsOverlay extends Control:
	var warnings: Array = []
	func _draw() -> void:
		if warnings.is_empty():
			return
		var vp := size
		for w in warnings:
			if not bool(w.get("visible", false)):
				continue
			var side := int(w.get("side", 1))
			var y := clampf(float(w.get("y", vp.y * 0.5)), 64.0, vp.y - 64.0)
			var pulse := 0.45 + 0.55 * float(w.get("pulse", 0.5))
			var col := Color(0.95, 0.56, 0.22, pulse)
			var x := 14.0 if side < 0 else vp.x - 14.0
			var dir := -1.0 if side < 0 else 1.0
			var pts := PackedVector2Array([
				Vector2(x + dir * 8.0, y),
				Vector2(x - dir * 6.0, y - 10.0),
				Vector2(x - dir * 6.0, y + 10.0),
			])
			draw_colored_polygon(pts, col)


func _ready() -> void:
	diagnostics = Diagnostics.new()
	add_child(diagnostics)

	_weapons_list = WeaponCatalogScript.all_weapons()

	# World layer (hidden in Phone Controller mode to save battery).
	world_root = Node2D.new()
	world_root.name = "WorldRoot"
	add_child(world_root)

	world_renderer = WorldRendererScript.new()
	world_renderer.name = "WorldRenderer"
	world_root.add_child(world_renderer)

	actors_layer = Node2D.new()
	actors_layer.name = "Actors"
	actors_layer.z_index = 2
	world_root.add_child(actors_layer)

	weapon_vfx = WeaponVfxScript.new()
	weapon_vfx.name = "WeaponVfx"
	weapon_vfx.z_index = 4
	world_root.add_child(weapon_vfx)

	camera = Camera2D.new()
	camera.name = "GameCamera"
	camera.position = Vector2(480.0, 270.0)
	camera.enabled = true
	world_root.add_child(camera)

	# Network session (4P star WebRTC + /v1/lobby)
	network_session = NetworkSessionScript.new()
	network_session.name = "NetworkSession"
	network_session.diagnostics = diagnostics
	network_session.lobby_state_changed.connect(_on_lobby_state_changed)
	network_session.peer_connected.connect(_on_peer_connected)
	network_session.peer_disconnected.connect(_on_peer_disconnected)
	network_session.gameplay_packet.connect(_on_gameplay_packet)
	network_session.chat_packet.connect(_on_chat_packet)
	add_child(network_session)

	# UI CanvasLayer
	ui_layer = CanvasLayer.new()
	ui_layer.name = "UILayer"
	ui_layer.layer = 10
	add_child(ui_layer)

	edge_warnings = EdgeWarningsOverlay.new()
	edge_warnings.name = "EdgeWarnings"
	edge_warnings.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edge_warnings.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_layer.add_child(edge_warnings)

	game_ui = GameUIScript.new()
	game_ui.name = "GameUI"
	game_ui.solo_requested.connect(_on_solo_requested)
	game_ui.stage_selected.connect(_on_stage_selected)
	game_ui.hero_selected.connect(_on_hero_selected)
	game_ui.weapon_selected.connect(_on_weapon_selected)
	game_ui.settings_changed.connect(_on_settings_changed)
	game_ui.play_mode_changed.connect(_on_play_mode_changed)
	game_ui.lobby_action.connect(_on_lobby_action)
	game_ui.chat_toggle_requested.connect(_on_chat_toggle_requested)
	game_ui.ping_requested.connect(func(): _pending_ping = true)
	ui_layer.add_child(game_ui)
	game_ui.set_weapons(_weapons_list)
	game_ui.bind_browser_entries(bind_browser_entry, paste_into_entry)

	chat = PlayerChatScript.new()
	chat.name = "PlayerChat"
	chat.outgoing.connect(_on_chat_outgoing)
	chat.unread_changed.connect(func(cnt: int):
		if game_ui != null and game_ui.get_hud_overlay() != null:
			game_ui.get_hud_overlay().set_unread_chat(cnt)
	)
	add_child(chat)
	chat.setup(self, ui_layer)
	chat.bind_browser_entry(bind_browser_entry)
	chat.set_collapsed(true)
	_register_web_paste_fallback()

	_apply_settings(game_ui.get_settings())
	_init_core(1, 1, _stage_index)
	_sync_world_visibility()
	_sync_responsive_viewport()
	_push_hud()

	get_viewport().size_changed.connect(_sync_responsive_viewport)

	# Keep solo/title preview richly lit with live CraftPix backdrop & hero.
	_update_visual_scene(0.0)
	if not game_ui.get_prefill_room().is_empty():
		_on_lobby_action("open", {})


func bind_browser_entry(edit: LineEdit, title: String, limit: int = 128, secret: bool = false, on_commit: Callable = Callable()) -> void:
	if not OS.has_feature("web") or edit == null:
		return
	var key_id: int = edit.get_instance_id()
	if _native_entries.has(key_id):
		return
	var entry: Dictionary = {
		"edit": edit,
		"title": title,
		"limit": limit,
		"secret": secret,
		"on_commit": on_commit,
		"mounted": false,
		"on_input_cb": null,
		"on_submit_cb": null,
		"on_blur_cb": null,
	}
	_native_entries[key_id] = entry
	edit.focus_entered.connect(func(): _mount_native_entry(key_id))
	edit.gui_input.connect(func(event: InputEvent):
		var trigger: bool = false
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			trigger = true
		elif event is InputEventScreenTouch and event.pressed:
			trigger = true
		if trigger:
			_mount_native_entry(key_id)
	)
	edit.visibility_changed.connect(func():
		if not is_instance_valid(edit) or not edit.is_visible_in_tree():
			_unmount_native_entry(key_id)
	)
	edit.tree_exiting.connect(func():
		_unmount_native_entry(key_id)
		_native_entries.erase(key_id)
	)


func _mount_native_entry(key_id: int) -> void:
	if not OS.has_feature("web") or not _native_entries.has(key_id):
		return
	var native_iface = JavaScriptBridge.get_interface("EmberNativeInput")
	if native_iface == null:
		return
	var entry: Dictionary = _native_entries[key_id]
	var edit: LineEdit = entry["edit"] as LineEdit
	if not is_instance_valid(edit) or not edit.is_visible_in_tree():
		return
	var rect: Rect2 = edit.get_global_rect()
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if rect.size.x <= 0.0 or rect.size.y <= 0.0 or vp.x <= 0.0 or vp.y <= 0.0:
		return
	var limit: int = int(entry["limit"])
	var on_commit: Callable = entry["on_commit"] as Callable
	if entry["on_input_cb"] == null:
		entry["on_input_cb"] = JavaScriptBridge.create_callback(func(args):
			if args.size() == 0 or not is_instance_valid(edit):
				return
			var val: String = str(args[0]).left(limit)
			if edit.text != val:
				edit.text = val
				edit.text_changed.emit(edit.text)
		)
	if entry["on_submit_cb"] == null:
		entry["on_submit_cb"] = JavaScriptBridge.create_callback(func(args):
			entry["mounted"] = false
			if _active_native_id == key_id:
				_active_native_id = 0
			if not is_instance_valid(edit):
				return
			var val: String = (str(args[0]) if args.size() > 0 else edit.text).left(limit)
			edit.text = val
			edit.text_changed.emit(edit.text)
			if on_commit.is_valid():
				on_commit.call(val)
			else:
				edit.text_submitted.emit(val)
		)
	if entry["on_blur_cb"] == null:
		entry["on_blur_cb"] = JavaScriptBridge.create_callback(func(args):
			entry["mounted"] = false
			if _active_native_id == key_id:
				_active_native_id = 0
			if args.size() > 0 and is_instance_valid(edit):
				var val: String = str(args[0]).left(limit)
				if edit.text != val:
					edit.text = val
					edit.text_changed.emit(edit.text)
		)
	# Unmount any previously active field before mounting the new one.
	if _active_native_id != 0 and _active_native_id != key_id:
		_unmount_native_entry(_active_native_id)
	var ph: String = edit.placeholder_text if not edit.placeholder_text.is_empty() else str(entry["title"])
	entry["mounted"] = true
	_active_native_id = key_id
	native_iface.mount(
		str(key_id),
		rect.position.x, rect.position.y, rect.size.x, rect.size.y,
		vp.x, vp.y,
		edit.text, ph, limit, bool(entry["secret"]),
		entry["on_input_cb"], entry["on_submit_cb"], entry["on_blur_cb"]
	)


func _unmount_native_entry(key_id: int) -> void:
	if not _native_entries.has(key_id):
		return
	var entry: Dictionary = _native_entries[key_id]
	if bool(entry.get("mounted", false)):
		entry["mounted"] = false
		if OS.has_feature("web"):
			var native_iface = JavaScriptBridge.get_interface("EmberNativeInput")
			if native_iface != null:
				native_iface.unmount(str(key_id))
	if _active_native_id == key_id:
		_active_native_id = 0


func _unmount_all_native_entries() -> void:
	for key_id in _native_entries.keys():
		var entry: Dictionary = _native_entries[key_id]
		entry["mounted"] = false
	_active_native_id = 0
	if OS.has_feature("web"):
		var native_iface = JavaScriptBridge.get_interface("EmberNativeInput")
		if native_iface != null:
			native_iface.unmountAll()


func _register_web_paste_fallback() -> void:
	if not OS.has_feature("web"):
		return
	var native_iface = JavaScriptBridge.get_interface("EmberNativeInput")
	if native_iface == null:
		return
	_paste_fallback_cb = JavaScriptBridge.create_callback(func(args):
		if args.size() == 0:
			return
		var target_id: int = _active_native_id
		if target_id == 0:
			var focused := get_viewport().gui_get_focus_owner()
			if focused is LineEdit and _native_entries.has(focused.get_instance_id()):
				target_id = focused.get_instance_id()
		if target_id == 0 or not _native_entries.has(target_id):
			return
		var txt: String = str(args[0]).strip_edges()
		if txt.is_empty():
			return
		var entry: Dictionary = _native_entries[target_id]
		var edit: LineEdit = entry["edit"] as LineEdit
		if is_instance_valid(edit) and edit.is_visible_in_tree():
			var lim: int = int(entry["limit"])
			edit.text = txt.left(lim)
			edit.text_changed.emit(edit.text)
			if bool(entry.get("mounted", false)):
				native_iface.setValue(str(target_id), edit.text)
	)
	native_iface.setPasteFallback(_paste_fallback_cb)


func paste_into_entry(edit: LineEdit, limit: int = 128, on_commit: Callable = Callable()) -> void:
	if edit == null:
		return
	var key_id: int = edit.get_instance_id()
	if not OS.has_feature("web"):
		var desktop_txt: String = DisplayServer.clipboard_get().strip_edges()
		if desktop_txt.is_empty():
			edit.grab_focus()
			return
		edit.text = desktop_txt.left(limit)
		edit.text_changed.emit(edit.text)
		if on_commit.is_valid():
			on_commit.call(edit.text)
		return
	var native_iface = JavaScriptBridge.get_interface("EmberNativeInput")
	if native_iface == null:
		edit.grab_focus()
		return
	_clipboard_read_cb = JavaScriptBridge.create_callback(func(args):
		if not is_instance_valid(edit):
			return
		var txt: String = (str(args[0]) if args.size() > 0 else "").strip_edges()
		if txt.is_empty():
			# Zero-popup fallback: mount inline native <input> so Ctrl+V / long-press Paste works.
			_mount_native_entry(key_id)
			return
		edit.text = txt.left(limit)
		edit.text_changed.emit(edit.text)
		if _native_entries.has(key_id) and bool(_native_entries[key_id].get("mounted", false)):
			native_iface.setValue(str(key_id), edit.text)
		if on_commit.is_valid():
			on_commit.call(edit.text)
	)
	native_iface.readClipboard(_clipboard_read_cb)


func _process(_delta: float) -> void:
	if not OS.has_feature("web") or _active_native_id == 0:
		return
	var native_iface = JavaScriptBridge.get_interface("EmberNativeInput")
	if native_iface == null:
		return
	if not _native_entries.has(_active_native_id):
		_unmount_all_native_entries()
		return
	var entry: Dictionary = _native_entries[_active_native_id]
	var edit: LineEdit = entry["edit"] as LineEdit
	if not is_instance_valid(edit) or not edit.is_visible_in_tree():
		_unmount_native_entry(_active_native_id)
		return
	var rect: Rect2 = edit.get_global_rect()
	var vp: Vector2 = get_viewport().get_visible_rect().size
	if rect.size.x > 0.0 and rect.size.y > 0.0 and vp.x > 0.0 and vp.y > 0.0:
		native_iface.sync(str(_active_native_id), rect.position.x, rect.position.y, rect.size.x, rect.size.y, vp.x, vp.y)


func _init_core(role: int, slot: int, stage_idx: int) -> void:
	if core != null:
		core.close()
	core = PortableCoreV2.new()
	if not core.valid:
		push_error("PortableCoreV2 failed to load (expected ec_v2_* ABI 0x00020000).")
		return
	core.outgoing_message.connect(_on_core_outgoing)
	core.core_event.connect(_on_core_event)
	core.configure(role, slot, stage_idx)
	local_slot = slot
	_stage_index = stage_idx
	if role == 1:
		core.set_player_active(1, true, _hero_class)
	_clear_entity_views()
	_last_stage_info = core.stage_info()
	world_renderer.load_stage(_stage_index, _map_stage_for_renderer(_last_stage_info))
	weapon_vfx.clear_all()
	_sync_entity_views(0.0)


func _sync_responsive_viewport() -> void:
	var win_sz := DisplayServer.window_get_size()
	if win_sz.x <= 0 or win_sz.y <= 0 or win_sz == _last_viewport_px:
		return
	_last_viewport_px = win_sz
	var is_portrait := win_sz.y > int(float(win_sz.x) * 1.05)
	var target := Vector2i(420, 740) if is_portrait else Vector2i(960, 540)
	if win_sz.x <= 900 and not is_portrait:
		target = Vector2i(844, 390)
	get_tree().root.content_scale_size = target


func _apply_settings(s: Dictionary) -> void:
	player_name = str(s.get("player_name", "Adventurer"))
	_hero_class = clampi(int(s.get("hero_class", 0)), 0, 3)
	_stage_index = clampi(int(s.get("stage_index", 0)), 0, 3)
	_shake_enabled = bool(s.get("screen_shake", true))
	_low_flash = bool(s.get("low_flash", false))
	var audio_on := bool(s.get("audio_enabled", true))
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, not audio_on)
	if weapon_vfx != null:
		weapon_vfx.set_accessibility(_low_flash, not _shake_enabled)
	if network_session != null:
		network_session.configure_mode(
			str(s.get("play_mode", "direct")),
			4,
			str(s.get("play_mode", "direct")) == "shared_screen" and str(s.get("shared_role", "host")) == "controller",
			int(s.get("route_mode", 0))
		)
		var key_str := str(game_ui.get_settings_panel().get_playtest_key()) if game_ui != null else ""
		if not key_str.is_empty():
			network_session.set_playtest_key(key_str)
	_sync_world_visibility()


func _sync_world_visibility() -> void:
	var suppressed: bool = game_ui != null and bool(game_ui.is_world_render_suppressed())
	if world_root != null:
		world_root.visible = not suppressed
	if camera != null:
		camera.enabled = not suppressed
	if edge_warnings != null:
		edge_warnings.visible = not suppressed
	if suppressed and weapon_vfx != null:
		weapon_vfx.clear_all()


func _map_stage_for_renderer(info: Dictionary) -> Dictionary:
	var cp: Rect2 = info.get("checkpoint", Rect2())
	var pt: Rect2 = info.get("portal", Rect2())
	return {
		"platforms": info.get("platforms", []),
		"hazards": info.get("hazards", []),
		"checkpoint": Vector2(cp.get_center().x, cp.end.y),
		"checkpoint_active": bool(info.get("checkpoint_reached", false)),
		"portal": Vector2(pt.get_center().x, pt.end.y),
		"portal_open": bool(info.get("portal_open", false)),
	}


func _map_enemy_for_view(e: Dictionary) -> Dictionary:
	var fsm := clampi(int(e.get("fsm", 0)), 0, FSM_TO_CLIP.size() - 1)
	var hurt_ticks := int(e.get("hurt_ticks", 0))
	var out: Dictionary = e.duplicate()
	out["fsm"] = fsm
	out["hurt_ticks"] = hurt_ticks
	out["max_poise"] = e.get("poise_max", 0)
	out["state"] = 5 if (hurt_ticks > 0 and fsm != 7) else FSM_TO_CLIP[fsm]
	out["staggered"] = (fsm == 5 or int(e.get("stagger_ticks", 0)) > 0)
	return out


func _clear_entity_views() -> void:
	for s in sprites.values():
		if is_instance_valid(s):
			s.queue_free()
	sprites.clear()
	for ev in enemy_views.values():
		if is_instance_valid(ev):
			ev.queue_free()
	enemy_views.clear()


func _on_solo_requested(stage_idx: int, hero_cls: int) -> void:
	_stage_index = clampi(stage_idx, 0, 3)
	_hero_class = clampi(hero_cls, 0, 3)
	mode = "solo"
	network_session.close()
	chat.clear_session()
	_init_core(1, 1, _stage_index)
	_sync_world_visibility()
	_push_hud()


func _on_stage_selected(stage_idx: int) -> void:
	_stage_index = clampi(stage_idx, 0, 3)
	if mode != "client" and core != null and core.valid:
		core.select_stage(_stage_index)
		_last_stage_info = core.stage_info()
		world_renderer.load_stage(_stage_index, _map_stage_for_renderer(_last_stage_info))
		_clear_entity_views()
		weapon_vfx.clear_all()
		_sync_entity_views(0.0)


func _on_hero_selected(hero_cls: int) -> void:
	_hero_class = clampi(hero_cls, 0, 3)
	if mode != "client" and core != null and core.valid:
		core.set_player_active(local_slot, true, _hero_class)
		_sync_entity_views(0.0)


func _on_weapon_selected(weapon_id: int) -> void:
	_equipped_weapon_id = clampi(weapon_id, 0, WeaponCatalogScript.WEAPON_COUNT - 1)
	_push_hud()


func _on_settings_changed(s: Dictionary) -> void:
	_apply_settings(s)


func _on_play_mode_changed(_play_mode: String, _shared_role: String) -> void:
	_sync_world_visibility()
	if _play_mode == "shared_screen" and _shared_role == "host":
		if network_session.room_id.is_empty() and network_session.key_verified:
			mode = "host"
			_init_core(1, 1, _stage_index)
			network_session.create_room("%s Party" % player_name.left(18), 4, "shared_screen")


func _on_lobby_action(action: String, payload: Dictionary) -> void:
	match action:
		"open":
			if network_session.key_verified:
				network_session.open_lobby()
			else:
				game_ui.get_lobby_panel().set_key_error("")
			game_ui.update_lobby(network_session.get_lobby_state())
		"verify_key":
			var candidate := str(payload.get("key", "")).strip_edges()
			if not NetworkSessionScript.validate_key(candidate):
				game_ui.get_lobby_panel().set_key_error("Enter a valid playtest key (8–128 ASCII characters).")
				return
			game_ui.get_lobby_panel().set_verifying(true)
			var res: Dictionary = await network_session.verify_and_open_lobby(candidate)
			game_ui.get_lobby_panel().set_verifying(false)
			if not bool(res.get("ok", false)):
				if not bool(res.get("stale", false)):
					game_ui.get_lobby_panel().set_key_error(str(res.get("error", "Playtest key invalid or expired.")))
				return
			# Strictly memory-only sync to SettingsPanel (never saved to disk).
			game_ui.get_settings_panel().set_playtest_key(candidate)
			game_ui.get_lobby_panel().set_key_error("")
			var prefill: String = str(game_ui.get_prefill_room())
			if not prefill.is_empty():
				var as_ctrl: bool = bool(game_ui.is_prefill_controller())
				game_ui.clear_prefill_room()
				if as_ctrl:
					game_ui.get_settings_panel().set_play_mode("shared_screen", "controller")
				network_session.join_room(prefill, as_ctrl)
			else:
				game_ui.update_lobby(network_session.get_lobby_state())
		"change_key":
			if not network_session.room_id.is_empty():
				network_session.close()
				mode = "solo"
				chat.clear_session()
				_init_core(1, 1, _stage_index)
			network_session.clear_verified_key()
			game_ui.get_settings_panel().set_playtest_key("")
			game_ui.update_lobby(network_session.get_lobby_state())
		"player_name":
			var cleaned := PlayerChatScript.clean_text(str(payload.get("name", "")), 24)
			if not cleaned.is_empty():
				player_name = cleaned
				game_ui.get_settings_panel().player_name = cleaned
				game_ui.get_settings_panel().save_settings()
		"refresh":
			if network_session.key_verified:
				network_session.active = true
				network_session.refresh_rooms()
			else:
				game_ui.update_lobby(network_session.get_lobby_state())
		"create":
			if not network_session.key_verified:
				game_ui.get_lobby_panel().set_key_error("Verify your playtest key first.")
				game_ui.update_lobby(network_session.get_lobby_state())
				return
			if payload.has("playerName"):
				var cleaned := PlayerChatScript.clean_text(str(payload.get("playerName", "")), 24)
				if not cleaned.is_empty():
					player_name = cleaned
			mode = "host"
			_init_core(1, 1, _stage_index)
			var mp := clampi(int(payload.get("maxPlayers", 4)), 2, 4)
			var rmode := str(payload.get("mode", game_ui.get_play_mode()))
			network_session.create_room(str(payload.get("name", "Ember Party")), mp, rmode)
		"join":
			var as_ctrl := bool(payload.get("controllerOnly", false))
			var rid := str(payload.get("id", "")).strip_edges().to_upper()
			if not network_session.key_verified:
				if rid.length() == 8:
					game_ui.set_prefill_room(rid, as_ctrl)
				game_ui.show_screen("lobby")
				game_ui.update_lobby(network_session.get_lobby_state())
				return
			if payload.has("playerName"):
				var cleaned := PlayerChatScript.clean_text(str(payload.get("playerName", "")), 24)
				if not cleaned.is_empty():
					player_name = cleaned
			if as_ctrl:
				game_ui.get_settings_panel().set_play_mode("shared_screen", "controller")
			network_session.join_room(rid, as_ctrl)
		"play_now":
			if network_session.role == "client":
				game_ui.show_screen("controller" if game_ui.is_world_render_suppressed() else "playing")
			else:
				game_ui.show_screen("playing")
		"leave":
			network_session.close()
			mode = "solo"
			chat.clear_session()
			_init_core(1, 1, _stage_index)
			if network_session.key_verified:
				network_session.open_lobby()
			else:
				game_ui.update_lobby(network_session.get_lobby_state())
		"retry_tls":
			network_session.request_tls_retry()
		"copy_join_url":
			var url := str(payload.get("url", ""))
			if not url.is_empty():
				if OS.has_feature("web"):
					var cb = JavaScriptBridge.get_interface("EmberClipboard")
					if cb != null:
						cb.copy(url, JavaScriptBridge.create_callback(func(_args): pass))
				else:
					DisplayServer.clipboard_set(url)


func _on_lobby_state_changed(state: Dictionary) -> void:
	if game_ui != null:
		game_ui.update_lobby(state)
	var net_role := str(state.get("role", ""))
	if net_role == "client" and mode != "client":
		mode = "client"
		local_slot = int(state.get("local_slot", 2))
		_init_core(2, local_slot, _stage_index)
	elif net_role == "host" and mode != "host":
		mode = "host"
		local_slot = 1


func _on_peer_connected(slot: int, _controller_only: bool) -> void:
	if mode == "host" and core != null and core.valid and slot >= 2 and slot <= 4:
		core.set_player_active(slot, true, (slot - 1) % 4)
		chat.connected(slot, slot)
		if game_ui.get_current_screen() == "lobby" and (network_session == null or network_session.transport_established):
			game_ui.show_screen("playing")
	elif mode == "client":
		if network_session == null or network_session.transport_established:
			game_ui.show_screen("controller" if game_ui.is_world_render_suppressed() else "playing")


func _on_peer_disconnected(slot: int) -> void:
	if mode == "host" and core != null and core.valid and slot >= 2 and slot <= 4:
		core.set_player_active(slot, false)
		chat.peer_left(slot)


func _on_core_outgoing(target_slot: int, bytes: PackedByteArray) -> void:
	if mode in ["host", "client"] and network_session != null:
		network_session.send_gameplay(target_slot, bytes)


func _on_gameplay_packet(sender_slot: int, bytes: PackedByteArray) -> void:
	if core != null and core.valid:
		core.receive_message(sender_slot, bytes)


func _on_chat_toggle_requested() -> void:
	if chat == null:
		return
	chat.toggle_panel()
	game_ui.set_chat_open(not chat.collapsed or chat.composing)


func _on_chat_outgoing(peer: int, packet: Dictionary) -> void:
	if network_session != null and mode in ["host", "client"]:
		network_session.send_chat(peer, packet)


func _on_chat_packet(sender_slot: int, packet: Dictionary) -> void:
	if chat != null:
		chat.receive(sender_slot, packet)


func _on_core_event(ev_type: int, ev_slot: int, _val: int, _val2: int, _tick: int) -> void:
	match ev_type:
		EV_ENEMY_KILL:
			if _shake_enabled:
				world_renderer.add_shake(Vector2.RIGHT, 4.5)
			if sprites.has(ev_slot):
				sprites[ev_slot].trigger_hitstop()
		EV_STAGGER:
			if _shake_enabled:
				world_renderer.add_shake(Vector2.UP, 3.5)
		EV_PLAYER_HURT:
			if _shake_enabled:
				world_renderer.add_shake(Vector2.LEFT, 5.0)
		EV_CHECKPOINT:
			_last_stage_info = core.stage_info()
			world_renderer.set_stage_info(_map_stage_for_renderer(_last_stage_info))
		EV_STAGE_CHANGE:
			_last_stage_info = core.stage_info()
			_stage_index = int(_last_stage_info.get("stage_index", _stage_index))
			world_renderer.load_stage(_stage_index, _map_stage_for_renderer(_last_stage_info))
			_clear_entity_views()
			weapon_vfx.clear_all()
			_push_hud()


func social_peers() -> PackedInt32Array:
	if network_session != null:
		return network_session.social_peers()
	return PackedInt32Array()


func peer_slot(peer_id: int) -> int:
	return clampi(peer_id, 1, 4)


func camera_view_rect() -> Rect2:
	var cpos: Vector2 = camera.position if camera != null else Vector2(480.0, 270.0)
	return Rect2(cpos - Vector2(WorldRendererScript.VIEW_W * 0.5, WorldRendererScript.VIEW_H * 0.5), Vector2(WorldRendererScript.VIEW_W, WorldRendererScript.VIEW_H))


func _gather_local_input() -> Dictionary:
	if chat != null and chat.composing:
		return {"axis": 0.0, "aim_y": 0.0, "flags": 0}
	if game_ui != null:
		var scr: String = str(game_ui.get_current_screen())
		if scr not in ["playing", "controller"]:
			return {"axis": 0.0, "aim_y": 0.0, "flags": 0}

	var axis := 0.0
	var aim_y := 0.0
	var flags := 0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		axis -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		axis += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		aim_y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		aim_y += 1.0
	if Input.is_key_pressed(KEY_SPACE) or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		flags |= FLAG_JUMP
	if Input.is_key_pressed(KEY_J) or Input.is_key_pressed(KEY_F) or Input.is_key_pressed(KEY_Z):
		flags |= FLAG_MELEE
	if Input.is_key_pressed(KEY_K) or Input.is_key_pressed(KEY_L) or Input.is_key_pressed(KEY_X):
		flags |= FLAG_FIRE
	if Input.is_key_pressed(KEY_P) or _pending_ping:
		flags |= FLAG_PING
		_pending_ping = false

	var cycle := 0
	if Input.is_key_pressed(KEY_Q) or Input.is_key_pressed(KEY_BRACKETLEFT):
		cycle = -1
	elif Input.is_key_pressed(KEY_E) or Input.is_key_pressed(KEY_BRACKETRIGHT):
		cycle = 1
	if cycle != 0 and _prev_cycle_flag == 0:
		var total := WeaponCatalogScript.WEAPON_COUNT
		_equipped_weapon_id = (_equipped_weapon_id + cycle + total) % total
		_push_hud()
	_prev_cycle_flag = cycle

	if game_ui != null:
		var ti: Dictionary = game_ui.get_touch_input()
		var t_axis := float(ti.get("axis", 0.0))
		if absf(t_axis) > absf(axis):
			axis = t_axis
		var t_aim := float(ti.get("aim_y", 0.0))
		if absf(t_aim) > absf(aim_y):
			aim_y = t_aim
		flags |= int(ti.get("flags", 0))

	return {"axis": clampf(axis, -1.0, 1.0), "aim_y": clampf(aim_y, -1.0, 1.0), "flags": flags}


func _physics_process(delta: float) -> void:
	if game_ui == null:
		return
	game_ui.set_chat_open(chat != null and (chat.composing or (chat.panel != null and chat.panel.visible)))
	var scr: String = str(game_ui.get_current_screen())
	if scr not in ["playing", "controller"]:
		_world_preview_age += delta
		_update_visual_scene(delta)
		return
	if core == null or not core.valid:
		return
	var inp := _gather_local_input()
	core.set_local_input(float(inp["axis"]), float(inp["aim_y"]), int(inp["flags"]), _equipped_weapon_id)
	core.step()

	if not game_ui.is_world_render_suppressed():
		_update_visual_scene(delta)
	_hud_tick += 1
	if _hud_tick >= 3:
		_hud_tick = 0
		_push_hud()


func _update_visual_scene(delta: float) -> void:
	if game_ui != null and game_ui.is_world_render_suppressed():
		return
	if core == null or not core.valid:
		return
	_last_stage_info = core.stage_info()
	world_renderer.set_stage_info(_map_stage_for_renderer(_last_stage_info))
	world_renderer.update_visuals(delta)
	_sync_entity_views(delta)


func _sync_entity_views(delta: float) -> void:
	if game_ui != null and game_ui.is_world_render_suppressed():
		return
	var players: Array = core.players_state()
	var seen_slots := {}
	for p in players:
		var slot := int(p.get("slot", 1))
		seen_slots[slot] = true
		if not sprites.has(slot):
			var cv = CharacterView.new()
			cv.configure_hero(int(p.get("hero_class", (slot - 1) % 4)))
			actors_layer.add_child(cv)
			sprites[slot] = cv
		var p_view: Dictionary = p.duplicate()
		var atk_ticks := int(p.get("attack_ticks", 0))
		p_view["attack_ticks"] = atk_ticks
		p_view["cast_ticks"] = int(p.get("cast_ticks", 0))
		p_view["attack"] = float(atk_ticks) / 60.0
		sprites[slot].present(p_view, slot == local_slot, {
			"dt": delta,
			"low_flash": _low_flash,
			"show_marker": mode != "solo",
		})
	for slot in sprites.keys():
		if not seen_slots.has(slot):
			sprites[slot].queue_free()
			sprites.erase(slot)

	var sw := float(_last_stage_info.get("width", 3200.0))
	var sh := float(_last_stage_info.get("height", 720.0))
	var cam_res: Dictionary = world_renderer.update_camera(players, Rect2(0.0, 0.0, sw, sh), delta, _shake_enabled)
	camera.position = Vector2(cam_res.get("position", Vector2(480.0, 270.0)))
	var view_rect := camera_view_rect()

	var enemies: Array = core.enemies_state()
	var seen_enemies := {}
	_active_warnings.clear()
	for e in enemies:
		var eid := int(e.get("id", 0))
		seen_enemies[eid] = true
		if not enemy_views.has(eid):
			var ev := EnemyViewScript.new()
			actors_layer.add_child(ev)
			enemy_views[eid] = ev
		enemy_views[eid].present(_map_enemy_for_view(e), _stage_index, {
			"dt": delta,
			"low_flash": _low_flash,
		})
		var warn: Dictionary = EnemyViewScript.offscreen_warning(e, view_rect)
		if bool(warn.get("visible", false)):
			warn["y"] = float(warn["y"]) - view_rect.position.y
			_active_warnings.append(warn)
	for eid in enemy_views.keys():
		if not seen_enemies.has(eid):
			enemy_views[eid].queue_free()
			enemy_views.erase(eid)
	if edge_warnings != null:
		edge_warnings.warnings = _active_warnings
		edge_warnings.queue_redraw()

	var floor_y := sh - 80.0
	weapon_vfx.sync_projectiles(core.projectiles_state(), floor_y)


func _push_hud() -> void:
	if game_ui == null or core == null or not core.valid:
		return
	var players: Array = core.players_state()
	var boss_dict: Dictionary = {"active": false}
	for e in core.enemies_state():
		if int(e.get("archetype", 0)) == 4 and bool(e.get("alive", false)):
			boss_dict = {
				"active": true,
				"name": BOSS_NAMES[clampi(_stage_index, 0, BOSS_NAMES.size() - 1)],
				"hp": float(e.get("hp", 0.0)),
				"max_hp": float(e.get("max_hp", 1.0)),
				"poise": float(e.get("poise", 0.0)),
				"max_poise": float(e.get("poise_max", 1.0)),
				"staggered": int(e.get("fsm", 0)) == 5 or int(e.get("stagger_ticks", 0)) > 0,
			}
			break
	var weapon_info := WeaponCatalogScript.get_weapon(_equipped_weapon_id)
	game_ui.update_hud({
		"players": players,
		"stage_index": _stage_index,
		"stage_name": STAGE_NAMES[clampi(_stage_index, 0, STAGE_NAMES.size() - 1)],
		"boss": boss_dict,
		"weapon": weapon_info,
		"unread_chat": chat.unread_count if chat != null else 0,
	})
