class_name TouchControls
extends Control

## Multi-touch forged dark-obsidian & hammered-gold virtual analog stick + icon-only buttons.
## Enforces per-finger touch ownership through off-control drags, 16% radial
## dead zone, safe-area inset margins, modal/UI bleed prevention, and instant
## release on focus loss, visibility change, resize, rotation, or touch cancel.

signal input_changed(state: Dictionary)
signal haptic_requested(duration_ms: int)

const UiIconsScript := preload("res://src/ui/ui_icons.gd")

const DEAD_ZONE := 0.16
const FLAG_JUMP := 1 << 0
const FLAG_MELEE := 1 << 1
const FLAG_FIRE := 1 << 2
const FLAG_PING := 1 << 5

const IRON_WELL := Color(0.068, 0.058, 0.052, 0.78)
const IRON_KNOB := Color(0.165, 0.148, 0.136, 0.96)
const EMBER_PRESSED := Color(0.847, 0.420, 0.157, 0.78)
const GOLD_RING := Color("b8914a")
const GOLD_BRIGHT := Color("f7d98e")
const GOLD_DARK := Color("4f3c1e")

var mode := "auto" # "auto" | "on" | "off"
var force_touch := false
var touch_detected := false
var blocked := false
var controller_layout := false
var safe_area := {"top": 0.0, "right": 0.0, "bottom": 0.0, "left": 0.0}

var stick_center := Vector2(104.0, 420.0)
var stick_origin := Vector2(104.0, 420.0)
var stick_radius := 58.0
var stick_knob_radius := 24.0
var stick_touch_id := -1
var stick_vec := Vector2.ZERO

# Array of {id, label, icon_name, icon_tint, center, radius, flag, accent, pressed}
var buttons: Array = []
var button_touch_owners: Dictionary = {} # touch_index (int) -> button_id (String)
var _button_held: Dictionary = {} # button_id (String) -> int count
var _button_icons: Dictionary = {} # button_id (String) -> Texture2D
var _mouse_active_id := -999
var _last_emitted_sig := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_on_resized)
	visibility_changed.connect(_on_visibility_changed)
	_ensure_button_icons()
	_detect_initial_touch_capability()
	_layout_controls()
	_update_effective_visibility()


func _ensure_button_icons() -> void:
	if not _button_icons.is_empty():
		return
	_button_icons["jump"] = UiIconsScript.get_icon("jump", 32, Color("f7d98e"))
	_button_icons["melee"] = UiIconsScript.get_icon("melee", 32, Color("dde4ee"))
	_button_icons["fire"] = UiIconsScript.get_icon("fire", 32, Color("ffa040"))
	_button_icons["ping"] = UiIconsScript.get_icon("ping", 32, Color("68d8f0"))


func get_button_icon(button_id: String) -> Texture2D:
	_ensure_button_icons()
	return _button_icons.get(button_id, null)


func _detect_initial_touch_capability() -> void:
	if OS.has_feature("web"):
		var mobile = JavaScriptBridge.get_interface("EmberMobile")
		if mobile != null:
			var parsed = JSON.parse_string(str(mobile.query()))
			if parsed is Dictionary:
				if _to_bool(parsed.get("touch", false)) or _to_bool(parsed.get("coarsePointer", false)):
					touch_detected = true
				var touch_param := str(parsed.get("touchParam", ""))
				if touch_param == "1" or touch_param == "on":
					force_touch = true
				elif touch_param == "0" or touch_param == "off":
					mode = "off"
	elif DisplayServer.is_touchscreen_available():
		touch_detected = true


static func _to_bool(val) -> bool:
	if val is bool:
		return val
	if val is int or val is float:
		return int(val) != 0
	if val is String:
		var s: String = val.strip_edges().to_lower()
		return s == "true" or s == "1" or s == "yes"
	return false


func set_mode(new_mode: String) -> void:
	var normalized := new_mode.to_lower()
	if normalized not in ["auto", "on", "off"]:
		normalized = "auto"
	mode = normalized
	_update_effective_visibility()
	if not visible:
		release_all()


func set_force_touch(enabled: bool) -> void:
	force_touch = enabled
	_update_effective_visibility()


func set_touch_detected(detected: bool) -> void:
	touch_detected = detected
	_update_effective_visibility()


func set_blocked(is_blocked: bool) -> void:
	if blocked == is_blocked:
		return
	blocked = is_blocked
	if blocked:
		release_all()
	queue_redraw()


func set_controller_layout(enabled: bool) -> void:
	controller_layout = enabled
	_layout_controls()
	_update_effective_visibility()
	queue_redraw()


func apply_safe_area(insets: Dictionary) -> void:
	for side in ["top", "right", "bottom", "left"]:
		var raw = insets.get(side, 0.0)
		safe_area[side] = maxf(0.0, float(raw)) if (raw is int or raw is float) else 0.0
	_layout_controls()
	queue_redraw()


func is_controls_visible() -> bool:
	if controller_layout:
		return mode != "off"
	if mode == "on":
		return true
	if mode == "off":
		return false
	return force_touch or touch_detected


func _update_effective_visibility() -> void:
	visible = is_controls_visible()
	queue_redraw()


func _on_resized() -> void:
	# Cancel active virtual controls across rotation/resize so no finger sticks.
	release_all()
	_layout_controls()
	queue_redraw()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		release_all()


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_WM_WINDOW_FOCUS_OUT,
		NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_EXIT_TREE,
	]:
		release_all()


func _layout_controls() -> void:
	_ensure_button_icons()
	var vp := size
	if vp.x <= 1.0 or vp.y <= 1.0:
		var root_vp := get_viewport()
		vp = root_vp.get_visible_rect().size if root_vp != null else Vector2(960, 540)
	var sl := float(safe_area["left"])
	var sr := float(safe_area["right"])
	var sb := float(safe_area["bottom"])
	var is_portrait := vp.y > vp.x * 1.05
	var compact := minf(vp.x, vp.y) < 460.0

	if controller_layout:
		stick_radius = clampf(minf(vp.x, vp.y) * (0.17 if is_portrait else 0.19), 54.0, 82.0)
	else:
		stick_radius = clampf(minf(vp.x, vp.y) * (0.135 if compact else 0.105), 48.0, 68.0)
	stick_knob_radius = maxf(20.0, stick_radius * 0.42)

	var pad_x := sl + (20.0 if compact else 28.0)
	var pad_y := sb + (24.0 if is_portrait else (18.0 if compact else 26.0))
	if controller_layout and is_portrait:
		pad_y = sb + 64.0
	stick_center = Vector2(pad_x + stick_radius, vp.y - pad_y - stick_radius)
	if stick_touch_id < 0:
		stick_origin = stick_center

	# Action button radii stay well above the 44x44 logical touch target minimum.
	var primary_r := 36.0 if controller_layout else (30.0 if compact else 32.0)
	var secondary_r := 30.0 if controller_layout else (25.0 if compact else 27.0)
	var ping_r := 26.0 if controller_layout else 23.0
	if not is_portrait and vp.y < 420.0:
		primary_r = minf(primary_r, 32.0)
		secondary_r = minf(secondary_r, 27.0)

	var right_edge := vp.x - sr - (20.0 if compact else 28.0)
	var bottom_edge := vp.y - sb - (24.0 if is_portrait else (18.0 if compact else 26.0))
	if controller_layout and is_portrait:
		bottom_edge = vp.y - sb - 64.0

	var gap := 14.0 if controller_layout else 12.0
	var jump_pos := Vector2(right_edge - primary_r, bottom_edge - primary_r)
	var melee_pos := Vector2(jump_pos.x - primary_r - gap - secondary_r, bottom_edge - secondary_r - 2.0)
	var fire_pos := Vector2(right_edge - primary_r - 8.0, jump_pos.y - primary_r - gap - secondary_r)
	var ping_pos := Vector2(melee_pos.x - 6.0, fire_pos.y - 2.0)

	# In controller layout arrange buttons in a balanced diamond pad like the reference.
	if controller_layout:
		var cluster_cx := right_edge - primary_r - secondary_r - gap
		var cluster_cy := bottom_edge - primary_r - secondary_r - gap * 0.6
		var span := primary_r + secondary_r * 0.55 + gap * 0.45
		jump_pos = Vector2(cluster_cx, cluster_cy - span)
		melee_pos = Vector2(cluster_cx - span, cluster_cy)
		fire_pos = Vector2(cluster_cx + span, cluster_cy)
		ping_pos = Vector2(cluster_cx, cluster_cy + span)

	# Prevent left/right clusters from ever overlapping on ultra-narrow screens.
	var min_right_x := stick_center.x + stick_radius + secondary_r + 12.0
	if melee_pos.x < min_right_x:
		var lift := 82.0 if is_portrait else 0.0
		melee_pos.y -= lift
		fire_pos.y -= lift
		ping_pos.y -= lift
		if melee_pos.x < stick_center.x + stick_radius * 0.4:
			melee_pos.x = maxf(melee_pos.x, vp.x * 0.56)
			ping_pos.x = melee_pos.x

	buttons = [
		{"id": "jump", "label": "JUMP", "center": jump_pos, "radius": primary_r, "flag": FLAG_JUMP, "accent": Color("e6b85c")},
		{"id": "melee", "label": "ATK", "center": melee_pos, "radius": secondary_r, "flag": FLAG_MELEE, "accent": Color("c4cedb")},
		{"id": "fire", "label": "FIRE", "center": fire_pos, "radius": secondary_r, "flag": FLAG_FIRE, "accent": Color("ef8628")},
		{"id": "ping", "label": "PING", "center": ping_pos, "radius": ping_r, "flag": FLAG_PING, "accent": Color("5ccce6")},
	]


func _unhandled_input(event: InputEvent) -> void:
	if not visible or blocked:
		return
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		if not touch_detected and mode == "auto":
			touch_detected = true
		if touch.pressed and not touch.canceled:
			if _try_begin_touch(touch.index, touch.position):
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and (force_touch or mode == "on"):
			if _try_begin_touch(_mouse_active_id, mb.position):
				get_viewport().set_input_as_handled()


func _input(event: InputEvent) -> void:
	# Owned drags, releases, and cancels are observed in _input so crossing a UI
	# panel can never strand a held stick or button.
	if event is InputEventScreenTouch:
		var touch: InputEventScreenTouch = event
		if touch.canceled:
			if _owns_touch(touch.index):
				_end_touch(touch.index, true)
		elif not touch.pressed:
			if _owns_touch(touch.index):
				_end_touch(touch.index, false)
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event
		if _owns_touch(drag.index):
			_move_touch(drag.index, drag.position)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _owns_touch(_mouse_active_id):
			_end_touch(_mouse_active_id, false)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		if _owns_touch(_mouse_active_id):
			_move_touch(_mouse_active_id, event.position)


func simulate_touch(index: int, pressed: bool, pos: Vector2, canceled: bool = false) -> bool:
	if canceled:
		if _owns_touch(index):
			_end_touch(index, true)
			return true
		return false
	if pressed:
		if not visible or blocked:
			return false
		return _try_begin_touch(index, pos)
	if _owns_touch(index):
		_end_touch(index, false)
		return true
	return false


func simulate_drag(index: int, pos: Vector2) -> bool:
	if not _owns_touch(index):
		return false
	_move_touch(index, pos)
	return true


func _owns_touch(index: int) -> bool:
	return index == stick_touch_id or button_touch_owners.has(index)


func _try_begin_touch(index: int, pos: Vector2) -> bool:
	if _owns_touch(index):
		return false
	for btn in buttons:
		var center: Vector2 = btn["center"]
		var hit_r := float(btn["radius"]) * 1.18
		if pos.distance_to(center) <= hit_r:
			var bid := str(btn["id"])
			button_touch_owners[index] = bid
			_button_held[bid] = int(_button_held.get(bid, 0)) + 1
			_pulse_haptic(12)
			_emit_if_changed()
			queue_redraw()
			return true
	var stick_hit_r := stick_radius * 1.65
	if stick_touch_id < 0 and pos.distance_to(stick_center) <= stick_hit_r:
		stick_touch_id = index
		stick_origin = stick_center
		_update_stick_from_pos(pos)
		_pulse_haptic(8)
		_emit_if_changed()
		queue_redraw()
		return true
	return false


func _move_touch(index: int, pos: Vector2) -> void:
	if index == stick_touch_id:
		_update_stick_from_pos(pos)
		_emit_if_changed()
		queue_redraw()


func _end_touch(index: int, _canceled: bool) -> void:
	if index == stick_touch_id:
		stick_touch_id = -1
		stick_vec = Vector2.ZERO
		stick_origin = stick_center
	if button_touch_owners.has(index):
		var bid := str(button_touch_owners[index])
		button_touch_owners.erase(index)
		var count := maxi(0, int(_button_held.get(bid, 0)) - 1)
		if count == 0:
			_button_held.erase(bid)
		else:
			_button_held[bid] = count
	_emit_if_changed()
	queue_redraw()


func _update_stick_from_pos(pos: Vector2) -> void:
	var delta := pos - stick_origin
	var dist := delta.length()
	var norm := dist / maxf(1.0, stick_radius)
	if norm <= DEAD_ZONE:
		stick_vec = Vector2.ZERO
		return
	var clamped_mag := clampf((norm - DEAD_ZONE) / (1.0 - DEAD_ZONE), 0.0, 1.0)
	stick_vec = delta.normalized() * clamped_mag


func release_all() -> void:
	var had_input := stick_touch_id >= 0 or not button_touch_owners.is_empty() or stick_vec != Vector2.ZERO or not _button_held.is_empty()
	stick_touch_id = -1
	stick_vec = Vector2.ZERO
	stick_origin = stick_center
	button_touch_owners.clear()
	_button_held.clear()
	if had_input:
		_emit_if_changed()
		queue_redraw()


func get_input_state() -> Dictionary:
	var jump := int(_button_held.get("jump", 0)) > 0
	var melee := int(_button_held.get("melee", 0)) > 0
	var fire := int(_button_held.get("fire", 0)) > 0
	var ping := int(_button_held.get("ping", 0)) > 0
	var flags := 0
	if jump:
		flags |= FLAG_JUMP
	if melee:
		flags |= FLAG_MELEE
	if fire:
		flags |= FLAG_FIRE
	if ping:
		flags |= FLAG_PING
	return {
		"axis": clampf(stick_vec.x, -1.0, 1.0),
		"aim_y": clampf(stick_vec.y, -1.0, 1.0),
		"jump": jump,
		"melee": melee,
		"fire": fire,
		"ping": ping,
		"flags": flags,
		"stick_vec": stick_vec,
	}


func get_stick_rect() -> Rect2:
	return Rect2(stick_center - Vector2(stick_radius, stick_radius), Vector2(stick_radius * 2.0, stick_radius * 2.0))


func get_button_rect(button_id: String) -> Rect2:
	for btn in buttons:
		if btn["id"] == button_id:
			var r := float(btn["radius"])
			var c: Vector2 = btn["center"]
			return Rect2(c - Vector2(r, r), Vector2(r * 2.0, r * 2.0))
	return Rect2()


func _emit_if_changed() -> void:
	var state := get_input_state()
	var sig := "%.2f,%.2f,%d" % [float(state["axis"]), float(state["aim_y"]), int(state["flags"])]
	if sig != _last_emitted_sig:
		_last_emitted_sig = sig
		input_changed.emit(state)


func _pulse_haptic(duration_ms: int) -> void:
	haptic_requested.emit(duration_ms)
	if OS.has_feature("web"):
		var mobile = JavaScriptBridge.get_interface("EmberMobile")
		if mobile != null:
			mobile.vibrate(duration_ms)


func _draw() -> void:
	if not visible:
		return
	_ensure_button_icons()
	var alpha_scale := 0.35 if blocked else 1.0
	var active_stick := stick_touch_id >= 0

	# Forged dark-obsidian & hammered-gold double-ring analog thumbstick
	var shadow_col := Color(0, 0, 0, 0.50 * alpha_scale)
	draw_circle(stick_origin + Vector2(0, 3), stick_radius + 4.0, shadow_col)
	draw_circle(stick_origin, stick_radius + 2.0, Color(0.055, 0.048, 0.042, 0.86 * alpha_scale))
	draw_circle(stick_origin, stick_radius - 3.0, Color(IRON_WELL.r, IRON_WELL.g, IRON_WELL.b, (0.90 if controller_layout else 0.72) * alpha_scale))

	var outer_gold := GOLD_BRIGHT if active_stick else GOLD_RING
	outer_gold.a *= alpha_scale
	draw_arc(stick_origin, stick_radius + 1.0, 0.0, TAU, 48, Color(GOLD_DARK.r, GOLD_DARK.g, GOLD_DARK.b, 0.90 * alpha_scale), 4.5, true)
	draw_arc(stick_origin, stick_radius, 0.0, TAU, 48, outer_gold, 2.4, true)
	draw_arc(stick_origin, stick_radius - 5.5, 0.0, TAU, 44, Color(outer_gold.r, outer_gold.g, outer_gold.b, 0.42 * alpha_scale), 1.4, true)
	draw_arc(stick_origin, stick_radius * DEAD_ZONE, 0.0, TAU, 24, Color(outer_gold.r, outer_gold.g, outer_gold.b, 0.22 * alpha_scale), 1.2, true)

	# 4 cardinal brass triangle ticks (N, E, S, W)
	for i in 4:
		var ang := float(i) * PI * 0.5
		var dir := Vector2(cos(ang), sin(ang))
		var perp := Vector2(-dir.y, dir.x)
		var tip := stick_origin + dir * (stick_radius + 7.0)
		var base_c := stick_origin + dir * (stick_radius - 1.5)
		var tri := PackedVector2Array([tip, base_c + perp * 4.5, base_c - perp * 4.5])
		draw_colored_polygon(tri, outer_gold)

	# Movable forged dome thumbstick knob
	var knob_pos := stick_origin + stick_vec * stick_radius * 0.68
	draw_circle(knob_pos + Vector2(0, 2.5), stick_knob_radius + 2.0, Color(0, 0, 0, 0.48 * alpha_scale))
	var knob_fill := IRON_KNOB
	knob_fill.a *= alpha_scale
	draw_circle(knob_pos, stick_knob_radius, knob_fill)
	draw_circle(knob_pos, stick_knob_radius * 0.72, Color(0.22, 0.20, 0.18, 0.85 * alpha_scale))
	draw_arc(knob_pos, stick_knob_radius, 0.0, TAU, 32, Color(0.42, 0.36, 0.28, 0.85 * alpha_scale), 2.0, true)
	var knob_rim := outer_gold
	draw_arc(knob_pos, stick_knob_radius - 2.0, 0.0, TAU, 32, knob_rim if active_stick else Color(knob_rim.r, knob_rim.g, knob_rim.b, 0.55 * alpha_scale), 2.0 if active_stick else 1.4, true)
	# Subtle top metallic sheen + center brass dimple
	draw_arc(knob_pos, stick_knob_radius * 0.50, -PI * 0.82, -PI * 0.18, 16, Color(1, 1, 1, 0.18 * alpha_scale), 2.0, true)
	draw_circle(knob_pos, 3.2, Color(knob_rim.r, knob_rim.g, knob_rim.b, 0.45 * alpha_scale))

	# Forged double-ring icon-only circular action buttons
	for btn in buttons:
		var bid := str(btn["id"])
		var center: Vector2 = btn["center"]
		var r := float(btn["radius"])
		var is_down := int(_button_held.get(bid, 0)) > 0
		var accent: Color = btn["accent"]

		draw_circle(center + Vector2(0, 3), r + 3.0, Color(0, 0, 0, 0.50 * alpha_scale))
		var well_fill := Color(accent.r * 0.65, accent.g * 0.45, accent.b * 0.25, 0.90) if is_down else IRON_WELL
		if bid == "fire" and is_down:
			well_fill = EMBER_PRESSED
		well_fill.a *= alpha_scale
		draw_circle(center, r, well_fill)

		var outer_ring := accent.lightened(0.22) if is_down else Color(GOLD_RING.r, GOLD_RING.g, GOLD_RING.b, 0.88)
		outer_ring.a *= alpha_scale
		draw_arc(center, r + 1.0, 0.0, TAU, 36, Color(GOLD_DARK.r, GOLD_DARK.g, GOLD_DARK.b, 0.92 * alpha_scale), 4.2, true)
		draw_arc(center, r, 0.0, TAU, 36, outer_ring, 2.6 if is_down else 2.1, true)
		draw_arc(center, r - 4.0, 0.0, TAU, 32, Color(accent.r, accent.g, accent.b, (0.85 if is_down else 0.42) * alpha_scale), 1.5, true)

		var tex: Texture2D = _button_icons.get(bid, null)
		if tex != null:
			var icon_sz := clampf(r * 1.12, 26.0, 42.0)
			var dst := Rect2(center - Vector2(icon_sz, icon_sz) * 0.5, Vector2(icon_sz, icon_sz))
			var mod := Color(1.0, 1.0, 1.0, alpha_scale)
			draw_texture_rect(tex, dst, false, mod)
