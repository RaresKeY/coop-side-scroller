extends SceneTree
var failed := false

func check(cond: bool, msg: String):
	if not cond:
		failed = true
		push_error("FAIL: " + msg)

func _initialize():
	call_deferred("verify")

func verify():
	# 1. Verify clips metadata JSON
	var raw := FileAccess.get_file_as_string("res://assets/craftpix-clips.json")
	var clips = JSON.parse_string(raw)
	check(clips is Dictionary, "craftpix-clips.json failed to parse")
	if clips is Dictionary:
		for legacy in ["Idle", "Walk", "Run", "Jump", "Attack 1", "Hurt", "Dead"]:
			check(clips.has(legacy) and clips[legacy].size() > 0, "Missing legacy clip: " + legacy)
		var heroes: Dictionary = clips.get("heroes", {})
		for h in ["0", "1", "2", "3"]:
			check(heroes.has(h), "Missing hero metadata: " + h)
		var enemies: Dictionary = clips.get("enemies", {})
		for e in ["walker", "drone", "brute", "caster", "boss_0", "boss_1", "boss_2"]:
			check(enemies.has(e), "Missing enemy metadata: " + e)
		var stages: Dictionary = clips.get("stages", {})
		for s in ["0", "1", "2", "3"]:
			check(stages.has(s), "Missing stage metadata: " + s)

	# 2. Verify all hero/portrait/enemy/boss/stage/UI textures load
	var required_tex := [
		"res://assets/private/character/Idle.png",
		"res://assets/private/ui/button.png",
		"res://assets/private/ui/button-HOVER.png",
		"res://assets/private/ui/button-PUSHED.png",
		"res://assets/private/tiles/Tile_02.png",
	]
	for h in range(4):
		required_tex.append("res://assets/private/portraits/hero_%d.png" % h)
		for clip in ["Idle", "Walk", "Run", "Jump", "Attack 1", "Hurt", "Dead"]:
			required_tex.append("res://assets/private/character/hero_%d/%s.png" % [h, clip])
	for e in ["walker", "drone", "brute", "caster", "boss_0", "boss_1", "boss_2"]:
		for clip in ["Idle", "Walk", "Attack", "Hurt", "Dead"]:
			required_tex.append("res://assets/private/enemies/%s/%s.png" % [e, clip])
	for s in range(4):
		for f in ["tile_top.png", "tile_fill.png", "tile_plat.png", "bg_sky.png", "bg_clouds.png", "bg_far.png", "bg_mid.png", "portal.png", "hazard.png", "checkpoint.png"]:
			required_tex.append("res://assets/private/stages/stage_%d/%s" % [s, f])

	for path in required_tex:
		check(ResourceLoader.exists(path), "Missing resource: " + path)
		if ResourceLoader.exists(path):
			var tex := load(path) as Texture2D
			check(tex != null and tex.get_width() > 0 and tex.get_height() > 0, "Invalid texture: " + path)

	# 3. Verify shaders load cleanly
	for sp in ["res://shaders/entity_fx.gdshader", "res://shaders/ember_atmosphere.gdshader"]:
		var sh := load(sp) as Shader
		check(sh != null, "Shader failed to load: " + sp)

	# 4. Instantiate CharacterView, test all 4 heroes + backward-compat + polish
	var cv_script = load("res://src/character_view.gd")
	var cv = cv_script.new()
	root.add_child(cv)
	for h in range(4):
		cv.configure_hero(h)
		check(cv.sprite_frames != null and cv.sprite_frames.has_animation("Idle"), "Hero %d Idle missing" % h)
		var state := {"slot": h + 1, "hero_class": h, "x": 120.0, "y": 448.0, "face": 1, "animation": 0, "attack_id": 0, "attack": 0.0, "grounded": true, "vy": 0.0, "hp": 100}
		cv.present(state) # backward-compatible 1-arg call
		state.hp = 80
		cv.present(state, h == 0, {"low_flash": true, "hit_impact": true, "dt": 1.0 / 60.0})
		check(cv.flash_sec > 0.0, "Hero %d damage flash did not trigger" % h)
		check(cv.hitstop_sec > 0.0, "Hero %d hitstop did not trigger" % h)
	cv.free()

	# 5. Instantiate EnemyView, test all archetypes + Boss1..3 + offscreen helper
	var ev_script = load("res://src/enemy_view.gd")
	var ev = ev_script.new()
	root.add_child(ev)
	for arch in [0, 1, 2, 3, 4]:
		for stg in ([0, 1, 2] if arch == 4 else [0]):
			var es := {"archetype": arch, "x": 500.0, "y": 448.0, "hp": 100, "max_hp": 100, "poise": 50, "max_poise": 50, "facing": -1, "state": 0, "offscreen_warn_ticks": 20}
			ev.present(es, stg, {"dt": 1.0 / 60.0})
			es.hp = 70
			ev.present(es, stg, {"dt": 1.0 / 60.0, "low_flash": false})
			check(ev.sprite.sprite_frames != null and ev.sprite.sprite_frames.has_animation("Idle"), "Enemy arch=%d stg=%d missing Idle" % [arch, stg])
			var warn: Dictionary = ev_script.offscreen_warning(es, Rect2(0, 0, 400, 540))
			check(bool(warn.get("visible", false)) and int(warn.get("side", 0)) == 1, "Offscreen warning helper failed")
	ev.free()

	# 6. Instantiate WorldRenderer, test all 4 stages + camera dead zone/look-ahead/shake
	var wr_script = load("res://src/world_renderer.gd")
	var wr = wr_script.new()
	root.add_child(wr)
	var stage_info := {
		"platforms": [Rect2(0, 448, 3200, 92), Rect2(320, 360, 160, 24)],
		"hazards": [Rect2(600, 432, 64, 16)],
		"checkpoint": Vector2(1200, 448),
		"checkpoint_active": true,
		"portal": Vector2(3050, 448),
	}
	for s in range(4):
		wr.load_stage(s, stage_info)
		wr.update_visuals(1.0 / 60.0)
	wr.add_shake(Vector2(1, 0), 12.0) # should clamp to SHAKE_MAX (6.0)
	var cam: Dictionary = wr.update_camera([{"x": 900.0, "vx": 220.0, "alive": true}], Rect2(0, 0, 3200, 540), 1.0 / 60.0, true)
	check((cam.shake as Vector2).length() <= 6.001, "Screen shake exceeded 6 px cap")
	var cam_off: Dictionary = wr.update_camera([{"x": 900.0, "vx": 0.0, "alive": true}], Rect2(0, 0, 3200, 540), 1.0 / 60.0, false)
	check((cam_off.shake as Vector2).length() == 0.0, "shake_enabled=false did not zero shake")
	wr.free()

	print("CRAFTPIX ASSETS TEST ", "FAIL" if failed else "PASS", " checked_textures=", required_tex.size())
	quit(1 if failed else 0)
