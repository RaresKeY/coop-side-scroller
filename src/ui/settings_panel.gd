class_name SettingsPanel
extends Control

## Non-secret preferences panel (user://settings.json).
## Default play mode is "direct" (play straight on phone/device).
## The playtest key stays strictly in memory and is NEVER persisted.

signal settings_changed(settings: Dictionary)
signal play_mode_changed(play_mode: String, shared_role: String)
signal closed()

const DEFAULT_PATH := "user://settings.json"
const BG_DARK := Color(0.055, 0.050, 0.048, 0.95)
const SURFACE := Color(0.105, 0.090, 0.080, 0.95)
const GOLD := Color("e6b85c")
const GOLD_DIM := Color(0.902, 0.722, 0.361, 0.30)
const EMBER := Color("d86b28")
const TEXT_MAIN := Color("f3ead7")
const TEXT_MUTED := Color("b8aa92")

const FORBIDDEN_KEYS := ["playtest_key", "key", "token", "secret", "password", "authorization", "seat"]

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

var _sheet: PanelContainer
var _mode_direct_btn: Button
var _mode_shared_btn: Button
var _shared_group: VBoxContainer
var _role_host_btn: Button
var _role_ctrl_btn: Button
var _host_p1_check: CheckButton
var _touch_opt: OptionButton
var _shake_check: CheckButton
var _low_flash_check: CheckButton
var _audio_check: CheckButton
var _route_opt: OptionButton
var _name_edit: LineEdit
var _key_edit: LineEdit
var _key_status: Label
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
	backdrop.color = Color(0.02, 0.015, 0.015, 0.65)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			close_panel()
	)
	add_child(backdrop)

	_sheet = PanelContainer.new()
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = BG_DARK
	style.border_color = GOLD_DIM
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	_sheet.add_theme_stylebox_override("panel", style)
	add_child(_sheet)

	var frame := VBoxContainer.new()
	frame.add_theme_constant_override("separation", 10)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sheet.add_child(frame)

	var header := HBoxContainer.new()
	frame.add_child(header)
	var title := Label.new()
	title.text = "Settings"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 19)
	title.add_theme_color_override("font_color", GOLD)
	header.add_child(title)
	var close_top := Button.new()
	close_top.text = "Done"
	close_top.custom_minimum_size = Vector2(72, 44)
	_style_btn(close_top, true)
	close_top.pressed.connect(close_panel)
	header.add_child(close_top)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)

	# Play Mode section
	body.add_child(_section_label("Play Mode"))
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 8)
	body.add_child(mode_row)
	_mode_direct_btn = Button.new()
	_mode_direct_btn.text = "Direct on Device\n(Default)"
	_mode_direct_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_direct_btn.custom_minimum_size = Vector2(0, 52)
	_mode_direct_btn.pressed.connect(func(): set_play_mode("direct", shared_role))
	mode_row.add_child(_mode_direct_btn)

	_mode_shared_btn = Button.new()
	_mode_shared_btn.text = "Shared Screen +\nPhone Controller"
	_mode_shared_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mode_shared_btn.custom_minimum_size = Vector2(0, 52)
	_mode_shared_btn.pressed.connect(func(): set_play_mode("shared_screen", shared_role))
	mode_row.add_child(_mode_shared_btn)

	_shared_group = VBoxContainer.new()
	_shared_group.add_theme_constant_override("separation", 6)
	body.add_child(_shared_group)
	var role_row := HBoxContainer.new()
	role_row.add_theme_constant_override("separation", 8)
	_shared_group.add_child(role_row)
	_role_host_btn = Button.new()
	_role_host_btn.text = "Shared Screen Host"
	_role_host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_role_host_btn.custom_minimum_size = Vector2(0, 44)
	_role_host_btn.pressed.connect(func(): set_play_mode("shared_screen", "host"))
	role_row.add_child(_role_host_btn)
	_role_ctrl_btn = Button.new()
	_role_ctrl_btn.text = "Phone Controller"
	_role_ctrl_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_role_ctrl_btn.custom_minimum_size = Vector2(0, 44)
	_role_ctrl_btn.pressed.connect(func(): set_play_mode("shared_screen", "controller"))
	role_row.add_child(_role_ctrl_btn)

	_host_p1_check = CheckButton.new()
	_host_p1_check.text = "Host plays P1"
	_host_p1_check.custom_minimum_size.y = 44
	_host_p1_check.toggled.connect(func(v: bool):
		if _syncing:
			return
		host_plays_p1 = v
		_commit_change()
	)
	_shared_group.add_child(_host_p1_check)

	# Controls & Accessibility
	body.add_child(_section_label("Controls & Accessibility"))
	var touch_row := HBoxContainer.new()
	touch_row.add_theme_constant_override("separation", 8)
	body.add_child(touch_row)
	var touch_lbl := Label.new()
	touch_lbl.text = "Touch Controls"
	touch_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	touch_lbl.add_theme_color_override("font_color", TEXT_MAIN)
	touch_row.add_child(touch_lbl)
	_touch_opt = OptionButton.new()
	_touch_opt.custom_minimum_size = Vector2(148, 44)
	_touch_opt.add_item("Auto", 0)
	_touch_opt.add_item("Always On", 1)
	_touch_opt.add_item("Off", 2)
	_touch_opt.item_selected.connect(func(idx: int):
		if _syncing:
			return
		touch_mode = ["auto", "on", "off"][clampi(idx, 0, 2)]
		_commit_change()
	)
	touch_row.add_child(_touch_opt)

	_shake_check = CheckButton.new()
	_shake_check.text = "Screen Shake"
	_shake_check.custom_minimum_size.y = 44
	_shake_check.toggled.connect(func(v: bool):
		if _syncing:
			return
		screen_shake = v
		_commit_change()
	)
	body.add_child(_shake_check)

	_low_flash_check = CheckButton.new()
	_low_flash_check.text = "Low-Flash Hits"
	_low_flash_check.custom_minimum_size.y = 44
	_low_flash_check.toggled.connect(func(v: bool):
		if _syncing:
			return
		low_flash = v
		_commit_change()
	)
	body.add_child(_low_flash_check)

	_audio_check = CheckButton.new()
	_audio_check.text = "Audio"
	_audio_check.custom_minimum_size.y = 44
	_audio_check.toggled.connect(func(v: bool):
		if _syncing:
			return
		audio_enabled = v
		_commit_change()
	)
	body.add_child(_audio_check)

	# Network & Identity
	body.add_child(_section_label("Multiplayer & Identity"))
	var route_row := HBoxContainer.new()
	route_row.add_theme_constant_override("separation", 8)
	body.add_child(route_row)
	var route_lbl := Label.new()
	route_lbl.text = "Route"
	route_lbl.add_theme_color_override("font_color", TEXT_MAIN)
	route_row.add_child(route_lbl)
	_route_opt = OptionButton.new()
	_route_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_route_opt.custom_minimum_size.y = 44
	_route_opt.add_item("Direct + Relay fallback", 0)
	_route_opt.add_item("Relay only (test)", 1)
	_route_opt.add_item("Direct only (no relay)", 2)
	_route_opt.add_item("Compatibility (TLS 443)", 3)
	_route_opt.item_selected.connect(func(idx: int):
		if _syncing:
			return
		route_mode = clampi(idx, 0, 3)
		_commit_change()
	)
	route_row.add_child(_route_opt)

	var name_lbl := Label.new()
	name_lbl.text = "Player Name (1–24 chars)"
	name_lbl.add_theme_font_size_override("font_size", 12)
	name_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	body.add_child(name_lbl)
	_name_edit = LineEdit.new()
	_name_edit.max_length = 24
	_name_edit.custom_minimum_size.y = 44
	_name_edit.placeholder_text = "Adventurer"
	_name_edit.text_changed.connect(func(val: String):
		if _syncing:
			return
		var cleaned := _clean_name(val)
		if not cleaned.is_empty():
			player_name = cleaned
			_commit_change()
	)
	body.add_child(_name_edit)

	var key_lbl := Label.new()
	key_lbl.text = "Playtest Key (memory only · never saved)"
	key_lbl.add_theme_font_size_override("font_size", 12)
	key_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	body.add_child(key_lbl)
	_key_edit = LineEdit.new()
	_key_edit.secret = true
	_key_edit.max_length = 128
	_key_edit.custom_minimum_size.y = 44
	_key_edit.placeholder_text = "8–128 characters"
	_key_edit.text_changed.connect(func(val: String):
		if _syncing:
			return
		_playtest_key = val.strip_edges()
		_update_key_status()
		settings_changed.emit(get_settings())
	)
	body.add_child(_key_edit)

	_key_status = Label.new()
	_key_status.add_theme_font_size_override("font_size", 11)
	_key_status.add_theme_color_override("font_color", TEXT_MUTED)
	body.add_child(_key_status)


func _section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", GOLD)
	return lbl


func _style_btn(btn: Button, active: bool) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = EMBER if active else SURFACE
	n.border_color = GOLD if active else GOLD_DIM
	n.set_border_width_all(2 if active else 1)
	n.set_corner_radius_all(8)
	n.content_margin_left = 10
	n.content_margin_right = 10
	n.content_margin_top = 6
	n.content_margin_bottom = 6
	btn.add_theme_stylebox_override("normal", n)
	var h := n.duplicate()
	h.border_color = GOLD
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.add_theme_color_override("font_color", TEXT_MAIN)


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
	_style_btn(_mode_direct_btn, play_mode == "direct")
	_style_btn(_mode_shared_btn, play_mode == "shared_screen")
	_shared_group.visible = play_mode == "shared_screen"
	_style_btn(_role_host_btn, shared_role == "host")
	_style_btn(_role_ctrl_btn, shared_role == "controller")
	_host_p1_check.button_pressed = host_plays_p1
	_touch_opt.selected = maxi(0, ["auto", "on", "off"].find(touch_mode))
	_shake_check.button_pressed = screen_shake
	_low_flash_check.button_pressed = low_flash
	_audio_check.button_pressed = audio_enabled
	_route_opt.selected = clampi(route_mode, 0, 3)
	if _name_edit.text != player_name:
		_name_edit.text = player_name
	if _key_edit.text != _playtest_key:
		_key_edit.text = _playtest_key
	_update_key_status()
	_syncing = false


func _update_key_status() -> void:
	if _key_status == null:
		return
	var len := _playtest_key.length()
	if len == 0:
		_key_status.text = "Optional for Solo. Required for Private Rooms (not saved)."
	elif len < 8:
		_key_status.text = "Key too short (%d/8 min chars)." % len
	else:
		_key_status.text = "Key ready in memory (%d chars · never written to disk)." % len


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
	# Memory-only; deliberately never calls save_settings().
	_playtest_key = value.strip_edges().left(128)
	if _key_edit != null:
		_syncing = true
		_key_edit.text = _playtest_key
		_syncing = false
		_update_key_status()


func bind_browser_entries(binder: Callable) -> void:
	if not binder.is_valid():
		return
	if _name_edit != null:
		binder.call(_name_edit, "Your player name", 24, false, Callable())
	if _key_edit != null:
		binder.call(_key_edit, "Private playtest key", 128, true, Callable())


func get_playtest_key() -> String:
	return _playtest_key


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
	var w := clampf(v.x - 24.0, 260.0, 520.0)
	var h := clampf(v.y - 24.0, 240.0, 620.0)
	_sheet.size = Vector2(w, h)
	_sheet.position = Vector2(floorf((v.x - w) * 0.5), floorf((v.y - h) * 0.5))
