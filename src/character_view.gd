extends AnimatedSprite2D
# Presentation only: physics, logical states and damage stay in C++.
# Supports hero classes 0..3 (Knight, Mage, Rogue, Saber Fighter) plus v1 fallback.

const ENTITY_SHADER = preload("res://shaders/entity_fx.gdshader")
const PIXEL_SHADER = preload("res://shaders/pixel_superscale.gdshader")
const WORLD_SCALE := 1.0
const ATTACK_ENDS := [3, 8, 11, 15, 24]
const ATTACK_REGIONS := [
	Rect2(0, 0, 148, 128),
	Rect2(148, 0, 108, 128),
	Rect2(256, 0, 128, 128),
	Rect2(384, 0, 148, 128),
	Rect2(536, 0, 128, 128),
]
const JUMP_FEET := [128, 128, 128, 128, 128, 119, 108, 106, 109, 118, 117, 128, 128, 128, 128, 128, 128]
const LANDING := [13, 14, 15, 16, 16, 14, 13, 12, 0]
const SLOT_COLORS := [
	Color("ffd46b"), # P1 Gold
	Color("72e0ff"), # P2 Cyan
	Color("7ee88f"), # P3 Emerald
	Color("ff8fa3"), # P4 Rose
]
const HERO_SCALES := [1.0, 1.05, 1.05, 1.0]
const HERO_ANCHORS := [Vector2(64, 110), Vector2(64, 111), Vector2(64, 111), Vector2(64, 128)]

static var _clips_cache: Dictionary = {}
static var _frames_cache: Dictionary = {}

var hero_class := 3
var base_scale := WORLD_SCALE
var anchor_default := Vector2(64, 128)
var last_animation := -1
var last_attack := -1
var last_grounded := true
var last_hp := -1
var local_ticks := 0
var landing_tick := -1
var age := 0
var sampled_clip := ""
var sampled_frame := -1

# Game-feel polish timers (presentation-only, never affect simulation!)
var squash_scale := Vector2.ONE
var hitstop_sec := 0.0
var flash_sec := 0.0
var _local_marker: Polygon2D

func _init():
	scale = Vector2.ONE * WORLD_SCALE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var sampling := ShaderMaterial.new()
	sampling.shader = ENTITY_SHADER
	material = sampling
	_ensure_marker()

func _ensure_marker():
	if _local_marker != null:
		return
	_local_marker = Polygon2D.new()
	_local_marker.polygon = PackedVector2Array([Vector2(-6, -8), Vector2(6, -8), Vector2(0, 0)])
	_local_marker.color = Color("ffd46b")
	_local_marker.visible = false
	_local_marker.z_index = 4
	add_child(_local_marker)

static func _load_clips() -> Dictionary:
	if _clips_cache.is_empty():
		var raw := FileAccess.get_file_as_string("res://assets/craftpix-clips.json")
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary:
			_clips_cache = parsed
	return _clips_cache

static func make_frames() -> SpriteFrames:
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	var metadata := _load_clips()
	var speeds := {"Idle": 6.0, "Walk": 12.0, "Run": 24.0, "Jump": 24.0, "Attack 1": 12.5, "Hurt": 14.0, "Dead": 10.0}
	for clip in speeds:
		var path: String = "res://assets/private/character/" + clip + ".png"
		if not ResourceLoader.exists(path):
			continue
		var texture := load(path) as Texture2D
		if texture == null:
			continue
		frames.add_animation(clip)
		frames.set_animation_speed(clip, speeds[clip])
		frames.set_animation_loop(clip, clip in ["Idle", "Walk", "Run"])
		var fallback_range := range(maxi(1, texture.get_width() / 128))
		var cells = metadata.get(clip, fallback_range)
		for cell in cells:
			var idx := int(cell)
			var region := AtlasTexture.new()
			region.atlas = texture
			if clip == "Attack 1" and idx < ATTACK_REGIONS.size():
				region.region = ATTACK_REGIONS[idx]
			else:
				region.region = Rect2(idx * 128, 0, 128, 128)
			frames.add_frame(clip, region)
	return frames

static func make_hero_frames(hclass: int) -> SpriteFrames:
	var cid := clampi(hclass, 0, 3)
	if _frames_cache.has(cid):
		return _frames_cache[cid]
	if cid == 3 and not ResourceLoader.exists("res://assets/private/character/hero_3/Idle.png"):
		var legacy := make_frames()
		_frames_cache[cid] = legacy
		return legacy
	var metadata := _load_clips()
	var heroes: Dictionary = metadata.get("heroes", {})
	var hmeta: Dictionary = heroes.get(str(cid), {})
	var clips_meta: Dictionary = hmeta.get("clips", {})
	var cw := int(hmeta.get("cell_w", 128))
	var ch := int(hmeta.get("cell_h", 128))
	var speeds := {"Idle": 7.0, "Walk": 11.0, "Run": 16.0, "Jump": 12.0, "Attack 1": 14.0, "Hurt": 12.0, "Dead": 9.0}
	if cid == 3:
		speeds = {"Idle": 6.0, "Walk": 12.0, "Run": 24.0, "Jump": 24.0, "Attack 1": 12.5, "Hurt": 14.0, "Dead": 10.0}
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	for clip in speeds:
		var path := "res://assets/private/character/hero_%d/%s.png" % [cid, clip]
		if not ResourceLoader.exists(path):
			continue
		var texture := load(path) as Texture2D
		if texture == null:
			continue
		frames.add_animation(clip)
		frames.set_animation_speed(clip, speeds[clip])
		frames.set_animation_loop(clip, clip in ["Idle", "Walk", "Run"])
		var cinfo: Dictionary = clips_meta.get(clip, {})
		var cells: Array = cinfo.get("frames", range(maxi(1, texture.get_width() / cw)))
		for cell in cells:
			var idx := int(cell)
			var region := AtlasTexture.new()
			region.atlas = texture
			if cid == 3 and clip == "Attack 1" and idx < ATTACK_REGIONS.size():
				region.region = ATTACK_REGIONS[idx]
			else:
				region.region = Rect2(idx * cw, 0, cw, ch)
			frames.add_frame(clip, region)
	if not frames.has_animation("Idle"):
		var fb := make_frames()
		_frames_cache[cid] = fb
		return fb
	_frames_cache[cid] = frames
	return frames

func configure_hero(hclass: int):
	hero_class = clampi(hclass, 0, 3)
	var hmeta: Dictionary = _load_clips().get("heroes", {}).get(str(hero_class), {})
	base_scale = HERO_SCALES[hero_class]
	anchor_default = Vector2(
		float(hmeta.get("anchor_x", HERO_ANCHORS[hero_class].x)),
		float(hmeta.get("anchor_y", HERO_ANCHORS[hero_class].y))
	)
	sprite_frames = make_hero_frames(hero_class)
	sampled_clip = ""
	sampled_frame = -1
	scale = Vector2.ONE * base_scale

func _anchor_for_clip(clip: String, idx: int, texture: AtlasTexture) -> Vector2:
	var anchor := anchor_default
	if hero_class == 3:
		if clip == "Attack 1" and idx < ATTACK_REGIONS.size():
			return Vector2(idx * 128 + 76 - texture.region.position.x, 111)
		elif clip == "Jump" and idx < JUMP_FEET.size():
			return Vector2(anchor.x, JUMP_FEET[idx])
		return anchor
	var hmeta: Dictionary = _load_clips().get("heroes", {}).get(str(hero_class), {})
	var cinfo: Dictionary = hmeta.get("clips", {}).get(clip, {})
	if not cinfo.is_empty():
		anchor = Vector2(float(cinfo.get("anchor_x", anchor.x)), float(cinfo.get("anchor_y", anchor.y)))
	return anchor

# Preserved for finite full-scene frame audit (no product frame controls).
func show_frame(clip: String, index: int, feet: Vector2, facing: int):
	if sprite_frames == null or not sprite_frames.has_animation(clip):
		return
	if is_playing():
		stop()
	if animation != clip:
		animation = clip
	var count := sprite_frames.get_frame_count(clip)
	var selected := clampi(index, 0, maxi(0, count - 1))
	if frame != selected:
		frame = selected
	flip_h = facing < 0
	var texture := sprite_frames.get_frame_texture(clip, frame) as AtlasTexture
	if texture == null:
		return
	var anchor := _anchor_for_clip(clip, frame, texture)
	var half := texture.get_size() * 0.5
	offset = Vector2((half.x - anchor.x) * (-1.0 if flip_h else 1.0), half.y - anchor.y)
	position = feet
	if sampled_clip != clip or sampled_frame != frame:
		sampled_clip = clip
		sampled_frame = frame
		var size := texture.atlas.get_size()
		var region := texture.region
		if material is ShaderMaterial:
			(material as ShaderMaterial).set_shader_parameter(
				"frame_bounds",
				Vector4(region.position.x / size.x, region.position.y / size.y, region.end.x / size.x, region.end.y / size.y)
			)

func trigger_flash(low_flash: bool = false):
	flash_sec = 0.04 if low_flash else 0.06

func trigger_hitstop():
	hitstop_sec = 0.045 # #09: 45 ms visual pose hold without pausing C++ sim

func _clip_for_anim(anim_id: int) -> String:
	var table := ["Idle", "Run", "Jump", "Attack 1", "Walk", "Hurt", "Dead", "Attack 1"]
	var name: String = table[clampi(anim_id, 0, table.size() - 1)]
	if sprite_frames != null and sprite_frames.has_animation(name):
		return name
	return "Idle"

func present(state: Dictionary, is_local: bool = true, options: Dictionary = {}):
	var dt := float(options.get("dt", 1.0 / 60.0))
	var low_flash := bool(options.get("low_flash", false))
	var slot := clampi(int(state.get("slot", 1)), 1, 4)

	if state.has("hero_class") and int(state.hero_class) != hero_class and sprite_frames != null:
		configure_hero(int(state.hero_class))

	# Damage flash (#123: 60 ms ivory per-entity flash)
	var cur_hp := int(state.get("hp", last_hp))
	if last_hp >= 0 and cur_hp < last_hp:
		trigger_flash(low_flash)
	last_hp = cur_hp
	if options.get("hit_impact", false):
		trigger_hitstop()

	local_ticks += 1
	var anim_id := int(state.get("animation", 0))
	var atk_id := int(state.get("attack_id", 0))
	var grounded := bool(state.get("grounded", true))
	var vy := float(state.get("vy", 0.0))
	var face := int(state.get("face", state.get("facing", 1)))

	# Feet-anchored squash & stretch (#122: sprite visual only, never hitboxes)
	if not grounded and last_grounded and vy < -1.0:
		squash_scale = Vector2(0.84, 1.18) # takeoff stretch
	elif grounded and not last_grounded:
		landing_tick = local_ticks
		squash_scale = Vector2(1.20, 0.82) # landing squash
	squash_scale = squash_scale.lerp(Vector2.ONE, clampf(dt * 14.0, 0.0, 1.0))

	if anim_id != last_animation or atk_id != last_attack:
		age = 0
	elif hitstop_sec <= 0.0:
		age += 1

	hitstop_sec = maxf(0.0, hitstop_sec - dt)
	flash_sec = maxf(0.0, flash_sec - dt)

	var clip := _clip_for_anim(anim_id)
	var count := maxi(1, sprite_frames.get_frame_count(clip)) if sprite_frames != null and sprite_frames.has_animation(clip) else 1
	var index := 0

	if anim_id == 3:
		if hero_class == 3 and sprite_frames != null and count >= 5:
			var attack_age := clampi(24 - roundi(float(state.get("attack", 0.0)) * 60.0), 0, 23)
			while index < ATTACK_ENDS.size() - 1 and attack_age >= ATTACK_ENDS[index]:
				index += 1
		else:
			var attack_t := clampf(1.0 - float(state.get("attack", 0.0)) / 0.4, 0.0, 0.999)
			index = clampi(int(attack_t * count), 0, count - 1)
	elif anim_id == 7:
		# EC2_ANIM_CAST has no melee attack countdown; animate smoothly across Attack 1 using age.
		var cast_spd := sprite_frames.get_animation_speed(clip) if sprite_frames != null and sprite_frames.has_animation(clip) else 14.0
		index = int(age * cast_spd / 60.0) % count
	elif anim_id == 2:
		if hero_class == 3 and count >= 13:
			if age < 3 and vy < -4.5: index = age
			elif vy < -0.3: index = clampi(3 + int((vy + 4.8) / 4.8 * 5.0), 3, 7)
			elif vy <= 1.0: index = 8
			else: index = clampi(9 + int((vy - 1.0) / 6.5 * 4.0), 9, 12)
		else:
			index = int(age * 0.2) % count
	elif anim_id == 6:
		index = mini(int(age * 0.16), count - 1)
	else:
		var landed := local_ticks - landing_tick
		if hero_class == 3 and anim_id == 0 and landing_tick >= 0 and landed < LANDING.size() and sprite_frames != null and sprite_frames.has_animation("Jump"):
			clip = "Jump"
			index = LANDING[landed]
		else:
			var spd := sprite_frames.get_animation_speed(clip) if sprite_frames != null and sprite_frames.has_animation(clip) else 10.0
			index = int(age * spd / 60.0) % count

	show_frame(clip, index, Vector2(float(state.get("x", 0.0)), float(state.get("y", 0.0))), face)
	scale = Vector2(squash_scale.x * base_scale, squash_scale.y * base_scale)

	# Shader flash + P1-P4 slot rim
	if material is ShaderMaterial:
		var sm := material as ShaderMaterial
		var max_flash := 0.45 if low_flash else 0.92
		var flash_val := clampf(flash_sec / (0.04 if low_flash else 0.06), 0.0, 1.0) * max_flash
		sm.set_shader_parameter("flash_amount", flash_val)
		var rim_col: Color = SLOT_COLORS[slot - 1]
		sm.set_shader_parameter("rim_color", rim_col)
		sm.set_shader_parameter("rim_strength", 0.55 if not is_local else 0.35)
		sm.set_shader_parameter("alpha_mul", 0.45 if anim_id == 6 else 1.0)

	# Local player yellow downward triangle marker
	_ensure_marker()
	_local_marker.visible = is_local and anim_id != 6 and bool(options.get("show_marker", true))
	if _local_marker.visible:
		_local_marker.position = Vector2(0.0, -76.0 / maxf(0.1, base_scale))
		_local_marker.color = SLOT_COLORS[slot - 1] if slot > 1 else Color("ffd46b")

	last_animation = anim_id
	last_attack = atk_id
	last_grounded = grounded
