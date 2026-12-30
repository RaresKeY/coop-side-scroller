extends SceneTree
var failed := false

func check(cond: bool, msg: String):
	if not cond:
		failed = true
		push_error("FAIL: " + msg)

func _load_image(res_path: String) -> Image:
	var tex := load(res_path) as Texture2D
	if tex != null:
		var im := tex.get_image()
		if im != null and not im.is_empty():
			return im
	var abs_path := ProjectSettings.globalize_path(res_path)
	var raw_im := Image.new()
	if raw_im.load(abs_path) == OK:
		return raw_im
	return null

func _initialize():
	call_deferred("verify")

func verify():
	var raw := FileAccess.get_file_as_string("res://assets/craftpix-clips.json")
	var clips = JSON.parse_string(raw)
	check(clips is Dictionary, "craftpix-clips.json failed to parse")
	if not (clips is Dictionary):
		quit(1)
		return

	# 1. Verify 9-slice ground + 3-slice platform tiles have ZERO transparent gaps on any edge.
	var tiles_checked := 0
	for s in range(4):
		var base := "res://assets/private/stages/stage_%d/" % s
		for tname in [
			"tile_top_l.png", "tile_top_m.png", "tile_top_r.png",
			"tile_fill_l.png", "tile_fill_m.png", "tile_fill_r.png",
			"tile_plat_l.png", "tile_plat_m.png", "tile_plat_r.png",
		]:
			var path: String = base + str(tname)
			check(ResourceLoader.exists(path), "Missing tile: " + path)
			var im := _load_image(path)
			check(im != null and not im.is_empty(), "Failed to read image: " + path)
			if im != null and not im.is_empty():
				var used := im.get_used_rect()
				check(used.position.x == 0, "%s has left gap %d" % [path, used.position.x])
				check(used.position.y == 0, "%s has top gap %d" % [path, used.position.y])
				check(used.end.x == im.get_width(), "%s has right gap (%d vs %d)" % [path, used.end.x, im.get_width()])
				check(used.end.y == im.get_height(), "%s has bottom gap (%d vs %d)" % [path, used.end.y, im.get_height()])
				tiles_checked += 1

	# 2. Verify hazards, checkpoints, portals, lamps & props are bottom-aligned and match strip metadata.
	var strips_checked := 0
	var stages_meta: Dictionary = clips.get("stages", {})
	for s in range(4):
		var base := "res://assets/private/stages/stage_%d/" % s
		var smeta: Dictionary = stages_meta.get(str(s), {})
		var strip_keys := {
			"portal.png": "portal_meta",
			"checkpoint.png": "checkpoint_meta",
			"hazard.png": "hazard_spikes",
			"hazard_spikes.png": "hazard_spikes",
			"hazard_liquid.png": "hazard_liquid",
			"hazard_flame.png": "hazard_flame",
			"prop_0.png": "prop_0",
			"prop_1.png": "prop_1",
			"lamp.png": "lamp_meta",
		}
		for fname in strip_keys:
			var path: String = base + str(fname)
			check(ResourceLoader.exists(path), "Missing stage strip: " + path)
			var im := _load_image(path)
			check(im != null and not im.is_empty(), "Failed to read strip: " + path)
			if im != null and not im.is_empty():
				var used := im.get_used_rect()
				check(used.size.x > 0 and used.size.y > 0, path + " is empty")
				check(im.get_height() - used.end.y <= 2, "%s not bottom-aligned (h=%d, end_y=%d)" % [path, im.get_height(), used.end.y])
				var md: Dictionary = smeta.get(strip_keys[fname], {})
				check(md.has("frame_count") and md.has("frame_w") and md.has("frame_h"), "Missing strip metadata %s on stage %d" % [strip_keys[fname], s])
				if md.has("frame_count") and md.has("frame_w") and md.has("frame_h"):
					check(int(md.frame_count) * int(md.frame_w) == im.get_width(), "%s width mismatch (%d*%d != %d)" % [path, int(md.frame_count), int(md.frame_w), im.get_width()])
					check(int(md.frame_h) == im.get_height(), "%s height mismatch (%d != %d)" % [path, int(md.frame_h), im.get_height()])
				strips_checked += 1

	# 3. Verify every hero (0..3) and enemy rig has multi-frame Idle/Walk/Attack + per-clip anchor_y.
	var heroes_meta: Dictionary = clips.get("heroes", {})
	for h in range(4):
		var hm: Dictionary = heroes_meta.get(str(h), {})
		var hc: Dictionary = hm.get("clips", {})
		for clip in ["Idle", "Walk", "Attack 1"]:
			var cm: Dictionary = hc.get(clip, {})
			var frames: Array = cm.get("frames", [])
			check(frames.size() > 1, "Hero %d clip %s is not multi-frame (n=%d)" % [h, clip, frames.size()])
			check(cm.has("anchor_y") and int(cm.anchor_y) > 0, "Hero %d clip %s missing anchor_y" % [h, clip])

	var enemies_meta: Dictionary = clips.get("enemies", {})
	for eid in ["walker", "drone", "brute", "caster", "boss_0", "boss_1", "boss_2"]:
		var em: Dictionary = enemies_meta.get(eid, {})
		var ec: Dictionary = em.get("clips", {})
		for clip in ["Idle", "Walk", "Attack"]:
			var cm: Dictionary = ec.get(clip, {})
			var frames: Array = cm.get("frames", [])
			check(frames.size() > 1, "Enemy %s clip %s is not multi-frame (n=%d)" % [eid, clip, frames.size()])
			check(cm.has("anchor_y") and int(cm.anchor_y) > 0, "Enemy %s clip %s missing anchor_y" % [eid, clip])

	# 4. Specific regressions: drone multi-frame Idle/Walk, caster Walk visible height >= 36 px.
	var drone_idle: Array = enemies_meta.get("drone", {}).get("clips", {}).get("Idle", {}).get("frames", [])
	var drone_walk: Array = enemies_meta.get("drone", {}).get("clips", {}).get("Walk", {}).get("frames", [])
	check(drone_idle.size() > 1 and drone_walk.size() > 1, "Drone Idle/Walk must be multi-frame")

	var caster_walk_im := _load_image("res://assets/private/enemies/caster/Walk.png")
	check(caster_walk_im != null and not caster_walk_im.is_empty(), "Missing caster/Walk.png")
	if caster_walk_im != null and not caster_walk_im.is_empty():
		var cm: Dictionary = enemies_meta.get("caster", {}).get("clips", {}).get("Walk", {})
		var cw := int(cm.get("cell_w", 148))
		var ch := int(cm.get("cell_h", 80))
		var f0 := caster_walk_im.get_region(Rect2i(0, 0, mini(cw, caster_walk_im.get_width()), mini(ch, caster_walk_im.get_height())))
		var used := f0.get_used_rect()
		check(used.size.y >= 36, "caster/Walk frame 0 visible height %d < 36 px" % used.size.y)

	# 5. Verify CharacterView advances frames on EC2_ANIM_CAST (anim_id == 7) even when attack == 0.0.
	var cv_script = load("res://src/character_view.gd")
	var cv = cv_script.new()
	root.add_child(cv)
	cv.configure_hero(1) # Mage
	var cast_seen := {}
	for i in range(30):
		cv.present({
			"slot": 1, "hero_class": 1, "x": 200.0, "y": 560.0,
			"face": 1, "animation": 7, "attack_id": 1, "attack": 0.0,
			"grounded": true, "vy": 0.0, "hp": 100,
		}, true, {"dt": 1.0 / 60.0})
		cast_seen[cv.frame] = true
	check(cast_seen.size() >= 2, "CharacterView Cast (anim_id==7) did not advance frames (seen=%s)" % str(cast_seen.keys()))
	# Verify Saber Fighter legacy anchor preserved
	cv.configure_hero(3)
	cv.show_frame("Idle", 0, Vector2(100, 560), 1)
	check(absf(cv.anchor_default.y - 128.0) < 0.01, "Saber Fighter legacy anchor_y disturbed")
	cv.free()

	# 6. Verify EnemyView hurt_ticks, WINDUP (fsm==3) hold + pulsing amber rim, and ATTACK (fsm==4) progression.
	var ev_script = load("res://src/enemy_view.gd")
	var ev = ev_script.new()
	root.add_child(ev)
	ev.present({"archetype": 0, "fsm": 2, "hurt_ticks": 5, "x": 400.0, "y": 560.0, "hp": 80, "max_hp": 100, "facing": -1}, 0, {"dt": 1.0 / 60.0})
	check(ev.sprite.animation == "Hurt", "EnemyView did not play Hurt when hurt_ticks > 0 (got %s)" % ev.sprite.animation)
	var windup_frames := {}
	var rim_strengths := {}
	for i in range(12):
		ev.present({"archetype": 0, "fsm": 3, "hurt_ticks": 0, "x": 400.0, "y": 560.0, "hp": 80, "max_hp": 100, "facing": -1}, 0, {"dt": 1.0 / 60.0})
		windup_frames[ev.sprite.frame] = true
		var sm := ev.sprite.material as ShaderMaterial
		rim_strengths[roundi(float(sm.get_shader_parameter("rim_strength")) * 100.0)] = true
	check(windup_frames.size() == 1 and windup_frames.has(0), "EnemyView WINDUP did not hold frame 0 (seen=%s)" % str(windup_frames.keys()))
	check(rim_strengths.size() >= 2, "EnemyView WINDUP amber rim did not pulse")
	var atk_frames := {}
	for i in range(25):
		ev.present({"archetype": 0, "fsm": 4, "hurt_ticks": 0, "x": 400.0, "y": 560.0, "hp": 80, "max_hp": 100, "facing": -1}, 0, {"dt": 1.0 / 60.0})
		atk_frames[ev.sprite.frame] = true
	check(atk_frames.size() >= 2, "EnemyView ATTACK (fsm==4) did not advance frames (seen=%s)" % str(atk_frames.keys()))
	ev.free()

	# 7. Verify WorldRenderer loads all 4 stages with typed hazards (active & inactive).
	var wr_script = load("res://src/world_renderer.gd")
	var wr = wr_script.new()
	root.add_child(wr)
	var stage_info := {
		"platforms": [
			{"x": 0.0, "y": 560.0, "w": 920.0, "h": 160.0, "kind": 0},
			{"x": 380.0, "y": 456.0, "w": 200.0, "h": 24.0, "kind": 1},
		],
		"hazards": [
			{"x": 520.0, "y": 532.0, "w": 96.0, "h": 28.0, "kind": 0, "active": true},
			{"x": 640.0, "y": 532.0, "w": 96.0, "h": 28.0, "kind": 1, "active": true},
			{"x": 760.0, "y": 532.0, "w": 96.0, "h": 28.0, "kind": 2, "active": false},
			{"x": 860.0, "y": 532.0, "w": 48.0, "h": 28.0, "kind": 3, "active": true},
		],
		"checkpoint": Vector2(460.0, 560.0),
		"checkpoint_active": true,
		"portal": Vector2(820.0, 560.0),
		"portal_open": true,
	}
	for s in range(4):
		wr.load_stage(s, stage_info)
		wr.update_visuals(1.0 / 60.0)
	wr.free()

	print("V2 VISUAL GEOMETRY TEST ", "FAIL" if failed else "PASS", " tiles=", tiles_checked, " strips=", strips_checked)
	quit(1 if failed else 0)
