class_name ControllerMode
extends Control

## Dedicated low-battery 60 Hz Phone Controller gamepad UI.
## Rendered when play_mode == "shared_screen" and shared_role == "controller".
## Embeds TouchControls in oversized console-gamepad layout alongside live
## Hero badge, trailing HP bar (#124), Stage/Boss strip, aim indicator,
## quick weapon switcher (< / >), and 60-weapon Arsenal Drawer trigger.

signal prev_weapon_requested()
signal next_weapon_requested()
signal arsenal_requested()
signal chat_toggle_requested()
signal menu_requested()
signal ping_requested()

const TouchControlsScript := preload("res://src/touch_controls.gd")

const BG_OBSIDIAN := Color("0d0a09")
const SURFACE := Color(0.105, 0.090, 0.080, 0.94)
const GOLD := Color("e6b85c")
const GOLD_DIM := Color(0.902, 0.722, 0.361, 0.32)
const EMBER := Color("d86b28")
const HP_RED := Color("c83e37")
const HP_TRAIL := Color("f2c65e")
const TEXT_MAIN := Color("f3ead7")
const TEXT_MUTED := Color("b8aa92")
const HERO_NAMES := ["Knight", "Mage", "Rogue", "Saber"]
const SLOT_COLORS := [Color("e8b954"), Color("68c4d8"), Color("e07b5a"), Color("8cd47e")]
const STAGE_NAMES := ["Verdant Ruins", "Mountain Pass", "Catacomb Depths", "Ember Citadel"]

var touch_controls: Control
var _safe_area := {"top": 0.0, "right": 0.0, "bottom": 0.0, "left": 0.0}
var _hp_target := 1.0
var _hp_trail := 1.0
var _stick_preview := Vector2.ZERO

var _top_bar: MarginContainer
var _hero_badge: Label
var _hp_fill: ColorRect
var _hp_trail_rect: ColorRect
var _hp_label: Label
var _stage_label: Label
var _weapon_bar: PanelContainer
var _weapon_label: Label
var _weapon_swatches: Array = []
var _aim_indicator: Control


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	resized.connect(func(): apply_responsive_layout(size))
	apply_responsive_layout(size)


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = BG_OBSIDIAN
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# Subtle tactile aim indicator in center of gamepad
	_aim_indicator = Control.new()
	_aim_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aim_indicator.draw.connect(_draw_aim_indicator)
	add_child(_aim_indicator)

	# Embedded oversized virtual gamepad
	touch_controls = TouchControlsScript.new()
	touch_controls.set_controller_layout(true)
	touch_controls.set_mode("on")
	touch_controls.input_changed.connect(_on_touch_input_changed)
	add_child(touch_controls)

	# Top status strip
	_top_bar = MarginContainer.new()
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top_bar)

	var top_card := PanelContainer.new()
	top_card.add_theme_stylebox_override("panel", _style_panel(SURFACE, GOLD_DIM, 1, 10))
	_top_bar.add_child(top_card)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	top_card.add_child(top_row)

	var status_col := VBoxContainer.new()
	status_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_col.add_theme_constant_override("separation", 3)
	top_row.add_child(status_col)

	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 8)
	status_col.add_child(meta_row)

	_hero_badge = Label.new()
	_hero_badge.text = "P1 · Knight"
	_hero_badge.add_theme_font_size_override("font_size", 13)
	_hero_badge.add_theme_color_override("font_color", GOLD)
	meta_row.add_child(_hero_badge)

	_stage_label = Label.new()
	_stage_label.text = "Verdant Ruins"
	_stage_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_label.clip_text = true
	_stage_label.add_theme_font_size_override("font_size", 11)
	_stage_label.add_theme_color_override("font_color", TEXT_MUTED)
	meta_row.add_child(_stage_label)

	_hp_label = Label.new()
	_hp_label.text = "100/100"
	_hp_label.add_theme_font_size_override("font_size", 11)
	_hp_label.add_theme_color_override("font_color", TEXT_MAIN)
	meta_row.add_child(_hp_label)

	var hp_bg := ColorRect.new()
	hp_bg.color = Color(0.14, 0.08, 0.08, 0.94)
	hp_bg.custom_minimum_size = Vector2(0, 10)
	hp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_col.add_child(hp_bg)
	_hp_trail_rect = ColorRect.new()
	_hp_trail_rect.color = HP_TRAIL
	_hp_trail_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hp_trail_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_bg.add_child(_hp_trail_rect)
	_hp_fill = ColorRect.new()
	_hp_fill.color = HP_RED
	_hp_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_bg.add_child(_hp_fill)

	var chat_btn := Button.new()
	chat_btn.text = "Chat"
	chat_btn.custom_minimum_size = Vector2(54, 44)
	_style_btn(chat_btn, false)
	chat_btn.pressed.connect(func(): chat_toggle_requested.emit())
	top_row.add_child(chat_btn)

	var menu_btn := Button.new()
	menu_btn.text = "Menu"
	menu_btn.custom_minimum_size = Vector2(54, 44)
	_style_btn(menu_btn, false)
	menu_btn.pressed.connect(func(): menu_requested.emit())
	top_row.add_child(menu_btn)

	# Weapon switcher + Arsenal button
	_weapon_bar = PanelContainer.new()
	_weapon_bar.add_theme_stylebox_override("panel", _style_panel(SURFACE, GOLD_DIM, 1, 10))
	add_child(_weapon_bar)

	var w_row := HBoxContainer.new()
	w_row.add_theme_constant_override("separation", 6)
	_weapon_bar.add_child(w_row)

	var prev_btn := Button.new()
	prev_btn.text = "<"
	prev_btn.custom_minimum_size = Vector2(44, 44)
	_style_btn(prev_btn, false)
	prev_btn.pressed.connect(func(): prev_weapon_requested.emit())
	w_row.add_child(prev_btn)

	var w_col := VBoxContainer.new()
	w_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w_col.custom_minimum_size.x = 126
	w_col.add_theme_constant_override("separation", 3)
	w_row.add_child(w_col)

	_weapon_label = Label.new()
	_weapon_label.text = "#00 Homing"
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_weapon_label.clip_text = true
	_weapon_label.add_theme_font_size_override("font_size", 12)
	_weapon_label.add_theme_color_override("font_color", TEXT_MAIN)
	w_col.add_child(_weapon_label)

	var swatch_row := HBoxContainer.new()
	swatch_row.add_theme_constant_override("separation", 2)
	w_col.add_child(swatch_row)
	for _i in 5:
		var chip := ColorRect.new()
		chip.color = GOLD
		chip.custom_minimum_size = Vector2(10, 6)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		swatch_row.add_child(chip)
		_weapon_swatches.append(chip)

	var next_btn := Button.new()
	next_btn.text = ">"
	next_btn.custom_minimum_size = Vector2(44, 44)
	_style_btn(next_btn, false)
	next_btn.pressed.connect(func(): next_weapon_requested.emit())
	w_row.add_child(next_btn)

	var arsenal_btn := Button.new()
	arsenal_btn.text = "Arsenal"
	arsenal_btn.custom_minimum_size = Vector2(64, 44)
	_style_btn(arsenal_btn, true)
	arsenal_btn.pressed.connect(func(): arsenal_requested.emit())
	w_row.add_child(arsenal_btn)

	var ping_btn := Button.new()
	ping_btn.text = "Ping"
	ping_btn.custom_minimum_size = Vector2(46, 44)
	_style_btn(ping_btn, false)
	ping_btn.pressed.connect(func(): ping_requested.emit())
	w_row.add_child(ping_btn)


func _process(delta: float) -> void:
	if _hp_target >= _hp_trail:
		_hp_trail = _hp_target
	else:
		_hp_trail = maxf(_hp_target, _hp_trail - delta * 0.55)
	if _hp_fill != null:
		_hp_fill.anchor_right = clampf(_hp_target, 0.0, 1.0)
		_hp_trail_rect.anchor_right = clampf(_hp_trail, 0.0, 1.0)


func _on_touch_input_changed(state: Dictionary) -> void:
	_stick_preview = state.get("stick_vec", Vector2.ZERO)
	if _aim_indicator != null:
		_aim_indicator.queue_redraw()
	if bool(state.get("ping", false)):
		ping_requested.emit()


func _draw_aim_indicator() -> void:
	var c := _aim_indicator.size * 0.5
	var r := clampf(minf(_aim_indicator.size.x, _aim_indicator.size.y) * 0.36, 26.0, 48.0)
	_aim_indicator.draw_arc(c, r, 0.0, TAU, 36, Color(0.90, 0.72, 0.36, 0.24), 2.0, true)
	_aim_indicator.draw_line(c + Vector2(-r - 6, 0), c + Vector2(r + 6, 0), Color(0.90, 0.72, 0.36, 0.14), 1.0)
	_aim_indicator.draw_line(c + Vector2(0, -r - 6), c + Vector2(0, r + 6), Color(0.90, 0.72, 0.36, 0.14), 1.0)
	var tip := c + _stick_preview * r * 0.85
	_aim_indicator.draw_line(c, tip, GOLD, 2.5, true)
	_aim_indicator.draw_circle(tip, 6.0, EMBER if _stick_preview.length() > 0.05 else GOLD)


func update_state(state: Dictionary) -> void:
	var slot := clampi(int(state.get("local_slot", 1)), 1, 4)
	var hero := clampi(int(state.get("hero_class", slot - 1)), 0, 3)
	var sc: Color = SLOT_COLORS[slot - 1]
	_hero_badge.text = "P%d · %s" % [slot, HERO_NAMES[hero]]
	_hero_badge.add_theme_color_override("font_color", sc)

	var hp := maxf(0.0, float(state.get("hp", 100.0)))
	var max_hp := maxf(1.0, float(state.get("max_hp", 100.0)))
	_hp_target = clampf(hp / max_hp, 0.0, 1.0)
	var alive := bool(state.get("alive", hp > 0.0))
	if alive:
		_hp_label.text = "%d/%d" % [int(round(hp)), int(round(max_hp))]
	else:
		var respawn_s := float(state.get("respawn_ticks", 0)) / 60.0
		_hp_label.text = "Respawn %.1fs" % maxf(0.0, respawn_s)

	var s_idx := clampi(int(state.get("stage_index", 0)), 0, 3)
	_stage_label.text = str(state.get("stage_name", STAGE_NAMES[s_idx]))

	if state.has("weapon") and state["weapon"] is Dictionary:
		set_weapon_info(state["weapon"])


func set_weapon_info(weapon: Dictionary) -> void:
	var wid := int(weapon.get("id", 0))
	_weapon_label.text = "#%02d %s" % [wid, str(weapon.get("name", "Weapon #%02d" % wid))]
	var colors: Array = weapon.get("colors", [])
	for i in _weapon_swatches.size():
		var chip: ColorRect = _weapon_swatches[i]
		if i < colors.size() and colors[i] is Color:
			chip.color = colors[i]
		elif i < colors.size() and colors[i] is String:
			chip.color = Color(colors[i])
		else:
			chip.color = GOLD if i == 0 else EMBER


func get_input_state() -> Dictionary:
	if touch_controls != null:
		return touch_controls.get_input_state()
	return {"axis": 0.0, "aim_y": 0.0, "jump": false, "melee": false, "fire": false, "ping": false, "flags": 0, "stick_vec": Vector2.ZERO}


func set_blocked(is_blocked: bool) -> void:
	if touch_controls != null:
		touch_controls.set_blocked(is_blocked)


func release_all() -> void:
	if touch_controls != null:
		touch_controls.release_all()


func apply_safe_area(insets: Dictionary) -> void:
	for side in ["top", "right", "bottom", "left"]:
		var raw = insets.get(side, 0.0)
		_safe_area[side] = maxf(0.0, float(raw)) if (raw is int or raw is float) else 0.0
	if touch_controls != null:
		touch_controls.apply_safe_area(_safe_area)
	apply_responsive_layout(size)


func apply_responsive_layout(vp: Vector2) -> void:
	if _top_bar == null:
		return
	var v := vp
	if v.x <= 1.0 or v.y <= 1.0:
		var root_vp := get_viewport()
		v = root_vp.get_visible_rect().size if root_vp != null else Vector2(844, 390)
	var sl := float(_safe_area["left"])
	var sr := float(_safe_area["right"])
	var st := float(_safe_area["top"])
	var is_portrait := v.y > v.x * 1.05

	_top_bar.position = Vector2(sl + 8.0, st + 8.0)
	_top_bar.size = Vector2(maxf(240.0, v.x - sl - sr - 16.0), 62.0)

	var wb_w := clampf(v.x - sl - sr - 16.0, 296.0, 412.0)
	_weapon_bar.size = Vector2(wb_w, 0.0)
	_weapon_bar.reset_size()
	if is_portrait:
		_weapon_bar.position = Vector2(floorf((v.x - _weapon_bar.size.x) * 0.5), st + 82.0)
		_aim_indicator.size = Vector2(128, 128)
		_aim_indicator.position = Vector2(floorf((v.x - 128.0) * 0.5), floorf(v.y * 0.34))
	else:
		_weapon_bar.position = Vector2(floorf((v.x - _weapon_bar.size.x) * 0.5), st + 76.0)
		_aim_indicator.size = Vector2(116, 116)
		_aim_indicator.position = Vector2(floorf((v.x - 116.0) * 0.5), floorf(v.y * 0.44))


func _style_panel(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


func _style_btn(btn: Button, primary: bool) -> void:
	var n := _style_panel(EMBER if primary else BG_OBSIDIAN, GOLD if primary else GOLD_DIM, 1, 8)
	btn.add_theme_stylebox_override("normal", n)
	var h := n.duplicate()
	h.border_color = GOLD
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.add_theme_color_override("font_color", TEXT_MAIN)
