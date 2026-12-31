class_name GameUI
extends Control

## Top-level mobile-first forged obsidian & hammered-gold UI coordinator.
## Title screen matches the Ember Bridge reference: crest header, mode chip,
## icon-only settings gear, 4 CraftPix hero portrait cards, 2x2 biome stage tiles,
## and PLAY / ROOMS CTAs.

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
const UiIconsScript := preload("res://src/ui/ui_icons.gd")
const UiThemeScript := preload("res://src/ui/ui_theme.gd")

const HEROES: Array[Dictionary] = [
	{"id": 0, "name": "Knight", "color": Color("e8b954")},
	{"id": 1, "name": "Mage", "color": Color("68c4d8")},
	{"id": 2, "name": "Rogue", "color": Color("e07b5a")},
	{"id": 3, "name": "Saber", "color": Color("8cd47e")},
]

const STAGES: Array[Dictionary] = [
	{"id": 0, "name": "Verdant Ruins", "icon": "stage_0", "tint": Color("8cd47e")},
	{"id": 1, "name": "Mountain Pass", "icon": "stage_1", "tint": Color("e6c88a")},
	{"id": 2, "name": "Catacomb Depths", "icon": "stage_2", "tint": Color("e2d8c3")},
	{"id": 3, "name": "Ember Citadel", "icon": "stage_3", "tint": Color("f08a38")},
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
var _mode_chip_icon: TextureRect
var _mode_badge: Label
var _hero_buttons: Array = []
var _hero_stars: Array = []
var _stage_buttons: Array = []
var _play_cta_btn: Button
var _rooms_cta_btn: Button
var _ctrl_cta_btn: Button


class ForgedCorners extends Control:
	## Draws hammered brass corner brackets & rivets on the outer PanelContainer border.
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		var ml := 0.0
		var mr := 0.0
		var mt := 0.0
		var mb := 0.0
		var p: Control = get_parent() as Control
		if p != null and p.has_theme_stylebox_override("panel"):
			var sb: StyleBox = p.get_theme_stylebox("panel")
			if sb != null:
				ml = sb.content_margin_left
				mr = sb.content_margin_right
				mt = sb.content_margin_top
				mb = sb.content_margin_bottom
		var x0: float = -ml + 2.0
		var y0: float = -mt + 2.0
		var x1: float = size.x + mr - 2.0
		var y1: float = size.y + mb - 2.0
		var w: float = x1 - x0
		var h: float = y1 - y0
		if w < 28.0 or h < 28.0:
			return
		var b_len: float = 12.0
		var b_t: float = 3.0
		var col := Color("c99846")
		var hi := Color("f7d98e")
		var dk := Color(0.18, 0.12, 0.06, 0.9)
		var corners: Array[Array] = [
			[Vector2(x0, y0), Vector2(1, 0), Vector2(0, 1)],
			[Vector2(x1, y0), Vector2(-1, 0), Vector2(0, 1)],
			[Vector2(x0, y1), Vector2(1, 0), Vector2(0, -1)],
			[Vector2(x1, y1), Vector2(-1, 0), Vector2(0, -1)],
		]
		for c in corners:
			var o: Vector2 = c[0]
			var dx: Vector2 = c[1]
			var dy: Vector2 = c[2]
			var h_rect := Rect2(minf(o.x, o.x + dx.x * b_len), minf(o.y, o.y + dy.y * b_t), b_len, b_t)
			var v_rect := Rect2(minf(o.x, o.x + dx.x * b_t), minf(o.y, o.y + dy.y * b_len), b_t, b_len)
			draw_rect(h_rect, col)
			draw_rect(v_rect, col)
			var rp: Vector2 = o + dx * 5.0 + dy * 5.0
			draw_circle(rp, 2.1, dk)
			draw_circle(rp - Vector2(0.4, 0.4), 1.3, hi)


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
	touch_controls = TouchControlsScript.new()
	add_child(touch_controls)

	hud_overlay = HudOverlayScript.new()
	hud_overlay.prev_weapon_requested.connect(func(): _cycle_weapon(-1))
	hud_overlay.next_weapon_requested.connect(func(): _cycle_weapon(1))
	hud_overlay.arsenal_requested.connect(func(): show_screen("arsenal"))
	hud_overlay.chat_toggle_requested.connect(func(): chat_toggle_requested.emit())
	hud_overlay.menu_requested.connect(_on_menu_requested)
	add_child(hud_overlay)

	controller_mode = ControllerModeScript.new()
	controller_mode.hide()
	controller_mode.prev_weapon_requested.connect(func(): _cycle_weapon(-1))
	controller_mode.next_weapon_requested.connect(func(): _cycle_weapon(1))
	controller_mode.arsenal_requested.connect(func(): show_screen("arsenal"))
	controller_mode.chat_toggle_requested.connect(func(): chat_toggle_requested.emit())
	controller_mode.menu_requested.connect(_on_menu_requested)
	controller_mode.ping_requested.connect(func(): ping_requested.emit())
	add_child(controller_mode)

	_build_title_screen()

	lobby_panel = LobbyPanelScript.new()
	lobby_panel.lobby_action.connect(func(action: String, payload: Dictionary): lobby_action.emit(action, payload))
	lobby_panel.closed.connect(_on_overlay_closed)
	add_child(lobby_panel)

	arsenal_drawer = ArsenalDrawerScript.new()
	arsenal_drawer.weapon_selected.connect(_on_weapon_selected)
	arsenal_drawer.closed.connect(_on_overlay_closed)
	add_child(arsenal_drawer)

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
	veil.color = Color(0.03, 0.022, 0.018, 0.44)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title_layer.add_child(veil)

	_title_card = PanelContainer.new()
	var card_style: StyleBoxFlat = UiThemeScript.panel_box(UiThemeScript.OBSIDIAN, UiThemeScript.GOLD, 2, 12, 14)
	card_style.content_margin_left = 18
	card_style.content_margin_right = 18
	card_style.content_margin_top = 14
	card_style.content_margin_bottom = 14
	card_style.shadow_size = 14
	card_style.shadow_color = Color(0, 0, 0, 0.72)
	_title_card.add_theme_stylebox_override("panel", card_style)
	_title_layer.add_child(_title_card)

	var rivets := ForgedCorners.new()
	rivets.z_index = 2
	_title_card.add_child(rivets)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_title_card.add_child(scroll)

	_title_col = VBoxContainer.new()
	_title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_col.add_theme_constant_override("separation", 8)
	scroll.add_child(_title_col)
	var col: VBoxContainer = _title_col

	# Header: Gold EMBER BRIDGE crest + compact mode chip + top-right Gear icon button
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	col.add_child(head)

	var crest_box := VBoxContainer.new()
	crest_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crest_box.add_theme_constant_override("separation", 4)
	head.add_child(crest_box)

	var crest_panel := PanelContainer.new()
	crest_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var crest_style: StyleBoxFlat = UiThemeScript.panel_box(Color(0.14, 0.10, 0.06, 0.96), UiThemeScript.GOLD, 2, 10, 8)
	crest_style.content_margin_left = 14
	crest_style.content_margin_right = 14
	crest_style.content_margin_top = 4
	crest_style.content_margin_bottom = 4
	crest_panel.add_theme_stylebox_override("panel", crest_style)
	crest_box.add_child(crest_panel)

	var title := Label.new()
	title.text = "EMBER BRIDGE"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", UiThemeScript.GOLD_BRIGHT)
	title.add_theme_color_override("font_shadow_color", Color(0.12, 0.05, 0.01, 0.95))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 2)
	crest_panel.add_child(title)

	var chip_panel := PanelContainer.new()
	chip_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var chip_style: StyleBoxFlat = UiThemeScript.panel_box(UiThemeScript.IRON_WELL, UiThemeScript.GOLD_DIM, 1, 6, 4)
	chip_style.content_margin_left = 8
	chip_style.content_margin_right = 8
	chip_style.content_margin_top = 2
	chip_style.content_margin_bottom = 2
	chip_panel.add_theme_stylebox_override("panel", chip_style)
	crest_box.add_child(chip_panel)

	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 5)
	chip_panel.add_child(chip_row)

	_mode_chip_icon = TextureRect.new()
	_mode_chip_icon.texture = UiIconsScript.get_icon("phone", 14, UiThemeScript.GOLD)
	_mode_chip_icon.custom_minimum_size = Vector2(14, 14)
	_mode_chip_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mode_chip_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chip_row.add_child(_mode_chip_icon)

	_mode_badge = Label.new()
	_mode_badge.text = "Direct"
	_mode_badge.add_theme_font_size_override("font_size", 11)
	_mode_badge.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN)
	chip_row.add_child(_mode_badge)

	var settings_btn: Button = UiThemeScript.make_icon_btn("gear", "Settings", false, 44, 24)
	settings_btn.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	settings_btn.pressed.connect(func(): show_screen("settings"))
	head.add_child(settings_btn)

	# Divider
	var div_top := ColorRect.new()
	div_top.color = UiThemeScript.GOLD_DIM
	div_top.custom_minimum_size.y = 1
	col.add_child(div_top)

	# 4 square forged Hero Portrait Cards (CraftPix portraits + 1-word name + corner star)
	_hero_grid = GridContainer.new()
	_hero_grid.columns = 4
	_hero_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_grid.add_theme_constant_override("h_separation", 10)
	_hero_grid.add_theme_constant_override("v_separation", 8)
	col.add_child(_hero_grid)
	for h in HEROES:
		var hid: int = int(h["id"])
		var hb := Button.new()
		hb.text = ""
		hb.tooltip_text = str(h["name"])
		hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hb.custom_minimum_size = Vector2(88, 108)
		hb.pressed.connect(func(): select_hero(hid))

		var card_inner := VBoxContainer.new()
		card_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		card_inner.offset_left = 5
		card_inner.offset_right = -5
		card_inner.offset_top = 5
		card_inner.offset_bottom = -5
		card_inner.add_theme_constant_override("separation", 4)
		hb.add_child(card_inner)

		var portrait_well := PanelContainer.new()
		portrait_well.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait_well.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		portrait_well.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var well_style: StyleBoxFlat = UiThemeScript.panel_box(UiThemeScript.IRON_WELL, Color(0.90, 0.72, 0.36, 0.25), 1, 6, 3)
		well_style.shadow_size = 0
		portrait_well.add_theme_stylebox_override("panel", well_style)
		card_inner.add_child(portrait_well)

		var port := TextureRect.new()
		port.mouse_filter = Control.MOUSE_FILTER_IGNORE
		port.texture = UiIconsScript.hero_portrait(hid)
		port.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		port.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		port.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		port.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		port.size_flags_vertical = Control.SIZE_EXPAND_FILL
		portrait_well.add_child(port)

		var hname := Label.new()
		hname.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hname.text = str(h["name"])
		hname.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hname.add_theme_font_size_override("font_size", 13)
		hname.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN)
		card_inner.add_child(hname)

		var star := TextureRect.new()
		star.mouse_filter = Control.MOUSE_FILTER_IGNORE
		star.texture = UiIconsScript.get_icon("star", 18, UiThemeScript.GOLD_BRIGHT)
		star.custom_minimum_size = Vector2(18, 18)
		star.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		star.offset_left = -22
		star.offset_right = -4
		star.offset_top = 4
		star.offset_bottom = 22
		star.visible = (hid == _selected_hero)
		hb.add_child(star)

		_hero_grid.add_child(hb)
		_hero_buttons.append(hb)
		_hero_stars.append(star)

	# 2x2 Stage Biome Tiles
	var stage_grid := GridContainer.new()
	stage_grid.columns = 2
	stage_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_grid.add_theme_constant_override("h_separation", 8)
	stage_grid.add_theme_constant_override("v_separation", 8)
	col.add_child(stage_grid)
	for st in STAGES:
		var sid: int = int(st["id"])
		var sb := Button.new()
		sb.text = "%d. %s" % [sid + 1, str(st["name"])]
		sb.alignment = HORIZONTAL_ALIGNMENT_LEFT
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.custom_minimum_size = Vector2(0, 44)
		sb.clip_text = true
		sb.tooltip_text = sb.text
		UiThemeScript.set_btn_icon(sb, str(st["icon"]), 20, st["tint"] as Color)
		sb.pressed.connect(func(): select_stage(sid))
		stage_grid.add_child(sb)
		_stage_buttons.append(sb)

	# Bottom CTA row: ember PLAY + forged ROOMS
	var cta_row := HBoxContainer.new()
	cta_row.add_theme_constant_override("separation", 10)
	col.add_child(cta_row)

	_play_cta_btn = Button.new()
	_play_cta_btn.text = "PLAY"
	_play_cta_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_cta_btn.custom_minimum_size = Vector2(0, 48)
	_play_cta_btn.add_theme_font_size_override("font_size", 16)
	UiThemeScript.style_btn(_play_cta_btn, true)
	UiThemeScript.set_btn_icon(_play_cta_btn, "melee", 22, Color.WHITE)
	_play_cta_btn.pressed.connect(func():
		show_screen("playing")
		solo_requested.emit(_selected_stage, _selected_hero)
	)
	cta_row.add_child(_play_cta_btn)

	_rooms_cta_btn = Button.new()
	_rooms_cta_btn.text = "ROOMS"
	_rooms_cta_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rooms_cta_btn.custom_minimum_size = Vector2(0, 48)
	_rooms_cta_btn.add_theme_font_size_override("font_size", 16)
	UiThemeScript.style_btn(_rooms_cta_btn, false)
	UiThemeScript.set_btn_icon(_rooms_cta_btn, "rooms", 22, UiThemeScript.GOLD)
	_rooms_cta_btn.pressed.connect(func():
		show_screen("lobby")
		lobby_action.emit("open", {})
	)
	cta_row.add_child(_rooms_cta_btn)

	_ctrl_cta_btn = Button.new()
	_ctrl_cta_btn.text = "CONTROLLER"
	_ctrl_cta_btn.custom_minimum_size = Vector2(0, 44)
	UiThemeScript.style_btn(_ctrl_cta_btn, true)
	UiThemeScript.set_btn_icon(_ctrl_cta_btn, "gamepad", 20, Color.WHITE)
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
	var is_ctrl: bool = _to_bool(parsed.get("controller", false))
	var room: String = str(parsed.get("room", "")).strip_edges().to_upper()
	if room.length() == 8 and room.is_valid_hex_number(false):
		_prefill_room = room
		_prefill_controller = is_ctrl
		lobby_panel.set_prefill_room(room, is_ctrl)
	if is_ctrl:
		settings_panel.set_play_mode("shared_screen", "controller")
	var safe = parsed.get("safeArea", null)
	if safe is Dictionary:
		apply_safe_area(safe)
	var touch_param: String = str(parsed.get("touchParam", ""))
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
	var mode: String = str(s.get("play_mode", "direct"))
	var role: String = str(s.get("shared_role", "host"))
	touch_controls.set_mode(str(s.get("touch_mode", "auto")))
	lobby_panel.set_mode(mode, role)
	lobby_panel.set_player_name(str(s.get("player_name", "Adventurer")))
	_refresh_picker_styles()
	_refresh_mode_badge()


func _refresh_picker_styles() -> void:
	for i in _hero_buttons.size():
		var btn: Button = _hero_buttons[i] as Button
		var selected: bool = (i == _selected_hero)
		var border: Color = UiThemeScript.GOLD_BRIGHT if selected else UiThemeScript.GOLD_DIM
		var bg: Color = Color(0.24, 0.16, 0.08, 0.96) if selected else UiThemeScript.IRON
		var st: StyleBoxFlat = UiThemeScript.panel_box(bg, border, 3 if selected else 1, 10, 4)
		if selected:
			st.shadow_color = Color(0.95, 0.65, 0.22, 0.55)
			st.shadow_size = 8
		var hv: StyleBoxFlat = st.duplicate() as StyleBoxFlat
		hv.border_color = UiThemeScript.GOLD_BRIGHT
		btn.add_theme_stylebox_override("normal", st)
		btn.add_theme_stylebox_override("hover", hv)
		btn.add_theme_stylebox_override("pressed", hv)
		btn.add_theme_stylebox_override("focus", hv)
		if i < _hero_stars.size():
			var star: TextureRect = _hero_stars[i] as TextureRect
			if star != null:
				star.visible = selected
	for i in _stage_buttons.size():
		var sb: Button = _stage_buttons[i] as Button
		var active: bool = (i == _selected_stage)
		UiThemeScript.style_btn(sb, active, false)
		var st_info: Dictionary = STAGES[i]
		UiThemeScript.set_btn_icon(sb, str(st_info["icon"]), 20, Color.WHITE if active else (st_info["tint"] as Color))


func _refresh_mode_badge() -> void:
	var mode: String = get_play_mode()
	var role: String = get_shared_role()
	if mode == "shared_screen":
		if role == "controller":
			_mode_chip_icon.texture = UiIconsScript.get_icon("gamepad", 14, UiThemeScript.GOLD)
			_mode_badge.text = "Controller"
			_ctrl_cta_btn.show()
		else:
			_mode_chip_icon.texture = UiIconsScript.get_icon("tv", 14, UiThemeScript.GOLD)
			_mode_badge.text = "Shared"
			_ctrl_cta_btn.hide()
	else:
		_mode_chip_icon.texture = UiIconsScript.get_icon("phone", 14, UiThemeScript.GOLD)
		_mode_badge.text = "Direct"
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
	var total: int = maxi(1, arsenal_drawer.get_weapon_count())
	var next_id: int = (_equipped_weapon_id + delta + total) % total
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
	var modal_up: bool = settings_panel.visible or arsenal_drawer.visible or _title_layer.visible or _current_screen == "lobby" or _chat_open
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


func bind_browser_entries(binder: Callable, paster: Callable = Callable()) -> void:
	if lobby_panel != null:
		lobby_panel.bind_browser_entries(binder, paster)
	if settings_panel != null:
		var wants_paster: bool = false
		for m in settings_panel.get_method_list():
			if str(m.get("name", "")) == "bind_browser_entries":
				var args_list: Array = m.get("args", [])
				wants_paster = args_list.size() >= 2
				break
		if wants_paster:
			settings_panel.call("bind_browser_entries", binder, paster)
		else:
			settings_panel.call("bind_browser_entries", binder)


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
	var root_vp: Viewport = get_viewport()
	var v: Vector2 = root_vp.get_visible_rect().size if root_vp != null else size
	if v.x <= 1.0 or v.y <= 1.0:
		v = Vector2(960, 540)
	var is_narrow: bool = v.x < 500.0
	var is_short: bool = v.y <= 420.0
	if _hero_grid != null:
		_hero_grid.columns = 2 if is_narrow else 4
	if _title_col != null:
		_title_col.add_theme_constant_override("separation", 6 if is_short else 8)
	for hb in _hero_buttons:
		var btn: Button = hb as Button
		if btn != null:
			btn.custom_minimum_size = Vector2(80, 90 if is_short else 100)
	for sb in _stage_buttons:
		var sbtn: Button = sb as Button
		if sbtn != null:
			sbtn.custom_minimum_size.y = 38.0 if is_short else 42.0
	if _play_cta_btn != null:
		_play_cta_btn.custom_minimum_size.y = 42.0 if is_short else 46.0
	if _rooms_cta_btn != null:
		_rooms_cta_btn.custom_minimum_size.y = 42.0 if is_short else 46.0
	if _title_card != null:
		var avail_w: float = maxf(260.0, v.x - float(_safe_area["left"]) - float(_safe_area["right"]) - 20.0)
		var avail_h: float = maxf(240.0, v.y - float(_safe_area["top"]) - float(_safe_area["bottom"]) - 16.0)
		var w: float = minf(avail_w, 540.0)
		var h: float = minf(avail_h, 480.0 if is_narrow else 412.0)
		_title_card.size = Vector2(w, h)
		_title_card.position = Vector2(floorf((v.x - w) * 0.5), floorf((v.y - h) * 0.5))
	if hud_overlay != null:
		hud_overlay.set_touch_layout(touch_controls.visible)
