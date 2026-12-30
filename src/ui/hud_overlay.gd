class_name HudOverlay
extends Control

## Compact dark-ember-and-gold gameplay HUD:
## - Party strip (P1-P4 HP with trailing gold drain #124, alive/respawn timer #89)
## - Stage name + Boss trailing gold HP bar (#124) + Poise/Stagger bar (#10)
## - Equipped weapon quick bar (< / > + Arsenal trigger)
## - Menu/Settings + Chat buttons with unread badge (>= 44x44 touch targets)

signal prev_weapon_requested()
signal next_weapon_requested()
signal arsenal_requested()
signal chat_toggle_requested()
signal menu_requested()

const BG_PLATE := Color(0.055, 0.050, 0.048, 0.72)
const GOLD := Color("e6b85c")
const GOLD_DIM := Color(0.902, 0.722, 0.361, 0.30)
const EMBER := Color("d86b28")
const HP_RED := Color("c83e37")
const HP_TRAIL := Color("f2c65e")
const POISE_AMBER := Color("d98c2b")
const TEXT_MAIN := Color("f3ead7")
const TEXT_MUTED := Color("b8aa92")
const SLOT_COLORS := [Color("e8b954"), Color("68c4d8"), Color("e07b5a"), Color("8cd47e")]
const HERO_TAGS := ["KNT", "MAG", "ROG", "SBR"]
const STAGE_NAMES := ["Verdant Ruins", "Mountain Pass", "Catacomb Depths", "Ember Citadel"]

var _safe_area := {"top": 0.0, "right": 0.0, "bottom": 0.0, "left": 0.0}
var _touch_layout := false
var _unread_chat := 0

# Trailing bar values (#124)
var _player_trail := [1.0, 1.0, 1.0, 1.0]
var _player_target := [1.0, 1.0, 1.0, 1.0]
var _boss_trail := 1.0
var _boss_target := 1.0

var _party_box: HBoxContainer
var _seat_widgets: Array = []
var _stage_panel: PanelContainer
var _stage_lbl: Label
var _stage_prog_lbl: Label
var _boss_box: VBoxContainer
var _boss_name_lbl: Label
var _boss_hp_fill: ColorRect
var _boss_hp_trail: ColorRect
var _boss_poise_fill: ColorRect
var _boss_poise_bg: ColorRect
var _actions_box: HBoxContainer
var _chat_btn: Button
var _unread_badge: Label
var _menu_btn: Button
var _weapon_bar: PanelContainer
var _weapon_prev_btn: Button
var _weapon_next_btn: Button
var _weapon_name_lbl: Label
var _weapon_swatches: Array = []
var _arsenal_btn: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	resized.connect(func(): apply_responsive_layout(size))
	apply_responsive_layout(size)


func _build_ui() -> void:
	# Top-left: compact P1-P4 party strip
	_party_box = HBoxContainer.new()
	_party_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_party_box.add_theme_constant_override("separation", 6)
	add_child(_party_box)
	for i in 4:
		var slot := i + 1
		var plate := PanelContainer.new()
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sc: Color = SLOT_COLORS[i]
		plate.add_theme_stylebox_override("panel", _plate_style(BG_PLATE, Color(sc.r, sc.g, sc.b, 0.42), 1, 7))
		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 2)
		plate.add_child(v)

		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_theme_constant_override("separation", 4)
		v.add_child(top)
		var name_lbl := Label.new()
		name_lbl.text = "P%d %s" % [slot, HERO_TAGS[i]]
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_lbl.add_theme_font_size_override("font_size", 11)
		name_lbl.add_theme_color_override("font_color", sc)
		top.add_child(name_lbl)
		var state_lbl := Label.new()
		state_lbl.text = ""
		state_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		state_lbl.add_theme_font_size_override("font_size", 10)
		state_lbl.add_theme_color_override("font_color", TEXT_MUTED)
		top.add_child(state_lbl)

		var bar_bg := ColorRect.new()
		bar_bg.color = Color(0.14, 0.11, 0.10, 0.90)
		bar_bg.custom_minimum_size = Vector2(72, 6)
		bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(bar_bg)
		var trail := ColorRect.new()
		trail.color = HP_TRAIL
		trail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		trail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_bg.add_child(trail)
		var fill := ColorRect.new()
		fill.color = HP_RED
		fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_bg.add_child(fill)

		_party_box.add_child(plate)
		_seat_widgets.append({
			"plate": plate,
			"name": name_lbl,
			"state": state_lbl,
			"bar_bg": bar_bg,
			"trail": trail,
			"fill": fill,
		})
		plate.visible = (i == 0)

	# Top-center: Stage progress + Boss HP/Poise bar
	_stage_panel = PanelContainer.new()
	_stage_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_panel.add_theme_stylebox_override("panel", _plate_style(BG_PLATE, GOLD_DIM, 1, 8))
	add_child(_stage_panel)

	var s_col := VBoxContainer.new()
	s_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s_col.add_theme_constant_override("separation", 3)
	_stage_panel.add_child(s_col)

	var s_head := HBoxContainer.new()
	s_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s_head.add_theme_constant_override("separation", 8)
	s_col.add_child(s_head)

	_stage_lbl = Label.new()
	_stage_lbl.text = "Verdant Ruins"
	_stage_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_lbl.add_theme_font_size_override("font_size", 12)
	_stage_lbl.add_theme_color_override("font_color", GOLD)
	s_head.add_child(_stage_lbl)

	_stage_prog_lbl = Label.new()
	_stage_prog_lbl.text = "Stage 1/4"
	_stage_prog_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_prog_lbl.add_theme_font_size_override("font_size", 11)
	_stage_prog_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	s_head.add_child(_stage_prog_lbl)

	_boss_box = VBoxContainer.new()
	_boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_box.add_theme_constant_override("separation", 2)
	_boss_box.hide()
	s_col.add_child(_boss_box)

	_boss_name_lbl = Label.new()
	_boss_name_lbl.text = "BOSS"
	_boss_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_name_lbl.add_theme_font_size_override("font_size", 10)
	_boss_name_lbl.add_theme_color_override("font_color", TEXT_MAIN)
	_boss_box.add_child(_boss_name_lbl)

	var bhp_bg := ColorRect.new()
	bhp_bg.color = Color(0.14, 0.08, 0.08, 0.92)
	bhp_bg.custom_minimum_size = Vector2(160, 8)
	bhp_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_box.add_child(bhp_bg)
	_boss_hp_trail = ColorRect.new()
	_boss_hp_trail.color = HP_TRAIL
	_boss_hp_trail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_boss_hp_trail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bhp_bg.add_child(_boss_hp_trail)
	_boss_hp_fill = ColorRect.new()
	_boss_hp_fill.color = HP_RED
	_boss_hp_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_boss_hp_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bhp_bg.add_child(_boss_hp_fill)

	_boss_poise_bg = ColorRect.new()
	_boss_poise_bg.color = Color(0.12, 0.10, 0.08, 0.88)
	_boss_poise_bg.custom_minimum_size = Vector2(160, 4)
	_boss_poise_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_box.add_child(_boss_poise_bg)
	_boss_poise_fill = ColorRect.new()
	_boss_poise_fill.color = POISE_AMBER
	_boss_poise_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_boss_poise_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_poise_bg.add_child(_boss_poise_fill)

	# Top-right: Chat + Menu buttons (>= 44x44)
	_actions_box = HBoxContainer.new()
	_actions_box.add_theme_constant_override("separation", 6)
	add_child(_actions_box)

	_chat_btn = Button.new()
	_chat_btn.text = "Chat"
	_chat_btn.custom_minimum_size = Vector2(56, 44)
	_style_btn(_chat_btn, false)
	_chat_btn.pressed.connect(func(): chat_toggle_requested.emit())
	_actions_box.add_child(_chat_btn)

	_unread_badge = Label.new()
	_unread_badge.text = ""
	_unread_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_unread_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_unread_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_unread_badge.add_theme_font_size_override("font_size", 10)
	_unread_badge.add_theme_color_override("font_color", TEXT_MAIN)
	var b_style := StyleBoxFlat.new()
	b_style.bg_color = EMBER
	b_style.set_corner_radius_all(8)
	b_style.content_margin_left = 4
	b_style.content_margin_right = 4
	_unread_badge.add_theme_stylebox_override("normal", b_style)
	_unread_badge.position = Vector2(38, -4)
	_unread_badge.hide()
	_chat_btn.add_child(_unread_badge)

	_menu_btn = Button.new()
	_menu_btn.text = "Menu"
	_menu_btn.custom_minimum_size = Vector2(56, 44)
	_style_btn(_menu_btn, false)
	_menu_btn.pressed.connect(func(): menu_requested.emit())
	_actions_box.add_child(_menu_btn)

	# Equipped weapon quick bar
	_weapon_bar = PanelContainer.new()
	_weapon_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_weapon_bar.add_theme_stylebox_override("panel", _plate_style(BG_PLATE, GOLD_DIM, 1, 9))
	add_child(_weapon_bar)

	var w_row := HBoxContainer.new()
	w_row.add_theme_constant_override("separation", 6)
	_weapon_bar.add_child(w_row)

	_weapon_prev_btn = Button.new()
	_weapon_prev_btn.text = "<"
	_weapon_prev_btn.custom_minimum_size = Vector2(44, 44)
	_style_btn(_weapon_prev_btn, false)
	_weapon_prev_btn.pressed.connect(func(): prev_weapon_requested.emit())
	w_row.add_child(_weapon_prev_btn)

	var w_mid := VBoxContainer.new()
	w_mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w_mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w_mid.custom_minimum_size.x = 132
	w_mid.add_theme_constant_override("separation", 2)
	w_row.add_child(w_mid)

	_weapon_name_lbl = Label.new()
	_weapon_name_lbl.text = "#00 Homing"
	_weapon_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_weapon_name_lbl.clip_text = true
	_weapon_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weapon_name_lbl.add_theme_font_size_override("font_size", 11)
	_weapon_name_lbl.add_theme_color_override("font_color", TEXT_MAIN)
	w_mid.add_child(_weapon_name_lbl)

	var swatch_row := HBoxContainer.new()
	swatch_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch_row.add_theme_constant_override("separation", 2)
	w_mid.add_child(swatch_row)
	for _j in 5:
		var chip := ColorRect.new()
		chip.color = GOLD
		chip.custom_minimum_size = Vector2(10, 5)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch_row.add_child(chip)
		_weapon_swatches.append(chip)

	_weapon_next_btn = Button.new()
	_weapon_next_btn.text = ">"
	_weapon_next_btn.custom_minimum_size = Vector2(44, 44)
	_style_btn(_weapon_next_btn, false)
	_weapon_next_btn.pressed.connect(func(): next_weapon_requested.emit())
	w_row.add_child(_weapon_next_btn)

	_arsenal_btn = Button.new()
	_arsenal_btn.text = "Arsenal"
	_arsenal_btn.custom_minimum_size = Vector2(68, 44)
	_style_btn(_arsenal_btn, true)
	_arsenal_btn.pressed.connect(func(): arsenal_requested.emit())
	w_row.add_child(_arsenal_btn)


func _process(delta: float) -> void:
	# Smooth trailing gold bar drain (#124) without touching simulation state.
	var drain_speed := delta * 0.55
	for i in 4:
		var t: float = float(_player_target[i])
		var tr: float = float(_player_trail[i])
		if t >= tr:
			_player_trail[i] = t
		else:
			_player_trail[i] = maxf(t, tr - drain_speed)
		var w: Dictionary = _seat_widgets[i]
		(w["fill"] as ColorRect).anchor_right = clampf(t, 0.0, 1.0)
		(w["trail"] as ColorRect).anchor_right = clampf(float(_player_trail[i]), 0.0, 1.0)
	if _boss_target >= _boss_trail:
		_boss_trail = _boss_target
	else:
		_boss_trail = maxf(_boss_target, _boss_trail - drain_speed * 0.8)
	if _boss_hp_fill != null:
		_boss_hp_fill.anchor_right = clampf(_boss_target, 0.0, 1.0)
		_boss_hp_trail.anchor_right = clampf(_boss_trail, 0.0, 1.0)


func update_hud(state: Dictionary) -> void:
	var players: Array = state.get("players", [])
	for i in 4:
		var w: Dictionary = _seat_widgets[i]
		var plate: PanelContainer = w["plate"]
		var p: Dictionary = {}
		for entry in players:
			if entry is Dictionary and int(entry.get("slot", 0)) == i + 1:
				p = entry
				break
		if p.is_empty() or not bool(p.get("active", true)):
			plate.visible = false
			continue
		plate.visible = true
		var hero := clampi(int(p.get("hero_class", i)), 0, 3)
		var hp := maxf(0.0, float(p.get("hp", 100.0)))
		var max_hp := maxf(1.0, float(p.get("max_hp", 100.0)))
		var ratio := clampf(hp / max_hp, 0.0, 1.0)
		_player_target[i] = ratio
		(w["fill"] as ColorRect).anchor_right = ratio
		(w["name"] as Label).text = "P%d %s" % [i + 1, HERO_TAGS[hero]]
		var alive := bool(p.get("alive", hp > 0.0))
		var respawn_s := float(p.get("respawn_ticks", 0)) / 60.0
		if alive:
			(w["state"] as Label).text = "%d" % int(round(hp))
			(w["state"] as Label).add_theme_color_override("font_color", TEXT_MUTED)
		else:
			(w["state"] as Label).text = "%.1fs" % maxf(0.0, respawn_s)
			(w["state"] as Label).add_theme_color_override("font_color", Color("f08a6c"))

	var stage_idx := clampi(int(state.get("stage_index", 0)), 0, 3)
	_stage_lbl.text = str(state.get("stage_name", STAGE_NAMES[stage_idx]))
	_stage_prog_lbl.text = "Stage %d/4" % (stage_idx + 1)

	var boss = state.get("boss", null)
	if boss is Dictionary and bool(boss.get("active", false)):
		_boss_box.show()
		_boss_name_lbl.text = str(boss.get("name", "BOSS"))
		var bhp := maxf(0.0, float(boss.get("hp", 100.0)))
		var bmax := maxf(1.0, float(boss.get("max_hp", 100.0)))
		_boss_target = clampf(bhp / bmax, 0.0, 1.0)
		_boss_hp_fill.anchor_right = _boss_target
		var poise := maxf(0.0, float(boss.get("poise", 100.0)))
		var pmax := maxf(1.0, float(boss.get("max_poise", 100.0)))
		var staggered := bool(boss.get("staggered", false))
		_boss_poise_fill.anchor_right = clampf(poise / pmax, 0.0, 1.0)
		_boss_poise_fill.color = GOLD if staggered else POISE_AMBER
	else:
		_boss_box.hide()

	if state.has("weapon") and state["weapon"] is Dictionary:
		set_weapon_info(state["weapon"])
	if state.has("unread_chat"):
		set_unread_chat(int(state["unread_chat"]))


func set_weapon_info(weapon: Dictionary) -> void:
	var wid := int(weapon.get("id", 0))
	var wname := str(weapon.get("name", "Weapon #%02d" % wid))
	_weapon_name_lbl.text = "#%02d %s" % [wid, wname]
	var colors: Array = weapon.get("colors", [])
	for i in _weapon_swatches.size():
		var chip: ColorRect = _weapon_swatches[i]
		if i < colors.size() and colors[i] is Color:
			chip.color = colors[i]
		elif i < colors.size() and colors[i] is String:
			chip.color = Color(colors[i])
		else:
			chip.color = GOLD if i == 0 else EMBER


func set_unread_chat(count: int) -> void:
	_unread_chat = maxi(0, count)
	if _unread_badge == null:
		return
	if _unread_chat <= 0:
		_unread_badge.hide()
	else:
		_unread_badge.text = "99+" if _unread_chat > 99 else str(_unread_chat)
		_unread_badge.show()


func set_touch_layout(is_touch: bool) -> void:
	_touch_layout = is_touch
	apply_responsive_layout(size)


func apply_safe_area(insets: Dictionary) -> void:
	for side in ["top", "right", "bottom", "left"]:
		var raw = insets.get(side, 0.0)
		_safe_area[side] = maxf(0.0, float(raw)) if (raw is int or raw is float) else 0.0
	apply_responsive_layout(size)


func apply_responsive_layout(vp: Vector2) -> void:
	if _party_box == null:
		return
	var v := vp
	if v.x <= 1.0 or v.y <= 1.0:
		var root_vp := get_viewport()
		v = root_vp.get_visible_rect().size if root_vp != null else Vector2(960, 540)
	var sl := float(_safe_area["left"])
	var sr := float(_safe_area["right"])
	var st := float(_safe_area["top"])
	var sb := float(_safe_area["bottom"])
	var is_portrait := v.y > v.x * 1.05

	_party_box.position = Vector2(sl + 8.0, st + 8.0)
	_actions_box.reset_size()
	_actions_box.position = Vector2(v.x - sr - _actions_box.size.x - 8.0, st + 8.0)

	var stage_w := clampf(v.x - sl - sr - 16.0 if is_portrait else v.x * 0.30, 170.0, 290.0)
	_stage_panel.size = Vector2(stage_w, 0.0)
	_stage_panel.reset_size()
	if is_portrait:
		_stage_panel.position = Vector2(sl + 8.0, st + 60.0)
	else:
		var cx := floorf((v.x - _stage_panel.size.x) * 0.5)
		var min_x := _party_box.position.x + minf(_party_box.size.x, 180.0) + 8.0
		var max_x := _actions_box.position.x - _stage_panel.size.x - 8.0
		if max_x >= min_x:
			_stage_panel.position = Vector2(clampf(cx, min_x, max_x), st + 8.0)
		else:
			_stage_panel.position = Vector2(floorf((v.x - _stage_panel.size.x) * 0.5), st + 56.0)

	var wb_w := clampf(v.x - sl - sr - 16.0 if is_portrait else 380.0, 290.0, 410.0)
	_weapon_bar.size = Vector2(wb_w, 0.0)
	_weapon_bar.reset_size()
	var bottom_lift := (198.0 if is_portrait else 12.0) if _touch_layout else 10.0
	_weapon_bar.position = Vector2(floorf((v.x - _weapon_bar.size.x) * 0.5), v.y - sb - _weapon_bar.size.y - bottom_lift)


func get_interactive_rects() -> Array:
	var rects: Array = []
	if _actions_box != null and _actions_box.visible:
		rects.append(_actions_box.get_rect())
	if _weapon_bar != null and _weapon_bar.visible:
		rects.append(_weapon_bar.get_rect())
	return rects


func _plate_style(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 5
	s.content_margin_bottom = 5
	return s


func _style_btn(btn: Button, primary: bool) -> void:
	var n := _plate_style(EMBER if primary else BG_PLATE, GOLD if primary else GOLD_DIM, 1, 8)
	btn.add_theme_stylebox_override("normal", n)
	var h := n.duplicate()
	h.border_color = GOLD
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.add_theme_color_override("font_color", TEXT_MAIN)
