class_name SettingsPanel
extends Control

## Forged icon-first Settings sheet (user://settings.json).
## Matches the Settings imagegen reference:
## - Header: gear icon + SETTINGS + ember icon-only check Done button
## - 2 large forged Play Mode cards (Direct phone vs Shared TV + compact Host/Controller row)
## - 2x2 icon toggle tile grid (Audio, Shake, Low Flash, Touch · Auto|On|Off)
## - Shield icon + segmented route pills (Auto, Relay, TLS, Direct)
## - User icon + Player Name input + 1-tap Paste icon button
## Playtest key stays strictly memory-only (managed by Key Gate) and is NEVER persisted.

signal settings_changed(settings: Dictionary)
signal play_mode_changed(play_mode: String, shared_role: String)
signal closed()

const UiIconsScript := preload("res://src/ui/ui_icons.gd")
const UiThemeScript := preload("res://src/ui/ui_theme.gd")

const DEFAULT_PATH := "user://settings.json"
const FORBIDDEN_KEYS := ["playtest_key", "key", "token", "secret", "password", "authorization", "seat"]
const ROUTE_PILLS := [
	{"mode": 0, "label": "Auto"},
	{"mode": 1, "label": "Relay"},
	{"mode": 3, "label": "TLS"},
	{"mode": 2, "label": "Direct"},
]

var settings_path := DEFAULT_PATH
var play_mode := "direct" # "direct" (default) | "shared_screen"
var shared_role := "host" # "host" | "controller"
var host_plays_p1 := true
var touch_mode := "auto" # "auto" | "on" | "off"
var screen_shake := true
var low_flash := false
var audio_enabled := true
var route_mode := 0 # 0=Direct+Relay, 1=Relay only, 2=Direct only, 3=TLS 443
var player_name := "Adventurer"
var hero_class := 0
var stage_index := 0

# Memory-only — never saved to disk or localStorage.
var _playtest_key := ""
var _browser_paster: Callable = Callable()

var _sheet: PanelContainer
var _done_btn: Button
var _mode_direct_btn: Button
var _mode_direct_icon: TextureRect
var _mode_direct_lbl: Label
var _mode_shared_btn: Button
var _mode_shared_icon: TextureRect
var _mode_shared_lbl: Label
var _shared_group: VBoxContainer
var _role_host_btn: Button
var _role_ctrl_btn: Button
var _host_p1_btn: Button
var _audio_btn: Button
var _shake_btn: Button
var _low_flash_btn: Button
var _touch_btn: Button
var _touch_badge_lbl: Label
var _route_buttons: Dictionary = {} # route_mode int -> Button
var _name_edit: LineEdit
var _paste_name_btn: Button
var _syncing := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	load_settings(settings_path)
	_build_ui()
	_sync_ui_from_state()
	resized.connect(func(): apply_responsive_layout(size))
	apply_responsive_layout(size)
	hide()


func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.015, 0.015, 0.68)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			close_panel()
	)
	add_child(backdrop)

	_sheet = PanelContainer.new()
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	_sheet.add_theme_stylebox_override("panel", UiThemeScript.panel_box(UiThemeScript.OBSIDIAN, UiThemeScript.GOLD, 2, 6, 16))
	_attach_corner_brackets(_sheet)
	add_child(_sheet)

	var frame := VBoxContainer.new()
	frame.add_theme_constant_override("separation", 12)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sheet.add_child(frame)

	# Header: gear icon + SETTINGS + ember icon-only check Done button
	var header_pad := MarginContainer.new()
	header_pad.add_theme_constant_override("margin_left", 6)
	header_pad.add_theme_constant_override("margin_right", 6)
	header_pad.add_theme_constant_override("margin_top", 2)
	frame.add_child(header_pad)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	header_pad.add_child(header)

	var gear_icon := TextureRect.new()
	gear_icon.custom_minimum_size = Vector2(24, 24)
	gear_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	gear_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	gear_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gear_icon.texture = UiIconsScript.get_icon("gear", 26, UiThemeScript.GOLD_BRIGHT)
	header.add_child(gear_icon)

	var title := Label.new()
	title.text = "SETTINGS"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", UiThemeScript.GOLD_BRIGHT)
	header.add_child(title)

	_done_btn = Button.new()
	_done_btn.text = ""
	_done_btn.tooltip_text = "Done"
	_done_btn.custom_minimum_size = Vector2(44, 44)
	_done_btn.icon = UiIconsScript.get_icon("check", 24, Color.WHITE)
	_done_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_done_btn.expand_icon = false
	UiThemeScript.style_btn(_done_btn, true, false)
	_done_btn.pressed.connect(close_panel)
	header.add_child(_done_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	scroll.add_child(body)

	# Play Mode: 2 large forged icon-led cards
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 10)
	body.add_child(mode_row)

	var direct_parts := _make_mode_card("phone", "Direct")
	_mode_direct_btn = direct_parts["btn"]
	_mode_direct_icon = direct_parts["icon"]
	_mode_direct_lbl = direct_parts["label"]
	_mode_direct_btn.pressed.connect(func(): set_play_mode("direct", shared_role))
	mode_row.add_child(_mode_direct_btn)

	var shared_parts := _make_mode_card("tv", "Shared")
	_mode_shared_btn = shared_parts["btn"]
	_mode_shared_icon = shared_parts["icon"]
	_mode_shared_lbl = shared_parts["label"]
	_mode_shared_btn.pressed.connect(func(): set_play_mode("shared_screen", shared_role))
	mode_row.add_child(_mode_shared_btn)

	# Compact Host / Controller sub-row when Shared selected
	_shared_group = VBoxContainer.new()
	_shared_group.add_theme_constant_override("separation", 6)
	body.add_child(_shared_group)
	var role_row := HBoxContainer.new()
	role_row.add_theme_constant_override("separation", 8)
	_shared_group.add_child(role_row)

	_role_host_btn = Button.new()
	_role_host_btn.text = "Host"
	_role_host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_role_host_btn.custom_minimum_size = Vector2(0, 44)
	_role_host_btn.icon = UiIconsScript.get_icon("tv", 18, UiThemeScript.GOLD)
	_role_host_btn.add_theme_constant_override("h_separation", 6)
	_role_host_btn.pressed.connect(func(): set_play_mode("shared_screen", "host"))
	role_row.add_child(_role_host_btn)

	_role_ctrl_btn = Button.new()
	_role_ctrl_btn.text = "Controller"
	_role_ctrl_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_role_ctrl_btn.custom_minimum_size = Vector2(0, 44)
	_role_ctrl_btn.icon = UiIconsScript.get_icon("gamepad", 18, UiThemeScript.GOLD)
	_role_ctrl_btn.add_theme_constant_override("h_separation", 6)
	_role_ctrl_btn.pressed.connect(func(): set_play_mode("shared_screen", "controller"))
	role_row.add_child(_role_ctrl_btn)

	_host_p1_btn = Button.new()
	_host_p1_btn.text = "Host plays P1"
	_host_p1_btn.custom_minimum_size = Vector2(0, 40)
	_host_p1_btn.toggle_mode = true
	_host_p1_btn.pressed.connect(func():
		if _syncing:
			return
		host_plays_p1 = not host_plays_p1
		_sync_ui_from_state()
		_commit_change()
	)
	_shared_group.add_child(_host_p1_btn)

	# 2x2 Icon Toggle Tile Grid
	var tile_grid := GridContainer.new()
	tile_grid.columns = 2
	tile_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile_grid.add_theme_constant_override("h_separation", 10)
	tile_grid.add_theme_constant_override("v_separation", 10)
	body.add_child(tile_grid)

	_audio_btn = _make_toggle_tile("sound_on", "Audio")
	_audio_btn.pressed.connect(func():
		audio_enabled = not audio_enabled
		_sync_ui_from_state()
		_commit_change()
	)
	tile_grid.add_child(_audio_btn)

	_shake_btn = _make_toggle_tile("shake", "Shake")
	_shake_btn.pressed.connect(func():
		screen_shake = not screen_shake
		_sync_ui_from_state()
		_commit_change()
	)
	tile_grid.add_child(_shake_btn)

	_low_flash_btn = _make_toggle_tile("low_flash", "Low Flash")
	_low_flash_btn.pressed.connect(func():
		low_flash = not low_flash
		_sync_ui_from_state()
		_commit_change()
	)
	tile_grid.add_child(_low_flash_btn)

	_touch_btn = _make_touch_cycle_tile()
	_touch_btn.pressed.connect(func():
		var order := ["auto", "on", "off"]
		var next_idx := (order.find(touch_mode) + 1) % order.size()
		touch_mode = order[next_idx]
		_sync_ui_from_state()
		_commit_change()
	)
	tile_grid.add_child(_touch_btn)

	# Compact shield icon + segmented route pills
	var route_bar := PanelContainer.new()
	route_bar.add_theme_stylebox_override("panel", _forged_well(UiThemeScript.GOLD_DIM, 1, 8, 6))
	body.add_child(route_bar)

	var route_row := HBoxContainer.new()
	route_row.add_theme_constant_override("separation", 6)
	route_bar.add_child(route_row)

	var shield_icon := TextureRect.new()
	shield_icon.custom_minimum_size = Vector2(22, 22)
	shield_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shield_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	shield_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	shield_icon.texture = UiIconsScript.get_icon("shield", 22, UiThemeScript.GOLD)
	route_row.add_child(shield_icon)

	for pill in ROUTE_PILLS:
		var rm := int(pill["mode"])
		var pbtn := Button.new()
		pbtn.text = str(pill["label"])
		pbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pbtn.custom_minimum_size = Vector2(0, 38)
		pbtn.add_theme_font_size_override("font_size", 12)
		pbtn.pressed.connect(func():
			route_mode = rm
			_sync_ui_from_state()
			_commit_change()
		)
		route_row.add_child(pbtn)
		_route_buttons[rm] = pbtn

	# Compact user icon + player name input + 1-tap paste icon button
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	body.add_child(name_row)

	var user_icon := TextureRect.new()
	user_icon.custom_minimum_size = Vector2(22, 22)
	user_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	user_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	user_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	user_icon.texture = UiIconsScript.get_icon("user", 22, UiThemeScript.GOLD)
	name_row.add_child(user_icon)

	_name_edit = LineEdit.new()
	_name_edit.max_length = 24
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.custom_minimum_size = Vector2(0, 44)
	_name_edit.placeholder_text = "Player name"
	UiThemeScript.style_input(_name_edit)
	_name_edit.text_changed.connect(func(val: String):
		if _syncing:
			return
		var cleaned := _clean_name(val)
		if not cleaned.is_empty():
			player_name = cleaned
			_commit_change()
	)
	name_row.add_child(_name_edit)

	_paste_name_btn = Button.new()
	_paste_name_btn.text = ""
	_paste_name_btn.tooltip_text = "Paste name"
	_paste_name_btn.custom_minimum_size = Vector2(44, 44)
	_paste_name_btn.icon = UiIconsScript.get_icon("paste", 20, UiThemeScript.GOLD_BRIGHT)
	_paste_name_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_paste_name_btn.expand_icon = false
	UiThemeScript.style_btn(_paste_name_btn, false, false)
	_paste_name_btn.pressed.connect(_on_paste_name_pressed)
	name_row.add_child(_paste_name_btn)


func _make_mode_card(icon_name: String, label_text: String) -> Dictionary:
	var btn := Button.new()
	btn.text = ""
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 86)

	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 6)
	btn.add_child(col)

	var icon_rect := TextureRect.new()
	icon_rect.custom_minimum_size = Vector2(30, 30)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_rect.texture = UiIconsScript.get_icon(icon_name, 32, UiThemeScript.TEXT_MAIN)
	col.add_child(icon_rect)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN)
	col.add_child(lbl)

	return {"btn": btn, "icon": icon_rect, "label": lbl}


func _make_toggle_tile(icon_name: String, label_text: String) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 50)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.icon = UiIconsScript.get_icon(icon_name, 22, UiThemeScript.GOLD)
	btn.add_theme_constant_override("h_separation", 10)
	btn.add_theme_font_size_override("font_size", 13)
	return btn


func _make_touch_cycle_tile() -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 50)
	btn.tooltip_text = "Touch · Auto / On / Off"

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 10
	row.offset_right = -10
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	btn.add_child(row)

	var icon_rect := TextureRect.new()
	icon_rect.custom_minimum_size = Vector2(20, 20)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_rect.texture = UiIconsScript.get_icon("touch", 22, UiThemeScript.GOLD_BRIGHT)
	row.add_child(icon_rect)

	var lbl := Label.new()
	lbl.text = "Touch"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN)
	row.add_child(lbl)

	var badge_frame := PanelContainer.new()
	badge_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bs := StyleBoxFlat.new()
	bs.bg_color = UiThemeScript.GOLD
	bs.set_corner_radius_all(4)
	bs.content_margin_left = 6
	bs.content_margin_right = 6
	bs.content_margin_top = 2
	bs.content_margin_bottom = 2
	badge_frame.add_theme_stylebox_override("panel", bs)
	row.add_child(badge_frame)

	_touch_badge_lbl = Label.new()
	_touch_badge_lbl.text = "Auto"
	_touch_badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_badge_lbl.add_theme_font_size_override("font_size", 10)
	_touch_badge_lbl.add_theme_color_override("font_color", Color(0.12, 0.08, 0.03, 1.0))
	badge_frame.add_child(_touch_badge_lbl)

	return btn


func _style_toggle_tile(btn: Button, is_on: bool, icon_name: String) -> void:
	var bg := Color(0.24, 0.175, 0.085, 0.96) if is_on else Color(0.105, 0.118, 0.135, 0.92)
	var border := UiThemeScript.GOLD if is_on else Color(0.45, 0.50, 0.56, 0.48)
	var n := UiThemeScript.panel_box(bg, border, 2 if is_on else 1, 8, 10)
	n.shadow_size = 3
	n.shadow_offset = Vector2(0, 2)
	var h := n.duplicate()
	h.bg_color = bg.lightened(0.08)
	h.border_color = UiThemeScript.GOLD_BRIGHT
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.add_theme_stylebox_override("focus", h)
	btn.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN if is_on else UiThemeScript.TEXT_MUTED)
	btn.icon = UiIconsScript.get_icon(icon_name, 22, UiThemeScript.GOLD_BRIGHT if is_on else Color("7b8594"))


func _on_paste_name_pressed() -> void:
	if _name_edit == null:
		return
	var on_commit := func(val: String):
		var cleaned := _clean_name(val.left(24))
		if not cleaned.is_empty():
			player_name = cleaned
			_sync_ui_from_state()
			_commit_change()
	if _browser_paster.is_valid():
		_browser_paster.call(_name_edit, 24, on_commit)
		return
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		var raw := DisplayServer.clipboard_get().strip_edges().left(24)
		if raw.is_empty():
			_name_edit.grab_focus()
			return
		on_commit.call(raw)


func _clean_name(value: String) -> String:
	var text := value.strip_edges()
	if text.is_empty() or text.length() > 24:
		return ""
	for i in text.length():
		var code := text.unicode_at(i)
		if code < 32 or (code >= 127 and code < 160) or (code >= 0x202a and code <= 0x202e) or (code >= 0x2066 and code <= 0x2069):
			return ""
	return text


func _sync_ui_from_state() -> void:
	if _mode_direct_btn == null:
		return
	_syncing = true
	var is_direct := play_mode == "direct"
	UiThemeScript.style_btn(_mode_direct_btn, is_direct, false)
	UiThemeScript.style_btn(_mode_shared_btn, not is_direct, false)
	_mode_direct_icon.texture = UiIconsScript.get_icon("phone", 32, Color.WHITE if is_direct else UiThemeScript.TEXT_MUTED)
	_mode_direct_lbl.add_theme_color_override("font_color", Color.WHITE if is_direct else UiThemeScript.TEXT_MUTED)
	_mode_shared_icon.texture = UiIconsScript.get_icon("tv", 32, Color.WHITE if not is_direct else UiThemeScript.TEXT_MUTED)
	_mode_shared_lbl.add_theme_color_override("font_color", Color.WHITE if not is_direct else UiThemeScript.TEXT_MUTED)

	_shared_group.visible = not is_direct
	UiThemeScript.style_btn(_role_host_btn, false, shared_role == "host")
	UiThemeScript.style_btn(_role_ctrl_btn, false, shared_role == "controller")
	_host_p1_btn.button_pressed = host_plays_p1
	_style_toggle_tile(_host_p1_btn, host_plays_p1, "check" if host_plays_p1 else "close")

	_style_toggle_tile(_audio_btn, audio_enabled, "sound_on" if audio_enabled else "sound_off")
	_style_toggle_tile(_shake_btn, screen_shake, "shake")
	_style_toggle_tile(_low_flash_btn, low_flash, "low_flash")

	var touch_on := touch_mode != "off"
	var t_bg := Color(0.24, 0.175, 0.085, 0.96) if touch_on else Color(0.105, 0.118, 0.135, 0.92)
	var t_border := UiThemeScript.GOLD if touch_on else Color(0.45, 0.50, 0.56, 0.48)
	var tn := UiThemeScript.panel_box(t_bg, t_border, 2 if touch_on else 1, 8, 8)
	_touch_btn.add_theme_stylebox_override("normal", tn)
	var th := tn.duplicate()
	th.border_color = UiThemeScript.GOLD_BRIGHT
	_touch_btn.add_theme_stylebox_override("hover", th)
	_touch_btn.add_theme_stylebox_override("pressed", th)
	var mode_label := "Auto" if touch_mode == "auto" else ("On" if touch_mode == "on" else "Off")
	_touch_badge_lbl.text = mode_label
	_touch_btn.tooltip_text = "Touch · %s" % mode_label

	for rm in _route_buttons:
		var rbtn: Button = _route_buttons[rm]
		var r_active := int(rm) == route_mode
		if r_active:
			UiThemeScript.style_btn(rbtn, true, false)
		else:
			var flat := StyleBoxFlat.new()
			flat.bg_color = Color(0, 0, 0, 0)
			flat.set_corner_radius_all(6)
			rbtn.add_theme_stylebox_override("normal", flat)
			var fh := StyleBoxFlat.new()
			fh.bg_color = Color(1, 1, 1, 0.08)
			fh.set_corner_radius_all(6)
			rbtn.add_theme_stylebox_override("hover", fh)
			rbtn.add_theme_stylebox_override("pressed", fh)
			rbtn.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)

	if _name_edit.text != player_name:
		_name_edit.text = player_name
	_syncing = false


func _commit_change() -> void:
	save_settings(settings_path)
	settings_changed.emit(get_settings())


func set_play_mode(new_mode: String, new_role: String = "host") -> void:
	var m := "shared_screen" if new_mode == "shared_screen" else "direct"
	var r := "controller" if new_role == "controller" else "host"
	var changed := (play_mode != m) or (shared_role != r)
	play_mode = m
	shared_role = r
	_sync_ui_from_state()
	if changed:
		save_settings(settings_path)
		play_mode_changed.emit(play_mode, shared_role)
		settings_changed.emit(get_settings())


func set_playtest_key(value: String) -> void:
	# Memory-only; deliberately never calls save_settings() or persists.
	_playtest_key = value.strip_edges().left(128)


func bind_browser_entries(binder: Callable, paster: Callable = Callable()) -> void:
	_browser_paster = paster
	if not binder.is_valid():
		return
	if _name_edit != null:
		binder.call(_name_edit, "Your player name", 24, false, Callable())


func get_playtest_key() -> String:
	return _playtest_key


func get_done_button() -> Button:
	return _done_btn


func get_audio_button() -> Button:
	return _audio_btn


func get_shake_button() -> Button:
	return _shake_btn


func get_low_flash_button() -> Button:
	return _low_flash_btn


func get_touch_button() -> Button:
	return _touch_btn


func get_route_button(rm: int) -> Button:
	return _route_buttons.get(rm, null)


func get_paste_name_button() -> Button:
	return _paste_name_btn


func get_settings() -> Dictionary:
	return {
		"play_mode": play_mode,
		"shared_role": shared_role,
		"host_plays_p1": host_plays_p1,
		"touch_mode": touch_mode,
		"screen_shake": screen_shake,
		"low_flash": low_flash,
		"audio_enabled": audio_enabled,
		"route_mode": route_mode,
		"player_name": player_name,
		"hero_class": hero_class,
		"stage_index": stage_index,
		"has_playtest_key": _playtest_key.length() >= 8,
	}


func get_persisted_dict() -> Dictionary:
	return {
		"play_mode": play_mode,
		"shared_role": shared_role,
		"host_plays_p1": host_plays_p1,
		"touch_mode": touch_mode,
		"screen_shake": screen_shake,
		"low_flash": low_flash,
		"audio_enabled": audio_enabled,
		"route_mode": route_mode,
		"player_name": player_name,
		"hero_class": hero_class,
		"stage_index": stage_index,
	}


func save_settings(path: String = "") -> bool:
	var target := settings_path if path.is_empty() else path
	var data := get_persisted_dict()
	for bad in FORBIDDEN_KEYS:
		data.erase(bad)
	var f := FileAccess.open(target, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true


func load_settings(path: String = "") -> bool:
	var target := settings_path if path.is_empty() else path
	if not FileAccess.file_exists(target):
		return false
	var f := FileAccess.open(target, FileAccess.READ)
	if f == null:
		return false
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	if not parsed is Dictionary:
		return false
	var m := str(parsed.get("play_mode", "direct"))
	play_mode = "shared_screen" if m == "shared_screen" else "direct"
	var r := str(parsed.get("shared_role", "host"))
	shared_role = "controller" if r == "controller" else "host"
	host_plays_p1 = bool(parsed.get("host_plays_p1", true))
	var tm := str(parsed.get("touch_mode", "auto"))
	touch_mode = tm if tm in ["auto", "on", "off"] else "auto"
	screen_shake = bool(parsed.get("screen_shake", true))
	low_flash = bool(parsed.get("low_flash", false))
	audio_enabled = bool(parsed.get("audio_enabled", true))
	route_mode = clampi(int(parsed.get("route_mode", 0)), 0, 3)
	var cleaned_name := _clean_name(str(parsed.get("player_name", "Adventurer")))
	if not cleaned_name.is_empty():
		player_name = cleaned_name
	hero_class = clampi(int(parsed.get("hero_class", 0)), 0, 3)
	stage_index = clampi(int(parsed.get("stage_index", 0)), 0, 3)
	# Never restore any secret key even if a file was manually edited.
	_playtest_key = ""
	_sync_ui_from_state()
	return true


func open_panel() -> void:
	_sync_ui_from_state()
	apply_responsive_layout(size)
	show()


func close_panel() -> void:
	if visible:
		hide()
		closed.emit()


func apply_responsive_layout(vp: Vector2) -> void:
	if _sheet == null:
		return
	var v := vp
	if v.x <= 1.0 or v.y <= 1.0:
		var root_vp := get_viewport()
		v = root_vp.get_visible_rect().size if root_vp != null else Vector2(960, 540)
	var w := clampf(v.x - 24.0, 268.0, 440.0)
	var h := clampf(v.y - 24.0, 240.0, 460.0)
	_sheet.size = Vector2(w, h)
	_sheet.position = Vector2(floorf((v.x - w) * 0.5), floorf((v.y - h) * 0.5))


func _forged_well(border: Color, bw: int, radius: int, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = UiThemeScript.IRON_WELL
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s


func _attach_corner_brackets(panel: Control) -> void:
	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(func():
		var ox := -overlay.position.x
		var oy := -overlay.position.y
		var w := panel.size.x
		var h := panel.size.y
		var m := 2.0
		var b := 12.0
		var col := UiThemeScript.GOLD_BRIGHT
		overlay.draw_line(Vector2(ox + m, oy + m), Vector2(ox + b, oy + m), col, 2.5)
		overlay.draw_line(Vector2(ox + m, oy + m), Vector2(ox + m, oy + b), col, 2.5)
		overlay.draw_line(Vector2(ox + w - m, oy + m), Vector2(ox + w - b, oy + m), col, 2.5)
		overlay.draw_line(Vector2(ox + w - m, oy + m), Vector2(ox + w - m, oy + b), col, 2.5)
		overlay.draw_line(Vector2(ox + m, oy + h - m), Vector2(ox + b, oy + h - m), col, 2.5)
		overlay.draw_line(Vector2(ox + m, oy + h - m), Vector2(ox + m, oy + h - b), col, 2.5)
		overlay.draw_line(Vector2(ox + w - m, oy + h - m), Vector2(ox + w - b, oy + h - m), col, 2.5)
		overlay.draw_line(Vector2(ox + w - m, oy + h - m), Vector2(ox + w - m, oy + h - b), col, 2.5)
		for pt in [Vector2(ox + 6, oy + 6), Vector2(ox + w - 6, oy + 6), Vector2(ox + 6, oy + h - 6), Vector2(ox + w - 6, oy + h - 6)]:
			overlay.draw_circle(pt, 1.8, col)
	)
	panel.add_child(overlay)
