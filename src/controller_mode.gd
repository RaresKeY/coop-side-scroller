class_name ControllerMode
extends Control

## Dedicated low-battery 60 Hz forged Phone Controller gamepad UI.
## Matches ui_ref_mobile_controller bottom half: riveted dark-obsidian plate with
## hammered-gold corner brackets, CraftPix hero portrait + beveled trailing HP bar,
## icon-only Chat & Gear buttons, glowing golden compass aim reticle, compact
## icon-only weapon switcher (< / emblem + gems / > / arsenal / ping), and
## oversized icon-only TouchControls.

signal prev_weapon_requested()
signal next_weapon_requested()
signal arsenal_requested()
signal chat_toggle_requested()
signal menu_requested()
signal ping_requested()

const TouchControlsScript := preload("res://src/touch_controls.gd")
const UiIconsScript := preload("res://src/ui/ui_icons.gd")
const UiThemeScript := preload("res://src/ui/ui_theme.gd")

const SLATE_BG := Color("1c1d20")
const HP_RED := Color("c83e37")
const HP_RED_HI := Color("e2584f")
const HP_TRAIL := Color("f2c65e")
const HERO_NAMES := ["Knight", "Mage", "Rogue", "Saber"]
const SLOT_COLORS := [Color("e8b954"), Color("68c4d8"), Color("e07b5a"), Color("8cd47e")]
const STAGE_NAMES := ["Verdant Ruins", "Mountain Pass", "Catacomb Depths", "Ember Citadel"]

var touch_controls: Control
var _safe_area := {"top": 0.0, "right": 0.0, "bottom": 0.0, "left": 0.0}
var _hp_target := 1.0
var _hp_trail := 1.0
var _stick_preview := Vector2.ZERO

var _skin_plate: Control
var _top_bar: MarginContainer
var _portrait_frame: PanelContainer
var _portrait_rect: TextureRect
var _hero_badge: Label
var _hp_fill: ColorRect
var _hp_trail_rect: ColorRect
var _hp_label: Label
var _stage_label: Label
var _chat_btn: Button
var _menu_btn: Button
var _weapon_bar: PanelContainer
var _prev_btn: Button
var _next_btn: Button
var _arsenal_btn: Button
var _ping_btn: Button
var _weapon_icon_rect: TextureRect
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
	# Riveted dark-obsidian forged gamepad chassis with corner gold brackets
	_skin_plate = Control.new()
	_skin_plate.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_skin_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_skin_plate.draw.connect(_draw_gamepad_chassis)
	add_child(_skin_plate)

	# Glowing golden forged compass aim reticle in center
	_aim_indicator = Control.new()
	_aim_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aim_indicator.draw.connect(_draw_aim_indicator)
	add_child(_aim_indicator)

	# Embedded oversized icon-only virtual gamepad
	touch_controls = TouchControlsScript.new()
	touch_controls.set_controller_layout(true)
	touch_controls.set_mode("on")
	touch_controls.input_changed.connect(_on_touch_input_changed)
	add_child(touch_controls)

	# Top status strip: CraftPix portrait + trailing HP bar + icon-only Chat & Gear
	_top_bar = MarginContainer.new()
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top_bar)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	_top_bar.add_child(top_row)

	var hero_card := PanelContainer.new()
	hero_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_card.add_theme_stylebox_override("panel", UiThemeScript.panel_box(UiThemeScript.OBSIDIAN, UiThemeScript.GOLD_DIM, 2, 10, 6))
	top_row.add_child(hero_card)

	var hero_row := HBoxContainer.new()
	hero_row.add_theme_constant_override("separation", 9)
	hero_card.add_child(hero_row)

	_portrait_frame = PanelContainer.new()
	_portrait_frame.custom_minimum_size = Vector2(38, 38)
	_portrait_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pf_style := StyleBoxFlat.new()
	pf_style.bg_color = UiThemeScript.IRON_WELL
	pf_style.border_color = SLOT_COLORS[0]
	pf_style.set_border_width_all(2)
	pf_style.set_corner_radius_all(6)
	pf_style.content_margin_left = 2
	pf_style.content_margin_right = 2
	pf_style.content_margin_top = 2
	pf_style.content_margin_bottom = 2
	_portrait_frame.add_theme_stylebox_override("panel", pf_style)
	hero_row.add_child(_portrait_frame)

	_portrait_rect = TextureRect.new()
	_portrait_rect.custom_minimum_size = Vector2(32, 32)
	_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_portrait_rect.texture = UiIconsScript.hero_portrait(0)
	_portrait_frame.add_child(_portrait_rect)

	var status_col := VBoxContainer.new()
	status_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_col.alignment = BoxContainer.ALIGNMENT_CENTER
	status_col.add_theme_constant_override("separation", 4)
	hero_row.add_child(status_col)

	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 8)
	status_col.add_child(meta_row)

	_hero_badge = Label.new()
	_hero_badge.text = "P1 · Knight"
	_hero_badge.add_theme_font_size_override("font_size", 12)
	_hero_badge.add_theme_color_override("font_color", SLOT_COLORS[0])
	meta_row.add_child(_hero_badge)

	_stage_label = Label.new()
	_stage_label.text = "Verdant Ruins"
	_stage_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_label.clip_text = true
	_stage_label.add_theme_font_size_override("font_size", 11)
	_stage_label.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
	meta_row.add_child(_stage_label)

	_hp_label = Label.new()
	_hp_label.text = "100/100"
	_hp_label.add_theme_font_size_override("font_size", 11)
	_hp_label.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN)
	meta_row.add_child(_hp_label)

	var hp_frame := Panel.new()
	hp_frame.custom_minimum_size = Vector2(0, 12)
	hp_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hf_style := StyleBoxFlat.new()
	hf_style.bg_color = Color(0.11, 0.075, 0.068, 0.96)
	hf_style.border_color = UiThemeScript.GOLD_DIM
	hf_style.set_border_width_all(1)
	hf_style.set_corner_radius_all(3)
	hp_frame.add_theme_stylebox_override("panel", hf_style)
	status_col.add_child(hp_frame)

	_hp_trail_rect = ColorRect.new()
	_hp_trail_rect.color = HP_TRAIL
	_hp_trail_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hp_trail_rect.offset_left = 1
	_hp_trail_rect.offset_right = -1
	_hp_trail_rect.offset_top = 1
	_hp_trail_rect.offset_bottom = -1
	_hp_trail_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_frame.add_child(_hp_trail_rect)

	_hp_fill = ColorRect.new()
	_hp_fill.color = HP_RED
	_hp_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hp_fill.offset_left = 1
	_hp_fill.offset_right = -1
	_hp_fill.offset_top = 1
	_hp_fill.offset_bottom = -1
	_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hp_frame.add_child(_hp_fill)

	var sheen := ColorRect.new()
	sheen.color = Color(HP_RED_HI.r, HP_RED_HI.g, HP_RED_HI.b, 0.50)
	sheen.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	sheen.offset_bottom = 4
	sheen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hp_fill.add_child(sheen)

	_chat_btn = _make_icon_btn("chat", "Chat", false, 44, UiThemeScript.GOLD_BRIGHT)
	_chat_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chat_btn.pressed.connect(func(): chat_toggle_requested.emit())
	top_row.add_child(_chat_btn)

	_menu_btn = _make_icon_btn("gear", "Menu", false, 44, UiThemeScript.GOLD_BRIGHT)
	_menu_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_menu_btn.pressed.connect(func(): menu_requested.emit())
	top_row.add_child(_menu_btn)

	# Compact forged weapon switcher with icon-only < / > / arsenal / ping
	_weapon_bar = PanelContainer.new()
	_weapon_bar.add_theme_stylebox_override("panel", UiThemeScript.panel_box(UiThemeScript.OBSIDIAN, UiThemeScript.GOLD_DIM, 2, 10, 6))
	add_child(_weapon_bar)

	var w_row := HBoxContainer.new()
	w_row.add_theme_constant_override("separation", 6)
	w_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_weapon_bar.add_child(w_row)

	_prev_btn = _make_icon_btn("chevron_left", "Previous Weapon", false, 44, UiThemeScript.TEXT_MAIN)
	_prev_btn.pressed.connect(func(): prev_weapon_requested.emit())
	w_row.add_child(_prev_btn)

	_weapon_icon_rect = TextureRect.new()
	_weapon_icon_rect.custom_minimum_size = Vector2(26, 26)
	_weapon_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_weapon_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_weapon_icon_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_weapon_icon_rect.texture = UiIconsScript.weapon_icon("spectral", Color("68d8f0"))
	w_row.add_child(_weapon_icon_rect)

	var w_col := VBoxContainer.new()
	w_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w_col.custom_minimum_size.x = 104
	w_col.alignment = BoxContainer.ALIGNMENT_CENTER
	w_col.add_theme_constant_override("separation", 3)
	w_row.add_child(w_col)

	_weapon_label = Label.new()
	_weapon_label.text = "#00 Spectral"
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_weapon_label.clip_text = true
	_weapon_label.add_theme_font_size_override("font_size", 11)
	_weapon_label.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN)
	w_col.add_child(_weapon_label)

	var swatch_row := HBoxContainer.new()
	swatch_row.add_theme_constant_override("separation", 3)
	w_col.add_child(swatch_row)
	for _i in 5:
		var gem := Panel.new()
		gem.custom_minimum_size = Vector2(10, 7)
		gem.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tint_gem(gem, UiThemeScript.GOLD)
		swatch_row.add_child(gem)
		_weapon_swatches.append(gem)

	_next_btn = _make_icon_btn("chevron_right", "Next Weapon", false, 44, UiThemeScript.TEXT_MAIN)
	_next_btn.pressed.connect(func(): next_weapon_requested.emit())
	w_row.add_child(_next_btn)

	_arsenal_btn = _make_icon_btn("arsenal", "Arsenal", true, 44, Color.WHITE)
	_arsenal_btn.pressed.connect(func(): arsenal_requested.emit())
	w_row.add_child(_arsenal_btn)

	_ping_btn = _make_icon_btn("ping", "Ping", false, 44, Color("68d8f0"))
	_ping_btn.pressed.connect(func(): ping_requested.emit())
	w_row.add_child(_ping_btn)


func _tint_gem(gem: Panel, col: Color) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.border_color = col.lightened(0.42)
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	gem.add_theme_stylebox_override("panel", s)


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


func _draw_gamepad_chassis() -> void:
	var w := _skin_plate.size.x
	var h := _skin_plate.size.y
	if w <= 2.0 or h <= 2.0:
		return
	# Obsidian brushed metal plate
	_skin_plate.draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), SLATE_BG, true)
	# Subtle top/bottom recessed iron trim border
	var trim := Color(0.08, 0.075, 0.072, 0.95)
	_skin_plate.draw_rect(Rect2(0, 0, w, 6), trim, true)
	_skin_plate.draw_rect(Rect2(0, h - 6, w, 6), trim, true)
	_skin_plate.draw_rect(Rect2(0, 0, 6, h), trim, true)
	_skin_plate.draw_rect(Rect2(w - 6, 0, 6, h), trim, true)

	# Panel seam lines matching reference gamepad
	var seam_dark := Color(0.05, 0.048, 0.048, 0.85)
	var seam_hi := Color(0.32, 0.32, 0.34, 0.25)
	var mid_y := h * 0.54
	_skin_plate.draw_line(Vector2(14, mid_y), Vector2(w - 14, mid_y), seam_dark, 2.0)
	_skin_plate.draw_line(Vector2(14, mid_y + 2), Vector2(w - 14, mid_y + 2), seam_hi, 1.0)
	_skin_plate.draw_line(Vector2(w * 0.5, mid_y), Vector2(w * 0.5, h - 14), seam_dark, 2.0)
	_skin_plate.draw_line(Vector2(w * 0.5 + 2, mid_y), Vector2(w * 0.5 + 2, h - 14), seam_hi, 1.0)

	# Subtle iron rivets along seams and border
	var rivet_col := Color(0.38, 0.38, 0.40, 0.55)
	for rx in [26.0, w - 26.0]:
		for ry in [mid_y - 10.0, mid_y + 12.0, h * 0.78, h - 24.0]:
			_skin_plate.draw_circle(Vector2(rx, ry), 2.5, seam_dark)
			_skin_plate.draw_circle(Vector2(rx - 0.6, ry - 0.6), 1.6, rivet_col)

	# Outer hammered-gold border frame + 4 bold L-shaped corner brackets
	_skin_plate.draw_rect(Rect2(6, 6, w - 12, h - 12), Color(0.55, 0.42, 0.20, 0.55), false, 2.0)
	var gold := UiThemeScript.GOLD
	var brk := 30.0
	var bw := 4.5
	# Top-left
	_skin_plate.draw_line(Vector2(6, 6), Vector2(6 + brk, 6), gold, bw)
	_skin_plate.draw_line(Vector2(6, 6), Vector2(6, 6 + brk), gold, bw)
	# Top-right
	_skin_plate.draw_line(Vector2(w - 6, 6), Vector2(w - 6 - brk, 6), gold, bw)
	_skin_plate.draw_line(Vector2(w - 6, 6), Vector2(w - 6, 6 + brk), gold, bw)
	# Bottom-left
	_skin_plate.draw_line(Vector2(6, h - 6), Vector2(6 + brk, h - 6), gold, bw)
	_skin_plate.draw_line(Vector2(6, h - 6), Vector2(6, h - 6 - brk), gold, bw)
	# Bottom-right
	_skin_plate.draw_line(Vector2(w - 6, h - 6), Vector2(w - 6 - brk, h - 6), gold, bw)
	_skin_plate.draw_line(Vector2(w - 6, h - 6), Vector2(w - 6, h - 6 - brk), gold, bw)
	for cpt in [Vector2(14, 14), Vector2(w - 14, 14), Vector2(14, h - 14), Vector2(w - 14, h - 14)]:
		_skin_plate.draw_circle(cpt, 2.6, UiThemeScript.GOLD_BRIGHT)


func _draw_aim_indicator() -> void:
	var c := _aim_indicator.size * 0.5
	var r := clampf(minf(_aim_indicator.size.x, _aim_indicator.size.y) * 0.34, 34.0, 56.0)
	var gold := UiThemeScript.GOLD
	var glow := Color(1.0, 0.72, 0.25, 0.22)
	var bright := Color("ffe399")

	# Dark recessed iron bezel with 8 compass teeth
	_aim_indicator.draw_circle(c, r + 10.0, Color(0.06, 0.052, 0.046, 0.92))
	_aim_indicator.draw_arc(c, r + 10.0, 0.0, TAU, 48, Color(0.45, 0.36, 0.22, 0.70), 2.0, true)
	for i in 8:
		var a := float(i) * TAU / 8.0
		var dir := Vector2(cos(a), sin(a))
		var perp := Vector2(-dir.y, dir.x)
		var is_card := (i % 2) == 0
		var spike_len := r + (19.0 if is_card else 12.0)
		var half_w := 7.0 if is_card else 4.2
		var tri := PackedVector2Array([
			c + dir * spike_len,
			c + dir * (r + 1.0) + perp * half_w,
			c + dir * (r + 1.0) - perp * half_w,
		])
		_aim_indicator.draw_colored_polygon(tri, gold if is_card else Color(0.48, 0.38, 0.22, 0.95))

	# Inner glowing amber dial + crosshair reticle
	_aim_indicator.draw_circle(c, r, Color(0.09, 0.072, 0.056, 0.95))
	_aim_indicator.draw_circle(c, r * 0.85, glow)
	_aim_indicator.draw_arc(c, r, 0.0, TAU, 48, gold, 2.4, true)
	_aim_indicator.draw_arc(c, r * 0.70, 0.0, TAU, 40, Color(1.0, 0.78, 0.32, 0.65), 1.6, true)
	_aim_indicator.draw_arc(c, r * 0.36, 0.0, TAU, 28, bright, 1.5, true)

	# 4 glowing crosshair spokes
	for i in 4:
		var a := float(i) * PI * 0.5
		var dir := Vector2(cos(a), sin(a))
		_aim_indicator.draw_line(c + dir * (r * 0.22), c + dir * (r * 0.86), bright, 2.2, true)
	_aim_indicator.draw_circle(c, 3.2, bright)

	# Live stick aim vector overlay
	if _stick_preview.length() > 0.05:
		var tip := c + _stick_preview * r * 0.78
		_aim_indicator.draw_line(c, tip, UiThemeScript.EMBER_BRIGHT, 3.0, true)
		_aim_indicator.draw_circle(tip, 6.0, UiThemeScript.EMBER_BRIGHT)
		_aim_indicator.draw_circle(tip, 3.0, Color.WHITE)


func update_state(state: Dictionary) -> void:
	var slot := clampi(int(state.get("local_slot", 1)), 1, 4)
	var hero := clampi(int(state.get("hero_class", slot - 1)), 0, 3)
	var sc: Color = SLOT_COLORS[slot - 1]
	_hero_badge.text = "P%d · %s" % [slot, HERO_NAMES[hero]]
	_hero_badge.add_theme_color_override("font_color", sc.lightened(0.18))
	if _portrait_rect != null:
		_portrait_rect.texture = UiIconsScript.hero_portrait(hero)
	if _portrait_frame != null:
		var pf_style := _portrait_frame.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
		if pf_style != null:
			pf_style.border_color = sc
			_portrait_frame.add_theme_stylebox_override("panel", pf_style)

	var hp := maxf(0.0, float(state.get("hp", 100.0)))
	var max_hp := maxf(1.0, float(state.get("max_hp", 100.0)))
	_hp_target = clampf(hp / max_hp, 0.0, 1.0)
	var alive := bool(state.get("alive", hp > 0.0))
	if alive:
		_hp_label.text = "%d/%d" % [int(round(hp)), int(round(max_hp))]
	else:
		var respawn_s := float(state.get("respawn_ticks", 0)) / 60.0
		_hp_label.text = "%.1fs" % maxf(0.0, respawn_s)

	var s_idx := clampi(int(state.get("stage_index", 0)), 0, 3)
	_stage_label.text = str(state.get("stage_name", STAGE_NAMES[s_idx]))

	if state.has("weapon") and state["weapon"] is Dictionary:
		set_weapon_info(state["weapon"])


func set_weapon_info(weapon: Dictionary) -> void:
	var wid := int(weapon.get("id", 0))
	var wname := str(weapon.get("name", "Weapon #%02d" % wid))
	var cat_name := str(weapon.get("category_name", weapon.get("category", wname)))
	_weapon_label.text = "#%02d %s" % [wid, wname]
	var colors: Array = weapon.get("colors", [])
	var accent: Color = UiThemeScript.GOLD_BRIGHT
	for i in _weapon_swatches.size():
		var gem: Panel = _weapon_swatches[i]
		var col: Color = UiThemeScript.GOLD if i == 0 else UiThemeScript.EMBER
		if i < colors.size() and colors[i] is Color:
			col = colors[i]
		elif i < colors.size() and colors[i] is String:
			col = Color(colors[i])
		if i == 0:
			accent = col
		_tint_gem(gem, col)
	if _weapon_icon_rect != null:
		_weapon_icon_rect.texture = UiIconsScript.weapon_icon(cat_name, accent)


func get_input_state() -> Dictionary:
	if touch_controls != null:
		return touch_controls.get_input_state()
	return {"axis": 0.0, "aim_y": 0.0, "jump": false, "melee": false, "fire": false, "ping": false, "flags": 0, "stick_vec": Vector2.ZERO}


func get_portrait_texture() -> Texture2D:
	return _portrait_rect.texture if _portrait_rect != null else null


func get_chat_button() -> Button:
	return _chat_btn


func get_menu_button() -> Button:
	return _menu_btn


func get_arsenal_button() -> Button:
	return _arsenal_btn


func get_ping_button() -> Button:
	return _ping_btn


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

	_top_bar.position = Vector2(sl + 14.0, st + 14.0)
	_top_bar.size = Vector2(maxf(240.0, v.x - sl - sr - 28.0), 54.0)

	var wb_w := clampf(v.x - sl - sr - 28.0, 296.0, 412.0)
	_weapon_bar.size = Vector2(wb_w, 0.0)
	_weapon_bar.reset_size()
	if is_portrait:
		var aim_sz := 168.0
		_aim_indicator.size = Vector2(aim_sz, aim_sz)
		_aim_indicator.position = Vector2(floorf((v.x - aim_sz) * 0.5), floorf(v.y * 0.21))
		_weapon_bar.position = Vector2(floorf((v.x - _weapon_bar.size.x) * 0.5), floorf(v.y * 0.50))
	else:
		var aim_sz := 148.0
		_aim_indicator.size = Vector2(aim_sz, aim_sz)
		_aim_indicator.position = Vector2(floorf((v.x - aim_sz) * 0.5), floorf(v.y * 0.22))
		_weapon_bar.position = Vector2(floorf((v.x - _weapon_bar.size.x) * 0.5), floorf(v.y * 0.65))
	if _skin_plate != null:
		_skin_plate.queue_redraw()


func _make_icon_btn(icon_name: String, tooltip: String, primary: bool, sz: int, tint: Color) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.tooltip_text = tooltip
	btn.custom_minimum_size = Vector2(sz, sz)
	btn.icon = UiIconsScript.get_icon(icon_name, 22, tint)
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = false
	UiThemeScript.style_btn(btn, primary, false)
	return btn
