class_name WeaponVfxManager
extends Node2D
## Lightweight transparent world-space VFX overlay hosting Projectile Workshop
## Flow, Sequence/Families, plasma.gdshader, spectral_flow.gdshader and
## impact.gdshader effects directly in world coordinates.
##
## Visual-only contract: gameplay collision and damage stay strictly in C++ ec_v2_*.
## No lab background, grid, guide circles or text labels are rendered.

const Recipes = preload("res://src/weapons/recipes.gd")
const Flow = preload("res://src/weapons/flow.gd")
const Families = preload("res://src/weapons/families.gd")
const WeaponCatalogScript = preload("res://src/weapons/weapon_catalog.gd")
const PLASMA_SHADER = preload("res://shaders/weapons/plasma.gdshader")
const IMPACT_SHADER = preload("res://shaders/weapons/impact.gdshader")

const MAX_ACTIVE_EFFECTS := 16
const MAX_IMPACTS := 12
const MOBILE_FLOW_LIMIT := 160
const REDUCED_FLOW_LIMIT := 80
const MOBILE_CHARGE_FLOW_LIMIT := 64
const REDUCED_CHARGE_FLOW_LIMIT := 32
const MAX_IMPACT_SPARKS := 28
const REDUCED_IMPACT_SPARKS := 10
const MAX_EMISSION_RATE := 48.0
const REDUCED_EMISSION_RATE := 26.0
const MAX_GAMEPLAY_CHARGE := 0.12
const MAX_EFFECT_AGE := 7.0
const DEFAULT_CORE_EXTENT := 2.5

# Ordered oldest-first for deterministic FIFO eviction at MAX_ACTIVE_EFFECTS.
var _effects: Array[Dictionary] = []
var _by_proj_id: Dictionary = {}
var _impacts: Array[Dictionary] = []
var _white_tex: ImageTexture
var _clock := 0.0
var _low_flash := false
var _reduced_motion := false
var _next_anon_id := -1

class _EffectHost extends Node2D:
	## Minimal host facade expected by sequence.gd / attacks.gd / more_attacks.gd / families.gd.
	var source := Vector2.ZERO
	var target := Vector2.RIGHT * 240.0
	var orb: Sprite2D
	var clock := 0.0
	var core_extent := DEFAULT_CORE_EXTENT
	var shots := 0
	var hits := 0
	var misses := 0
	var looping := false
	var marks := false

	func cleanup() -> void:
		if orb != null:
			orb.free()
			orb = null

func _init() -> void:
	var img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	_white_tex = ImageTexture.create_from_image(img)

func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	if dt <= 0.0:
		return
	advance(dt)

func advance(dt: float) -> void:
	if dt <= 0.0:
		return
	_clock += dt
	for i in range(_effects.size() - 1, -1, -1):
		var entry: Dictionary = _effects[i]
		entry.age = float(entry.age) + dt
		var mode := int(entry.mode)
		if mode == 0:
			_advance_direct(entry, dt)
		else:
			_advance_family(entry, dt)
		if bool(entry.finished) or float(entry.age) >= MAX_EFFECT_AGE:
			_dispose_entry(entry)
			_effects.remove_at(i)
	for i in range(_impacts.size() - 1, -1, -1):
		var imp: Dictionary = _impacts[i]
		imp.age = float(imp.age) + dt
		var sprite: Sprite2D = imp.sprite
		var t := clampf(float(imp.age) / maxf(0.05, float(imp.life)), 0.0, 1.0)
		var mat: ShaderMaterial = sprite.material
		mat.set_shader_parameter("progress", t)
		mat.set_shader_parameter("clock", _clock)
		if float(imp.age) >= float(imp.life):
			sprite.free()
			_impacts.remove_at(i)

func set_accessibility(low_flash: bool, reduced_motion: bool) -> void:
	_low_flash = low_flash
	_reduced_motion = reduced_motion

func active_effect_count() -> int:
	return _effects.size()

func clear_all() -> void:
	for entry in _effects:
		_dispose_entry(entry)
	_effects.clear()
	_by_proj_id.clear()
	for imp in _impacts:
		var sprite: Sprite2D = imp.sprite
		if is_instance_valid(sprite):
			sprite.free()
	_impacts.clear()

func spawn_weapon_effect(proj_id: int, weapon_id: int, source_pos: Vector2, target_pos: Vector2, floor_y: float, seed_val: int = 1) -> void:
	var id := proj_id
	if id < 0:
		id = _next_anon_id
		_next_anon_id -= 1
	if _by_proj_id.has(id):
		var old_entry: Dictionary = _by_proj_id[id]
		_dispose_entry(old_entry)
		_effects.erase(old_entry)
	while _effects.size() >= MAX_ACTIVE_EFFECTS:
		var oldest: Dictionary = _effects.pop_front()
		_dispose_entry(oldest)

	var settings := _tune_settings_for_gameplay(WeaponCatalogScript.recipe_for(weapon_id), seed_val)
	var cast_mode := int(settings.cast_mode)
	var entry: Dictionary
	if cast_mode == 0:
		entry = _create_direct_effect(id, weapon_id, settings, source_pos, target_pos)
	else:
		entry = _create_family_effect(id, weapon_id, settings, source_pos, target_pos, floor_y)
	_effects.append(entry)
	_by_proj_id[id] = entry

func update_projectile(proj_id: int, pos: Vector2, vel: Vector2) -> void:
	if not _by_proj_id.has(proj_id):
		return
	var entry: Dictionary = _by_proj_id[proj_id]
	entry.seen_sync = true
	entry.last_pos = pos
	entry.vel = vel
	if int(entry.mode) == 0:
		var core: Sprite2D = entry.core
		var wake = entry.wake
		var prev_pos: Vector2 = entry.pos
		entry.pos = pos
		if is_instance_valid(core) and bool(entry.alive):
			core.position = pos
			if vel.length_squared() > 1.0:
				core.rotation = vel.angle()
		if is_instance_valid(wake) and bool(entry.alive) and prev_pos.distance_squared_to(pos) > 0.25:
			var size_scale := float(entry.settings.size) * 0.65
			wake.emit_between(prev_pos, pos, 1.0 / 60.0, size_scale, 1.0)
	else:
		var host: _EffectHost = entry.host
		if is_instance_valid(host):
			var local_pos := pos - host.position
			host.target = local_pos

func trigger_impact(proj_id: int, pos: Vector2) -> void:
	var settings: Dictionary = {}
	if _by_proj_id.has(proj_id):
		var entry: Dictionary = _by_proj_id[proj_id]
		settings = entry.settings
		entry.impacted = true
		if int(entry.mode) == 0:
			entry.alive = false
			var core: Sprite2D = entry.core
			if is_instance_valid(core):
				core.visible = false
			var wake = entry.wake
			if is_instance_valid(wake):
				wake.release_charge()
		else:
			var host: _EffectHost = entry.host
			if is_instance_valid(host):
				host.target = pos - host.position
	else:
		settings = _tune_settings_for_gameplay(WeaponCatalogScript.recipe_for(0), 1)
	_spawn_impact(pos, settings)

func sync_projectiles(projectiles: Array, floor_y: float) -> void:
	var seen: Dictionary = {}
	for raw in projectiles:
		if not (raw is Dictionary):
			continue
		var p: Dictionary = raw
		var proj_id := int(p.get("id", -1))
		if proj_id < 0:
			continue
		seen[proj_id] = true
		var weapon_id := int(p.get("weapon_id", 0))
		var pos := Vector2(float(p.get("x", 0.0)), float(p.get("y", 0.0)))
		var vel := Vector2(float(p.get("vx", 0.0)), float(p.get("vy", 0.0)))
		if not _by_proj_id.has(proj_id):
			var dir := vel.normalized() if vel.length_squared() > 1.0 else Vector2.RIGHT
			var target := pos + dir * 240.0
			target.y = clampf(target.y, floor_y - 260.0, floor_y)
			spawn_weapon_effect(proj_id, weapon_id, pos, target, floor_y, proj_id * 97 + weapon_id * 31 + 1)
		update_projectile(proj_id, pos, vel)
	for entry in _effects:
		var id := int(entry.proj_id)
		if bool(entry.alive) and not seen.has(id) and bool(entry.seen_sync):
			if int(entry.mode) == 0:
				trigger_impact(id, Vector2(entry.pos))
			else:
				entry.alive = false

func _tune_settings_for_gameplay(base: Dictionary, seed_val: int) -> Dictionary:
	var s := base.duplicate(true)
	s.seed = clampi(abs(seed_val), 1, 2147483646)
	s.charge = minf(float(s.charge), MAX_GAMEPLAY_CHARGE)
	s.rest = 0.05
	s.background = 0.0
	var opacity_scale := 0.52 if _low_flash else 0.78
	var halo_scale := 0.35 if _low_flash else 0.62
	s.opacity = clampf(float(s.opacity) * opacity_scale, 0.08, 1.0)
	s.halo = clampf(float(s.halo) * halo_scale, 0.0, 0.9)
	s.emission = minf(float(s.emission), REDUCED_EMISSION_RATE if _reduced_motion else MAX_EMISSION_RATE)
	s.impact_count = mini(int(s.impact_count), REDUCED_IMPACT_SPARKS if _reduced_motion else MAX_IMPACT_SPARKS)
	if _reduced_motion:
		s.impact_life = minf(float(s.impact_life), 0.4)
		s.lifetime = minf(float(s.lifetime), 0.55)
		s.flicker = float(s.flicker) * 0.35
	if _low_flash:
		s.flicker = float(s.flicker) * 0.25
		s.exposure = minf(float(s.exposure), -0.35)
	return s

func _apply_core_material(mat: ShaderMaterial, s: Dictionary) -> void:
	mat.set_shader_parameter("core_kind", int(s.core_kind))
	mat.set_shader_parameter("core_color", Recipes.grade(Color(s.core_color), s))
	mat.set_shader_parameter("hot_color", Recipes.grade(Color(s.hot_color), s))
	mat.set_shader_parameter("body_color", Recipes.grade(Color(s.body_color), s))
	mat.set_shader_parameter("halo_color", Recipes.grade(Color(s.halo_color), s))
	mat.set_shader_parameter("halo", float(s.halo))
	mat.set_shader_parameter("core_size", float(s.core_size))
	mat.set_shader_parameter("core_stretch", float(s.core_stretch))
	mat.set_shader_parameter("core_pulse", float(s.core_pulse) * (0.2 if _reduced_motion else 1.0))
	mat.set_shader_parameter("core_pulse_rate", float(s.core_pulse_rate))
	mat.set_shader_parameter("core_spin", float(s.core_spin) * (0.3 if _reduced_motion else 1.0))
	mat.set_shader_parameter("core_edge", float(s.core_edge))
	mat.set_shader_parameter("core_turbulence", float(s.core_turbulence))
	mat.set_shader_parameter("core_orbit", float(s.core_orbit))
	mat.set_shader_parameter("core_satellites", float(s.core_satellites))
	mat.set_shader_parameter("core_blend", float(s.core_blend))
	mat.set_shader_parameter("canvas_extent", DEFAULT_CORE_EXTENT)
	mat.set_shader_parameter("intensity", float(s.opacity) * (0.72 if _low_flash else 0.95))
	mat.set_shader_parameter("clock", _clock)

func _create_direct_effect(id: int, weapon_id: int, settings: Dictionary, source_pos: Vector2, target_pos: Vector2) -> Dictionary:
	var root := Node2D.new()
	root.name = "WeaponDirect_%d" % id
	add_child(root)
	var wake = Flow.new()
	wake.sample_limit = REDUCED_FLOW_LIMIT if _reduced_motion else MOBILE_FLOW_LIMIT
	root.add_child(wake)
	if wake.material == null:
		wake._ready()
	wake.configure(settings)
	var core := Sprite2D.new()
	core.texture = _white_tex
	var mat := ShaderMaterial.new()
	mat.shader = PLASMA_SHADER
	_apply_core_material(mat, settings)
	core.material = mat
	core.position = source_pos
	core.scale = Vector2.ONE * 96.0 * DEFAULT_CORE_EXTENT * float(settings.size) * 0.45
	var dir := source_pos.direction_to(target_pos)
	if dir.length_squared() < 0.01:
		dir = Vector2.RIGHT
	core.rotation = dir.angle()
	root.add_child(core)
	wake.emit_between(source_pos, source_pos, 1.0 / 60.0, float(settings.size) * 0.65, 0.5)
	return {
		"proj_id": id,
		"weapon_id": weapon_id,
		"mode": 0,
		"settings": settings,
		"root": root,
		"wake": wake,
		"core": core,
		"pos": source_pos,
		"last_pos": source_pos,
		"vel": dir * float(settings.speed),
		"age": 0.0,
		"alive": true,
		"impacted": false,
		"seen_sync": false,
		"finished": false,
	}

func _create_family_effect(id: int, weapon_id: int, settings: Dictionary, source_pos: Vector2, target_pos: Vector2, floor_y: float) -> Dictionary:
	var host := _EffectHost.new()
	host.name = "WeaponFamily_%d" % id
	# Anchor a local frame so all Workshop WALLS/REGION bounds apply identically
	# anywhere inside the 3200x720 world.
	var firing_left := target_pos.x < source_pos.x
	var local_src_x := 760.0 if firing_left else 160.0
	var frame_origin := Vector2(source_pos.x - local_src_x, floor_y - 360.0)
	host.position = frame_origin
	var local_source := source_pos - frame_origin
	var local_target := target_pos - frame_origin
	if local_source.distance_to(local_target) < 40.0:
		local_target = local_source + Vector2(-220.0 if firing_left else 220.0, 0.0)
	local_target.y = clampf(local_target.y, 60.0, 360.0)
	host.source = local_source
	host.target = local_target
	host.core_extent = DEFAULT_CORE_EXTENT
	host.clock = _clock
	host.looping = false
	host.marks = false

	var orb := Sprite2D.new()
	orb.texture = _white_tex
	var mat := ShaderMaterial.new()
	mat.shader = PLASMA_SHADER
	_apply_core_material(mat, settings)
	orb.material = mat
	orb.visible = false
	host.orb = orb
	add_child(host)

	var fx = Families.new()
	host.add_child(fx)
	fx.setup(host)
	if is_instance_valid(fx.charge_wake):
		fx.charge_wake.sample_limit = REDUCED_CHARGE_FLOW_LIMIT if _reduced_motion else MOBILE_CHARGE_FLOW_LIMIT
	fx.configure(settings)
	fx.start()
	return {
		"proj_id": id,
		"weapon_id": weapon_id,
		"mode": int(settings.cast_mode),
		"settings": settings,
		"root": host,
		"host": host,
		"fx": fx,
		"pos": source_pos,
		"last_pos": source_pos,
		"vel": source_pos.direction_to(target_pos) * float(settings.speed),
		"age": 0.0,
		"alive": true,
		"impacted": false,
		"seen_sync": false,
		"finished": false,
	}

func _advance_direct(entry: Dictionary, dt: float) -> void:
	var wake = entry.wake
	var core: Sprite2D = entry.core
	if not is_instance_valid(wake):
		entry.finished = true
		return
	wake.advance(dt)
	if is_instance_valid(core) and core.visible:
		var mat: ShaderMaterial = core.material
		mat.set_shader_parameter("clock", _clock)
		if not bool(entry.seen_sync):
			var prev: Vector2 = entry.pos
			var vel: Vector2 = entry.vel
			var next := prev + vel * dt
			entry.pos = next
			core.position = next
			if vel.length_squared() > 1.0:
				core.rotation = vel.angle()
			wake.emit_between(prev, next, dt, float(entry.settings.size) * 0.65, 1.0)
	if not bool(entry.alive) and wake.particles.is_empty():
		entry.finished = true

func _advance_family(entry: Dictionary, dt: float) -> void:
	var host: _EffectHost = entry.host
	var fx = entry.fx
	if not is_instance_valid(host) or not is_instance_valid(fx):
		entry.finished = true
		return
	host.clock = _clock
	fx.advance(dt)
	if int(fx.phase) >= 4:
		entry.finished = true
	elif not bool(entry.alive) and int(fx.phase) >= 2 and int(fx.active_count()) == 0:
		entry.finished = true

func _spawn_impact(world_pos: Vector2, settings: Dictionary) -> void:
	while _impacts.size() >= MAX_IMPACTS:
		var oldest: Dictionary = _impacts.pop_front()
		var old_sprite: Sprite2D = oldest.sprite
		if is_instance_valid(old_sprite):
			old_sprite.free()
	var sprite := Sprite2D.new()
	sprite.texture = _white_tex
	var mat := ShaderMaterial.new()
	mat.shader = IMPACT_SHADER
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("clock", _clock)
	mat.set_shader_parameter("body_color", Recipes.grade(Color(settings.body_color), settings))
	mat.set_shader_parameter("tail_color", Recipes.grade(Color(settings.tail_color), settings))
	var impact_opacity := float(settings.opacity) * (0.45 if _low_flash else 0.78)
	mat.set_shader_parameter("opacity", impact_opacity)
	sprite.material = mat
	sprite.position = world_pos
	var radius := clampf(float(settings.aoe_radius) * float(settings.impact_size), 28.0, 140.0)
	sprite.scale = Vector2.ONE * radius * (0.75 if _reduced_motion else 1.0)
	add_child(sprite)
	_impacts.append({
		"sprite": sprite,
		"age": 0.0,
		"life": clampf(float(settings.impact_life), 0.18, 0.7 if _reduced_motion else 1.1),
	})

func _dispose_entry(entry: Dictionary) -> void:
	var id := int(entry.proj_id)
	if _by_proj_id.get(id) == entry:
		_by_proj_id.erase(id)
	if entry.has("fx") and is_instance_valid(entry.fx):
		entry.fx.clear()
	if entry.has("host") and is_instance_valid(entry.host):
		entry.host.cleanup()
	if entry.has("root") and is_instance_valid(entry.root):
		entry.root.free()
