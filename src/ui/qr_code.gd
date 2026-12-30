class_name QrCodeView
extends Control

## Pure-GDScript ISO/IEC 18004 QR Code generator and crisp renderer.
## Supports Versions 1-6, Byte mode, Error Correction Levels L and M,
## multi-block Reed-Solomon interleaving, and penalty-scored mask selection.

const QUIET_ZONE := 4

# Per version (1..6), per EC level: [ec_per_block, g1_blocks, g1_data_cw, g2_blocks, g2_data_cw]
const EC_TABLE := {
	"L": {
		1: [7, 1, 19, 0, 0],
		2: [10, 1, 34, 0, 0],
		3: [15, 1, 55, 0, 0],
		4: [20, 1, 80, 0, 0],
		5: [26, 1, 108, 0, 0],
		6: [18, 2, 68, 0, 0],
	},
	"M": {
		1: [10, 1, 16, 0, 0],
		2: [16, 1, 28, 0, 0],
		3: [26, 1, 44, 0, 0],
		4: [18, 2, 32, 0, 0],
		5: [24, 2, 43, 0, 0],
		6: [16, 4, 27, 0, 0],
	},
}

const ALIGNMENT_CENTERS := {
	1: [],
	2: [6, 18],
	3: [6, 22],
	4: [6, 26],
	5: [6, 30],
	6: [6, 34],
}

const EC_FORMAT_BITS := {
	"L": 1, # 01
	"M": 0, # 00
}

@export var dark_color: Color = Color("110d0b")
@export var light_color: Color = Color("faf6ee")

var _text := ""
var _ec_level := "L"
var _version := 0
var _dimension := 0
var _mask := 0
var _modules: Array = []

static var _gf_exp: PackedInt32Array
static var _gf_log: PackedInt32Array
static var _gf_ready := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(128, 128)
	if not _text.is_empty() and _modules.is_empty():
		set_text(_text, _ec_level)


func set_text(value: String, ec_level: String = "L") -> bool:
	_text = value
	_ec_level = ec_level.to_upper()
	if _ec_level != "M":
		_ec_level = "L"
	var result := encode_matrix(value, _ec_level)
	if not bool(result.get("ok", false)):
		_version = 0
		_dimension = 0
		_modules.clear()
		queue_redraw()
		return false
	_version = int(result["version"])
	_dimension = int(result["dimension"])
	_mask = int(result["mask"])
	_modules = result["modules"]
	queue_redraw()
	return true


func get_matrix() -> Array:
	return _modules.duplicate(true)


func get_version() -> int:
	return _version


func get_dimension() -> int:
	return _dimension


func get_quiet_zone() -> int:
	return QUIET_ZONE


func get_mask() -> int:
	return _mask


func _draw() -> void:
	if _dimension <= 0 or _modules.is_empty():
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.12, 0.1, 0.09, 0.9), true)
		return
	var total_modules := _dimension + QUIET_ZONE * 2
	var side := minf(size.x, size.y)
	if side <= 0.0:
		return
	# Snap module size to crisp integer pixels when large enough so scanners lock fast.
	var mod_px := side / float(total_modules)
	if mod_px >= 2.0:
		mod_px = floorf(mod_px)
	var qr_px := mod_px * float(total_modules)
	var origin := Vector2(floorf((size.x - qr_px) * 0.5), floorf((size.y - qr_px) * 0.5))
	draw_rect(Rect2(origin, Vector2(qr_px, qr_px)), light_color, true)
	for r in _dimension:
		var row: PackedByteArray = _modules[r]
		var run_start := -1
		for c in _dimension:
			if row[c] == 1:
				if run_start < 0:
					run_start = c
			else:
				if run_start >= 0:
					var rect := Rect2(
						origin.x + float(QUIET_ZONE + run_start) * mod_px,
						origin.y + float(QUIET_ZONE + r) * mod_px,
						float(c - run_start) * mod_px,
						mod_px
					)
					draw_rect(rect, dark_color, true)
					run_start = -1
		if run_start >= 0:
			var rect := Rect2(
				origin.x + float(QUIET_ZONE + run_start) * mod_px,
				origin.y + float(QUIET_ZONE + r) * mod_px,
				float(_dimension - run_start) * mod_px,
				mod_px
			)
			draw_rect(rect, dark_color, true)


static func encode_matrix(value: String, ec_level: String = "L") -> Dictionary:
	_ensure_gf()
	var level := ec_level.to_upper()
	if not EC_TABLE.has(level):
		level = "L"
	var payload := value.to_utf8_buffer()
	var version := _select_version(payload.size(), level)
	if version <= 0:
		return {"ok": false, "error": "payload_too_large"}
	var info: Array = EC_TABLE[level][version]
	var ec_len := int(info[0])
	var g1_blocks := int(info[1])
	var g1_data := int(info[2])
	var g2_blocks := int(info[3])
	var g2_data := int(info[4])
	var total_data := g1_blocks * g1_data + g2_blocks * g2_data

	var data_cw := _encode_data_codewords(payload, total_data)
	var all_cw := _build_interleaved_codewords(data_cw, ec_len, g1_blocks, g1_data, g2_blocks, g2_data)
	var dim := 17 + version * 4

	var base_modules: Array = []
	var reserved: Array = []
	for r in dim:
		var m_row := PackedByteArray()
		m_row.resize(dim)
		var r_row := PackedByteArray()
		r_row.resize(dim)
		base_modules.append(m_row)
		reserved.append(r_row)

	_place_finder_pattern(base_modules, reserved, 0, 0, dim)
	_place_finder_pattern(base_modules, reserved, dim - 7, 0, dim)
	_place_finder_pattern(base_modules, reserved, 0, dim - 7, dim)
	_place_alignment_patterns(base_modules, reserved, version)
	_place_timing_patterns(base_modules, reserved, dim)
	_reserve_format_areas(base_modules, reserved, version, dim)
	_place_data_bits(base_modules, reserved, all_cw, dim)

	var best_mask := 0
	var best_penalty := 1 << 30
	var best_matrix: Array = []
	for mask_id in 8:
		var candidate: Array = []
		for r in dim:
			candidate.append((base_modules[r] as PackedByteArray).duplicate())
		_apply_mask(candidate, reserved, mask_id, dim)
		_write_format_info(candidate, level, mask_id, dim)
		var score := _penalty_score(candidate, dim)
		if score < best_penalty:
			best_penalty = score
			best_mask = mask_id
			best_matrix = candidate

	return {
		"ok": true,
		"version": version,
		"dimension": dim,
		"ec_level": level,
		"mask": best_mask,
		"modules": best_matrix,
	}


static func _ensure_gf() -> void:
	if _gf_ready:
		return
	_gf_exp.resize(512)
	_gf_log.resize(256)
	var x := 1
	for i in 255:
		_gf_exp[i] = x
		_gf_log[x] = i
		x <<= 1
		if (x & 0x100) != 0:
			x ^= 0x11D
	for i in range(255, 512):
		_gf_exp[i] = _gf_exp[i - 255]
	_gf_ready = true


static func _gf_mul(a: int, b: int) -> int:
	if a == 0 or b == 0:
		return 0
	return _gf_exp[_gf_log[a] + _gf_log[b]]


static func _poly_mul(p: Array, q: Array) -> Array:
	var result: Array = []
	result.resize(p.size() + q.size() - 1)
	result.fill(0)
	for i in p.size():
		for j in q.size():
			result[i + j] = int(result[i + j]) ^ _gf_mul(int(p[i]), int(q[j]))
	return result


static func _rs_generator(degree: int) -> Array:
	var poly: Array = [1]
	for i in degree:
		poly = _poly_mul(poly, [1, _gf_exp[i]])
	return poly


static func _rs_encode(data: PackedByteArray, ec_len: int) -> PackedByteArray:
	var gen := _rs_generator(ec_len)
	var msg: Array = []
	msg.resize(data.size() + ec_len)
	msg.fill(0)
	for i in data.size():
		msg[i] = int(data[i])
	for i in data.size():
		var coef := int(msg[i])
		if coef != 0:
			for j in range(1, gen.size()):
				msg[i + j] = int(msg[i + j]) ^ _gf_mul(int(gen[j]), coef)
	var ec := PackedByteArray()
	ec.resize(ec_len)
	for i in ec_len:
		ec[i] = int(msg[data.size() + i])
	return ec


static func _select_version(byte_count: int, level: String) -> int:
	for v in range(1, 7):
		var info: Array = EC_TABLE[level][v]
		var total_data := int(info[1]) * int(info[2]) + int(info[3]) * int(info[4])
		# Byte mode for versions 1-9: 4 mode bits + 8 length bits = 12 bits (2 bytes overhead with terminator)
		if byte_count + 2 <= total_data:
			return v
	return 0


static func _append_bits(bits: Array, value: int, count: int) -> void:
	for i in range(count - 1, -1, -1):
		bits.append((value >> i) & 1)


static func _encode_data_codewords(payload: PackedByteArray, total_data_cw: int) -> PackedByteArray:
	var bits: Array = []
	# Mode indicator: Byte mode = 0100
	_append_bits(bits, 0b0100, 4)
	# Character count indicator (8 bits for versions 1-9 in byte mode)
	_append_bits(bits, payload.size(), 8)
	for b in payload:
		_append_bits(bits, int(b), 8)
	var max_bits := total_data_cw * 8
	var terminator := mini(4, max_bits - bits.size())
	_append_bits(bits, 0, terminator)
	while bits.size() % 8 != 0:
		bits.append(0)
	var codewords := PackedByteArray()
	var idx := 0
	while idx < bits.size():
		var byte_val := 0
		for j in 8:
			byte_val = (byte_val << 1) | int(bits[idx + j])
		codewords.append(byte_val)
		idx += 8
	var pad_bytes := [0xEC, 0x11]
	var pad_i := 0
	while codewords.size() < total_data_cw:
		codewords.append(pad_bytes[pad_i])
		pad_i = (pad_i + 1) % 2
	return codewords


static func _build_interleaved_codewords(
	data_cw: PackedByteArray,
	ec_len: int,
	g1_blocks: int,
	g1_data: int,
	g2_blocks: int,
	g2_data: int
) -> PackedByteArray:
	var data_blocks: Array = []
	var ec_blocks: Array = []
	var offset := 0
	var max_data_len := 0
	for _i in g1_blocks:
		var blk := data_cw.slice(offset, offset + g1_data)
		offset += g1_data
		data_blocks.append(blk)
		ec_blocks.append(_rs_encode(blk, ec_len))
		max_data_len = maxi(max_data_len, blk.size())
	for _i in g2_blocks:
		var blk := data_cw.slice(offset, offset + g2_data)
		offset += g2_data
		data_blocks.append(blk)
		ec_blocks.append(_rs_encode(blk, ec_len))
		max_data_len = maxi(max_data_len, blk.size())

	var out := PackedByteArray()
	for i in max_data_len:
		for blk in data_blocks:
			if i < blk.size():
				out.append(blk[i])
	for i in ec_len:
		for ec_blk in ec_blocks:
			out.append(ec_blk[i])
	return out


static func _set_func_module(modules: Array, reserved: Array, x: int, y: int, dark: int, dim: int) -> void:
	if x < 0 or y < 0 or x >= dim or y >= dim:
		return
	modules[y][x] = dark
	reserved[y][x] = 1


static func _place_finder_pattern(modules: Array, reserved: Array, ox: int, oy: int, dim: int) -> void:
	for dy in range(-1, 8):
		for dx in range(-1, 8):
			var dark := 0
			if dx >= 0 and dx <= 6 and dy >= 0 and dy <= 6:
				var outer := dx == 0 or dx == 6 or dy == 0 or dy == 6
				var center := dx >= 2 and dx <= 4 and dy >= 2 and dy <= 4
				dark = 1 if (outer or center) else 0
			_set_func_module(modules, reserved, ox + dx, oy + dy, dark, dim)


static func _place_alignment_patterns(modules: Array, reserved: Array, version: int) -> void:
	var centers: Array = ALIGNMENT_CENTERS[version]
	if centers.is_empty():
		return
	var dim := 17 + version * 4
	for cy in centers:
		for cx in centers:
			if reserved[cy][cx] == 1:
				continue
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var dist := maxi(absi(dx), absi(dy))
					var dark := 1 if (dist == 2 or dist == 0) else 0
					_set_func_module(modules, reserved, cx + dx, cy + dy, dark, dim)


static func _place_timing_patterns(modules: Array, reserved: Array, dim: int) -> void:
	for i in range(8, dim - 8):
		var dark := 1 if (i % 2 == 0) else 0
		if reserved[6][i] == 0:
			_set_func_module(modules, reserved, i, 6, dark, dim)
		if reserved[i][6] == 0:
			_set_func_module(modules, reserved, 6, i, dark, dim)


static func _reserve_format_areas(modules: Array, reserved: Array, version: int, dim: int) -> void:
	for i in 9:
		if reserved[8][i] == 0:
			_set_func_module(modules, reserved, i, 8, 0, dim)
		if reserved[i][8] == 0:
			_set_func_module(modules, reserved, 8, i, 0, dim)
	for i in 8:
		_set_func_module(modules, reserved, dim - 1 - i, 8, 0, dim)
	for i in 7:
		_set_func_module(modules, reserved, 8, dim - 1 - i, 0, dim)
	# Mandatory dark module per ISO/IEC 18004
	_set_func_module(modules, reserved, 8, 4 * version + 9, 1, dim)


static func _place_data_bits(modules: Array, reserved: Array, codewords: PackedByteArray, dim: int) -> void:
	var bit_index := 0
	var total_bits := codewords.size() * 8
	var x := dim - 1
	var going_up := true
	while x > 0:
		if x == 6:
			x -= 1
		var r_start := dim - 1 if going_up else 0
		var r_end := -1 if going_up else dim
		var r_step := -1 if going_up else 1
		var y := r_start
		while y != r_end:
			for dx in [0, -1]:
				var cx: int = x + int(dx)
				if reserved[y][cx] == 0:
					var bit := 0
					if bit_index < total_bits:
						var cw := int(codewords[bit_index >> 3])
						bit = (cw >> (7 - (bit_index & 7))) & 1
						bit_index += 1
					modules[y][cx] = bit
			y += r_step
		going_up = not going_up
		x -= 2


static func _mask_bit(mask_id: int, r: int, c: int) -> bool:
	match mask_id:
		0: return (r + c) % 2 == 0
		1: return r % 2 == 0
		2: return c % 3 == 0
		3: return (r + c) % 3 == 0
		4: return (int(r / 2.0) + int(c / 3.0)) % 2 == 0
		5: return ((r * c) % 2) + ((r * c) % 3) == 0
		6: return (((r * c) % 2) + ((r * c) % 3)) % 2 == 0
		7: return (((r + c) % 2) + ((r * c) % 3)) % 2 == 0
	return false


static func _apply_mask(modules: Array, reserved: Array, mask_id: int, dim: int) -> void:
	for r in dim:
		for c in dim:
			if reserved[r][c] == 0 and _mask_bit(mask_id, r, c):
				modules[r][c] = int(modules[r][c]) ^ 1


static func _format_bits(level: String, mask_id: int) -> int:
	var data := (int(EC_FORMAT_BITS[level]) << 3) | (mask_id & 7)
	var rem := data << 10
	for i in range(14, 9, -1):
		if ((rem >> i) & 1) != 0:
			rem ^= (0x537 << (i - 10))
	return ((data << 10) | rem) ^ 0x5412


static func _write_format_info(modules: Array, level: String, mask_id: int, dim: int) -> void:
	var fmt := _format_bits(level, mask_id)
	# Around top-left finder
	var tl_coords := [
		Vector2i(0, 8), Vector2i(1, 8), Vector2i(2, 8), Vector2i(3, 8),
		Vector2i(4, 8), Vector2i(5, 8), Vector2i(7, 8), Vector2i(8, 8),
		Vector2i(8, 7), Vector2i(8, 5), Vector2i(8, 4), Vector2i(8, 3),
		Vector2i(8, 2), Vector2i(8, 1), Vector2i(8, 0),
	]
	for i in 15:
		var bit := (fmt >> (14 - i)) & 1
		var p: Vector2i = tl_coords[i]
		modules[p.y][p.x] = bit
	# Split across bottom-left and top-right finders
	for i in 7:
		var bit := (fmt >> (14 - i)) & 1
		modules[dim - 1 - i][8] = bit
	for i in 8:
		var bit := (fmt >> (7 - i)) & 1
		modules[8][dim - 8 + i] = bit


static func _penalty_score(modules: Array, dim: int) -> int:
	var penalty := 0
	# Rule 1: 5+ consecutive same-color modules in rows and columns
	for r in dim:
		var run_color := int(modules[r][0])
		var run_len := 1
		for c in range(1, dim):
			var v := int(modules[r][c])
			if v == run_color:
				run_len += 1
			else:
				if run_len >= 5:
					penalty += 3 + (run_len - 5)
				run_color = v
				run_len = 1
		if run_len >= 5:
			penalty += 3 + (run_len - 5)
	for c in dim:
		var run_color := int(modules[0][c])
		var run_len := 1
		for r in range(1, dim):
			var v := int(modules[r][c])
			if v == run_color:
				run_len += 1
			else:
				if run_len >= 5:
					penalty += 3 + (run_len - 5)
				run_color = v
				run_len = 1
		if run_len >= 5:
			penalty += 3 + (run_len - 5)

	# Rule 2: 2x2 blocks of same color
	for r in range(dim - 1):
		for c in range(dim - 1):
			var v := int(modules[r][c])
			if v == int(modules[r][c + 1]) and v == int(modules[r + 1][c]) and v == int(modules[r + 1][c + 1]):
				penalty += 3

	# Rule 3: finder-like 1:1:3:1:1 patterns preceded/followed by 4 light modules
	var p1 := [1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0]
	var p2 := [0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1]
	for r in dim:
		for c in range(dim - 10):
			var m1 := true
			var m2 := true
			for k in 11:
				var mv := int(modules[r][c + k])
				if mv != int(p1[k]):
					m1 = false
				if mv != int(p2[k]):
					m2 = false
			if m1 or m2:
				penalty += 40
	for c in dim:
		for r in range(dim - 10):
			var m1 := true
			var m2 := true
			for k in 11:
				var mv := int(modules[r + k][c])
				if mv != int(p1[k]):
					m1 = false
				if mv != int(p2[k]):
					m2 = false
			if m1 or m2:
				penalty += 40

	# Rule 4: dark module ratio deviation from 50%
	var dark_count := 0
	for r in dim:
		for c in dim:
			if int(modules[r][c]) == 1:
				dark_count += 1
	var pct := float(dark_count) * 100.0 / float(dim * dim)
	var prev_five := int(floorf(pct / 5.0)) * 5
	var next_five := int(ceilf(pct / 5.0)) * 5
	var d1 := absi(prev_five - 50) / 5
	var d2 := absi(next_five - 50) / 5
	penalty += mini(d1, d2) * 10
	return penalty
