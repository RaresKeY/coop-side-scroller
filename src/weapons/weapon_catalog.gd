class_name WeaponCatalog
extends RefCounted
## Static catalog exposing all 60 Projectile Workshop factory weapons and 27 categories.
## Runtime recipe data is owned solely by res://src/weapons/recipes.gd; this file
## does not depend on projectile-workshop or any editor/skill directory.

const Recipes = preload("res://src/weapons/recipes.gd")

const WEAPON_COUNT := 60
const CATEGORY_COUNT := 27

static var _cached_weapons: Array[Dictionary] = []
static var _cached_categories: Array[Dictionary] = []

static func count() -> int:
	return WEAPON_COUNT

static func recipe_for(id: int) -> Dictionary:
	var clamped := clampi(id, 0, Recipes.NAMES.size() - 1)
	return Recipes.defaults(clamped).duplicate(true)

static func get_weapon(id: int) -> Dictionary:
	var clamped := clampi(id, 0, Recipes.NAMES.size() - 1)
	_ensure_cache()
	return _cached_weapons[clamped].duplicate(true)

static func all_weapons() -> Array[Dictionary]:
	_ensure_cache()
	var out: Array[Dictionary] = []
	out.resize(_cached_weapons.size())
	for i in _cached_weapons.size():
		out[i] = _cached_weapons[i].duplicate(true)
	return out

static func categories() -> Array[Dictionary]:
	_ensure_cache()
	var out: Array[Dictionary] = []
	out.resize(_cached_categories.size())
	for i in _cached_categories.size():
		out[i] = _cached_categories[i].duplicate(true)
	return out

static func _ensure_cache() -> void:
	if _cached_weapons.size() == WEAPON_COUNT and _cached_categories.size() == CATEGORY_COUNT:
		return
	_cached_weapons.clear()
	_cached_categories.clear()
	var cat_members: Array[Array] = []
	for cat_id in Recipes.CASTS.size():
		cat_members.append([])
	for i in Recipes.NAMES.size():
		var r: Dictionary = Recipes.defaults(i)
		var cat_id := int(r.cast_mode)
		var colors: Array[Color] = []
		for key in Recipes.COLORS:
			colors.append(Color(str(r[key])))
		var entry := {
			"id": i,
			"name": str(Recipes.NAMES[i]),
			"category": cat_id,
			"category_name": str(Recipes.CASTS[cat_id]),
			"colors": colors,
			"summary": str(Recipes.DESCRIPTIONS[i]),
			"kind": int(r.kind),
			"core_kind": int(r.core_kind),
		}
		_cached_weapons.append(entry)
		if cat_id >= 0 and cat_id < cat_members.size():
			var ids: Array = cat_members[cat_id]
			ids.append(i)
	for cat_id in Recipes.CASTS.size():
		var weapon_ids: Array[int] = []
		for wid in cat_members[cat_id]:
			weapon_ids.append(int(wid))
		_cached_categories.append({
			"id": cat_id,
			"name": str(Recipes.CASTS[cat_id]),
			"weapon_ids": weapon_ids,
		})
