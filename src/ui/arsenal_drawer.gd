class_name ArsenalDrawer
extends Control

## Forged dark-obsidian categorized drawer for all 60 weapons (IDs 0..59).
## Matches the Arsenal imagegen reference: crossed-swords header + icon-only X,
## scrollable family filter pills with icons, 3-col desktop / 2-col mobile grid,
## framed weapon emblems, 5 glowing gem tiles, and gold star badge on equipped.

signal weapon_selected(weapon_id: int)
signal closed()

const UiIconsScript := preload("res://src/ui/ui_icons.gd")
const UiThemeScript := preload("res://src/ui/ui_theme.gd")

const FALLBACK_FAMILIES := [
	["homing", "Homing", ["f7d060", "e88a2e", "d94e28", "7a1d15", "fff3cc"]],
	["split", "Split", ["7ce0ff", "38a3e0", "1d5aa8", "0d2354", "e0f9ff"]],
	["straight", "Straight", ["ffd080", "ff8c38", "e04f1e", "6e1d10", "fff6de"]],
	["arc", "Arc", ["ffbe55", "e86f24", "a63017", "42100a", "ffefc2"]],
	["rain", "Rain", ["b0d8ff", "5aa0f0", "2e52b8", "141f5c", "eef7ff"]],
	["eruption", "Eruption", ["ff9b42", "e04e18", "8f1d14", "3b0c0c", "ffe4b8"]],
	["skipping", "Skipping", ["98f5d2", "3bc49d", "1a7868", "0c3330", "e0fff4"]],
	["glaive", "Glaive", ["f5e29e", "d9a944", "9c641f", "45280a", "fff8df"]],
	["seismic", "Seismic", ["e6b078", "b86c36", "6e3619", "2e160a", "fae4cc"]],
	["storm", "Storm", ["b5e8ff", "5ab2f5", "2e64c4", "132459", "edf9ff"]],
	["gravity", "Gravity", ["cfa2ff", "8e52e8", "4c2294", "1e0c45", "f2e6ff"]],
	["swarm", "Swarm", ["ffd966", "d99b26", "945c14", "402408", "fff4cc"]],
	["roller", "Roller", ["ff8b4a", "c94922", "6b2718", "2b110d", "ffd6bd"]],
	["geyser", "Geyser", ["8cf0ff", "38b5d9", "1a6494", "0b2945", "e0fbff"]],
	["flare", "Flare", ["ffe278", "f29936", "cc4920", "59190d", "fff7d6"]],
	["tether", "Tether", ["ffa8e6", "d958b4", "87256f", "3b0e32", "ffe6f7"]],
	["repulsor", "Repulsor", ["a2fff0", "45ccb8", "1b7d7a", "0b363a", "e6fffb"]],
	["braid", "Braid", ["c2c8ff", "747df0", "3d42a6", "181a4f", "eceeff"]],
	["flamethrower", "Flame", ["ffe066", "ff8024", "d92e14", "5c0f0a", "fff4c4"]],
	["water", "Wave", ["9ce4ff", "40a8f0", "1a5cb8", "0d2759", "e6f8ff"]],
	["beam", "Beam", ["fff0a8", "f5b840", "d4681c", "61250c", "fffbe6"]],
	["chain", "Chain", ["d6f7ff", "6ecfff", "2c78e0", "112c6e", "f2fcff"]],
	["sticky", "Sticky", ["ffc46e", "eb7028", "a32917", "42100a", "ffebd1"]],
	["orbit", "Orbit", ["b8ffd4", "4cd98d", "1f8558", "0c3826", "e8fff1"]],
	["ricochet", "Ricochet", ["f5e2c4", "d4a36e", "8c5d32", "3d2412", "fff4e6"]],
	["spiral", "Spiral", ["e6b3ff", "b060f0", "6828ab", "2a0f4d", "f7ebff"]],
	["tidal", "Tidal", ["85e0f0", "2ea0c4", "165c87", "092642", "e0f8fc"]],
]

var _weapons: Array = []
var _categories: Array = []
var _active_category := "all"
var _equipped_id := 0
var _backdrop: ColorRect
var _sheet: PanelContainer
var _title_label: Label
var _close_btn: Button
var _filter_row: HBoxContainer
var _grid: GridContainer
var _card_buttons: Dictionary = {} # weapon_id -> Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	load_default_weapons()
	resized.connect(_apply_layout)
	hide()


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.02, 0.015, 0.015, 0.68)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			close_drawer()
	)
	add_child(_backdrop)

	_sheet = PanelContainer.new()
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	_sheet.add_theme_stylebox_override("panel", UiThemeScript.panel_box(UiThemeScript.OBSIDIAN, UiThemeScript.GOLD, 2, 6, 16))
	_attach_corner_brackets(_sheet)
	add_child(_sheet)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 10)
	root_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sheet.add_child(root_col)

	var header_pad := MarginContainer.new()
	header_pad.add_theme_constant_override("margin_left", 6)
	header_pad.add_theme_constant_override("margin_right", 6)
	header_pad.add_theme_constant_override("margin_top", 2)
	root_col.add_child(header_pad)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	header_pad.add_child(header)

	var title_icon := TextureRect.new()
	title_icon.custom_minimum_size = Vector2(26, 26)
	title_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_icon.texture = UiIconsScript.get_icon("arsenal", 28, UiThemeScript.GOLD_BRIGHT)
	header.add_child(title_icon)

	_title_label = Label.new()
	_title_label.text = "ARSENAL · 60"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.add_theme_color_override("font_color", UiThemeScript.GOLD_BRIGHT)
	header.add_child(_title_label)

	_close_btn = Button.new()
	_close_btn.text = ""
	_close_btn.tooltip_text = "Close"
	_close_btn.custom_minimum_size = Vector2(44, 44)
	_close_btn.icon = UiIconsScript.get_icon("close", 22, UiThemeScript.GOLD_BRIGHT)
	_close_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_close_btn.expand_icon = false
	UiThemeScript.style_btn(_close_btn, false, false)
	_close_btn.pressed.connect(close_drawer)
	header.add_child(_close_btn)

	# Subtle hammered-gold divider
	var div := ColorRect.new()
	div.color = UiThemeScript.GOLD_DIM
	div.custom_minimum_size = Vector2(0, 1)
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_col.add_child(div)

	# Horizontal scrollable family filter pills with small category icons
	var pill_scroll := ScrollContainer.new()
	pill_scroll.custom_minimum_size = Vector2(0, 48)
	pill_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pill_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	root_col.add_child(pill_scroll)

	_filter_row = HBoxContainer.new()
	_filter_row.add_theme_constant_override("separation", 6)
	pill_scroll.add_child(_filter_row)

	# Vertical scrollable weapon card grid
	var list_scroll := ScrollContainer.new()
	list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_col.add_child(list_scroll)

	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	list_scroll.add_child(_grid)


func load_default_weapons() -> void:
	if ResourceLoader.exists("res://src/weapons/weapon_catalog.gd"):
		var catalog = load("res://src/weapons/weapon_catalog.gd")
		if catalog != null and catalog.has_method("all_weapons"):
			var loaded = catalog.all_weapons()
			if loaded is Array and not loaded.is_empty():
				set_weapons(loaded)
				return
	set_weapons(build_fallback_weapons())


static func build_fallback_weapons() -> Array:
	var list: Array = []
	var variants := ["Bolt", "Crest", "Volley", "Sigil"]
	for i in 60:
		var fam_idx := i % FALLBACK_FAMILIES.size()
		var fam: Array = FALLBACK_FAMILIES[fam_idx]
		var tier := int(i / FALLBACK_FAMILIES.size())
		var palette: Array[Color] = []
		for hex in fam[2]:
			palette.append(Color(str(hex)))
		var w_name := "%s %s" % [str(fam[1]), str(variants[mini(tier, variants.size() - 1)])]
		if tier == 0:
			w_name = str(fam[1])
		list.append({
			"id": i,
			"name": w_name,
			"category": str(fam[0]),
			"category_name": str(fam[1]),
			"colors": palette,
			"summary": "%s projectile family" % str(fam[1]),
		})
	return list


func set_weapons(list: Array) -> void:
	_weapons = []
	var cat_map := {}
	var cat_order: Array = []
	for item in list:
		if not item is Dictionary:
			continue
		var id := int(item.get("id", _weapons.size()))
		var raw_cat = item.get("category", "misc")
		var cat_name := str(item.get("category_name", str(raw_cat).capitalize()))
		var cat := cat_name.to_lower().replace(" ", "_") if (raw_cat is int or raw_cat is float) else str(raw_cat)
		var raw_colors = item.get("colors", [])
		var colors: Array = []
		if raw_colors is Array:
			for c in raw_colors:
				if c is Color:
					colors.append(c)
				elif c is String:
					colors.append(Color(c))
		while colors.size() < 5:
			colors.append(UiThemeScript.GOLD if colors.size() == 0 else UiThemeScript.EMBER)
		_weapons.append({
			"id": id,
			"name": str(item.get("name", "Weapon #%d" % id)),
			"category": cat,
			"category_name": cat_name,
			"colors": colors.slice(0, 5),
			"summary": str(item.get("summary", "")),
		})
		if not cat_map.has(cat):
			cat_map[cat] = {"id": cat, "name": cat_name, "count": 0, "color": colors[0]}
			cat_order.append(cat)
		cat_map[cat]["count"] = int(cat_map[cat]["count"]) + 1

	_categories = [{"id": "all", "name": "All", "count": _weapons.size(), "color": UiThemeScript.GOLD_BRIGHT}]
	for c_id in cat_order:
		_categories.append(cat_map[c_id])
	if _title_label != null:
		_title_label.text = "ARSENAL · %d" % _weapons.size()
	_rebuild_filters()
	_rebuild_grid()
	_apply_layout()


func _rebuild_filters() -> void:
	if _filter_row == null:
		return
	for child in _filter_row.get_children():
		_filter_row.remove_child(child)
		child.queue_free()
	for cat in _categories:
		var cid := str(cat["id"])
		var cname := str(cat["name"])
		var is_active := cid == _active_category
		var btn := Button.new()
		btn.text = cname
		btn.custom_minimum_size = Vector2(0, 40)
		btn.toggle_mode = true
		btn.button_pressed = is_active
		var tint: Color = Color.WHITE if is_active else cat.get("color", UiThemeScript.GOLD)
		if cid == "all":
			btn.icon = UiIconsScript.get_icon("arsenal", 16, Color.WHITE if is_active else UiThemeScript.GOLD)
		else:
			btn.icon = UiIconsScript.weapon_icon(cname, tint)
		btn.add_theme_constant_override("h_separation", 6)
		btn.add_theme_font_size_override("font_size", 12)
		UiThemeScript.style_btn(btn, is_active, false)
		btn.pressed.connect(func(): set_category_filter(cid))
		_filter_row.add_child(btn)


func _rebuild_grid() -> void:
	if _grid == null:
		return
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	_card_buttons.clear()

	for w in _weapons:
		if _active_category != "all" and str(w["category"]) != _active_category:
			continue
		var wid := int(w["id"])
		var is_eq := wid == _equipped_id
		var wcolors: Array = w["colors"]
		var accent: Color = wcolors[0] if not wcolors.is_empty() else UiThemeScript.GOLD
		var cat_name := str(w["category_name"])

		var card := Button.new()
		card.custom_minimum_size = Vector2(160, 74)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.clip_contents = true
		card.pressed.connect(func(): select_weapon(wid))
		_style_card(card, is_eq)

		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 8
		row.offset_right = -8
		row.offset_top = 8
		row.offset_bottom = -8
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 9)
		card.add_child(row)

		# Framed square emblem box on left
		var emblem_frame := PanelContainer.new()
		emblem_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		emblem_frame.custom_minimum_size = Vector2(52, 52)
		emblem_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var ef_style := StyleBoxFlat.new()
		ef_style.bg_color = Color(accent.r * 0.22, accent.g * 0.22, accent.b * 0.24, 0.96)
		ef_style.border_color = accent.lightened(0.18) if is_eq else Color(accent.r, accent.g, accent.b, 0.55)
		ef_style.set_border_width_all(2 if is_eq else 1)
		ef_style.set_corner_radius_all(7)
		ef_style.content_margin_left = 7
		ef_style.content_margin_right = 7
		ef_style.content_margin_top = 7
		ef_style.content_margin_bottom = 7
		emblem_frame.add_theme_stylebox_override("panel", ef_style)
		row.add_child(emblem_frame)

		var emblem_rect := TextureRect.new()
		emblem_rect.custom_minimum_size = Vector2(32, 32)
		emblem_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		emblem_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		emblem_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		emblem_rect.texture = UiIconsScript.weapon_icon(cat_name, accent.lightened(0.25))
		emblem_frame.add_child(emblem_rect)

		var right_col := VBoxContainer.new()
		right_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		right_col.alignment = BoxContainer.ALIGNMENT_CENTER
		right_col.add_theme_constant_override("separation", 3)
		row.add_child(right_col)

		var name_lbl := Label.new()
		name_lbl.text = str(w["name"])
		name_lbl.clip_text = true
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", UiThemeScript.GOLD_BRIGHT if is_eq else UiThemeScript.TEXT_MAIN)
		right_col.add_child(name_lbl)

		var id_lbl := Label.new()
		id_lbl.text = "#%02d" % wid
		id_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		id_lbl.add_theme_font_size_override("font_size", 11)
		id_lbl.add_theme_color_override("font_color", UiThemeScript.GOLD if is_eq else UiThemeScript.TEXT_MUTED)
		right_col.add_child(id_lbl)

		var swatch_row := HBoxContainer.new()
		swatch_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch_row.add_theme_constant_override("separation", 3)
		right_col.add_child(swatch_row)
		for col in wcolors:
			var gem := Panel.new()
			gem.custom_minimum_size = Vector2(12, 8)
			gem.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var gs := StyleBoxFlat.new()
			gs.bg_color = col
			gs.border_color = col.lightened(0.42)
			gs.set_border_width_all(1)
			gs.set_corner_radius_all(2)
			gem.add_theme_stylebox_override("panel", gs)
			swatch_row.add_child(gem)

		# Gold star corner badge for equipped weapon
		var star_badge := PanelContainer.new()
		star_badge.name = "EquippedStar"
		star_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb_style := StyleBoxFlat.new()
		sb_style.bg_color = UiThemeScript.GOLD
		sb_style.set_corner_radius_all(4)
		sb_style.content_margin_left = 2
		sb_style.content_margin_right = 2
		sb_style.content_margin_top = 2
		sb_style.content_margin_bottom = 2
		star_badge.add_theme_stylebox_override("panel", sb_style)
		star_badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		star_badge.offset_left = -22
		star_badge.offset_right = -4
		star_badge.offset_top = 4
		star_badge.offset_bottom = 22
		star_badge.visible = is_eq
		card.add_child(star_badge)

		var star_icon := TextureRect.new()
		star_icon.custom_minimum_size = Vector2(14, 14)
		star_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		star_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		star_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		star_icon.texture = UiIconsScript.get_icon("star", 16, Color(0.14, 0.09, 0.03, 1.0))
		star_badge.add_child(star_icon)

		card.set_meta("emblem_icon", emblem_rect)
		card.set_meta("name_lbl", name_lbl)
		card.set_meta("id_lbl", id_lbl)
		card.set_meta("star_badge", star_badge)
		_grid.add_child(card)
		_card_buttons[wid] = card


func open_drawer(equipped_id: int = -1) -> void:
	if equipped_id >= 0:
		_equipped_id = equipped_id
	_rebuild_grid()
	_apply_layout()
	show()


func close_drawer() -> void:
	if visible:
		hide()
		closed.emit()


func set_equipped(weapon_id: int) -> void:
	_equipped_id = weapon_id
	for wid in _card_buttons:
		var card: Button = _card_buttons[wid]
		var is_eq := int(wid) == _equipped_id
		_style_card(card, is_eq)
		if card.has_meta("star_badge"):
			(card.get_meta("star_badge") as Control).visible = is_eq
		if card.has_meta("name_lbl"):
			(card.get_meta("name_lbl") as Label).add_theme_color_override("font_color", UiThemeScript.GOLD_BRIGHT if is_eq else UiThemeScript.TEXT_MAIN)
		if card.has_meta("id_lbl"):
			(card.get_meta("id_lbl") as Label).add_theme_color_override("font_color", UiThemeScript.GOLD if is_eq else UiThemeScript.TEXT_MUTED)


func set_category_filter(cat_id: String) -> void:
	_active_category = cat_id
	_rebuild_filters()
	_rebuild_grid()


func select_weapon(weapon_id: int) -> void:
	set_equipped(weapon_id)
	weapon_selected.emit(weapon_id)


func get_weapon_count() -> int:
	return _weapons.size()


func get_visible_weapon_count() -> int:
	return _card_buttons.size()


func get_weapon_button(weapon_id: int) -> Button:
	return _card_buttons.get(weapon_id, null)


func get_card_button(weapon_id: int) -> Button:
	return _card_buttons.get(weapon_id, null)


func get_close_button() -> Button:
	return _close_btn


func get_grid_columns() -> int:
	return _grid.columns if _grid != null else 0


func _apply_layout() -> void:
	if _sheet == null or _grid == null:
		return
	var vp := size
	if vp.x <= 1.0 or vp.y <= 1.0:
		var root_vp := get_viewport()
		vp = root_vp.get_visible_rect().size if root_vp != null else Vector2(960, 540)
	var is_desktop := vp.x >= 720.0
	var is_portrait := vp.y > vp.x * 1.05
	if is_portrait:
		var h := clampf(vp.y * 0.78, 300.0, vp.y - 24.0)
		_sheet.position = Vector2(12.0, vp.y - h - 12.0)
		_sheet.size = Vector2(maxf(260.0, vp.x - 24.0), h)
		_grid.columns = 2 if vp.x >= 360.0 else 1
	elif is_desktop:
		var w := clampf(vp.x * 0.68, 600.0, minf(800.0, vp.x - 32.0))
		var h := clampf(vp.y * 0.76, 360.0, vp.y - 32.0)
		_sheet.size = Vector2(w, h)
		_sheet.position = Vector2(floorf((vp.x - w) * 0.5), floorf((vp.y - h) * 0.5))
		_grid.columns = 3
	else:
		var w := clampf(vp.x * 0.88, 340.0, vp.x - 24.0)
		var h := maxf(240.0, vp.y - 24.0)
		_sheet.size = Vector2(w, h)
		_sheet.position = Vector2(floorf((vp.x - w) * 0.5), floorf((vp.y - h) * 0.5))
		_grid.columns = 2


func _style_card(btn: Button, selected: bool) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = Color(0.20, 0.145, 0.080, 0.98) if selected else UiThemeScript.IRON
	n.border_color = UiThemeScript.GOLD_BRIGHT if selected else UiThemeScript.GOLD_DIM
	n.set_border_width_all(2 if selected else 1)
	n.set_corner_radius_all(8)
	if selected:
		n.shadow_color = Color(0.95, 0.72, 0.25, 0.42)
		n.shadow_size = 7
		n.shadow_offset = Vector2.ZERO
	btn.add_theme_stylebox_override("normal", n)
	var h := n.duplicate()
	h.bg_color = Color(0.22, 0.16, 0.09, 0.98)
	h.border_color = UiThemeScript.GOLD_BRIGHT
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)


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
		# Brass L-brackets hugging outer panel border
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
