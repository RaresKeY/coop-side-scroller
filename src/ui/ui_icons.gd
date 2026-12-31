class_name UiIcons
extends RefCounted

## Crisp cached icon textures + CraftPix hero portrait loader for icon-first UI.
## Generates anti-aliased RGBA textures once and caches statically so zero
## external icon files or licensing dependencies are required.

const HERO_PORTRAIT_PATHS: Array[String] = [
	"res://assets/private/portraits/hero_0.png",
	"res://assets/private/portraits/hero_1.png",
	"res://assets/private/portraits/hero_2.png",
	"res://assets/private/portraits/hero_3.png",
]
const HERO_FALLBACK_COLORS: Array[Color] = [
	Color("e8b954"),
	Color("68c4d8"),
	Color("e07b5a"),
	Color("8cd47e"),
]

static var _cache: Dictionary = {}
static var _portrait_cache: Dictionary = {}


static func get_icon(icon_name: String, sz: int = 24, tint: Color = Color("f3ead7")) -> Texture2D:
	var key: String = "%s_%d_%s" % [icon_name, sz, tint.to_html(true)]
	if _cache.has(key):
		return _cache[key] as Texture2D
	var img: Image = Image.create_empty(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var s: float = float(sz)
	var hole := Color(0, 0, 0, 0)
	match icon_name:
		"gear":
			_circle_ring(img, s * 0.5, s * 0.5, s * 0.28, s * 0.11, tint)
			for i in 8:
				var a: float = i * TAU / 8.0
				_thick_line(img, s * 0.5 + cos(a) * s * 0.26, s * 0.5 + sin(a) * s * 0.26,
					s * 0.5 + cos(a) * s * 0.42, s * 0.5 + sin(a) * s * 0.42, s * 0.10, tint)
		"chat":
			_round_rect(img, s * 0.14, s * 0.20, s * 0.72, s * 0.50, s * 0.14, tint)
			_fill_tri(img, Vector2(s * 0.28, s * 0.66), Vector2(s * 0.46, s * 0.66), Vector2(s * 0.22, s * 0.86), tint)
			_fill_disc(img, s * 0.34, s * 0.45, s * 0.055, hole)
			_fill_disc(img, s * 0.50, s * 0.45, s * 0.055, hole)
			_fill_disc(img, s * 0.66, s * 0.45, s * 0.055, hole)
		"close":
			_thick_line(img, s * 0.24, s * 0.24, s * 0.76, s * 0.76, s * 0.12, tint)
			_thick_line(img, s * 0.76, s * 0.24, s * 0.24, s * 0.76, s * 0.12, tint)
		"back":
			_thick_line(img, s * 0.76, s * 0.50, s * 0.26, s * 0.50, s * 0.12, tint)
			_thick_line(img, s * 0.48, s * 0.26, s * 0.24, s * 0.50, s * 0.12, tint)
			_thick_line(img, s * 0.48, s * 0.74, s * 0.24, s * 0.50, s * 0.12, tint)
		"check":
			_thick_line(img, s * 0.18, s * 0.54, s * 0.42, s * 0.76, s * 0.13, tint)
			_thick_line(img, s * 0.40, s * 0.76, s * 0.82, s * 0.26, s * 0.13, tint)
		"play":
			_fill_tri(img, Vector2(s * 0.28, s * 0.18), Vector2(s * 0.28, s * 0.82), Vector2(s * 0.82, s * 0.50), tint)
		"send":
			_fill_tri(img, Vector2(s * 0.18, s * 0.20), Vector2(s * 0.86, s * 0.50), Vector2(s * 0.18, s * 0.80), tint)
			_fill_tri(img, Vector2(s * 0.18, s * 0.44), Vector2(s * 0.52, s * 0.50), Vector2(s * 0.18, s * 0.56), hole)
		"plus":
			_thick_line(img, s * 0.50, s * 0.20, s * 0.50, s * 0.80, s * 0.14, tint)
			_thick_line(img, s * 0.20, s * 0.50, s * 0.80, s * 0.50, s * 0.14, tint)
		"key", "key_swap":
			_circle_ring(img, s * 0.34, s * 0.52, s * 0.17, s * 0.08, tint)
			_thick_line(img, s * 0.49, s * 0.52, s * 0.84, s * 0.52, s * 0.09, tint)
			_thick_line(img, s * 0.72, s * 0.52, s * 0.72, s * 0.69, s * 0.08, tint)
			_thick_line(img, s * 0.82, s * 0.52, s * 0.82, s * 0.65, s * 0.08, tint)
			if icon_name == "key_swap":
				_thick_line(img, s * 0.20, s * 0.20, s * 0.80, s * 0.20, s * 0.07, tint)
				_thick_line(img, s * 0.66, s * 0.10, s * 0.80, s * 0.20, s * 0.07, tint)
		"rooms", "users":
			_fill_disc(img, s * 0.36, s * 0.34, s * 0.14, tint)
			_fill_disc(img, s * 0.68, s * 0.38, s * 0.11, tint)
			_round_rect(img, s * 0.14, s * 0.54, s * 0.44, s * 0.28, s * 0.12, tint)
			_round_rect(img, s * 0.54, s * 0.56, s * 0.32, s * 0.24, s * 0.10, tint)
		"user":
			_fill_disc(img, s * 0.50, s * 0.32, s * 0.17, tint)
			_round_rect(img, s * 0.20, s * 0.54, s * 0.60, s * 0.30, s * 0.15, tint)
		"paste":
			_round_rect(img, s * 0.20, s * 0.20, s * 0.60, s * 0.68, s * 0.09, tint)
			_round_rect(img, s * 0.29, s * 0.31, s * 0.42, s * 0.47, s * 0.05, hole)
			_round_rect(img, s * 0.34, s * 0.12, s * 0.32, s * 0.15, s * 0.06, tint)
			_thick_line(img, s * 0.36, s * 0.46, s * 0.64, s * 0.46, s * 0.07, tint)
			_thick_line(img, s * 0.36, s * 0.61, s * 0.58, s * 0.61, s * 0.07, tint)
		"copy":
			_round_rect(img, s * 0.34, s * 0.14, s * 0.50, s * 0.58, s * 0.08, tint)
			_round_rect(img, s * 0.42, s * 0.22, s * 0.34, s * 0.42, s * 0.04, hole)
			_round_rect(img, s * 0.16, s * 0.30, s * 0.50, s * 0.58, s * 0.08, tint)
			_round_rect(img, s * 0.24, s * 0.38, s * 0.34, s * 0.42, s * 0.04, hole)
		"refresh":
			_arc_ring(img, s * 0.50, s * 0.50, s * 0.30, s * 0.09, 0.35, TAU - 0.85, tint)
			_fill_tri(img, Vector2(s * 0.66, s * 0.14), Vector2(s * 0.84, s * 0.34), Vector2(s * 0.58, s * 0.38), tint)
		"leave":
			_round_rect(img, s * 0.16, s * 0.14, s * 0.42, s * 0.72, s * 0.06, tint)
			_round_rect(img, s * 0.24, s * 0.22, s * 0.26, s * 0.56, s * 0.03, hole)
			_thick_line(img, s * 0.44, s * 0.50, s * 0.84, s * 0.50, s * 0.10, tint)
			_thick_line(img, s * 0.68, s * 0.34, s * 0.84, s * 0.50, s * 0.10, tint)
			_thick_line(img, s * 0.68, s * 0.66, s * 0.84, s * 0.50, s * 0.10, tint)
		"phone":
			_round_rect(img, s * 0.28, s * 0.12, s * 0.44, s * 0.76, s * 0.09, tint)
			_round_rect(img, s * 0.35, s * 0.22, s * 0.30, s * 0.50, s * 0.03, hole)
			_fill_disc(img, s * 0.50, s * 0.80, s * 0.045, hole)
		"tv":
			_round_rect(img, s * 0.12, s * 0.18, s * 0.76, s * 0.52, s * 0.08, tint)
			_round_rect(img, s * 0.20, s * 0.26, s * 0.60, s * 0.36, s * 0.04, hole)
			_thick_line(img, s * 0.34, s * 0.82, s * 0.66, s * 0.82, s * 0.08, tint)
			_thick_line(img, s * 0.50, s * 0.70, s * 0.50, s * 0.82, s * 0.08, tint)
		"gamepad":
			_round_rect(img, s * 0.10, s * 0.28, s * 0.80, s * 0.46, s * 0.18, tint)
			_thick_line(img, s * 0.30, s * 0.42, s * 0.30, s * 0.60, s * 0.07, hole)
			_thick_line(img, s * 0.21, s * 0.51, s * 0.39, s * 0.51, s * 0.07, hole)
			_fill_disc(img, s * 0.66, s * 0.46, s * 0.055, hole)
			_fill_disc(img, s * 0.76, s * 0.56, s * 0.055, hole)
		"sound_on":
			_fill_tri(img, Vector2(s * 0.18, s * 0.42), Vector2(s * 0.48, s * 0.18), Vector2(s * 0.48, s * 0.82), tint)
			_round_rect(img, s * 0.16, s * 0.38, s * 0.18, s * 0.24, s * 0.04, tint)
			_arc_ring(img, s * 0.46, s * 0.50, s * 0.22, s * 0.07, -0.9, 0.9, tint)
			_arc_ring(img, s * 0.46, s * 0.50, s * 0.35, s * 0.07, -0.95, 0.95, tint)
		"sound_off":
			_fill_tri(img, Vector2(s * 0.18, s * 0.42), Vector2(s * 0.46, s * 0.20), Vector2(s * 0.46, s * 0.80), tint)
			_round_rect(img, s * 0.16, s * 0.38, s * 0.16, s * 0.24, s * 0.04, tint)
			_thick_line(img, s * 0.56, s * 0.36, s * 0.82, s * 0.64, s * 0.09, tint)
			_thick_line(img, s * 0.82, s * 0.36, s * 0.56, s * 0.64, s * 0.09, tint)
		"shake":
			_thick_line(img, s * 0.14, s * 0.50, s * 0.28, s * 0.24, s * 0.09, tint)
			_thick_line(img, s * 0.28, s * 0.24, s * 0.44, s * 0.74, s * 0.09, tint)
			_thick_line(img, s * 0.44, s * 0.74, s * 0.60, s * 0.24, s * 0.09, tint)
			_thick_line(img, s * 0.60, s * 0.24, s * 0.76, s * 0.74, s * 0.09, tint)
			_thick_line(img, s * 0.76, s * 0.74, s * 0.88, s * 0.50, s * 0.09, tint)
		"low_flash":
			_circle_ring(img, s * 0.50, s * 0.50, s * 0.22, s * 0.08, tint)
			_fill_disc(img, s * 0.50, s * 0.50, s * 0.10, tint)
			_thick_line(img, s * 0.14, s * 0.50, s * 0.30, s * 0.28, s * 0.08, tint)
			_thick_line(img, s * 0.70, s * 0.28, s * 0.86, s * 0.50, s * 0.08, tint)
			_thick_line(img, s * 0.14, s * 0.50, s * 0.30, s * 0.72, s * 0.08, tint)
			_thick_line(img, s * 0.70, s * 0.72, s * 0.86, s * 0.50, s * 0.08, tint)
		"touch":
			_circle_ring(img, s * 0.50, s * 0.50, s * 0.30, s * 0.08, tint)
			_fill_disc(img, s * 0.50, s * 0.50, s * 0.13, tint)
		"route", "shield":
			_fill_tri(img, Vector2(s * 0.16, s * 0.22), Vector2(s * 0.84, s * 0.22), Vector2(s * 0.50, s * 0.88), tint)
			_round_rect(img, s * 0.20, s * 0.14, s * 0.60, s * 0.34, s * 0.07, tint)
			_circle_ring(img, s * 0.50, s * 0.42, s * 0.12, s * 0.07, hole)
			_thick_line(img, s * 0.50, s * 0.52, s * 0.50, s * 0.70, s * 0.08, hole)
		"arsenal":
			_thick_line(img, s * 0.20, s * 0.78, s * 0.76, s * 0.22, s * 0.11, tint)
			_thick_line(img, s * 0.80, s * 0.78, s * 0.24, s * 0.22, s * 0.11, tint)
			_thick_line(img, s * 0.18, s * 0.62, s * 0.38, s * 0.82, s * 0.08, tint)
			_thick_line(img, s * 0.82, s * 0.62, s * 0.62, s * 0.82, s * 0.08, tint)
		"chevron_left":
			_thick_line(img, s * 0.64, s * 0.20, s * 0.34, s * 0.50, s * 0.13, tint)
			_thick_line(img, s * 0.34, s * 0.50, s * 0.64, s * 0.80, s * 0.13, tint)
		"chevron_right":
			_thick_line(img, s * 0.36, s * 0.20, s * 0.66, s * 0.50, s * 0.13, tint)
			_thick_line(img, s * 0.66, s * 0.50, s * 0.36, s * 0.80, s * 0.13, tint)
		"star":
			for i in 5:
				var a0: float = -PI * 0.5 + i * TAU / 5.0
				var a1: float = a0 + TAU / 10.0
				var a2: float = a0 - TAU / 10.0
				_fill_tri(img, Vector2(s * 0.5, s * 0.5),
					Vector2(s * 0.5 + cos(a0) * s * 0.42, s * 0.5 + sin(a0) * s * 0.42),
					Vector2(s * 0.5 + cos(a1) * s * 0.18, s * 0.5 + sin(a1) * s * 0.18), tint)
				_fill_tri(img, Vector2(s * 0.5, s * 0.5),
					Vector2(s * 0.5 + cos(a0) * s * 0.42, s * 0.5 + sin(a0) * s * 0.42),
					Vector2(s * 0.5 + cos(a2) * s * 0.18, s * 0.5 + sin(a2) * s * 0.18), tint)
		"skull", "stage_2":
			_fill_disc(img, s * 0.50, s * 0.42, s * 0.26, tint)
			_round_rect(img, s * 0.33, s * 0.58, s * 0.34, s * 0.24, s * 0.06, tint)
			_fill_disc(img, s * 0.40, s * 0.44, s * 0.07, hole)
			_fill_disc(img, s * 0.60, s * 0.44, s * 0.07, hole)
			_fill_disc(img, s * 0.50, s * 0.55, s * 0.04, hole)
		"stage_0": # Verdant leaf
			_fill_tri(img, Vector2(s * 0.24, s * 0.76), Vector2(s * 0.52, s * 0.16), Vector2(s * 0.80, s * 0.48), tint)
			_fill_disc(img, s * 0.48, s * 0.54, s * 0.24, tint)
			_thick_line(img, s * 0.24, s * 0.78, s * 0.62, s * 0.38, s * 0.06, hole)
		"stage_1": # Mountain peak
			_fill_tri(img, Vector2(s * 0.12, s * 0.80), Vector2(s * 0.44, s * 0.22), Vector2(s * 0.76, s * 0.80), tint)
			_fill_tri(img, Vector2(s * 0.46, s * 0.80), Vector2(s * 0.70, s * 0.38), Vector2(s * 0.90, s * 0.80), tint)
		"stage_3", "fire": # Ember flame
			_fill_disc(img, s * 0.50, s * 0.60, s * 0.26, tint)
			_fill_tri(img, Vector2(s * 0.25, s * 0.56), Vector2(s * 0.50, s * 0.14), Vector2(s * 0.75, s * 0.56), tint)
			_fill_disc(img, s * 0.50, s * 0.64, s * 0.11, hole)
		"jump": # Upward wing chevron
			_thick_line(img, s * 0.20, s * 0.56, s * 0.50, s * 0.24, s * 0.13, tint)
			_thick_line(img, s * 0.50, s * 0.24, s * 0.80, s * 0.56, s * 0.13, tint)
			_thick_line(img, s * 0.26, s * 0.78, s * 0.50, s * 0.52, s * 0.10, tint)
			_thick_line(img, s * 0.50, s * 0.52, s * 0.74, s * 0.78, s * 0.10, tint)
		"melee": # Single bold diagonal sword
			_thick_line(img, s * 0.24, s * 0.76, s * 0.78, s * 0.22, s * 0.13, tint)
			_thick_line(img, s * 0.22, s * 0.52, s * 0.48, s * 0.78, s * 0.09, tint)
		"ping": # Radial beacon
			_circle_ring(img, s * 0.50, s * 0.50, s * 0.34, s * 0.07, tint)
			_circle_ring(img, s * 0.50, s * 0.50, s * 0.19, s * 0.07, tint)
			_fill_disc(img, s * 0.50, s * 0.50, s * 0.08, tint)
		_: # Default orb/spark
			_fill_disc(img, s * 0.50, s * 0.50, s * 0.22, tint)
			_circle_ring(img, s * 0.50, s * 0.50, s * 0.36, s * 0.06, tint)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func hero_portrait(hero_id: int) -> Texture2D:
	var idx: int = clampi(hero_id, 0, HERO_PORTRAIT_PATHS.size() - 1)
	if _portrait_cache.has(idx):
		return _portrait_cache[idx] as Texture2D
	var path: String = HERO_PORTRAIT_PATHS[idx]
	if ResourceLoader.exists(path):
		var tex: Texture2D = load(path) as Texture2D
		if tex != null:
			_portrait_cache[idx] = tex
			return tex
	var fallback: Texture2D = get_icon("user", 32, HERO_FALLBACK_COLORS[idx])
	_portrait_cache[idx] = fallback
	return fallback


static func weapon_icon(category_name: String, tint: Color) -> Texture2D:
	var c: String = category_name.to_lower()
	if c.contains("flame") or c.contains("flare") or c.contains("roller") or c.contains("eruption"):
		return get_icon("fire", 20, tint)
	if c.contains("chain") or c.contains("storm") or c.contains("braid") or c.contains("beam"):
		return get_icon("shake", 20, tint)
	if c.contains("water") or c.contains("tidal") or c.contains("geyser") or c.contains("rain"):
		return get_icon("stage_0", 20, tint)
	if c.contains("glaive") or c.contains("shard") or c.contains("tether"):
		return get_icon("melee", 20, tint)
	if c.contains("orbit") or c.contains("gravity") or c.contains("repulsor"):
		return get_icon("ping", 20, tint)
	return get_icon("star", 20, tint)


static func _blend(img: Image, x: int, y: int, col: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	if col.a <= 0.0:
		img.set_pixel(x, y, Color(0, 0, 0, 0))
	else:
		img.set_pixel(x, y, col)


static func _fill_disc(img: Image, cx: float, cy: float, r: float, col: Color) -> void:
	var x0: int = maxi(0, int(floorf(cx - r)))
	var x1: int = mini(img.get_width() - 1, int(ceilf(cx + r)))
	var y0: int = maxi(0, int(floorf(cy - r)))
	var y1: int = mini(img.get_height() - 1, int(ceilf(cy + r)))
	var r2: float = r * r
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var dx: float = float(x) + 0.5 - cx
			var dy: float = float(y) + 0.5 - cy
			if dx * dx + dy * dy <= r2:
				_blend(img, x, y, col)


static func _circle_ring(img: Image, cx: float, cy: float, r: float, thick: float, col: Color) -> void:
	_arc_ring(img, cx, cy, r, thick, -PI, PI, col)


static func _arc_ring(img: Image, cx: float, cy: float, r: float, thick: float, a0: float, a1: float, col: Color) -> void:
	var inner: float = maxf(0.0, r - thick * 0.5)
	var outer: float = r + thick * 0.5
	for y in range(maxi(0, int(cy - outer - 1.0)), mini(img.get_height(), int(cy + outer + 2.0))):
		for x in range(maxi(0, int(cx - outer - 1.0)), mini(img.get_width(), int(cx + outer + 2.0))):
			var dx: float = float(x) + 0.5 - cx
			var dy: float = float(y) + 0.5 - cy
			var d: float = sqrt(dx * dx + dy * dy)
			if d >= inner and d <= outer:
				var a: float = atan2(dy, dx)
				var inside: bool = (a >= a0 and a <= a1) if a1 <= PI else (a >= a0 or a <= a1 - TAU)
				if inside:
					_blend(img, x, y, col)


static func _round_rect(img: Image, rx: float, ry: float, rw: float, rh: float, rad: float, col: Color) -> void:
	var x0: int = maxi(0, int(floorf(rx)))
	var x1: int = mini(img.get_width() - 1, int(ceilf(rx + rw)))
	var y0: int = maxi(0, int(floorf(ry)))
	var y1: int = mini(img.get_height() - 1, int(ceilf(ry + rh)))
	var r: float = minf(rad, minf(rw, rh) * 0.5)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var px: float = float(x) + 0.5
			var py: float = float(y) + 0.5
			var qx: float = maxf(rx + r - px, maxf(0.0, px - (rx + rw - r)))
			var qy: float = maxf(ry + r - py, maxf(0.0, py - (ry + rh - r)))
			if qx * qx + qy * qy <= r * r:
				_blend(img, x, y, col)


static func _thick_line(img: Image, x0: float, y0: float, x1: float, y1: float, thick: float, col: Color) -> void:
	var dx: float = x1 - x0
	var dy: float = y1 - y0
	var len_sq: float = maxf(0.001, dx * dx + dy * dy)
	var r: float = maxf(0.75, thick * 0.5)
	var bx0: int = maxi(0, int(floorf(minf(x0, x1) - r)))
	var bx1: int = mini(img.get_width() - 1, int(ceilf(maxf(x0, x1) + r)))
	var by0: int = maxi(0, int(floorf(minf(y0, y1) - r)))
	var by1: int = mini(img.get_height() - 1, int(ceilf(maxf(y0, y1) + r)))
	for y in range(by0, by1 + 1):
		for x in range(bx0, bx1 + 1):
			var px: float = float(x) + 0.5
			var py: float = float(y) + 0.5
			var t: float = clampf(((px - x0) * dx + (py - y0) * dy) / len_sq, 0.0, 1.0)
			var cx: float = x0 + t * dx
			var cy: float = y0 + t * dy
			if (px - cx) * (px - cx) + (py - cy) * (py - cy) <= r * r:
				_blend(img, x, y, col)


static func _fill_tri(img: Image, a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
	var bx0: int = maxi(0, int(floorf(minf(a.x, minf(b.x, c.x)))))
	var bx1: int = mini(img.get_width() - 1, int(ceilf(maxf(a.x, maxf(b.x, c.x)))))
	var by0: int = maxi(0, int(floorf(minf(a.y, minf(b.y, c.y)))))
	var by1: int = mini(img.get_height() - 1, int(ceilf(maxf(a.y, maxf(b.y, c.y)))))
	for y in range(by0, by1 + 1):
		for x in range(bx0, bx1 + 1):
			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			var d1: float = (p.x - b.x) * (a.y - b.y) - (a.x - b.x) * (p.y - b.y)
			var d2: float = (p.x - c.x) * (b.y - c.y) - (b.x - c.x) * (p.y - c.y)
			var d3: float = (p.x - a.x) * (c.y - a.y) - (c.x - a.x) * (p.y - a.y)
			var has_neg: bool = (d1 < 0.0) or (d2 < 0.0) or (d3 < 0.0)
			var has_pos: bool = (d1 > 0.0) or (d2 > 0.0) or (d3 > 0.0)
			if not (has_neg and has_pos):
				_blend(img, x, y, col)
