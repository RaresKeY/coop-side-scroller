extends SceneTree
## Headless verification for the 60-weapon Projectile Workshop port:
## - WeaponCatalog: 60 weapons, 27 categories, deep-copied recipes, color arrays
## - All 3 ported GLES3/WebGL 2 shaders load cleanly
## - WeaponVfxManager: spawns ALL 60 weapons (0..59), advances launch -> flight -> impact -> drain
## - FIFO 16-instance cap when spawning 25 bursts + clean clear_all() with zero leaked nodes

const WeaponCatalogScript = preload("res://src/weapons/weapon_catalog.gd")
const WeaponVfxManagerScript = preload("res://src/weapons/weapon_vfx_manager.gd")

var _failures := 0

func _check(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		printerr("FAIL: ", msg)

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	# 1. Verify catalog contract
	_check(WeaponCatalogScript.count() == 60, "WeaponCatalog.count() must be 60")
	var all_w: Array[Dictionary] = WeaponCatalogScript.all_weapons()
	_check(all_w.size() == 60, "all_weapons() must return 60 entries")
	var cats: Array[Dictionary] = WeaponCatalogScript.categories()
	_check(cats.size() == 27, "categories() must return 27 entries")

	var cat_seen := {}
	var cat_member_count := 0
	for c in cats:
		var cid := int(c.id)
		_check(not cat_seen.has(cid), "duplicate category id %d" % cid)
		cat_seen[cid] = true
		cat_member_count += (c.weapon_ids as Array).size()
	_check(cat_member_count == 60, "all 60 weapons must belong to exactly one category (got %d)" % cat_member_count)

	for i in 60:
		var w := WeaponCatalogScript.get_weapon(i)
		_check(int(w.id) == i, "weapon id mismatch at %d" % i)
		_check(not str(w.name).is_empty(), "weapon %d missing name" % i)
		_check((w.colors as Array).size() == 5, "weapon %d must have 5 colors" % i)
		var r1 := WeaponCatalogScript.recipe_for(i)
		var r2 := WeaponCatalogScript.recipe_for(i)
		r1["speed"] = 99999.0
		_check(float(r2["speed"]) != 99999.0, "recipe_for(%d) must return a deep copy" % i)

	# 2. Verify shaders load cleanly
	for shader_path in [
		"res://shaders/weapons/spectral_flow.gdshader",
		"res://shaders/weapons/plasma.gdshader",
		"res://shaders/weapons/impact.gdshader",
	]:
		var sh := load(shader_path) as Shader
		_check(sh != null and not sh.code.is_empty(), "failed to load shader: %s" % shader_path)

	# 3. Exercise all 60 weapons in WeaponVfxManager (launch -> flight -> impact -> drain)
	var mgr := WeaponVfxManagerScript.new()
	root.add_child(mgr)
	await process_frame

	for i in 60:
		mgr.spawn_weapon_effect(1000 + i, i, Vector2(220.0, 420.0), Vector2(620.0, 420.0), 500.0, 100 + i)
		_check(mgr.active_effect_count() == 1, "weapon %d did not register active effect" % i)
		# Launch & charge phase
		for _step in 12:
			mgr.advance(1.0 / 60.0)
		# Flight update
		mgr.update_projectile(1000 + i, Vector2(440.0, 400.0), Vector2(360.0, -20.0))
		for _step in 20:
			mgr.advance(1.0 / 60.0)
		# Impact
		mgr.trigger_impact(1000 + i, Vector2(620.0, 420.0))
		# Drain until clear or bounded timeout
		for _step in 120:
			mgr.advance(1.0 / 30.0)
			if mgr.active_effect_count() == 0:
				break
		mgr.clear_all()
		_check(mgr.active_effect_count() == 0, "weapon %d clear_all() left active effects" % i)
		_check(mgr.get_child_count() == 0, "weapon %d clear_all() leaked child nodes (%d)" % [i, mgr.get_child_count()])

	# 4. Verify accessibility toggles + sync_projectiles
	mgr.set_accessibility(true, true)
	mgr.sync_projectiles([
		{"id": 5001, "weapon_id": 0, "x": 300.0, "y": 420.0, "vx": 400.0, "vy": 0.0},
		{"id": 5002, "weapon_id": 15, "x": 450.0, "y": 380.0, "vx": 320.0, "vy": -80.0},
	], 500.0)
	_check(mgr.active_effect_count() == 2, "sync_projectiles should create 2 effects")
	mgr.advance(0.1)
	mgr.sync_projectiles([
		{"id": 5001, "weapon_id": 0, "x": 340.0, "y": 420.0, "vx": 400.0, "vy": 0.0},
	], 500.0)
	mgr.clear_all()
	mgr.set_accessibility(false, false)

	# 5. Verify 16-instance FIFO cap with 25 concurrent bursts
	for i in 25:
		mgr.spawn_weapon_effect(2000 + i, i % 60, Vector2(180.0, 400.0), Vector2(680.0, 400.0), 500.0, 500 + i)
	_check(mgr.active_effect_count() == 16, "expected 16-instance cap after 25 spawns, got %d" % mgr.active_effect_count())
	mgr.advance(0.25)
	mgr.clear_all()
	_check(mgr.active_effect_count() == 0, "clear_all() must reset active_effect_count to 0")
	_check(mgr.get_child_count() == 0, "clear_all() must leave 0 child nodes")

	mgr.free()

	if _failures > 0:
		printerr("weapons_port_test FAILED with %d failure(s)" % _failures)
		quit(1)
	else:
		print("PASS: weapons_port_test (60 weapons, 27 categories, 3 shaders, 16-cap FIFO, clear_all)")
		quit(0)
