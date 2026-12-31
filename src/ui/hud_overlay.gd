class_name HudOverlay
extends Control

## Forged dark-obsidian & hammered-gold gameplay HUD:
## - Top-left Party Strip (P1-P4 CraftPix portraits, slot-rimmed plates, trailing gold HP bars #124)
## - Top-center Stage/Boss Crest (biome icon, 1/4, boss skull, beveled HP + poise bars #10)
## - Top-right icon-only Chat (with ember unread badge) & Gear Menu buttons (44x44)
## - Bottom-center Weapon Hotbar (< / emblem + name + 5 gems / > / ember Arsenal icon)

signal prev_weapon_requested()
signal next_weapon_requested()
signal arsenal_requested()
signal chat_toggle_requested()
signal menu_requested()

const UiIconsScript := preload("res://src/ui/ui_icons.gd")
const UiThemeScript := preload("res://src/ui/ui_theme.gd")

const HP_RED := Color("c83e37")
const HP_RED_HI := Color("e2584f")
const HP_TRAIL := Color("f2c65e")
const POISE_AMBER := Color("e5a038")
const POISE_GLOW := Color("ffe18f")
const SLOT_COLORS := [Color("e8b954"), Color("68c4d8"), Color("e07b5a"), Color("8cd47e")]
const HERO_TAGS := ["KNT", "MAG", "ROG", "SBR"]
const STAGE_NAMES := ["Verdant Ruins", "Mountain Pass", "Catacomb Depths", "Ember Citadel"]
const STAGE_ICON_TINTS := [Color("78d068"), Color("b8c6d8"), Color("d8d0c0"), Color("ff8c3a")]

var _safe_area := {"top": 0.0, "right": 0.0, "bottom": 0.0, "left": 0.0}
var _touch_layout := false
var _unread_chat := 0
var _local_slot := 1

# Trailing bar values (#124)
var _player_trail := [1.0, 1.0, 1.0, 1.0]
var _player_target := [1.0, 1.0, 1.0, 1.0]
var _boss_trail := 1.0
var _boss_target := 1.0

var _party_box: HBoxContainer
var _seat_widgets: Array = []
var _stage_panel: PanelContainer
var _stage_icon_rect: TextureRect
var _stage_lbl: Label
var _stage_prog_lbl: Label
var _boss_inline_box: HBoxContainer
var _boss_skull_rect: TextureRect
var _boss_hp_fill: ColorRect
var _boss_hp_trail: ColorRect
var _boss_poise_fill: ColorRect
var _boss_poise_bg: Control
var _actions_box: HBoxContainer
var _chat_btn: Button
var _unread_badge: Label
var _menu_btn: Button
var _weapon_bar: PanelContainer
var _weapon_prev_btn: Button
var _weapon_next_btn: Button
var _weapon_icon_frame: PanelContainer
var _weapon_icon_rect: TextureRect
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
	# Top-left: forged P1-P4 party strip with CraftPix portraits
	_party_box = HBoxContainer.new()
	_party_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_party_box.add_theme_constant_override("separation", 6)
	add_child(_party_box)
	for i in 4:
		var slot := i + 1
		var sc: Color = SLOT_COLORS[i]
		var plate := PanelContainer.new()
		plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plate.add_theme_stylebox_override("panel", _forged_plate(UiThemeScript.OBSIDIAN, Color(sc.r, sc.g, sc.b, 0.72), 2, 8, 6, 10))
		_attach_rivets(plate, Color(sc.r, sc.g, sc.b, 0.70), false)

		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 7)
		plate.add_child(row)

		# Framed CraftPix portrait (28x28 inside 32x32 forged bezel)
		var p_frame := PanelContainer.new()
		p_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p_frame.custom_minimum_size = Vector2(32, 32)
		p_frame.add_theme_stylebox_override("panel", _forged_well(Color(sc.r, sc.g, sc.b, 0.55), 1, 5, 2))
		row.add_child(p_frame)

		var portrait := TextureRect.new()
		portrait.custom_minimum_size = Vector2(28, 28)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait.texture = UiIconsScript.hero_portrait(i)
		p_frame.add_child(portrait)

		var v := VBoxContainer.new()
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_theme_constant_override("separation", 4)
		row.add_child(v)

		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_theme_constant_override("separation", 6)
		v.add_child(top)

		var name_lbl := Label.new()
		name_lbl.text = "P%d" % slot
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_lbl.add_theme_font_size_override("font_size", 12)
		name_lbl.add_theme_color_override("font_color", sc.lightened(0.20))
		top.add_child(name_lbl)

		var state_lbl := Label.new()
		state_lbl.text = "100"
		state_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		state_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		state_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		state_lbl.add_theme_font_size_override("font_size", 10)
		state_lbl.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
		top.add_child(state_lbl)

		var bar_parts := _make_beveled_bar(Vector2(88, 9), HP_RED, HP_RED_HI, HP_TRAIL)
		v.add_child(bar_parts["frame"])

		_party_box.add_child(plate)
		_seat_widgets.append({
			"plate": plate,
			"portrait": portrait,
			"p_frame": p_frame,
			"name": name_lbl,
			"state": state_lbl,
			"trail": bar_parts["trail"],
			"fill": bar_parts["fill"],
			"slot_color": sc,
		})
		plate.visible = (i == 0)

	# Top-center: slim forged Stage + Boss Crest
	_stage_panel = PanelContainer.new()
	_stage_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_panel.add_theme_stylebox_override("panel", _forged_plate(UiThemeScript.OBSIDIAN, UiThemeScript.GOLD_DIM, 2, 8, 6, 10))
	_attach_rivets(_stage_panel, UiThemeScript.GOLD, true)
	add_child(_stage_panel)

	var s_col := VBoxContainer.new()
	s_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s_col.add_theme_constant_override("separation", 4)
	_stage_panel.add_child(s_col)

	var s_row := HBoxContainer.new()
	s_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s_row.alignment = BoxContainer.ALIGNMENT_CENTER
	s_row.add_theme_constant_override("separation", 7)
	s_col.add_child(s_row)

	_stage_icon_rect = TextureRect.new()
	_stage_icon_rect.custom_minimum_size = Vector2(18, 18)
	_stage_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_stage_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_stage_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_icon_rect.texture = UiIconsScript.get_icon("stage_0", 20, STAGE_ICON_TINTS[0])
	s_row.add_child(_stage_icon_rect)

	_stage_prog_lbl = Label.new()
	_stage_prog_lbl.text = "1/4"
	_stage_prog_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_prog_lbl.add_theme_font_size_override("font_size", 12)
	_stage_prog_lbl.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN)
	s_row.add_child(_stage_prog_lbl)

	_stage_lbl = Label.new()
	_stage_lbl.text = "Verdant Ruins"
	_stage_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_lbl.clip_text = true
	_stage_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage_lbl.add_theme_font_size_override("font_size", 11)
	_stage_lbl.add_theme_color_override("font_color", UiThemeScript.GOLD)
	s_row.add_child(_stage_lbl)

	_boss_inline_box = HBoxContainer.new()
	_boss_inline_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_inline_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_boss_inline_box.add_theme_constant_override("separation", 5)
	_boss_inline_box.hide()
	s_row.add_child(_boss_inline_box)

	_boss_skull_rect = TextureRect.new()
	_boss_skull_rect.custom_minimum_size = Vector2(18, 18)
	_boss_skull_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_boss_skull_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_boss_skull_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_boss_skull_rect.texture = UiIconsScript.get_icon("skull", 20, UiThemeScript.TEXT_MAIN)
	_boss_inline_box.add_child(_boss_skull_rect)

	var b_bar_parts := _make_beveled_bar(Vector2(118, 10), HP_RED, HP_RED_HI, HP_TRAIL)
	var b_frame: Control = b_bar_parts["frame"]
	b_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_boss_inline_box.add_child(b_frame)
	_boss_hp_trail = b_bar_parts["trail"]
	_boss_hp_fill = b_bar_parts["fill"]

	_boss_poise_bg = _make_poise_bar()
	_boss_poise_bg.hide()
	s_col.add_child(_boss_poise_bg)

	# Top-right: two forged square icon-only 44x44 buttons (Chat + Gear)
	_actions_box = HBoxContainer.new()
	_actions_box.add_theme_constant_override("separation", 6)
	add_child(_actions_box)

	_chat_btn = _make_forged_icon_btn("chat", "Chat", false, 44, 22, UiThemeScript.GOLD_BRIGHT)
	_chat_btn.pressed.connect(func(): chat_toggle_requested.emit())
	_actions_box.add_child(_chat_btn)

	_unread_badge = Label.new()
	_unread_badge.text = ""
	_unread_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_unread_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_unread_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_unread_badge.add_theme_font_size_override("font_size", 9)
	_unread_badge.add_theme_color_override("font_color", Color.WHITE)
	var b_style := StyleBoxFlat.new()
	b_style.bg_color = UiThemeScript.EMBER_BRIGHT
	b_style.border_color = UiThemeScript.GOLD_BRIGHT
	b_style.set_border_width_all(1)
	b_style.set_corner_radius_all(8)
	b_style.content_margin_left = 4
	b_style.content_margin_right = 4
	b_style.content_margin_top = 0
	b_style.content_margin_bottom = 0
	_unread_badge.add_theme_stylebox_override("normal", b_style)
	_unread_badge.position = Vector2(30, -4)
	_unread_badge.custom_minimum_size = Vector2(14, 14)
	_unread_badge.hide()
	_chat_btn.add_child(_unread_badge)

	_menu_btn = _make_forged_icon_btn("gear", "Menu", false, 44, 22, UiThemeScript.GOLD_BRIGHT)
	_menu_btn.pressed.connect(func(): menu_requested.emit())
	_actions_box.add_child(_menu_btn)

	# Bottom-center: forged iron weapon hotbar
	_weapon_bar = PanelContainer.new()
	_weapon_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_weapon_bar.add_theme_stylebox_override("panel", _forged_plate(UiThemeScript.OBSIDIAN, UiThemeScript.GOLD_DIM, 2, 10, 6, 7))
	_attach_rivets(_weapon_bar, UiThemeScript.GOLD, false)
	add_child(_weapon_bar)

	var w_row := HBoxContainer.new()
	w_row.add_theme_constant_override("separation", 6)
	w_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_weapon_bar.add_child(w_row)

	_weapon_prev_btn = _make_forged_icon_btn("chevron_left", "Previous Weapon", false, 44, 22, UiThemeScript.TEXT_MAIN)
	_weapon_prev_btn.pressed.connect(func(): prev_weapon_requested.emit())
	w_row.add_child(_weapon_prev_btn)

	# Framed weapon-family emblem well
	var emblem_well := HBoxContainer.new()
	emblem_well.mouse_filter = Control.MOUSE_FILTER_IGNORE
	emblem_well.add_theme_constant_override("separation", 8)
	emblem_well.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w_row.add_child(emblem_well)

	_weapon_icon_frame = PanelContainer.new()
	_weapon_icon_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weapon_icon_frame.custom_minimum_size = Vector2(40, 40)
	_weapon_icon_frame.add_theme_stylebox_override("panel", _forged_well(Color(0.41, 0.77, 0.85, 0.75), 1, 6, 5))
	emblem_well.add_child(_weapon_icon_frame)

	_weapon_icon_rect = TextureRect.new()
	_weapon_icon_rect.custom_minimum_size = Vector2(26, 26)
	_weapon_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_weapon_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_weapon_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weapon_icon_rect.texture = UiIconsScript.weapon_icon("spectral", Color("68d8f0"))
	_weapon_icon_frame.add_child(_weapon_icon_rect)

	var w_mid := VBoxContainer.new()
	w_mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w_mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	w_mid.alignment = BoxContainer.ALIGNMENT_CENTER
	w_mid.custom_minimum_size.x = 122
	w_mid.add_theme_constant_override("separation", 4)
	emblem_well.add_child(w_mid)

	_weapon_name_lbl = Label.new()
	_weapon_name_lbl.text = "#00 Spectral"
	_weapon_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_weapon_name_lbl.clip_text = true
	_weapon_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_weapon_name_lbl.add_theme_font_size_override("font_size", 12)
	_weapon_name_lbl.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN)
	w_mid.add_child(_weapon_name_lbl)

	var swatch_row := HBoxContainer.new()
	swatch_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	swatch_row.add_theme_constant_override("separation", 4)
	w_mid.add_child(swatch_row)
	for _j in 5:
		var gem := _make_gem_swatch(UiThemeScript.GOLD)
		swatch_row.add_child(gem)
		_weapon_swatches.append(gem)

	_weapon_next_btn = _make_forged_icon_btn("chevron_right", "Next Weapon", false, 44, 22, UiThemeScript.TEXT_MAIN)
	_weapon_next_btn.pressed.connect(func(): next_weapon_requested.emit())
	w_row.add_child(_weapon_next_btn)

	_arsenal_btn = _make_forged_icon_btn("arsenal", "Arsenal", true, 46, 24, Color.WHITE)
	_arsenal_btn.pressed.connect(func(): arsenal_requested.emit())
	w_row.add_child(_arsenal_btn)


func _make_beveled_bar(min_sz: Vector2, fill_col: Color, hi_col: Color, trail_col: Color) -> Dictionary:
	var frame := Panel.new()
	frame.custom_minimum_size = min_sz
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f_style := StyleBoxFlat.new()
	f_style.bg_color = Color(0.11, 0.075, 0.068, 0.96)
	f_style.border_color = Color(0.42, 0.34, 0.22, 0.85)
	f_style.set_border_width_all(1)
	f_style.set_corner_radius_all(3)
	frame.add_theme_stylebox_override("panel", f_style)

	var inner := Control.new()
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = 1
	inner.offset_right = -1
	inner.offset_top = 1
	inner.offset_bottom = -1
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(inner)

	var trail := ColorRect.new()
	trail.color = trail_col
	trail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	trail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(trail)

	var fill := ColorRect.new()
	fill.color = fill_col
	fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(fill)

	var sheen := ColorRect.new()
	sheen.color = Color(hi_col.r, hi_col.g, hi_col.b, 0.55)
	sheen.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	sheen.offset_bottom = maxf(2.0, min_sz.y * 0.34)
	sheen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.add_child(sheen)

	return {"frame": frame, "trail": trail, "fill": fill}


func _make_poise_bar() -> Control:
	var bg := Panel.new()
	bg.custom_minimum_size = Vector2(140, 5)
	bg.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.11, 0.085, 0.065, 0.92)
	s.border_color = Color(0.42, 0.34, 0.22, 0.72)
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	bg.add_theme_stylebox_override("panel", s)

	_boss_poise_fill = ColorRect.new()
	_boss_poise_fill.color = POISE_AMBER
	_boss_poise_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_boss_poise_fill.offset_left = 1
	_boss_poise_fill.offset_right = -1
	_boss_poise_fill.offset_top = 1
	_boss_poise_fill.offset_bottom = -1
	_boss_poise_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(_boss_poise_fill)
	return bg


func _make_gem_swatch(col: Color) -> Panel:
	var gem := Panel.new()
	gem.custom_minimum_size = Vector2(14, 9)
	gem.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint_gem(gem, col)
	return gem


func _tint_gem(gem: Panel, col: Color) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.border_color = col.lightened(0.40)
	s.set_border_width_all(1)
	s.set_corner_radius_all(2)
	s.shadow_color = Color(col.r, col.g, col.b, 0.45)
	s.shadow_size = 2
	gem.add_theme_stylebox_override("panel", s)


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
	if state.has("local_slot"):
		_local_slot = clampi(int(state.get("local_slot", 1)), 1, 4)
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
		var sc: Color = w["slot_color"]
		var is_local := (i + 1) == _local_slot
		var ps := _forged_plate(UiThemeScript.OBSIDIAN, sc.lightened(0.18) if is_local else Color(sc.r, sc.g, sc.b, 0.58), 2, 8, 6, 10)
		if is_local:
			ps.shadow_color = Color(sc.r, sc.g, sc.b, 0.42)
			ps.shadow_size = 8
			ps.shadow_offset = Vector2.ZERO
		plate.add_theme_stylebox_override("panel", ps)
		(w["portrait"] as TextureRect).texture = UiIconsScript.hero_portrait(hero)
		var hp := maxf(0.0, float(p.get("hp", 100.0)))
		var max_hp := maxf(1.0, float(p.get("max_hp", 100.0)))
		var ratio := clampf(hp / max_hp, 0.0, 1.0)
		_player_target[i] = ratio
		(w["fill"] as ColorRect).anchor_right = ratio
		(w["name"] as Label).text = "P%d" % (i + 1)
		var alive := bool(p.get("alive", hp > 0.0))
		var respawn_s := float(p.get("respawn_ticks", 0)) / 60.0
		if alive:
			(w["state"] as Label).text = "%d" % int(round(hp))
			(w["state"] as Label).add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
		else:
			(w["state"] as Label).text = "%.1fs" % maxf(0.0, respawn_s)
			(w["state"] as Label).add_theme_color_override("font_color", Color("f08a6c"))

	var stage_idx := clampi(int(state.get("stage_index", 0)), 0, 3)
	var stage_name := str(state.get("stage_name", STAGE_NAMES[stage_idx]))
	_stage_icon_rect.texture = UiIconsScript.get_icon("stage_%d" % stage_idx, 20, STAGE_ICON_TINTS[stage_idx])
	_stage_lbl.text = stage_name
	_stage_prog_lbl.text = "%d/4" % (stage_idx + 1)
	_stage_panel.tooltip_text = "%s (%d/4)" % [stage_name, stage_idx + 1]

	var boss = state.get("boss", null)
	if boss is Dictionary and bool(boss.get("active", false)):
		_stage_lbl.hide()
		_boss_inline_box.show()
		_boss_poise_bg.show()
		var bhp := maxf(0.0, float(boss.get("hp", 100.0)))
		var bmax := maxf(1.0, float(boss.get("max_hp", 100.0)))
		_boss_target = clampf(bhp / bmax, 0.0, 1.0)
		_boss_hp_fill.anchor_right = _boss_target
		var poise := maxf(0.0, float(boss.get("poise", 100.0)))
		var pmax := maxf(1.0, float(boss.get("max_poise", 100.0)))
		var staggered := bool(boss.get("staggered", false))
		_boss_poise_fill.anchor_right = clampf(poise / pmax, 0.0, 1.0)
		_boss_poise_fill.color = POISE_GLOW if staggered else POISE_AMBER
	else:
		_boss_inline_box.hide()
		_boss_poise_bg.hide()
		_stage_lbl.show()

	if state.has("weapon") and state["weapon"] is Dictionary:
		set_weapon_info(state["weapon"])
	if state.has("unread_chat"):
		set_unread_chat(int(state["unread_chat"]))


func set_weapon_info(weapon: Dictionary) -> void:
	var wid := int(weapon.get("id", 0))
	var wname := str(weapon.get("name", "Weapon #%02d" % wid))
	var cat_name := str(weapon.get("category_name", weapon.get("category", wname)))
	_weapon_name_lbl.text = "#%02d %s" % [wid, wname]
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
	if _weapon_icon_frame != null:
		_weapon_icon_frame.add_theme_stylebox_override("panel", _forged_well(Color(accent.r, accent.g, accent.b, 0.78), 1, 6, 5))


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

	var stage_w := clampf(v.x - sl - sr - 16.0 if is_portrait else v.x * 0.28, 176.0, 290.0)
	_stage_panel.size = Vector2(stage_w, 0.0)
	_stage_panel.reset_size()
	if _boss_poise_bg != null:
		_boss_poise_bg.custom_minimum_size.x = maxf(100.0, stage_w - 42.0)
	if is_portrait:
		_stage_panel.position = Vector2(floorf((v.x - _stage_panel.size.x) * 0.5), st + 60.0)
	else:
		var cx := floorf((v.x - _stage_panel.size.x) * 0.5)
		var min_x := _party_box.position.x + minf(_party_box.size.x, 220.0) + 8.0
		var max_x := _actions_box.position.x - _stage_panel.size.x - 8.0
		if max_x >= min_x:
			_stage_panel.position = Vector2(clampf(cx, min_x, max_x), st + 8.0)
		else:
			_stage_panel.position = Vector2(floorf((v.x - _stage_panel.size.x) * 0.5), st + 56.0)

	var wb_w := clampf(v.x - sl - sr - 16.0 if is_portrait else 386.0, 300.0, 420.0)
	_weapon_bar.size = Vector2(wb_w, 0.0)
	_weapon_bar.reset_size()
	var bottom_lift := (198.0 if is_portrait else 12.0) if _touch_layout else 12.0
	_weapon_bar.position = Vector2(floorf((v.x - _weapon_bar.size.x) * 0.5), v.y - sb - _weapon_bar.size.y - bottom_lift)


func get_interactive_rects() -> Array:
	var rects: Array = []
	if _actions_box != null and _actions_box.visible:
		rects.append(_actions_box.get_rect())
	if _weapon_bar != null and _weapon_bar.visible:
		rects.append(_weapon_bar.get_rect())
	return rects


func get_chat_button() -> Button:
	return _chat_btn


func get_menu_button() -> Button:
	return _menu_btn


func get_arsenal_button() -> Button:
	return _arsenal_btn


func get_portrait_texture(slot_index: int) -> Texture2D:
	if slot_index < 0 or slot_index >= _seat_widgets.size():
		return null
	var w: Dictionary = _seat_widgets[slot_index]
	var tr: TextureRect = w["portrait"]
	return tr.texture


func get_stage_icon_texture() -> Texture2D:
	return _stage_icon_rect.texture if _stage_icon_rect != null else null


func get_weapon_icon_texture() -> Texture2D:
	return _weapon_icon_rect.texture if _weapon_icon_rect != null else null


func _make_forged_icon_btn(icon_name: String, tooltip: String, primary: bool, sz: int, icon_px: int, tint: Color) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.tooltip_text = tooltip
	btn.custom_minimum_size = Vector2(sz, sz)
	btn.icon = UiIconsScript.get_icon(icon_name, icon_px, tint)
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = false
	UiThemeScript.style_btn(btn, primary, false)
	return btn


func _forged_plate(bg: Color, border: Color, bw: int, radius: int, pad_y: int, pad_x: int) -> StyleBoxFlat:
	var s := UiThemeScript.panel_box(bg, border, bw, radius, pad_x)
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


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


func _attach_rivets(panel: Control, rivet_col: Color, top_crest: bool) -> void:
	var overlay := Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.draw.connect(func():
		var ox := -overlay.position.x
		var oy := -overlay.position.y
		var w := panel.size.x
		var h := panel.size.y
		var off := 4.5
		var col := Color(rivet_col.r, rivet_col.g, rivet_col.b, 0.72)
		for pt in [Vector2(ox + off, oy + off), Vector2(ox + w - off, oy + off), Vector2(ox + off, oy + h - off), Vector2(ox + w - off, oy + h - off)]:
			overlay.draw_circle(pt, 1.6, col)
		if top_crest:
			var cx := ox + w * 0.5
			var pts := PackedVector2Array([Vector2(cx, oy - 5), Vector2(cx + 8, oy + 1), Vector2(cx, oy + 5), Vector2(cx - 8, oy + 1)])
			overlay.draw_colored_polygon(pts, UiThemeScript.GOLD)
	)
	panel.add_child(overlay)
