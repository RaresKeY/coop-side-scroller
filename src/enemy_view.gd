class_name EnemyView
extends Node2D
# Presentation-only renderer for enemy archetypes 0..4 (plus Boss1..3 by stage).
# Implements #123 per-enemy ivory damage flash, #124 trailing gold HP bar,
# #10 poise/stagger bar on Brutes & Bosses, #12 offscreen edge warning helper,
# and pooled floating damage numbers.

const ENTITY_SHADER = preload("res://shaders/entity_fx.gdshader")
const MAX_DAMAGE_NUMBERS := 12
const ARCHETYPE_KEYS := ["walker", "drone", "brute", "caster", "boss_0"]

static var _clips_cache: Dictionary = {}
static var _frames_cache: Dictionary = {}

var sprite: AnimatedSprite2D
var _shader_mat: ShaderMaterial
var _rig_key := ""
var _cell_w := 128
var _cell_h := 128
var _anchor := Vector2(64, 128)
var _base_scale := 1.0

var _age := 0
var _last_state := -1
var _last_hp := -1
var _max_hp := 100.0
var _trail_hp := 100.0
var _trail_delay := 0.0
var _flash_sec := 0.0
var _archetype := 0
var _poise_ratio := 1.0
var _staggered := false
var _hp_bar_y := -82.0
var _dmg_nums: Array[Dictionary] = []

func _init():
	sprite = AnimatedSprite2D.new()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_shader_mat = ShaderMaterial.new()
	_shader_mat.shader = ENTITY_SHADER
	sprite.material = _shader_mat
	add_child(sprite)

static func _load_clips() -> Dictionary:
	if _clips_cache.is_empty():
		var raw := FileAccess.get_file_as_string("res://assets/craftpix-clips.json")
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary:
			_clips_cache = parsed
	return _clips_cache

static func _rig_for(archetype: int, stage_index: int) -> String:
	if archetype == 4:
		var b := clampi(stage_index, 0, 2)
		return "boss_%d" % b
	return ARCHETYPE_KEYS[clampi(archetype, 0, 3)]

static func make_enemy_frames(rig_key: String) -> SpriteFrames:
	if _frames_cache.has(rig_key):
		return _frames_cache[rig_key]
	var meta_all := _load_clips()
	var enemies_meta: Dictionary = meta_all.get("enemies", {})
	var emeta: Dictionary = enemies_meta.get(rig_key, {})
	var clips_meta: Dictionary = emeta.get("clips", {})
	var cw := int(emeta.get("cell_w", 128))
	var ch := int(emeta.get("cell_h", 128))
	var speeds := {"Idle": 6.0, "Walk": 10.0, "Run": 14.0, "Attack": 12.0, "Anger": 10.0, "Hurt": 12.0, "Dead": 9.0}
	var frames := SpriteFrames.new()
	if frames.has_animation("default"):
		frames.remove_animation("default")
	for clip in speeds:
		var path := "res://assets/private/enemies/%s/%s.png" % [rig_key, clip]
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
			region.region = Rect2(idx * cw, 0, cw, ch)
			frames.add_frame(clip, region)
	_frames_cache[rig_key] = frames
	return frames

func configure_enemy(archetype: int, stage_index: int = 0):
	_archetype = archetype
	var key := _rig_for(archetype, stage_index)
	if key == _rig_key and sprite.sprite_frames != null:
		return
	_rig_key = key
	var emeta: Dictionary = _load_clips().get("enemies", {}).get(key, {})
	_cell_w = int(emeta.get("cell_w", 128))
	_cell_h = int(emeta.get("cell_h", 128))
	_anchor = Vector2(float(emeta.get("anchor_x", _cell_w * 0.5)), float(emeta.get("anchor_y", _cell_h)))
	_base_scale = float(emeta.get("scale", 1.0))
	sprite.scale = Vector2.ONE * _base_scale
	sprite.sprite_frames = make_enemy_frames(key)
	if archetype == 4:
		_hp_bar_y = -124.0
	elif archetype == 2:
		_hp_bar_y = -92.0
	elif archetype == 1:
		_hp_bar_y = -68.0
	else:
		_hp_bar_y = -74.0

func _anchor_for_clip(clip: String) -> Vector2:
	var emeta: Dictionary = _load_clips().get("enemies", {}).get(_rig_key, {})
	var cinfo: Dictionary = emeta.get("clips", {}).get(clip, {})
	if not cinfo.is_empty():
		return Vector2(float(cinfo.get("anchor_x", _anchor.x)), float(cinfo.get("anchor_y", _anchor.y)))
	return _anchor

func spawn_damage_number(amount: int, color: Color = Color("fff2c6")):
	if _dmg_nums.size() >= MAX_DAMAGE_NUMBERS:
		_dmg_nums.pop_front()
	_dmg_nums.append({
		"text": str(amount),
		"pos": Vector2(randf_range(-10.0, 10.0), _hp_bar_y - 10.0),
		"age": 0.0,
		"life": 0.65,
		"color": color,
	})

func present(state: Dictionary, stage_index: int = 0, options: Dictionary = {}):
	var dt := float(options.get("dt", 1.0 / 60.0))
	var low_flash := bool(options.get("low_flash", false))
	var arch := int(state.get("archetype", state.get("kind", 0)))
	configure_enemy(arch, stage_index)

	var x := float(state.get("x", 0.0))
	var y := float(state.get("y", 0.0))
	position = Vector2(x, y)

	var hp := float(state.get("hp", 0.0))
	_max_hp = maxf(1.0, float(state.get("max_hp", _max_hp)))
	if _last_hp >= 0 and hp < _last_hp:
		var delta := roundi(_last_hp - hp)
		_flash_sec = 0.04 if low_flash else 0.06 # #123
		_trail_delay = 0.25 # #124: 250 ms trailing gold bar delay
		if delta > 0:
			spawn_damage_number(delta, Color("ffe399") if arch == 4 else Color("fff4d4"))
	elif _last_hp < 0:
		_trail_hp = hp
	_last_hp = int(hp)

	# Trailing gold HP drain (#124)
	if _trail_delay > 0.0:
		_trail_delay = maxf(0.0, _trail_delay - dt)
	elif _trail_hp > hp:
		_trail_hp = maxf(hp, _trail_hp - _max_hp * dt * 1.4)
	else:
		_trail_hp = hp

	_flash_sec = maxf(0.0, _flash_sec - dt)

	# Poise / stagger (#10)
	var max_poise := float(state.get("max_poise", 0.0))
	var poise := float(state.get("poise", max_poise))
	_poise_ratio = clampf(poise / maxf(1.0, max_poise), 0.0, 1.0) if max_poise > 0.0 else 0.0
	_staggered = bool(state.get("staggered", false)) or int(state.get("stagger_ticks", 0)) > 0

	# Update animation state (prefer explicit C++ fsm when present; fall back to legacy state)
	var st := int(state.get("state", state.get("animation", 0)))
	var fsm := int(state.get("fsm", -1))
	var hurt_ticks := int(state.get("hurt_ticks", 0))
	var is_dead := (hp <= 0.0) or (fsm == 7) or (fsm == -1 and st == 6)
	var is_hurt := (not is_dead) and (_staggered or hurt_ticks > 0 or fsm == 6 or (fsm == -1 and st in [4, 5]))
	var is_windup := (not is_dead) and (not is_hurt) and (fsm == 3)
	var is_attack := (not is_dead) and (not is_hurt) and (not is_windup) and (fsm == 4 or (fsm == -1 and st in [2, 3]))
	var is_walk := (not is_dead) and (not is_hurt) and (not is_windup) and (not is_attack) and (fsm in [1, 2] or (fsm == -1 and st == 1))

	var state_key := 7 if is_dead else (6 if is_hurt else (3 if is_windup else (4 if is_attack else (1 if is_walk else 0))))
	if state_key != _last_state:
		_age = 0
		_last_state = state_key
	else:
		_age += 1

	var clip := "Idle"
	if is_dead:
		clip = "Dead"
	elif is_hurt:
		clip = "Hurt"
	elif is_windup or is_attack:
		clip = "Attack"
	elif is_walk:
		clip = "Walk"

	if sprite.sprite_frames == null or not sprite.sprite_frames.has_animation(clip):
		clip = "Idle"
	if sprite.sprite_frames != null and sprite.sprite_frames.has_animation(clip):
		var count := maxi(1, sprite.sprite_frames.get_frame_count(clip))
		var spd := sprite.sprite_frames.get_animation_speed(clip)
		var fidx := 0
		if is_windup:
			# Hold telegraph anticipation pose during WINDUP (fsm == 3) instead of swinging early.
			fidx = 0
		elif clip == "Dead":
			fidx = mini(int(_age * spd / 60.0), count - 1)
		else:
			fidx = int(_age * spd / 60.0) % count
		if sprite.animation != clip:
			sprite.animation = clip
		sprite.frame = fidx
		sprite.flip_h = int(state.get("facing", state.get("face", -1))) < 0
		var tex := sprite.sprite_frames.get_frame_texture(clip, fidx) as AtlasTexture
		if tex != null:
			var anchor := _anchor_for_clip(clip)
			var half := tex.get_size() * 0.5
			sprite.offset = Vector2((half.x - anchor.x) * (-1.0 if sprite.flip_h else 1.0), half.y - anchor.y)
			var sz := tex.atlas.get_size()
			var r := tex.region
			_shader_mat.set_shader_parameter(
				"frame_bounds",
				Vector4(r.position.x / sz.x, r.position.y / sz.y, r.end.x / sz.x, r.end.y / sz.y)
			)

	var max_flash := 0.45 if low_flash else 0.95
	var fval := clampf(_flash_sec / (0.04 if low_flash else 0.06), 0.0, 1.0) * max_flash
	_shader_mat.set_shader_parameter("flash_amount", fval)
	if is_windup:
		var pulse := 0.5 + 0.5 * sin(float(_age) * 0.65)
		_shader_mat.set_shader_parameter("rim_color", Color("ffb830"))
		_shader_mat.set_shader_parameter("rim_strength", 0.45 + 0.40 * pulse)
	elif _staggered:
		_shader_mat.set_shader_parameter("rim_color", Color("ffaa33"))
		_shader_mat.set_shader_parameter("rim_strength", 0.65)
	else:
		_shader_mat.set_shader_parameter("rim_color", Color("ffffff", 0.0))
		_shader_mat.set_shader_parameter("rim_strength", 0.0)
	_shader_mat.set_shader_parameter("alpha_mul", 0.35 if hp <= 0.0 and _age > 24 else 1.0)

	# Advance floating damage numbers
	for i in range(_dmg_nums.size() - 1, -1, -1):
		_dmg_nums[i].age = float(_dmg_nums[i].age) + dt
		_dmg_nums[i].pos = (_dmg_nums[i].pos as Vector2) + Vector2(0.0, -34.0 * dt)
		if float(_dmg_nums[i].age) >= float(_dmg_nums[i].life):
			_dmg_nums.remove_at(i)

	queue_redraw()

# #12 Offscreen edge-warning chevron helper
static func offscreen_warning(enemy_state: Dictionary, view_rect: Rect2) -> Dictionary:
	var warn_ticks := int(enemy_state.get("offscreen_warn_ticks", 0))
	var ex := float(enemy_state.get("x", 0.0))
	var ey := float(enemy_state.get("y", 0.0))
	if warn_ticks <= 0 or view_rect.has_point(Vector2(ex, ey)):
		return {"visible": false, "side": 0, "y": ey, "pulse": 0.0}
	var side := -1 if ex < view_rect.position.x else 1
	var clamped_y := clampf(ey, view_rect.position.y + 32.0, view_rect.end.y - 32.0)
	var pulse := 0.5 + 0.5 * sin(float(warn_ticks) * 0.45)
	return {"visible": true, "side": side, "y": clamped_y, "pulse": pulse}

func _draw():
	if _last_hp <= 0 and _dmg_nums.is_empty():
		return
	if _last_hp > 0:
		var bw := 84.0 if _archetype == 4 else (64.0 if _archetype == 2 else 46.0)
		var bh := 6.0 if _archetype == 4 else 4.0
		var bx := -bw * 0.5
		var by := _hp_bar_y
		draw_rect(Rect2(bx - 1, by - 1, bw + 2, bh + 2), Color("160e19cc"))
		# #124 Trailing gold drain strip
		var trail_w := bw * clampf(_trail_hp / _max_hp, 0.0, 1.0)
		draw_rect(Rect2(bx, by, trail_w, bh), Color("f5b947"))
		# Current solid HP
		var hp_w := bw * clampf(float(_last_hp) / _max_hp, 0.0, 1.0)
		draw_rect(Rect2(bx, by, hp_w, bh), Color("e05353") if _archetype != 4 else Color("ff6e4a"))

		# #10 Visible poise/stagger bar on Brutes (2) & Bosses (4)
		if _archetype == 2 or _archetype == 4:
			var py := by + bh + 2.0
			draw_rect(Rect2(bx - 1, py - 1, bw + 2, 4.0), Color("160e19cc"))
			var pcol := Color("ffdd55") if _staggered else Color("77c7ff")
			draw_rect(Rect2(bx, py, bw * _poise_ratio, 2.0), pcol)

	var font := ThemeDB.fallback_font
	if font != null:
		for dn in _dmg_nums:
			var t := float(dn.age) / maxf(0.01, float(dn.life))
			var col: Color = dn.color
			col.a = clampf(1.0 - t, 0.0, 1.0)
			draw_string(font, dn.pos, dn.text, HORIZONTAL_ALIGNMENT_CENTER, -1, 13, col)
