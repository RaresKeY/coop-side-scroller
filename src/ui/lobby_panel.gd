class_name LobbyPanel
extends Control

## Responsive 4-player Private Lobby panel + collapsible Shared Screen Host banner
## with embedded pure-GDScript QR code and live P1-P4 seat badges.

signal lobby_action(action: String, payload: Dictionary)
signal closed()

const QrCodeScript := preload("res://src/ui/qr_code.gd")

const DEFAULT_JOIN_BASE := "https://rareskey.github.io/coop-side-scroller/"
const BG_DARK := Color(0.055, 0.050, 0.048, 0.94)
const SURFACE := Color(0.105, 0.090, 0.080, 0.95)
const GOLD := Color("e6b85c")
const GOLD_DIM := Color(0.902, 0.722, 0.361, 0.32)
const EMBER := Color("d86b28")
const TEXT_MAIN := Color("f3ead7")
const TEXT_MUTED := Color("b8aa92")
const SLOT_COLORS := [Color("e8b954"), Color("68c4d8"), Color("e07b5a"), Color("8cd47e")]
const HERO_NAMES := ["Knight", "Mage", "Rogue", "Saber"]

var play_mode := "direct" # "direct" | "shared_screen"
var shared_role := "host" # "host" | "controller"
var banner_collapsed := false
var _last_state: Dictionary = {}

# Directory / Join sheet
var _backdrop: ColorRect
var _sheet: PanelContainer
var _status_label: Label
var _room_name_edit: LineEdit
var _max_players_opt: OptionButton
var _controller_check: CheckButton
var _create_btn: Button
var _refresh_btn: Button
var _leave_btn: Button
var _retry_btn: Button
var _rooms_list: VBoxContainer
var _direct_join_edit: LineEdit
var _direct_join_btn: Button
var _sheet_qr_box: VBoxContainer
var _sheet_qr_view: Control
var _sheet_room_label: Label
var _sheet_url_label: Label
var _sheet_seats_row: HBoxContainer
var _listed_sig := ""

# Collapsible corner banner for Shared Screen Host during active gameplay
var _host_banner: PanelContainer
var _banner_body: VBoxContainer
var _banner_toggle_btn: Button
var _banner_room_lbl: Label
var _banner_url_lbl: Label
var _banner_qr: Control
var _banner_seats_row: HBoxContainer
var _safe_area := {"top": 0.0, "right": 0.0, "bottom": 0.0, "left": 0.0}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_lobby_sheet()
	_build_host_banner()
	resized.connect(func(): apply_responsive_layout(size))
	apply_responsive_layout(size)
	_sheet.hide()
	_backdrop.hide()
	_host_banner.hide()


func _build_lobby_sheet() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.02, 0.015, 0.015, 0.62)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_backdrop)

	_sheet = PanelContainer.new()
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	_sheet.add_theme_stylebox_override("panel", _panel_style(BG_DARK, GOLD_DIM, 2, 12))
	add_child(_sheet)

	var frame := VBoxContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_theme_constant_override("separation", 8)
	_sheet.add_child(frame)

	var header := HBoxContainer.new()
	frame.add_child(header)
	var title := Label.new()
	title.text = "Private Rooms (Up to 4P)"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", GOLD)
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(72, 44)
	_style_btn(close_btn, false)
	close_btn.pressed.connect(close_panel)
	header.add_child(close_btn)

	_status_label = Label.new()
	_status_label.text = "Enter your playtest key in Settings, then create or join a room."
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", TEXT_MUTED)
	frame.add_child(_status_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)

	# Create controls
	var create_row := HBoxContainer.new()
	create_row.add_theme_constant_override("separation", 8)
	body.add_child(create_row)
	_room_name_edit = LineEdit.new()
	_room_name_edit.text = "Ember Party"
	_room_name_edit.max_length = 32
	_room_name_edit.placeholder_text = "Room name"
	_room_name_edit.custom_minimum_size.y = 44
	_room_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create_row.add_child(_room_name_edit)

	_max_players_opt = OptionButton.new()
	_max_players_opt.custom_minimum_size = Vector2(80, 44)
	_max_players_opt.add_item("2P", 2)
	_max_players_opt.add_item("3P", 3)
	_max_players_opt.add_item("4P", 4)
	_max_players_opt.selected = 2 # default 4P
	create_row.add_child(_max_players_opt)

	_controller_check = CheckButton.new()
	_controller_check.text = "Join as Phone Controller (gamepad only)"
	_controller_check.custom_minimum_size.y = 44
	body.add_child(_controller_check)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	body.add_child(btn_row)
	_create_btn = Button.new()
	_create_btn.text = "Create Room"
	_create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_create_btn.custom_minimum_size.y = 44
	_style_btn(_create_btn, true)
	_create_btn.pressed.connect(func():
		var mp := _max_players_opt.get_selected_id()
		if mp < 2 or mp > 4:
			mp = 4
		lobby_action.emit("create", {
			"name": _room_name_edit.text.strip_edges(),
			"maxPlayers": mp,
			"mode": play_mode,
		})
	)
	btn_row.add_child(_create_btn)

	_refresh_btn = Button.new()
	_refresh_btn.text = "Refresh"
	_refresh_btn.custom_minimum_size = Vector2(96, 44)
	_style_btn(_refresh_btn, false)
	_refresh_btn.pressed.connect(func(): lobby_action.emit("refresh", {}))
	btn_row.add_child(_refresh_btn)

	# Direct Room ID join row (useful for ?room=XXXX or verbal codes)
	var direct_row := HBoxContainer.new()
	direct_row.add_theme_constant_override("separation", 8)
	body.add_child(direct_row)
	_direct_join_edit = LineEdit.new()
	_direct_join_edit.placeholder_text = "Room ID (8 hex chars)"
	_direct_join_edit.max_length = 8
	_direct_join_edit.custom_minimum_size.y = 44
	_direct_join_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	direct_row.add_child(_direct_join_edit)
	_direct_join_btn = Button.new()
	_direct_join_btn.text = "Join ID"
	_direct_join_btn.custom_minimum_size = Vector2(96, 44)
	_style_btn(_direct_join_btn, false)
	_direct_join_btn.pressed.connect(func():
		var rid := _direct_join_edit.text.strip_edges().to_upper()
		if rid.length() == 8:
			lobby_action.emit("join", {
				"id": rid,
				"controllerOnly": _controller_check.button_pressed,
			})
	)
	direct_row.add_child(_direct_join_btn)

	# Active room QR + Seats card
	_sheet_qr_box = VBoxContainer.new()
	_sheet_qr_box.add_theme_constant_override("separation", 6)
	_sheet_qr_box.hide()
	body.add_child(_sheet_qr_box)

	var qr_card := PanelContainer.new()
	qr_card.add_theme_stylebox_override("panel", _panel_style(SURFACE, GOLD_DIM, 1, 10))
	_sheet_qr_box.add_child(qr_card)

	var qr_hbox := HBoxContainer.new()
	qr_hbox.add_theme_constant_override("separation", 12)
	qr_card.add_child(qr_hbox)

	_sheet_qr_view = QrCodeScript.new()
	_sheet_qr_view.custom_minimum_size = Vector2(132, 132)
	qr_hbox.add_child(_sheet_qr_view)

	var qr_meta := VBoxContainer.new()
	qr_meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qr_meta.add_theme_constant_override("separation", 4)
	qr_hbox.add_child(qr_meta)

	_sheet_room_label = Label.new()
	_sheet_room_label.add_theme_font_size_override("font_size", 16)
	_sheet_room_label.add_theme_color_override("font_color", GOLD)
	qr_meta.add_child(_sheet_room_label)

	_sheet_url_label = Label.new()
	_sheet_url_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_sheet_url_label.add_theme_font_size_override("font_size", 11)
	_sheet_url_label.add_theme_color_override("font_color", TEXT_MAIN)
	qr_meta.add_child(_sheet_url_label)

	var key_note := Label.new()
	key_note.text = "Players must enter the shared playtest key (never embedded in QR/URL)."
	key_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	key_note.add_theme_font_size_override("font_size", 10)
	key_note.add_theme_color_override("font_color", TEXT_MUTED)
	qr_meta.add_child(key_note)

	var copy_btn := Button.new()
	copy_btn.text = "Copy Join Link"
	copy_btn.custom_minimum_size.y = 44
	_style_btn(copy_btn, false)
	copy_btn.pressed.connect(func():
		var rid := str(_last_state.get("room_id", ""))
		lobby_action.emit("copy_join_url", {"url": build_join_url(rid)})
	)
	qr_meta.add_child(copy_btn)

	_sheet_seats_row = HBoxContainer.new()
	_sheet_seats_row.add_theme_constant_override("separation", 6)
	_sheet_qr_box.add_child(_sheet_seats_row)

	# Room directory list
	var rooms_header := Label.new()
	rooms_header.text = "OPEN ROOMS"
	rooms_header.add_theme_font_size_override("font_size", 11)
	rooms_header.add_theme_color_override("font_color", GOLD)
	body.add_child(rooms_header)

	_rooms_list = VBoxContainer.new()
	_rooms_list.add_theme_constant_override("separation", 6)
	body.add_child(_rooms_list)

	# Footer actions
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	frame.add_child(footer)

	_retry_btn = Button.new()
	_retry_btn.text = "Retry TLS 443"
	_retry_btn.custom_minimum_size.y = 44
	_retry_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(_retry_btn, true)
	_retry_btn.hide()
	_retry_btn.pressed.connect(func(): lobby_action.emit("retry_tls", {}))
	footer.add_child(_retry_btn)

	_leave_btn = Button.new()
	_leave_btn.text = "Leave Room"
	_leave_btn.custom_minimum_size.y = 44
	_leave_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(_leave_btn, false)
	_leave_btn.pressed.connect(func(): lobby_action.emit("leave", {}))
	footer.add_child(_leave_btn)


func _build_host_banner() -> void:
	_host_banner = PanelContainer.new()
	_host_banner.mouse_filter = Control.MOUSE_FILTER_STOP
	_host_banner.add_theme_stylebox_override("panel", _panel_style(Color(0.055, 0.050, 0.048, 0.86), GOLD_DIM, 1, 10))
	add_child(_host_banner)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_host_banner.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	col.add_child(top)

	_banner_room_lbl = Label.new()
	_banner_room_lbl.text = "Room · ----"
	_banner_room_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_room_lbl.add_theme_font_size_override("font_size", 13)
	_banner_room_lbl.add_theme_color_override("font_color", GOLD)
	top.add_child(_banner_room_lbl)

	_banner_toggle_btn = Button.new()
	_banner_toggle_btn.text = "Hide QR"
	_banner_toggle_btn.custom_minimum_size = Vector2(72, 44)
	_style_btn(_banner_toggle_btn, false)
	_banner_toggle_btn.pressed.connect(func():
		set_banner_collapsed(not banner_collapsed)
		lobby_action.emit("toggle_banner", {"collapsed": banner_collapsed})
	)
	top.add_child(_banner_toggle_btn)

	_banner_body = VBoxContainer.new()
	_banner_body.add_theme_constant_override("separation", 6)
	col.add_child(_banner_body)

	_banner_qr = QrCodeScript.new()
	_banner_qr.custom_minimum_size = Vector2(124, 124)
	_banner_qr.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_body.add_child(_banner_qr)

	_banner_url_lbl = Label.new()
	_banner_url_lbl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_banner_url_lbl.add_theme_font_size_override("font_size", 10)
	_banner_url_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	_banner_body.add_child(_banner_url_lbl)

	var reminder := Label.new()
	reminder.text = "Scan to join · Playtest key required"
	reminder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	reminder.add_theme_font_size_override("font_size", 10)
	reminder.add_theme_color_override("font_color", TEXT_MAIN)
	_banner_body.add_child(reminder)

	_banner_seats_row = HBoxContainer.new()
	_banner_seats_row.add_theme_constant_override("separation", 4)
	_banner_body.add_child(_banner_seats_row)


static func build_join_url(room_id: String, base_url: String = "") -> String:
	var base := base_url if not base_url.is_empty() else DEFAULT_JOIN_BASE
	if OS.has_feature("web") and base_url.is_empty():
		var origin_url = JavaScriptBridge.eval("globalThis.location.origin + globalThis.location.pathname")
		if origin_url is String and origin_url.begins_with("http"):
			base = origin_url
	var rid := room_id.strip_edges().to_upper()
	if rid.is_empty():
		return base
	var sep := "&" if base.contains("?") else "?"
	return "%s%sroom=%s&controller=1" % [base, sep, rid]


func set_mode(new_mode: String, new_role: String) -> void:
	play_mode = "shared_screen" if new_mode == "shared_screen" else "direct"
	shared_role = "controller" if new_role == "controller" else "host"
	if _controller_check != null:
		_controller_check.button_pressed = (play_mode == "shared_screen" and shared_role == "controller")


func open_panel() -> void:
	apply_responsive_layout(size)
	_backdrop.show()
	_sheet.show()


func close_panel() -> void:
	if _sheet.visible:
		_sheet.hide()
		_backdrop.hide()
		closed.emit()


func set_prefill_room(room_id: String) -> void:
	if _direct_join_edit != null:
		_direct_join_edit.text = room_id.strip_edges().to_upper().left(8)


func show_host_banner(should_show: bool) -> void:
	if _host_banner != null:
		_host_banner.visible = should_show
		apply_responsive_layout(size)


func set_banner_collapsed(collapsed: bool) -> void:
	banner_collapsed = collapsed
	if _banner_body != null:
		_banner_body.visible = not collapsed
	if _banner_toggle_btn != null:
		_banner_toggle_btn.text = "Show QR" if collapsed else "Hide QR"
	apply_responsive_layout(size)


func get_qr_view() -> Control:
	if _host_banner != null and _host_banner.visible:
		return _banner_qr
	return _sheet_qr_view


func is_host_banner_visible() -> bool:
	return _host_banner != null and _host_banner.visible


func update_lobby(state: Dictionary) -> void:
	_last_state = state.duplicate(true)
	var room_id := str(state.get("room_id", ""))
	var status_text := str(state.get("status", ""))
	var err_text := str(state.get("error", ""))
	if not err_text.is_empty():
		_status_label.text = err_text
		_status_label.add_theme_color_override("font_color", Color("f08a6c"))
	elif not status_text.is_empty():
		_status_label.text = status_text
		_status_label.add_theme_color_override("font_color", TEXT_MUTED)

	var in_room := not room_id.is_empty()
	_leave_btn.visible = in_room
	_retry_btn.visible = in_room and bool(state.get("retry_supported", false)) and bool(state.get("setup_failed", false))
	_sheet_qr_box.visible = in_room

	var seats: Array = state.get("seats", [])
	if in_room:
		var join_url := build_join_url(room_id)
		_sheet_room_label.text = "Room %s" % room_id
		_sheet_url_label.text = join_url
		_sheet_qr_view.call("set_text", join_url, "L")
		_banner_room_lbl.text = "Room %s" % room_id
		_banner_url_lbl.text = join_url
		_banner_qr.call("set_text", join_url, "L")
		_rebuild_seats(_sheet_seats_row, seats)
		_rebuild_seats(_banner_seats_row, seats)

	var rooms: Array = state.get("rooms", [])
	var sig := JSON.stringify(rooms)
	if sig != _listed_sig:
		_listed_sig = sig
		_rebuild_rooms(rooms)


func _rebuild_seats(container: HBoxContainer, seats: Array) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
	for idx in 4:
		var slot := idx + 1
		var info: Dictionary = seats[idx] if idx < seats.size() and seats[idx] is Dictionary else {}
		var connected := bool(info.get("connected", false))
		var is_ctrl := bool(info.get("controller_only", false))
		var hero_idx := clampi(int(info.get("hero_class", idx)), 0, 3)
		var pill := PanelContainer.new()
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sc: Color = SLOT_COLORS[idx]
		pill.add_theme_stylebox_override("panel", _panel_style(
			Color(sc.r, sc.g, sc.b, 0.24) if connected else Color(0.08, 0.07, 0.065, 0.72),
			sc if connected else Color(0.45, 0.42, 0.36, 0.28),
			1, 6
		))
		var lbl := Label.new()
		if connected:
			lbl.text = "P%d %s" % [slot, "PAD" if is_ctrl else HERO_NAMES[hero_idx].left(3).to_upper()]
		else:
			lbl.text = "P%d --" % slot
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", TEXT_MAIN if connected else TEXT_MUTED)
		pill.add_child(lbl)
		container.add_child(pill)


func _rebuild_rooms(rooms: Array) -> void:
	for child in _rooms_list.get_children():
		_rooms_list.remove_child(child)
		child.queue_free()
	if rooms.is_empty():
		var empty := Label.new()
		empty.text = "No open rooms right now."
		empty.add_theme_font_size_override("font_size", 12)
		empty.add_theme_color_override("font_color", TEXT_MUTED)
		_rooms_list.add_child(empty)
		return
	for item in rooms:
		if not item is Dictionary:
			continue
		var rid := str(item.get("id", ""))
		var rname := str(item.get("name", "Room"))
		var count := int(item.get("players", 1))
		var mp := int(item.get("capacity", item.get("maxPlayers", 4)))
		var rmode := str(item.get("mode", "direct"))
		var btn := Button.new()
		var tag := "TV" if rmode == "shared_screen" else "Direct"
		btn.text = "Join %s · %d/%d · %s · %s" % [rid, count, mp, tag, rname]
		btn.custom_minimum_size.y = 44
		btn.clip_text = true
		_style_btn(btn, false)
		btn.pressed.connect(func():
			lobby_action.emit("join", {
				"id": rid,
				"controllerOnly": _controller_check.button_pressed,
			})
		)
		_rooms_list.add_child(btn)


func apply_safe_area(insets: Dictionary) -> void:
	for side in ["top", "right", "bottom", "left"]:
		var raw = insets.get(side, 0.0)
		_safe_area[side] = maxf(0.0, float(raw)) if (raw is int or raw is float) else 0.0
	apply_responsive_layout(size)


func apply_responsive_layout(vp: Vector2) -> void:
	var v := vp
	if v.x <= 1.0 or v.y <= 1.0:
		var root_vp := get_viewport()
		v = root_vp.get_visible_rect().size if root_vp != null else Vector2(960, 540)
	if _sheet != null:
		var w := clampf(v.x - 24.0, 260.0, 560.0)
		var h := clampf(v.y - 24.0, 240.0, 620.0)
		_sheet.size = Vector2(w, h)
		_sheet.position = Vector2(floorf((v.x - w) * 0.5), floorf((v.y - h) * 0.5))
	if _host_banner != null:
		var bw := clampf(212.0 if not banner_collapsed else 188.0, 172.0, v.x - 24.0)
		_host_banner.size = Vector2(bw, 0.0)
		_host_banner.reset_size()
		_host_banner.position = Vector2(v.x - _host_banner.size.x - float(_safe_area["right"]) - 12.0, float(_safe_area["top"]) + 64.0)


func _panel_style(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 10
	s.content_margin_bottom = 10
	return s


func _style_btn(btn: Button, primary: bool) -> void:
	var n := _panel_style(EMBER if primary else SURFACE, GOLD if primary else GOLD_DIM, 2 if primary else 1, 8)
	btn.add_theme_stylebox_override("normal", n)
	var h := n.duplicate()
	h.border_color = GOLD
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.add_theme_color_override("font_color", TEXT_MAIN)
