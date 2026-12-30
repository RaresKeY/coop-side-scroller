class_name GameUI
extends Control

## Top-level mobile-first dark-ember-and-gold UI coordinator for Ember Bridge.
## Default play mode is "direct" (no supporting screen required).
## Supports "shared_screen" with "host" (full game + QR banner) and
## "controller" (low-battery 60 Hz phone gamepad; skips 2D world rendering).

signal play_mode_changed(play_mode: String, shared_role: String)
signal solo_requested(stage_index: int, hero_class: int)
signal stage_selected(stage_index: int)
signal hero_selected(hero_class: int)
signal weapon_selected(weapon_id: int)
signal settings_changed(settings: Dictionary)
signal lobby_action(action: String, payload: Dictionary)
signal chat_toggle_requested()
signal ping_requested()

const TouchControlsScript := preload("res://src/touch_controls.gd")
const ArsenalDrawerScript := preload("res://src/ui/arsenal_drawer.gd")
const SettingsPanelScript := preload("res://src/ui/settings_panel.gd")
const LobbyPanelScript := preload("res://src/ui/lobby_panel.gd")
const HudOverlayScript := preload("res://src/ui/hud_overlay.gd")
const ControllerModeScript := preload("res://src/controller_mode.gd")

const BG_DARK := Color(0.055, 0.050, 0.048, 0.90)
const SURFACE := Color(0.105, 0.090, 0.080, 0.94)
const GOLD := Color("e6b85c")
const GOLD_DIM := Color(0.902, 0.722, 0.361, 0.32)
const EMBER := Color("d86b28")
const TEXT_MAIN := Color("f3ead7")
const TEXT_MUTED := Color("b8aa92")

const HEROES := [
	{"id": 0, "name": "Knight", "role": "Vanguard", "color": Color("e8b954")},
	{"id": 1, "name": "Mage", "role": "Arcanist", "color": Color("68c4d8")},
	{"id": 2, "name": "Rogue", "role": "Skirmisher", "color": Color("e07b5a")},
	{"id": 3, "name": "Saber", "role": "Duelist", "color": Color("8cd47e")},
]

const STAGES := [
	{"id": 0, "name": "Verdant Ruins"},
	{"id": 1, "name": "Mountain Pass"},
	{"id": 2, "name": "Catacomb Depths"},
	{"id": 3, "name": "Ember Citadel"},
]

var touch_controls: Control
var hud_overlay: Control
var controller_mode: Control
var arsenal_drawer: Control
var settings_panel: Control
var lobby_panel: Control

var _current_screen := "title" # "title" | "playing" | "lobby" | "controller"
var _selected_hero := 0
var _selected_stage := 0
var _equipped_weapon_id := 0
var _chat_open := false
var _safe_area := {"top": 0.0, "right": 0.0, "bottom": 0.0, "left": 0.0}
var _prefill_room := ""
var _prefill_controller := false

# Title / Play screen widgets
var _title_layer: Control
var _title_card: PanelContainer
var _title_col: VBoxContainer
var _hero_grid: GridContainer
var _mode_badge: Label
var _hero_buttons: Array = []
var _stage_buttons: Array = []
var _play_cta_btn: Button
var _rooms_cta_btn: Button
var _ctrl_cta_btn: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_children()
	_apply_web_mobile_params()
	_sync_from_settings()
	resized.connect(_on_resized)
	_on_resized()
	if not _prefill_room.is_empty():
		show_screen("lobby")
	else:
		show_screen("controller" if (get_play_mode() == "shared_screen" and get_shared_role() == "controller") else "title")


func _build_children() -> void:
	# 1. Gameplay touch controls (Direct mode)
	touch_controls = TouchControlsScript.new()
	add_child(touch_controls)

	# 2. Compact Gameplay HUD
	hud_overlay = HudOverlayScript.new()
	hud_overlay.prev_weapon_requested.connect(func(): _cycle_weapon(-1))
	hud_overlay.next_weapon_requested.connect(func(): _cycle_weapon(1))
	hud_overlay.arsenal_requested.connect(func(): show_screen("arsenal"))
	hud_overlay.chat_toggle_requested.connect(func(): chat_toggle_requested.emit())
	hud_overlay.menu_requested.connect(_on_menu_requested)
	add_child(hud_overlay)

	# 3. Dedicated Phone Controller Mode
	controller_mode = ControllerModeScript.new()
	controller_mode.hide()
	controller_mode.prev_weapon_requested.connect(func(): _cycle_weapon(-1))
	controller_mode.next_weapon_requested.connect(func(): _cycle_weapon(1))
	controller_mode.arsenal_requested.connect(func(): show_screen("arsenal"))
	controller_mode.chat_toggle_requested.connect(func(): chat_toggle_requested.emit())
	controller_mode.menu_requested.connect(_on_menu_requested)
	controller_mode.ping_requested.connect(func(): ping_requested.emit())
	add_child(controller_mode)

	# 4. Clean Title / Hero & Stage Picker Screen
	_build_title_screen()

	# 5. Lobby Panel + Shared Screen Host QR Banner
	lobby_panel = LobbyPanelScript.new()
	lobby_panel.lobby_action.connect(func(action: String, payload: Dictionary): lobby_action.emit(action, payload))
	lobby_panel.closed.connect(_on_overlay_closed)
	add_child(lobby_panel)

	# 6. 60-Weapon Arsenal Drawer
	arsenal_drawer = ArsenalDrawerScript.new()
	arsenal_drawer.weapon_selected.connect(_on_weapon_selected)
	arsenal_drawer.closed.connect(_on_overlay_closed)
	add_child(arsenal_drawer)

	# 7. Settings Panel (play_mode defaults to "direct")
	settings_panel = SettingsPanelScript.new()
	settings_panel.settings_changed.connect(_on_settings_changed)
	settings_panel.play_mode_changed.connect(_on_play_mode_changed)
	settings_panel.closed.connect(_on_overlay_closed)
	add_child(settings_panel)


func _build_title_screen() -> void:
	_title_layer = Control.new()
	_title_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_title_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_title_layer)

	var veil := ColorRect.new()
	veil.color = Color(0.03, 0.022, 0.020, 0.62)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title_layer.add_child(veil)

	_title_card = PanelContainer.new()
	_title_card.add_theme_stylebox_override("panel", _panel_style(BG_DARK, GOLD_DIM, 2, 14))
	_title_layer.add_child(_title_card)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_title_card.add_child(scroll)

	_title_col = VBoxContainer.new()
	_title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_col.add_theme_constant_override("separation", 8)
	scroll.add_child(_title_col)
	var col := _title_col

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	col.add_child(head)

	var title := Label.new()
	title.text = "EMBER BRIDGE"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", GOLD)
	head.add_child(title)

	var settings_btn := Button.new()
	settings_btn.text = "Settings"
	settings_btn.custom_minimum_size = Vector2(84, 44)
	_style_btn(settings_btn, false)
	settings_btn.pressed.connect(func(): show_screen("settings"))
	head.add_child(settings_btn)

	_mode_badge = Label.new()
	_mode_badge.text = "Mode: Direct on Device"
	_mode_badge.add_theme_font_size_override("font_size", 11)
	_mode_badge.add_theme_color_override("font_color", TEXT_MUTED)
	col.add_child(_mode_badge)

	# Hero Picker
	var h_lbl := Label.new()
	h_lbl.text = "CHOOSE HERO"
	h_lbl.add_theme_font_size_override("font_size", 11)
	h_lbl.add_theme_color_override("font_color", GOLD)
	col.add_child(h_lbl)

	_hero_grid = GridContainer.new()
	_hero_grid.columns = 4
	_hero_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_grid.add_theme_constant_override("h_separation", 6)
	_hero_grid.add_theme_constant_override("v_separation", 6)
	col.add_child(_hero_grid)
	for h in HEROES:
		var hid := int(h["id"])
		var hb := Button.new()
		hb.text = "%s\n%s" % [str(h["name"]), str(h["role"])]
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.custom_minimum_size = Vector2(0, 48)
		hb.pressed.connect(func(): select_hero(hid))
		_hero_grid.add_child(hb)
		_hero_buttons.append(hb)

	# Stage Picker
	var s_lbl := Label.new()
	s_lbl.text = "CHOOSE STAGE"
	s_lbl.add_theme_font_size_override("font_size", 11)
	s_lbl.add_theme_color_override("font_color", GOLD)
	col.add_child(s_lbl)

	var stage_grid := GridContainer.new()
	stage_grid.columns = 2
	stage_grid.add_theme_constant_override("h_separation", 6)
	stage_grid.add_theme_constant_override("v_separation", 6)
	col.add_child(stage_grid)
	for st in STAGES:
		var sid := int(st["id"])
		var sb := Button.new()
		sb.text = "%d. %s" % [sid + 1, str(st["name"])]
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.custom_minimum_size = Vector2(0, 44)
		sb.clip_text = true
		sb.pressed.connect(func(): select_stage(sid))
		stage_grid.add_child(sb)
		_stage_buttons.append(sb)

	# Primary CTAs
	var cta_row := HBoxContainer.new()
	cta_row.add_theme_constant_override("separation", 8)
	col.add_child(cta_row)

	_play_cta_btn = Button.new()
	_play_cta_btn.text = "Play Solo"
	_play_cta_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_cta_btn.custom_minimum_size = Vector2(0, 48)
	_style_btn(_play_cta_btn, true)
	_play_cta_btn.pressed.connect(func():
		show_screen("playing")
		solo_requested.emit(_selected_stage, _selected_hero)
	)
	cta_row.add_child(_play_cta_btn)

	_rooms_cta_btn = Button.new()
	_rooms_cta_btn.text = "Private Rooms"
	_rooms_cta_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rooms_cta_btn.custom_minimum_size = Vector2(0, 48)
	_style_btn(_rooms_cta_btn, false)
	_rooms_cta_btn.pressed.connect(func():
		show_screen("lobby")
		lobby_action.emit("open", {})
	)
	cta_row.add_child(_rooms_cta_btn)

	_ctrl_cta_btn = Button.new()
	_ctrl_cta_btn.text = "Open Phone Controller"
	_ctrl_cta_btn.custom_minimum_size = Vector2(0, 44)
	_style_btn(_ctrl_cta_btn, true)
	_ctrl_cta_btn.hide()
	_ctrl_cta_btn.pressed.connect(func():
		show_screen("controller")
		if not _prefill_room.is_empty():
			lobby_action.emit("join", {"id": _prefill_room, "controllerOnly": true})
	)
	col.add_child(_ctrl_cta_btn)


func _apply_web_mobile_params() -> void:
	if not OS.has_feature("web"):
		return
	var mobile = JavaScriptBridge.get_interface("EmberMobile")
	if mobile == null:
		return
	var parsed = JSON.parse_string(str(mobile.query()))
	if not parsed is Dictionary:
		return
	var is_ctrl := _to_bool(parsed.get("controller", false))
	var room := str(parsed.get("room", "")).strip_edges().to_upper()
	if room.length() == 8 and room.is_valid_hex_number(false):
		_prefill_room = room
		_prefill_controller = is_ctrl
		lobby_panel.set_prefill_room(room, is_ctrl)
	if is_ctrl:
		settings_panel.set_play_mode("shared_screen", "controller")
	var safe = parsed.get("safeArea", null)
	if safe is Dictionary:
		apply_safe_area(safe)
	var touch_param := str(parsed.get("touchParam", ""))
	if touch_param == "1" or touch_param == "on":
		touch_controls.set_force_touch(true)
	elif touch_param == "0" or touch_param == "off":
		touch_controls.set_mode("off")


static func _to_bool(val) -> bool:
	if val is bool:
		return val
	if val is int or val is float:
		return int(val) != 0
	return val is String and val.to_lower() in ["true", "1", "yes"]


func _sync_from_settings() -> void:
	var s: Dictionary = settings_panel.get_settings()
	_selected_hero = clampi(int(s.get("hero_class", 0)), 0, 3)
	_selected_stage = clampi(int(s.get("stage_index", 0)), 0, 3)
	var mode := str(s.get("play_mode", "direct"))
	var role := str(s.get("shared_role", "host"))
	touch_controls.set_mode(str(s.get("touch_mode", "auto")))
	lobby_panel.set_mode(mode, role)
	lobby_panel.set_player_name(str(s.get("player_name", "Adventurer")))
	_refresh_picker_styles()
	_refresh_mode_badge()


func _refresh_picker_styles() -> void:
	for i in _hero_buttons.size():
		var btn: Button = _hero_buttons[i]
		var selected := (i == _selected_hero)
		var accent: Color = HEROES[i]["color"]
		var st := _panel_style(Color(accent.r, accent.g, accent.b, 0.28) if selected else SURFACE, accent if selected else GOLD_DIM, 2 if selected else 1, 8)
		btn.add_theme_stylebox_override("normal", st)
		btn.add_theme_stylebox_override("hover", st)
		btn.add_theme_stylebox_override("pressed", st)
		btn.add_theme_color_override("font_color", TEXT_MAIN)
	for i in _stage_buttons.size():
		_style_btn(_stage_buttons[i], i == _selected_stage)


func _refresh_mode_badge() -> void:
	var mode := get_play_mode()
	var role := get_shared_role()
	if mode == "shared_screen":
		if role == "controller":
			_mode_badge.text = "Mode: Shared Screen · Phone Controller"
			_ctrl_cta_btn.show()
		else:
			_mode_badge.text = "Mode: Shared Screen · Host Display (QR Banner)"
			_ctrl_cta_btn.hide()
	else:
		_mode_badge.text = "Mode: Direct on Device (Default)"
		_ctrl_cta_btn.hide()


func select_hero(hero_class: int) -> void:
	_selected_hero = clampi(hero_class, 0, 3)
	settings_panel.hero_class = _selected_hero
	_refresh_picker_styles()
	hero_selected.emit(_selected_hero)


func select_stage(stage_index: int) -> void:
	_selected_stage = clampi(stage_index, 0, 3)
	settings_panel.stage_index = _selected_stage
	_refresh_picker_styles()
	stage_selected.emit(_selected_stage)


func _cycle_weapon(delta: int) -> void:
	var total := maxi(1, arsenal_drawer.get_weapon_count())
	var next_id := (_equipped_weapon_id + delta + total) % total
	_on_weapon_selected(next_id)


func _on_weapon_selected(weapon_id: int) -> void:
	_equipped_weapon_id = maxi(0, weapon_id)
	arsenal_drawer.set_equipped(_equipped_weapon_id)
	weapon_selected.emit(_equipped_weapon_id)


func _on_settings_changed(s: Dictionary) -> void:
	touch_controls.set_mode(str(s.get("touch_mode", "auto")))
	lobby_panel.set_mode(str(s.get("play_mode", "direct")), str(s.get("shared_role", "host")))
	lobby_panel.set_player_name(str(s.get("player_name", "Adventurer")))
	_refresh_mode_badge()
	_update_input_blocking()
	settings_changed.emit(s)


func _on_play_mode_changed(new_mode: String, new_role: String) -> void:
	lobby_panel.set_mode(new_mode, new_role)
	_refresh_mode_badge()
	if _current_screen == "playing":
		if new_mode == "shared_screen" and new_role == "controller":
			show_screen("controller")
		elif new_mode == "shared_screen" and new_role == "host":
			lobby_panel.show_host_banner(true)
		else:
			lobby_panel.show_host_banner(false)
	elif _current_screen == "controller" and not (new_mode == "shared_screen" and new_role == "controller"):
		show_screen("playing")
	play_mode_changed.emit(new_mode, new_role)


func _on_menu_requested() -> void:
	show_screen("settings")


func _on_overlay_closed() -> void:
	_update_input_blocking()


func show_screen(screen_name: String) -> void:
	match screen_name:
		"settings":
			settings_panel.open_panel()
		"arsenal":
			arsenal_drawer.open_drawer(_equipped_weapon_id)
		"lobby":
			_current_screen = "lobby"
			_title_layer.hide()
			hud_overlay.hide()
			controller_mode.hide()
			touch_controls.hide()
			lobby_panel.open_panel()
		"controller":
			_current_screen = "controller"
			_title_layer.hide()
			hud_overlay.hide()
			lobby_panel.close_panel()
			lobby_panel.show_host_banner(false)
			touch_controls.hide()
			controller_mode.show()
		"playing":
			_current_screen = "playing"
			_title_layer.hide()
			lobby_panel.close_panel()
			if get_play_mode() == "shared_screen" and get_shared_role() == "controller":
				hud_overlay.hide()
				touch_controls.hide()
				controller_mode.show()
				lobby_panel.show_host_banner(false)
			else:
				controller_mode.hide()
				hud_overlay.show()
				touch_controls.visible = touch_controls.is_controls_visible()
				hud_overlay.set_touch_layout(touch_controls.visible)
				lobby_panel.show_host_banner(get_play_mode() == "shared_screen" and get_shared_role() == "host")
		_:
			_current_screen = "title"
			_title_layer.show()
			hud_overlay.hide()
			controller_mode.hide()
			touch_controls.hide()
			lobby_panel.close_panel()
			lobby_panel.show_host_banner(false)
	_update_input_blocking()


func set_chat_open(is_open: bool) -> void:
	_chat_open = is_open
	_update_input_blocking()


func _update_input_blocking() -> void:
	var modal_up := settings_panel.visible or arsenal_drawer.visible or _title_layer.visible or _current_screen == "lobby" or _chat_open
	touch_controls.set_blocked(modal_up)
	controller_mode.set_blocked(modal_up)


func update_hud(state: Dictionary) -> void:
	hud_overlay.update_hud(state)
	controller_mode.update_state(state)
	if state.has("weapon") and state["weapon"] is Dictionary:
		_equipped_weapon_id = int(state["weapon"].get("id", _equipped_weapon_id))
		arsenal_drawer.set_equipped(_equipped_weapon_id)


func update_lobby(state: Dictionary) -> void:
	lobby_panel.update_lobby(state)


func get_settings() -> Dictionary:
	return settings_panel.get_settings()


func get_touch_input() -> Dictionary:
	if _current_screen == "controller" or (get_play_mode() == "shared_screen" and get_shared_role() == "controller"):
		return controller_mode.get_input_state()
	return touch_controls.get_input_state()


func set_weapons(list: Array) -> void:
	arsenal_drawer.set_weapons(list)


func apply_safe_area(insets: Dictionary) -> void:
	for side in ["top", "right", "bottom", "left"]:
		var raw = insets.get(side, 0.0)
		_safe_area[side] = maxf(0.0, float(raw)) if (raw is int or raw is float) else 0.0
	touch_controls.apply_safe_area(_safe_area)
	hud_overlay.apply_safe_area(_safe_area)
	controller_mode.apply_safe_area(_safe_area)
	lobby_panel.apply_safe_area(_safe_area)
	_on_resized()


func get_current_screen() -> String:
	return _current_screen


func get_play_mode() -> String:
	return settings_panel.play_mode


func get_shared_role() -> String:
	return settings_panel.shared_role


func get_selected_hero() -> int:
	return _selected_hero


func get_selected_stage() -> int:
	return _selected_stage


func is_world_render_suppressed() -> bool:
	return get_play_mode() == "shared_screen" and get_shared_role() == "controller"


func bind_browser_entries(binder: Callable) -> void:
	if lobby_panel != null:
		lobby_panel.bind_browser_entries(binder)
	if settings_panel != null:
		settings_panel.bind_browser_entries(binder)


func set_prefill_room(room_id: String, as_controller: bool = false) -> void:
	_prefill_room = room_id.strip_edges().to_upper().left(8)
	_prefill_controller = as_controller if not _prefill_room.is_empty() else false
	if lobby_panel != null:
		lobby_panel.set_prefill_room(_prefill_room, _prefill_controller)


func get_prefill_room() -> String:
	return _prefill_room


func is_prefill_controller() -> bool:
	return _prefill_controller


func clear_prefill_room() -> void:
	_prefill_room = ""
	_prefill_controller = false
	if lobby_panel != null:
		lobby_panel.set_prefill_room("", false)


func get_arsenal_drawer() -> Control:
	return arsenal_drawer


func get_settings_panel() -> Control:
	return settings_panel


func get_lobby_panel() -> Control:
	return lobby_panel


func get_hud_overlay() -> Control:
	return hud_overlay


func get_controller_mode() -> Control:
	return controller_mode


func get_touch_controls() -> Control:
	return touch_controls


func _on_resized() -> void:
	var root_vp := get_viewport()
	var v: Vector2 = root_vp.get_visible_rect().size if root_vp != null else size
	if v.x <= 1.0 or v.y <= 1.0:
		v = Vector2(960, 540)
	var is_narrow := v.x < 500.0
	var is_short := v.y <= 420.0
	if _hero_grid != null:
		_hero_grid.columns = 2 if is_narrow else 4
	if _title_col != null:
		_title_col.add_theme_constant_override("separation", 5 if is_short else 8)
	for hb in _hero_buttons:
		hb.custom_minimum_size.y = 42.0 if is_short else 48.0
	for sb in _stage_buttons:
		sb.custom_minimum_size.y = 38.0 if is_short else 44.0
	if _play_cta_btn != null:
		_play_cta_btn.custom_minimum_size.y = 42.0 if is_short else 48.0
	if _rooms_cta_btn != null:
		_rooms_cta_btn.custom_minimum_size.y = 42.0 if is_short else 48.0
	if _title_card != null:
		var avail_w := maxf(240.0, v.x - float(_safe_area["left"]) - float(_safe_area["right"]) - 20.0)
		var avail_h := maxf(240.0, v.y - float(_safe_area["top"]) - float(_safe_area["bottom"]) - 16.0)
		var w := minf(avail_w, 560.0)
		var h := minf(avail_h, 460.0 if is_narrow else 400.0)
		_title_card.size = Vector2(w, h)
		_title_card.position = Vector2(floorf((v.x - w) * 0.5), floorf((v.y - h) * 0.5))
	if hud_overlay != null:
		hud_overlay.set_touch_layout(touch_controls.visible)


func _panel_style(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 12
	s.content_margin_bottom = 12
	return s


func _style_btn(btn: Button, primary: bool) -> void:
	var n := _panel_style(EMBER if primary else SURFACE, GOLD if primary else GOLD_DIM, 2 if primary else 1, 8)
	n.content_margin_left = 8
	n.content_margin_right = 8
	n.content_margin_top = 6
	n.content_margin_bottom = 6
	btn.add_theme_stylebox_override("normal", n)
	var h := n.duplicate()
	h.border_color = GOLD
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.add_theme_color_override("font_color", TEXT_MAIN)
