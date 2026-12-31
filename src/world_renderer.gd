class_name WorldRenderer
extends Node2D
# Renders exact C++ stage_info() geometry using CraftPix 9-slice ground tiles,
# 3-slice floating platforms, 4-layer parallax backgrounds, aerial perspective
# haze (ember_atmosphere.gdshader), animated ember/dust motes, torch halos,
# grounded stage props, type-specific traps, checkpoint & portal, plus 1-4P
# framing camera with #49 dead zone, #50 look-ahead & #121 shake.

const ATMOSPHERE_SHADER = preload("res://shaders/ember_atmosphere.gdshader")
const VIEW_W := 960.0
const VIEW_H := 540.0
const TILE_SZ := 32.0
const DEAD_ZONE_FRAC := 0.2 # #49: central 1/5 width box
const LOOK_AHEAD_MAX := 64.0 # #50: smooth ease up to ~64 px ahead
const SHAKE_MAX := 6.0 # #121: bounded max 6 px
const NUM_MOTES := 28

const STAGE_TINTS := [
	{"bg": Color("90a899"), "fog": Color("1f2c26"), "sky": Color("1a2621"), "mote": Color("c7ffbe"), "torch": Color("a6ff9e")},
	{"bg": Color("8b92a6"), "fog": Color("242838"), "sky": Color("1b1f2c"), "mote": Color("dce8ff"), "torch": Color("ffcf7d")},
	{"bg": Color("7f6d8c"), "fog": Color("1a1424"), "sky": Color("140f1c"), "mote": Color("b896ff"), "torch": Color("7fe8ff")},
	{"bg": Color("a8776e"), "fog": Color("281312"), "sky": Color("1c0e10"), "mote": Color("ff9e5e"), "torch": Color("ff8c38")},
]

static var _clips_cache: Dictionary = {}

var stage_index := -1
var _stage_data: Dictionary = {}
var _stage_meta: Dictionary = {}
var _tiles: Dictionary = {}
var _bg_layers: Array[Texture2D] = []
var _portal_tex: Texture2D
var _checkpoint_tex: Texture2D
var _hazard_tex: Texture2D
var _hazard_spikes_tex: Texture2D
var _hazard_liquid_tex: Texture2D
var _hazard_flame_tex: Texture2D
var _prop_0_tex: Texture2D
var _prop_1_tex: Texture2D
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

static func _load_clips() -> Dictionary:
	if _clips_cache.is_empty():
		var raw := FileAccess.get_file_as_string("res://assets/craftpix-clips.json")
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary:
			_clips_cache = parsed
	return _clips_cache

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
	_stage_meta = _load_clips().get("stages", {}).get(str(idx), {})
	_tiles.clear()
	_bg_layers.clear()
	_portal_tex = null
	_checkpoint_tex = null
	_hazard_tex = null
	_hazard_spikes_tex = null
	_hazard_liquid_tex = null
	_hazard_flame_tex = null
	_prop_0_tex = null
	_prop_1_tex = null
	_lamp_tex = null

	var base := "res://assets/private/stages/stage_%d/" % idx
	for key in ["top_l", "top_m", "top_r", "fill_l", "fill_m", "fill_r", "plat_l", "plat_m", "plat_r", "top", "fill", "plat"]:
		var p: String = base + "tile_" + str(key) + ".png"
		if ResourceLoader.exists(p):
			_tiles[key] = load(p) as Texture2D
	for lname in ["bg_sky.png", "bg_clouds.png", "bg_far.png", "bg_mid.png"]:
		var p: String = base + str(lname)
		if ResourceLoader.exists(p):
			_bg_layers.append(load(p) as Texture2D)
	if ResourceLoader.exists(base + "portal.png"):
		_portal_tex = load(base + "portal.png") as Texture2D
	if ResourceLoader.exists(base + "checkpoint.png"):
		_checkpoint_tex = load(base + "checkpoint.png") as Texture2D
	if ResourceLoader.exists(base + "hazard.png"):
		_hazard_tex = load(base + "hazard.png") as Texture2D
	if ResourceLoader.exists(base + "hazard_spikes.png"):
		_hazard_spikes_tex = load(base + "hazard_spikes.png") as Texture2D
	if ResourceLoader.exists(base + "hazard_liquid.png"):
		_hazard_liquid_tex = load(base + "hazard_liquid.png") as Texture2D
	if ResourceLoader.exists(base + "hazard_flame.png"):
		_hazard_flame_tex = load(base + "hazard_flame.png") as Texture2D
	if ResourceLoader.exists(base + "prop_0.png"):
		_prop_0_tex = load(base + "prop_0.png") as Texture2D
	if ResourceLoader.exists(base + "prop_1.png"):
		_prop_1_tex = load(base + "prop_1.png") as Texture2D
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
		var half_dead := VIEW_W * DEAD_ZONE_FRAC * 0.5
		var target_x := cam_pos.x
		if avg_x > cam_pos.x + half_dead:
			target_x = avg_x - half_dead
		elif avg_x < cam_pos.x - half_dead:
			target_x = avg_x + half_dead
		var desired_ahead := clampf(avg_vx * 0.35, -LOOK_AHEAD_MAX, LOOK_AHEAD_MAX)
		_look_ahead = lerpf(_look_ahead, desired_ahead, clampf(dt * 4.5, 0.0, 1.0))
		target_x += _look_ahead
		var eff_w := maxf(240.0, get_viewport_rect().size.x) if is_inside_tree() else VIEW_W
		var min_x := stage_bounds.position.x + eff_w * 0.5
		var max_x := maxf(min_x, stage_bounds.end.x - eff_w * 0.5)
		var clamped_target := clampf(target_x, min_x, max_x)
		cam_pos.x = clamped_target if absf(cam_pos.x - clamped_target) > eff_w * 0.45 else lerpf(cam_pos.x, clamped_target, clampf(dt * 7.0, 0.0, 1.0))
		cam_pos.y = stage_bounds.end.y - VIEW_H * 0.5

	if _shake_strength > 0.01 and shake_enabled:
		var osc := sin(_time_sec * 58.0)
		_shake_vec = (_shake_dir * osc * _shake_strength).limit_length(SHAKE_MAX)
		_shake_strength = maxf(0.0, _shake_strength - dt * 24.0)
	else:
		_shake_vec = Vector2.ZERO
		if not shake_enabled:
			_shake_strength = 0.0

	return {"position": cam_pos + _shake_vec, "shake": _shake_vec, "look_ahead": _look_ahead}

func _strip_meta(meta_key: String, tex: Texture2D) -> Dictionary:
	var md = _stage_meta.get(meta_key, {})
	if md is Dictionary and md.has("frame_w") and md.has("frame_h") and md.has("frame_count"):
		return {
			"count": maxi(1, int(md.frame_count)),
			"w": float(maxi(1, int(md.frame_w))),
			"h": float(maxi(1, int(md.frame_h))),
		}
	if tex != null:
		return {"count": 1, "w": float(tex.get_width()), "h": float(tex.get_height())}
	return {"count": 1, "w": 32.0, "h": 32.0}

func _tile_tex(primary: String, fallback: String) -> Texture2D:
	var t: Texture2D = _tiles.get(primary, null)
	if t != null:
		return t
	return _tiles.get(fallback, null)

func _draw_3slice_row(rect: Rect2, tex_l: Texture2D, tex_m: Texture2D, tex_r: Texture2D, fallback_col: Color):
	if tex_m == null:
		draw_rect(rect, fallback_col)
		draw_rect(rect.grow(-1.0), fallback_col.lightened(0.14), false, 1.0)
		return
	var tl: Texture2D = tex_l if tex_l != null else tex_m
	var tr: Texture2D = tex_r if tex_r != null else tex_m
	var cap_w := minf(TILE_SZ, rect.size.x * 0.5)
	var mid_left := rect.position.x + cap_w
	var mid_right := rect.end.x - cap_w
	var h := rect.size.y

	# Left cap (flush at rect.position.x, rect.position.y)
	draw_texture_rect_region(tl, Rect2(rect.position.x, rect.position.y, cap_w, h), Rect2(0, 0, tl.get_width(), tl.get_height()))

	# Seamless tiled middle strip
	var x := mid_left
	var mw := float(tex_m.get_width())
	var mh := float(tex_m.get_height())
	while x < mid_right - 0.01:
		var seg_w := minf(TILE_SZ, mid_right - x)
		draw_texture_rect_region(tex_m, Rect2(x, rect.position.y, seg_w, h), Rect2(0, 0, mw * (seg_w / TILE_SZ), mh))
		x += TILE_SZ

	# Right cap (flush at rect.end.x, rect.position.y)
	if rect.size.x > cap_w + 0.01:
		draw_texture_rect_region(tr, Rect2(mid_right, rect.position.y, cap_w, h), Rect2(0, 0, tr.get_width(), tr.get_height()))

func _draw_9slice_platform(r: Rect2):
	var top_l := _tile_tex("top_l", "top")
	var top_m := _tile_tex("top_m", "top")
	var top_r := _tile_tex("top_r", "top")
	var fill_l := _tile_tex("fill_l", "fill")
	var fill_m := _tile_tex("fill_m", "fill")
	var fill_r := _tile_tex("fill_r", "fill")
	if fill_m == null:
		fill_m = top_m
	var top_h := minf(TILE_SZ, r.size.y)
	_draw_3slice_row(Rect2(r.position.x, r.position.y, r.size.x, top_h), top_l, top_m, top_r, Color("4b5a63"))
	var y := r.position.y + top_h
	while y < r.end.y - 0.01:
		var row_h := minf(TILE_SZ, r.end.y - y)
		_draw_3slice_row(Rect2(r.position.x, y, r.size.x, row_h), fill_l, fill_m, fill_r, Color("313a40"))
		y += TILE_SZ

func _draw_glow(center: Vector2, radius: float, color: Color):
	for i in range(4):
		var frac := float(4 - i) / 4.0
		var c := color
		c.a = (0.06 if i == 0 else 0.09)
		draw_circle(center, radius * frac, c)

func _draw_bottom_aligned_strip(tex: Texture2D, meta_key: String, foot_pos: Vector2, target_h: float, fps: float, tint: Color = Color.WHITE):
	if tex == null:
		return
	var md := _strip_meta(meta_key, tex)
	var fcount := int(md.count)
	var fw := float(md.w)
	var fh := float(md.h)
	var fidx := int(_time_sec * fps) % fcount
	var draw_w := target_h * (fw / maxf(1.0, fh))
	var dest := Rect2(foot_pos.x - draw_w * 0.5, foot_pos.y - target_h, draw_w, target_h)
	draw_texture_rect_region(tex, dest, Rect2(float(fidx) * fw, 0.0, fw, fh), tint)

func _draw_grounded_props(platforms: Array, cp_x: float, portal_x: float, torch_color: Color):
	if _prop_0_tex == null and _prop_1_tex == null and _lamp_tex == null:
		return
	var prop_defs := [
		{"tex": _prop_0_tex, "meta": "prop_0", "h": 54.0, "fps": 1.0, "is_lamp": false},
		{"tex": _lamp_tex, "meta": "lamp_meta", "h": 44.0, "fps": 7.0, "is_lamp": true},
		{"tex": _prop_1_tex, "meta": "prop_1", "h": 34.0, "fps": 1.0, "is_lamp": false},
	]
	for pi in range(platforms.size()):
		var p = platforms[pi]
		var is_solid := true
		var r := Rect2()
		if p is Rect2:
			r = p
			is_solid = r.size.y > 34.0
		else:
			r = Rect2(float(p.x), float(p.y), float(p.w), float(p.h))
			is_solid = int(p.get("kind", 0)) == 0
		if not is_solid or r.size.x < 220.0:
			continue
		var slot_idx := 0
		var x := r.position.x + 110.0 + float((pi * 37) % 60)
		while x < r.end.x - 110.0:
			if absf(x - cp_x) > 76.0 and absf(x - portal_x) > 96.0:
				var pd: Dictionary = prop_defs[(pi + slot_idx) % prop_defs.size()]
				var ptex: Texture2D = pd.tex
				if ptex != null:
					var h_draw := float(pd.h)
					if bool(pd.is_lamp):
						_draw_glow(Vector2(x, r.position.y - h_draw * 0.7), 34.0 + 4.0 * sin(_time_sec * 5.0 + x * 0.03), torch_color)
					_draw_bottom_aligned_strip(ptex, str(pd.meta), Vector2(x, r.position.y), h_draw, float(pd.fps), Color(0.92, 0.92, 0.96, 0.95))
			slot_idx += 1
			x += 230.0 + float(((pi * 53 + slot_idx * 41) % 70))

func _draw():
	var idx := clampi(stage_index, 0, 3)
	var tint: Dictionary = STAGE_TINTS[idx]
	var vp_sz := get_viewport_rect().size
	var draw_w := maxf(VIEW_W, vp_sz.x)
	var draw_h := maxf(VIEW_H, vp_sz.y)
	var view_left := cam_pos.x - draw_w * 0.5
	var view_top := cam_pos.y - draw_h * 0.5
	var screen_rect := Rect2(view_left, view_top, draw_w, draw_h)

	# Sky backdrop + 4-layer depth parallax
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

	var platforms: Array = _stage_data.get("platforms", [])
	var cp = _stage_data.get("checkpoint", null)
	var cp_x := -9999.0
	if cp != null:
		cp_x = (cp as Vector2).x if cp is Vector2 else float(cp.x)
	var portal = _stage_data.get("portal", null)
	var portal_x := -9999.0
	if portal != null:
		portal_x = (portal as Vector2).x if portal is Vector2 else float(portal.x)

	# Grounded decorative stage props sit BEHIND actors & flush on solid platform tops
	_draw_grounded_props(platforms, cp_x, portal_x, tint.torch)

	# Exact C++ platforms: 9-slice solid ground vs 3-slice one-way ledges
	var plat_l := _tile_tex("plat_l", "plat")
	var plat_m := _tile_tex("plat_m", "plat")
	var plat_r := _tile_tex("plat_r", "plat")
	for p in platforms:
		var r: Rect2
		var is_one_way := false
		if p is Rect2:
			r = p
			is_one_way = r.size.y <= 34.0
		else:
			r = Rect2(float(p.x), float(p.y), float(p.w), float(p.h))
			is_one_way = int(p.get("kind", 0)) == 1
		if is_one_way:
			_draw_3slice_row(r, plat_l, plat_m, plat_r, Color("4b5a63"))
		else:
			_draw_9slice_platform(r)

	# Subterranean bedrock below world bottom (y=720) so tall portrait screens
	# never show parallax sky peeking beneath the earth slab behind touch controls.
	var view_bottom := view_top + draw_h
	if view_bottom > 720.0:
		var bed_h := view_bottom - 720.0
		var fill_tex := _tile_tex("fill_m", "fill")
		if fill_tex != null:
			var fy := 720.0
			while fy < view_bottom - 0.01:
				var seg_h := minf(TILE_SZ, view_bottom - fy)
				var fx := floorf(view_left / TILE_SZ) * TILE_SZ
				while fx < view_left + draw_w:
					draw_texture_rect(fill_tex, Rect2(fx, fy, TILE_SZ, seg_h), false, Color(0.55, 0.53, 0.56, 1.0))
					fx += TILE_SZ
				fy += TILE_SZ
		else:
			draw_rect(Rect2(view_left, 720.0, draw_w, bed_h), Color("191614"))

	# Exact C++ hazards, selected by kind (0/2=spikes, 1=liquid, 3=flame)
	var hazards: Array = _stage_data.get("hazards", [])
	for h in hazards:
		var hr: Rect2
		var hkind := 0
		var is_active := true
		if h is Rect2:
			hr = h
		else:
			hr = Rect2(float(h.x), float(h.y), float(h.w), float(h.h))
			hkind = int(h.get("kind", 0))
			is_active = bool(h.get("active", true))

		var htex: Texture2D = null
		var hmeta_key := "hazard_spikes"
		var hfps := 5.0
		var glow_col := Color("ff6b35")
		if hkind == 1:
			htex = _hazard_liquid_tex if _hazard_liquid_tex != null else _hazard_tex
			hmeta_key = "hazard_liquid"
			hfps = 6.0
			glow_col = Color("4ee48a") if idx == 2 else (Color("5aaeff") if idx == 0 else Color("ff7b29"))
		elif hkind == 3:
			htex = _hazard_flame_tex if _hazard_flame_tex != null else _hazard_tex
			hmeta_key = "hazard_flame"
			hfps = 10.0
			glow_col = Color("ff8c38")
		else:
			htex = _hazard_spikes_tex if _hazard_spikes_tex != null else _hazard_tex
			hmeta_key = "hazard_spikes"
			hfps = 3.0
			glow_col = Color("ff6b35")

		if is_active:
			_draw_glow(hr.get_center(), 26.0, glow_col)

		if htex != null:
			var md := _strip_meta(hmeta_key, htex)
			var fcount := int(md.count)
			var fw := float(md.w)
			var fh := float(md.h)
			var fidx := (int(_time_sec * hfps) % fcount) if is_active else 0
			var haz_draw_h := hr.size.y if is_active else maxf(6.0, hr.size.y * 0.28)
			var draw_y := hr.end.y - haz_draw_h
			var tile_w := maxf(12.0, hr.size.y * (fw / maxf(1.0, fh)))
			var mod := Color.WHITE if is_active else Color(0.55, 0.55, 0.62, 0.55)
			var src_y := 0.0 if is_active else fh * 0.65
			var src_h := fh if is_active else fh * 0.35
			var x := hr.position.x
			while x < hr.end.x - 0.01:
				var seg_w := minf(tile_w, hr.end.x - x)
				draw_texture_rect_region(
					htex,
					Rect2(x, draw_y, seg_w, haz_draw_h),
					Rect2(float(fidx) * fw, src_y, fw * (seg_w / tile_w), src_h),
					mod
				)
				x += tile_w
		else:
			draw_rect(hr, Color("e65133") if is_active else Color("5c332c88"))

	# Checkpoint banner / statue (strictly bottom-aligned on cp_pos.y)
	if cp != null:
		var cp_pos: Vector2 = cp if cp is Vector2 else Vector2(float(cp.x), float(cp.y))
		var active := bool(_stage_data.get("checkpoint_active", false))
		_draw_glow(cp_pos + Vector2(0, -28), 44.0 if active else 24.0, Color("ffd46b") if active else Color("7799bb"))
		if _checkpoint_tex != null:
			_draw_bottom_aligned_strip(_checkpoint_tex, "checkpoint_meta", cp_pos, 56.0, 6.0, Color.WHITE if active else Color(0.84, 0.88, 0.96, 0.95))
		else:
			draw_rect(Rect2(cp_pos.x - 4, cp_pos.y - 52, 8, 52), Color("ffd46b") if active else Color("8aa4b8"))

	# Stage portal door (strictly bottom-aligned on pp.y)
	if portal != null:
		var pp: Vector2 = portal if portal is Vector2 else Vector2(float(portal.x), float(portal.y))
		var portal_open := bool(_stage_data.get("portal_open", true))
		var pulse := 1.0 + 0.14 * sin(_time_sec * 4.0)
		_draw_glow(pp + Vector2(0, -40), (56.0 if portal_open else 28.0) * pulse, tint.torch)
		if _portal_tex != null:
			_draw_bottom_aligned_strip(_portal_tex, "portal_meta", pp, 82.0, 1.0, Color.WHITE if portal_open else Color(0.75, 0.78, 0.86, 0.92))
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
