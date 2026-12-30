class_name ArsenalDrawer
extends Control

## Touch-scrollable categorized drawer for all 60 weapons (IDs 0..59).
## Automatically uses WeaponCatalog when present, with a complete 60-entry
## fallback list covering all 27 Projectile Workshop families.

signal weapon_selected(weapon_id: int)
signal closed()

const BG_DARK := Color(0.055, 0.050, 0.048, 0.94)
const CARD_BG := Color(0.105, 0.090, 0.080, 0.95)
const CARD_SELECTED := Color(0.20, 0.145, 0.085, 0.98)
const GOLD := Color("e6b85c")
const GOLD_DIM := Color(0.902, 0.722, 0.361, 0.30)
const EMBER := Color("d86b28")
const TEXT_MAIN := Color("f3ead7")
const TEXT_MUTED := Color("b8aa92")

const FALLBACK_FAMILIES := [
	["homing", "Homing", ["f7d060", "e88a2e", "d94e28", "7a1d15", "fff3cc"]],
	["split", "Split", ["7ce0ff", "38a3e0", "1d5aa8", "0d2354", "e0f9ff"]],
	["straight", "Straight", ["ffd080", "ff8c38", "e04f1e", "6e1d10", "fff6de"]],
	["arc", "Ballistic Arc", ["ffbe55", "e86f24", "a63017", "42100a", "ffefc2"]],
	["rain", "Overhead Rain", ["b0d8ff", "5aa0f0", "2e52b8", "141f5c", "eef7ff"]],
	["eruption", "Ground Eruption", ["ff9b42", "e04e18", "8f1d14", "3b0c0c", "ffe4b8"]],
	["skipping", "Skipping", ["98f5d2", "3bc49d", "1a7868", "0c3330", "e0fff4"]],
	["glaive", "Returning Glaive", ["f5e29e", "d9a944", "9c641f", "45280a", "fff8df"]],
	["seismic", "Seismic Surge", ["e6b078", "b86c36", "6e3619", "2e160a", "fae4cc"]],
	["storm", "Storm Lattice", ["b5e8ff", "5ab2f5", "2e64c4", "132459", "edf9ff"]],
	["gravity", "Gravity Snare", ["cfa2ff", "8e52e8", "4c2294", "1e0c45", "f2e6ff"]],
	["swarm", "Swarm", ["ffd966", "d99b26", "945c14", "402408", "fff4cc"]],
	["roller", "Basalt Roller", ["ff8b4a", "c94922", "6b2718", "2b110d", "ffd6bd"]],
	["geyser", "Geyser", ["8cf0ff", "38b5d9", "1a6494", "0b2945", "e0fbff"]],
	["flare", "Drifting Flare", ["ffe278", "f29936", "cc4920", "59190d", "fff7d6"]],
	["tether", "Tether Lash", ["ffa8e6", "d958b4", "87256f", "3b0e32", "ffe6f7"]],
	["repulsor", "Repulsor Bloom", ["a2fff0", "45ccb8", "1b7d7a", "0b363a", "e6fffb"]],
	["braid", "Magnetic Braid", ["c2c8ff", "747df0", "3d42a6", "181a4f", "eceeff"]],
	["flamethrower", "Flamethrower", ["ffe066", "ff8024", "d92e14", "5c0f0a", "fff4c4"]],
	["water", "Water Cannon", ["9ce4ff", "40a8f0", "1a5cb8", "0d2759", "e6f8ff"]],
	["beam", "Sweeping Beam", ["fff0a8", "f5b840", "d4681c", "61250c", "fffbe6"]],
	["chain", "Chain Lightning", ["d6f7ff", "6ecfff", "2c78e0", "112c6e", "f2fcff"]],
	["sticky", "Sticky Charges", ["ffc46e", "eb7028", "a32917", "42100a", "ffebd1"]],
	["orbit", "Orbit Sentries", ["b8ffd4", "4cd98d", "1f8558", "0c3826", "e8fff1"]],
	["ricochet", "Ricochet Shards", ["f5e2c4", "d4a36e", "8c5d32", "3d2412", "fff4e6"]],
	["spiral", "Spiral Barrage", ["e6b3ff", "b060f0", "6828ab", "2a0f4d", "f7ebff"]],
	["tidal", "Tidal Wash", ["85e0f0", "2ea0c4", "165c87", "092642", "e0f8fc"]],
]

var _weapons: Array = []
var _categories: Array = []
var _active_category := "all"
var _equipped_id := 0
var _backdrop: ColorRect
var _sheet: PanelContainer
var _title_label: Label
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
	_backdrop.color = Color(0.02, 0.015, 0.015, 0.62)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			close_drawer()
	)
	add_child(_backdrop)

	_sheet = PanelContainer.new()
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = BG_DARK
	style.border_color = GOLD_DIM
	style.set_border_width_all(2)
	style.set_corner_radius_all(12)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	_sheet.add_theme_stylebox_override("panel", style)
	add_child(_sheet)

	var root_col := VBoxContainer.new()
	root_col.add_theme_constant_override("separation", 10)
	root_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sheet.add_child(root_col)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	root_col.add_child(header)

	_title_label = Label.new()
	_title_label.text = "Arsenal · 60 Weapons"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.add_theme_font_size_override("font_size", 18)
	_title_label.add_theme_color_override("font_color", GOLD)
	header.add_child(_title_label)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(72, 44)
	_style_button(close_btn, false)
	close_btn.pressed.connect(close_drawer)
	header.add_child(close_btn)

	# Horizontal scrollable category pills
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
	_grid.columns = 2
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
			colors.append(GOLD if colors.size() == 0 else EMBER)
		_weapons.append({
			"id": id,
			"name": str(item.get("name", "Weapon #%d" % id)),
			"category": cat,
			"category_name": cat_name,
			"colors": colors.slice(0, 5),
			"summary": str(item.get("summary", "")),
		})
		if not cat_map.has(cat):
			cat_map[cat] = {"id": cat, "name": cat_name, "count": 0}
			cat_order.append(cat)
		cat_map[cat]["count"] = int(cat_map[cat]["count"]) + 1

	_categories = [{"id": "all", "name": "All", "count": _weapons.size()}]
	for c_id in cat_order:
		_categories.append(cat_map[c_id])
	if _title_label != null:
		_title_label.text = "Arsenal · %d Weapons" % _weapons.size()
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
		var btn := Button.new()
		btn.text = "%s (%d)" % [str(cat["name"]), int(cat["count"])]
		btn.custom_minimum_size = Vector2(0, 44)
		btn.toggle_mode = true
		btn.button_pressed = cid == _active_category
		_style_button(btn, cid == _active_category)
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
		var card := Button.new()
		card.custom_minimum_size = Vector2(150, 66)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.clip_contents = true
		card.pressed.connect(func(): select_weapon(wid))
		_style_card(card, wid == _equipped_id)

		var inner := VBoxContainer.new()
		inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		inner.offset_left = 8
		inner.offset_right = -8
		inner.offset_top = 6
		inner.offset_bottom = -6
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_theme_constant_override("separation", 3)
		card.add_child(inner)

		var top_row := HBoxContainer.new()
		top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_row.add_theme_constant_override("separation", 6)
		inner.add_child(top_row)

		var id_lbl := Label.new()
		id_lbl.text = "#%02d" % wid
		id_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		id_lbl.add_theme_font_size_override("font_size", 11)
		id_lbl.add_theme_color_override("font_color", GOLD if wid == _equipped_id else TEXT_MUTED)
		top_row.add_child(id_lbl)

		var name_lbl := Label.new()
		name_lbl.text = str(w["name"])
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.clip_text = true
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", TEXT_MAIN)
		top_row.add_child(name_lbl)

		var cat_lbl := Label.new()
		cat_lbl.text = str(w["category_name"])
		cat_lbl.clip_text = true
		cat_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cat_lbl.add_theme_font_size_override("font_size", 10)
		cat_lbl.add_theme_color_override("font_color", TEXT_MUTED)
		inner.add_child(cat_lbl)

		var swatch_row := HBoxContainer.new()
		swatch_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch_row.add_theme_constant_override("separation", 3)
		inner.add_child(swatch_row)
		for col in w["colors"]:
			var chip := ColorRect.new()
			chip.color = col
			chip.custom_minimum_size = Vector2(18, 7)
			chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			swatch_row.add_child(chip)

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
		_style_card(_card_buttons[wid], int(wid) == _equipped_id)


func set_category_filter(cat_id: String) -> void:
	_active_category = cat_id
	_rebuild_filters()
	_rebuild_grid()


func select_weapon(weapon_id: int) -> void:
	_equipped_id = weapon_id
	for wid in _card_buttons:
		_style_card(_card_buttons[wid], int(wid) == _equipped_id)
	weapon_selected.emit(weapon_id)


func get_weapon_count() -> int:
	return _weapons.size()


func get_visible_weapon_count() -> int:
	return _card_buttons.size()


func get_weapon_button(weapon_id: int) -> Button:
	return _card_buttons.get(weapon_id, null)


func _apply_layout() -> void:
	if _sheet == null or _grid == null:
		return
	var vp := size
	if vp.x <= 1.0 or vp.y <= 1.0:
		var root_vp := get_viewport()
		vp = root_vp.get_visible_rect().size if root_vp != null else Vector2(960, 540)
	var is_portrait := vp.y > vp.x * 1.05
	if is_portrait:
		var h := clampf(vp.y * 0.78, 300.0, vp.y - 24.0)
		_sheet.position = Vector2(12.0, vp.y - h - 12.0)
		_sheet.size = Vector2(maxf(260.0, vp.x - 24.0), h)
		_grid.columns = 2 if vp.x >= 360.0 else 1
	else:
		var w := clampf(vp.x * 0.50, 340.0, minf(520.0, vp.x - 24.0))
		var h := maxf(240.0, vp.y - 24.0)
		_sheet.position = Vector2(vp.x - w - 12.0, 12.0)
		_sheet.size = Vector2(w, h)
		_grid.columns = 2 if w >= 350.0 else 1


func _style_button(btn: Button, active: bool) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = EMBER if active else CARD_BG
	n.border_color = GOLD if active else GOLD_DIM
	n.set_border_width_all(1)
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


func _style_card(btn: Button, selected: bool) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = CARD_SELECTED if selected else CARD_BG
	n.border_color = GOLD if selected else GOLD_DIM
	n.set_border_width_all(2 if selected else 1)
	n.set_corner_radius_all(8)
	btn.add_theme_stylebox_override("normal", n)
	var h := n.duplicate()
	h.bg_color = CARD_SELECTED
	h.border_color = GOLD
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
