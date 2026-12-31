class_name UiTheme
extends RefCounted

## Shared forged dark-obsidian iron & hammered-gold beveled UI styles.
## Matches the Phase D imagegen UI references across WebGL2 & native adapters.

const _UiIcons := preload("res://src/ui/ui_icons.gd")

const OBSIDIAN := Color(0.055, 0.045, 0.040, 0.94)
const IRON := Color(0.115, 0.095, 0.082, 0.95)
const IRON_WELL := Color(0.075, 0.060, 0.052, 0.96)
const GOLD := Color("e6b85c")
const GOLD_BRIGHT := Color("f7d98e")
const GOLD_DIM := Color(0.902, 0.722, 0.361, 0.42)
const EMBER := Color("d86b28")
const EMBER_BRIGHT := Color("ee8436")
const CRIMSON := Color("c83e37")
const TEXT_MAIN := Color("f3ead7")
const TEXT_MUTED := Color("b8aa92")


static func panel_box(bg: Color = OBSIDIAN, border: Color = GOLD_DIM, bw: int = 2, radius: int = 12, pad: int = 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.shadow_color = Color(0, 0, 0, 0.55)
	s.shadow_size = 6
	s.shadow_offset = Vector2(0, 3)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s


static func input_box() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = IRON_WELL
	s.border_color = GOLD_DIM
	s.set_border_width_all(1)
	s.set_corner_radius_all(8)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


static func style_btn(btn: Button, primary: bool = false, active: bool = false) -> void:
	var bg: Color = EMBER if primary else (Color(0.24, 0.175, 0.095, 0.98) if active else IRON)
	var border: Color = GOLD_BRIGHT if (primary or active) else GOLD_DIM
	var n: StyleBoxFlat = panel_box(bg, border, 2 if (primary or active) else 1, 8, 8)
	n.shadow_size = 3
	n.shadow_offset = Vector2(0, 2)
	var h: StyleBoxFlat = n.duplicate() as StyleBoxFlat
	h.bg_color = EMBER_BRIGHT if primary else bg.lightened(0.10)
	h.border_color = GOLD_BRIGHT
	var p: StyleBoxFlat = n.duplicate() as StyleBoxFlat
	p.bg_color = bg.darkened(0.14)
	p.border_color = GOLD_BRIGHT
	p.shadow_offset = Vector2(0, 1)
	var d: StyleBoxFlat = n.duplicate() as StyleBoxFlat
	d.bg_color = bg.darkened(0.25)
	d.border_color = Color(0.55, 0.45, 0.25, 0.28)
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", p)
	btn.add_theme_stylebox_override("focus", h)
	btn.add_theme_stylebox_override("disabled", d)
	btn.add_theme_color_override("font_color", TEXT_MAIN)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_pressed_color", TEXT_MAIN)
	btn.add_theme_color_override("font_disabled_color", TEXT_MUTED)


static func style_input(edit: LineEdit) -> void:
	var n: StyleBoxFlat = input_box()
	var f: StyleBoxFlat = n.duplicate() as StyleBoxFlat
	f.border_color = GOLD
	f.set_border_width_all(2)
	edit.add_theme_stylebox_override("normal", n)
	edit.add_theme_stylebox_override("focus", f)
	edit.add_theme_color_override("font_color", TEXT_MAIN)
	edit.add_theme_color_override("font_placeholder_color", TEXT_MUTED)
	edit.add_theme_color_override("caret_color", GOLD)


static func make_icon_btn(icon_name: String, tooltip: String, primary: bool = false, sz: int = 44, icon_px: int = 22) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.tooltip_text = tooltip
	btn.custom_minimum_size = Vector2(sz, sz)
	btn.icon = _UiIcons.get_icon(icon_name, icon_px, Color.WHITE if primary else GOLD)
	btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	btn.expand_icon = false
	style_btn(btn, primary)
	return btn


static func set_btn_icon(btn: Button, icon_name: String, icon_px: int = 18, tint: Color = GOLD) -> void:
	btn.icon = _UiIcons.get_icon(icon_name, icon_px, tint)
	btn.add_theme_constant_override("h_separation", 6)
