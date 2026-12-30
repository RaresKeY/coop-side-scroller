class_name WorldRenderer
extends Node2D
# Renders exact C++ stage_info() geometry using CraftPix tilesets, 4-layer
# parallax backgrounds, aerial perspective haze (ember_atmosphere.gdshader),
# animated ember/dust motes, torch glow halos, traps, checkpoint & portal,
# plus 1-4P framing camera with #49 dead zone, #50 look-ahead & #121 shake.

const ATMOSPHERE_SHADER = preload("res://shaders/ember_atmosphere.gdshader")
const VIEW_W := 960.0
const VIEW_H := 540.0
const DEAD_ZONE_FRAC := 0.2 # #49: central 1/5 width box
const LOOK_AHEAD_MAX := 64.0 # #50: smooth ease up to ~64 px ahead
const SHAKE_MAX := 6.0 # #121: bounded max 6 px
const NUM_MOTES := 28

const STAGE_TINTS := [
	{"bg": Color("7d9886"), "fog": Color("1f2c26"), "sky": Color("1a2621"), "mote": Color("c7ffbe"), "torch": Color("a6ff9e")},
	{"bg": Color("8b92a6"), "fog": Color("242838"), "sky": Color("1b1f2c"), "mote": Color("dce8ff"), "torch": Color("ffcf7d")},
	{"bg": Color("7f6d8c"), "fog": Color("1a1424"), "sky": Color("140f1c"), "mote": Color("b896ff"), "torch": Color("7fe8ff")},
	{"bg": Color("9b6d65"), "fog": Color("281312"), "sky": Color("1c0e10"), "mote": Color("ff9e5e"), "torch": Color("ff8c38")},
]

var stage_index := -1
var _stage_data: Dictionary = {}
var _tiles: Dictionary = {}
var _bg_layers: Array[Texture2D] = []
var _portal_tex: Texture2D
var _hazard_tex: Texture2D
var _checkpoint_tex: Texture2D
var _lamp_tex: Texture2D
var _atmo_mat: ShaderMaterial
var _time_sec := 0.0
var _motes: Array[Dictionary] = []

# Framing camera state (#49, #50, #121)
var cam_pos := Vector2(480.0, 270.0)
var _look_ahead := 0.0
var _shake_vec := Vector2.ZERO
var _shake_strength := 0.0
var _shake_dir := Vector2.ZERO

func _init():
	_atmo_mat = ShaderMaterial.new()
	_atmo_mat.shader = ATMOSPHERE_SHADER
	for i in range(NUM_MOTES):
		_motes.append({
			"x": fmod(float(i * 137), VIEW_W),
			"y": fmod(float(i * 89), VIEW_H),
			"vy": -14.0 - float(i % 5) * 6.0,
			"vx": sin(float(i)) * 8.0,
			"r": 1.2 + float(i % 3) * 0.7,
		})

func load_stage(index: int, stage_info: Dictionary = {}):
	var idx := clampi(index, 0, 3)
	if not stage_info.is_empty():
		_stage_data = stage_info
	if idx == stage_index and not _tiles.is_empty():
		queue_redraw()
		return
	stage_index = idx
	_tiles.clear()
	_bg_layers.clear()
	_portal_tex = null
	_hazard_tex = null
	_checkpoint_tex = null
	_lamp_tex = null

	var base := "res://assets/private/stages/stage_%d/" % idx
	for key in ["top", "fill", "plat"]:
		var p: String = base + "tile_" + str(key) + ".png"
		if ResourceLoader.exists(p):
			_tiles[key] = load(p) as Texture2D
	for lname in ["bg_sky.png", "bg_clouds.png", "bg_far.png", "bg_mid.png"]:
		var p: String = base + str(lname)
		if ResourceLoader.exists(p):
			_bg_layers.append(load(p) as Texture2D)
	if ResourceLoader.exists(base + "portal.png"):
		_portal_tex = load(base + "portal.png") as Texture2D
	if ResourceLoader.exists(base + "hazard.png"):
		_hazard_tex = load(base + "hazard.png") as Texture2D
	if ResourceLoader.exists(base + "checkpoint.png"):
		_checkpoint_tex = load(base + "checkpoint.png") as Texture2D
	if ResourceLoader.exists(base + "lamp.png"):
		_lamp_tex = load(base + "lamp.png") as Texture2D

	var tint: Dictionary = STAGE_TINTS[idx]
	_atmo_mat.set_shader_parameter("fog_color", tint.fog)
	_atmo_mat.set_shader_parameter("fog_density", 0.24)
	_atmo_mat.set_shader_parameter("vignette_strength", 0.22)
	queue_redraw()

func set_stage_info(stage_info: Dictionary):
	_stage_data = stage_info
	queue_redraw()

func add_shake(dir: Vector2, strength: float):
	var d := dir.normalized() if dir.length_squared() > 0.001 else Vector2(1.0, 0.0)
	_shake_dir = d
	_shake_strength = minf(SHAKE_MAX, _shake_strength + clampf(strength, 0.0, SHAKE_MAX))

func update_visuals(dt: float):
	_time_sec += dt
	_atmo_mat.set_shader_parameter("time_sec", _time_sec)
	for m in _motes:
		m.x = fmod(float(m.x) + float(m.vx) * dt + VIEW_W, VIEW_W)
		m.y = fmod(float(m.y) + float(m.vy) * dt + VIEW_H, VIEW_H)
	queue_redraw()

# #49 Dead zone + #50 velocity look-ahead + #121 directional screen shake
func update_camera(players: Array, stage_bounds: Rect2, dt: float, shake_enabled: bool = true) -> Dictionary:
	var count := 0
	var avg_x := 0.0
	var avg_vx := 0.0
	for p in players:
		if p is Dictionary and bool(p.get("alive", true)):
			avg_x += float(p.get("x", 0.0))
			avg_vx += float(p.get("vx", 0.0))
			count += 1
	if count > 0:
		avg_x /= float(count)
		avg_vx /= float(count)
		# #49: only pan when average player exits central 1/5 viewport width box
		var half_dead := VIEW_W * DEAD_ZONE_FRAC * 0.5
		var target_x := cam_pos.x
		if avg_x > cam_pos.x + half_dead:
			target_x = avg_x - half_dead
		elif avg_x < cam_pos.x - half_dead:
			target_x = avg_x + half_dead
		# #50: smooth look-ahead up to +-64 px
		var desired_ahead := clampf(avg_vx * 0.35, -LOOK_AHEAD_MAX, LOOK_AHEAD_MAX)
		_look_ahead = lerpf(_look_ahead, desired_ahead, clampf(dt * 4.5, 0.0, 1.0))
		target_x += _look_ahead
		var eff_w := maxf(240.0, get_viewport_rect().size.x) if is_inside_tree() else VIEW_W
		var min_x := stage_bounds.position.x + eff_w * 0.5
		var max_x := maxf(min_x, stage_bounds.end.x - eff_w * 0.5)
		var clamped_target := clampf(target_x, min_x, max_x)
		cam_pos.x = clamped_target if absf(cam_pos.x - clamped_target) > eff_w * 0.45 else lerpf(cam_pos.x, clamped_target, clampf(dt * 7.0, 0.0, 1.0))
		cam_pos.y = stage_bounds.end.y - VIEW_H * 0.5

	# #121: decay directional screen shake cleanly to zero
	if _shake_strength > 0.01 and shake_enabled:
		var osc := sin(_time_sec * 58.0)
		_shake_vec = (_shake_dir * osc * _shake_strength).limit_length(SHAKE_MAX)
		_shake_strength = maxf(0.0, _shake_strength - dt * 24.0)
	else:
		_shake_vec = Vector2.ZERO
		if not shake_enabled:
			_shake_strength = 0.0

	return {"position": cam_pos + _shake_vec, "shake": _shake_vec, "look_ahead": _look_ahead}

func _draw_tiled_rect(rect: Rect2, tex: Texture2D, fallback_col: Color):
	if tex == null:
		draw_rect(rect, fallback_col)
		draw_rect(rect.grow(-1.0), fallback_col.lightened(0.14), false, 1.0)
		return
	var tw := float(maxi(16, tex.get_width()))
	var th := float(maxi(16, tex.get_height()))
	var draw_sz := minf(32.0, maxf(tw, th))
	var y := rect.position.y
	while y < rect.end.y:
		var h := minf(draw_sz, rect.end.y - y)
		var x := rect.position.x
		while x < rect.end.x:
			var w := minf(draw_sz, rect.end.x - x)
			draw_texture_rect_region(tex, Rect2(x, y, w, h), Rect2(0, 0, tw * (w / draw_sz), th * (h / draw_sz)))
			x += draw_sz
		y += draw_sz

func _draw_glow(center: Vector2, radius: float, color: Color):
	for i in range(4):
		var frac := float(4 - i) / 4.0
		var c := color
		c.a = (0.06 if i == 0 else 0.09)
		draw_circle(center, radius * frac, c)

func _draw():
	var idx := clampi(stage_index, 0, 3)
	var tint: Dictionary = STAGE_TINTS[idx]
	var vp_sz := get_viewport_rect().size
	var draw_w := maxf(VIEW_W, vp_sz.x)
	var draw_h := maxf(VIEW_H, vp_sz.y)
	var view_left := cam_pos.x - draw_w * 0.5
	var view_top := cam_pos.y - draw_h * 0.5
	var screen_rect := Rect2(view_left, view_top, draw_w, draw_h)

	# Sky backdrop + 4-layer depth parallax (muted so actors pop sharply!)
	draw_rect(screen_rect, tint.sky)
	var speeds := [0.05, 0.14, 0.28, 0.45]
	for li in range(_bg_layers.size()):
		var tex := _bg_layers[li]
		if tex == null:
			continue
		var spd: float = speeds[mini(li, speeds.size() - 1)]
		var off_x := fmod(view_left * spd, draw_w)
		if off_x < 0.0:
			off_x += draw_w
		var lcol: Color = tint.bg.lerp(Color.WHITE, 0.12 if li == 0 else 0.0)
		lcol.a = 0.72 - float(li) * 0.06
		for tile_i in range(-1, 2):
			draw_texture_rect(tex, Rect2(view_left - off_x + float(tile_i) * draw_w, view_top, draw_w, draw_h), false, lcol)

	# Exact C++ platforms
	var platforms: Array = _stage_data.get("platforms", [])
	var top_tex: Texture2D = _tiles.get("top", null)
	var fill_tex: Texture2D = _tiles.get("fill", top_tex)
	var plat_tex: Texture2D = _tiles.get("plat", top_tex)
	for p in platforms:
		var r: Rect2 = p if p is Rect2 else Rect2(float(p.x), float(p.y), float(p.w), float(p.h))
		if r.size.y <= 34.0:
			_draw_tiled_rect(r, plat_tex, Color("4b5a63"))
		else:
			_draw_tiled_rect(Rect2(r.position.x, r.position.y, r.size.x, 32.0), top_tex, Color("4b5a63"))
			_draw_tiled_rect(Rect2(r.position.x, r.position.y + 32.0, r.size.x, r.size.y - 32.0), fill_tex, Color("313a40"))

	# Exact C++ hazards
	var hazards: Array = _stage_data.get("hazards", [])
	for h in hazards:
		var hr: Rect2 = h if h is Rect2 else Rect2(float(h.x), float(h.y), float(h.w), float(h.h))
		_draw_glow(hr.get_center(), 28.0, Color("ff6b35"))
		if _hazard_tex != null:
			var fw := float(mini(_hazard_tex.get_width(), 64))
			var fh := float(_hazard_tex.get_height())
			var fcount := maxi(1, int(_hazard_tex.get_width() / maxi(1, int(fw))))
			var fidx := int(_time_sec * 8.0) % fcount
			draw_texture_rect_region(_hazard_tex, hr, Rect2(float(fidx) * fw, 0.0, fw, fh))
		else:
			draw_rect(hr, Color("e65133"))

	# Checkpoint banner / brazier
	var cp = _stage_data.get("checkpoint", null)
	if cp != null:
		var cp_pos: Vector2 = cp if cp is Vector2 else Vector2(float(cp.x), float(cp.y))
		var active := bool(_stage_data.get("checkpoint_active", false))
		_draw_glow(cp_pos + Vector2(0, -32), 42.0 if active else 24.0, Color("ffd46b") if active else Color("7799bb"))
		if _checkpoint_tex != null:
			var fw := float(mini(_checkpoint_tex.get_width(), 64))
			var fcount := maxi(1, int(_checkpoint_tex.get_width() / maxi(1, int(fw))))
			var fidx := int(_time_sec * 7.0) % fcount
			draw_texture_rect_region(_checkpoint_tex, Rect2(cp_pos.x - 24, cp_pos.y - 56, 48, 56), Rect2(float(fidx) * fw, 0.0, fw, float(_checkpoint_tex.get_height())))
		else:
			draw_rect(Rect2(cp_pos.x - 4, cp_pos.y - 52, 8, 52), Color("ffd46b") if active else Color("8aa4b8"))

	# Stage portal
	var portal = _stage_data.get("portal", null)
	if portal != null:
		var pp: Vector2 = portal if portal is Vector2 else Vector2(float(portal.x), float(portal.y))
		var pulse := 1.0 + 0.14 * sin(_time_sec * 4.0)
		_draw_glow(pp + Vector2(0, -40), 54.0 * pulse, tint.torch)
		if _portal_tex != null:
			draw_texture_rect(_portal_tex, Rect2(pp.x - 32, pp.y - 76, 64, 76), false)
		else:
			draw_rect(Rect2(pp.x - 22, pp.y - 68, 44, 68), tint.torch)

	# Ambient ember/dust motes
	for m in _motes:
		var mc: Color = tint.mote
		mc.a = 0.25 + 0.18 * sin(_time_sec * 2.5 + float(m.x) * 0.05)
		draw_circle(Vector2(view_left + float(m.x), view_top + float(m.y)), float(m.r), mc)

	# Subtle ground mist & atmospheric vignette tint
	var mist_col: Color = tint.fog
	mist_col.a = 0.22
	draw_rect(Rect2(view_left, view_top + draw_h * 0.72, draw_w, draw_h * 0.28), mist_col)
