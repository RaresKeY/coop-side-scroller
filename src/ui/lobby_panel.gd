class_name LobbyPanel
extends Control

## Forged obsidian & gold 3-step Private Rooms flow (1:1 to ui_ref_rooms):
##   Step 1 ("key_gate"):  ACCESS card with shield/key icon, masked key input + Paste, GO + Back
##   Step 2 ("directory"): ROOMS header + 3 icon buttons, user name + Paste, open rooms list,
##                         compact Create bar (2P/3P/4P, Phone/TV, Gamepad, +), Room ID + Paste + Join
##   Step 3 ("room"):      Room ID pill + live status dot, 2x2 P1-P4 hero portrait seat grid,
##                         QR frame + Copy-link icon, PLAY + Leave door icon + TLS retry when offered
## Plus collapsible Shared Screen Host QR banner during active gameplay.

signal lobby_action(action: String, payload: Dictionary)
signal closed()

const QrCodeScript := preload("res://src/ui/qr_code.gd")
const UiIconsScript := preload("res://src/ui/ui_icons.gd")
const UiThemeScript := preload("res://src/ui/ui_theme.gd")

const DEFAULT_JOIN_BASE := "https://rareskey.github.io/coop-side-scroller/"
const CORAL := Color("f08a6c")
const STATUS_ONLINE := Color("54d168")
const SLOT_COLORS: Array[Color] = [Color("e8b954"), Color("68c4d8"), Color("e07b5a"), Color("8cd47e")]
const HERO_NAMES: Array[String] = ["Knight", "Mage", "Rogue", "Saber"]

var play_mode := "direct" # "direct" | "shared_screen"
var shared_role := "host" # "host" | "controller"
var banner_collapsed := false
var _selected_max_players := 4
var _last_state: Dictionary = {}
var _view_mode := "key_gate" # "key_gate" | "directory" | "room"
var _key_verified := false
var _verifying := false
var _prefill_room := ""
var _prefill_controller := false
var _listed_sig := ""
var _browser_binder: Callable = Callable()
var _browser_paster: Callable = Callable()

# Overlay & sheet
var _backdrop: ColorRect
var _sheet: PanelContainer
var _title_icon: TextureRect
var _title_label: Label
var _room_id_pill: PanelContainer
var _room_id_pill_lbl: Label
var _status_dot: ColorRect
var _change_key_btn: Button
var _refresh_btn: Button
var _close_btn: Button

# Step 1: Playtest Key Gate (ACCESS)
var _key_gate_box: VBoxContainer
var _key_edit: LineEdit
var _key_paste_btn: Button
var _key_prefill_label: Label
var _key_error_label: Label
var _continue_btn: Button
var _key_back_btn: Button

# Step 2: Open Rooms Directory (ROOMS)
var _directory_box: VBoxContainer
var _status_label: Label
var _player_name_edit: LineEdit
var _name_paste_btn: Button
var _rooms_list: VBoxContainer
var _room_name_edit: LineEdit
var _room_name_paste_btn: Button
var _cap_buttons: Array = []
var _mode_direct_btn: Button
var _mode_shared_btn: Button
var _controller_check: Button
var _create_btn: Button
var _direct_join_edit: LineEdit
var _direct_join_paste_btn: Button
var _direct_join_btn: Button

# Step 3: Active Room / Connecting View
var _room_box: VBoxContainer
var _room_status_label: Label
var _sheet_qr_view: Control
var _sheet_room_label: Label
var _sheet_url_label: Label
var _sheet_seats_grid: GridContainer
var _room_footer: HBoxContainer
var _retry_btn: Button
var _play_now_btn: Button
var _leave_btn: Button

# Collapsible corner banner for Shared Screen Host during active gameplay
var _host_banner: PanelContainer
var _banner_body: VBoxContainer
var _banner_toggle_btn: Button
var _banner_room_lbl: Label
var _banner_url_lbl: Label
var _banner_qr: Control
var _banner_seats_row: HBoxContainer
var _safe_area := {"top": 0.0, "right": 0.0, "bottom": 0.0, "left": 0.0}


class ForgedCorners extends Control:
	## Draws hammered brass corner brackets & rivets on the outer PanelContainer border.
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		var ml := 0.0
		var mr := 0.0
		var mt := 0.0
		var mb := 0.0
		var p: Control = get_parent() as Control
		if p != null and p.has_theme_stylebox_override("panel"):
			var sb: StyleBox = p.get_theme_stylebox("panel")
			if sb != null:
				ml = sb.content_margin_left
				mr = sb.content_margin_right
				mt = sb.content_margin_top
				mb = sb.content_margin_bottom
		var x0: float = -ml + 2.0
		var y0: float = -mt + 2.0
		var x1: float = size.x + mr - 2.0
		var y1: float = size.y + mb - 2.0
		var w: float = x1 - x0
		var h: float = y1 - y0
		if w < 28.0 or h < 28.0:
			return
		var b_len: float = 12.0
		var b_t: float = 3.0
		var col := Color("c99846")
		var hi := Color("f7d98e")
		var dk := Color(0.18, 0.12, 0.06, 0.9)
		var corners: Array[Array] = [
			[Vector2(x0, y0), Vector2(1, 0), Vector2(0, 1)],
			[Vector2(x1, y0), Vector2(-1, 0), Vector2(0, 1)],
			[Vector2(x0, y1), Vector2(1, 0), Vector2(0, -1)],
			[Vector2(x1, y1), Vector2(-1, 0), Vector2(0, -1)],
		]
		for c in corners:
			var o: Vector2 = c[0]
			var dx: Vector2 = c[1]
			var dy: Vector2 = c[2]
			draw_rect(Rect2(minf(o.x, o.x + dx.x * b_len), minf(o.y, o.y + dy.y * b_t), b_len, b_t), col)
			draw_rect(Rect2(minf(o.x, o.x + dx.x * b_t), minf(o.y, o.y + dy.y * b_len), b_t, b_len), col)
			var rp: Vector2 = o + dx * 5.0 + dy * 5.0
			draw_circle(rp, 2.0, dk)
			draw_circle(rp - Vector2(0.4, 0.4), 1.3, hi)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_lobby_sheet()
	_build_host_banner()
	_apply_view_mode()
	resized.connect(func(): apply_responsive_layout(size))
	apply_responsive_layout(size)
	_sheet.hide()
	_backdrop.hide()
	_host_banner.hide()


func _build_lobby_sheet() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.02, 0.015, 0.012, 0.62)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_backdrop)

	_sheet = PanelContainer.new()
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	var sheet_style: StyleBoxFlat = UiThemeScript.panel_box(UiThemeScript.OBSIDIAN, UiThemeScript.GOLD, 2, 12, 16)
	sheet_style.content_margin_left = 18
	sheet_style.content_margin_right = 18
	sheet_style.content_margin_top = 16
	sheet_style.content_margin_bottom = 16
	sheet_style.shadow_size = 12
	sheet_style.shadow_color = Color(0, 0, 0, 0.72)
	_sheet.add_theme_stylebox_override("panel", sheet_style)
	add_child(_sheet)

	var rivets := ForgedCorners.new()
	rivets.z_index = 2
	_sheet.add_child(rivets)

	var frame := VBoxContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_theme_constant_override("separation", 10)
	_sheet.add_child(frame)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	frame.add_child(header)

	_title_icon = TextureRect.new()
	_title_icon.texture = UiIconsScript.get_icon("shield", 28, UiThemeScript.GOLD_BRIGHT)
	_title_icon.custom_minimum_size = Vector2(28, 28)
	_title_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_title_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_title_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_title_icon)

	_title_label = Label.new()
	_title_label.text = "ACCESS"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.add_theme_color_override("font_color", UiThemeScript.GOLD_BRIGHT)
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_title_label)

	# Step 3 compact Room ID pill + live status dot
	_room_id_pill = PanelContainer.new()
	var pill_st: StyleBoxFlat = UiThemeScript.panel_box(UiThemeScript.IRON_WELL, UiThemeScript.GOLD, 2, 8, 6)
	pill_st.content_margin_left = 10
	pill_st.content_margin_right = 10
	pill_st.content_margin_top = 4
	pill_st.content_margin_bottom = 4
	pill_st.shadow_size = 0
	_room_id_pill.add_theme_stylebox_override("panel", pill_st)
	_room_id_pill.hide()
	header.add_child(_room_id_pill)

	_room_id_pill_lbl = Label.new()
	_room_id_pill_lbl.text = "----"
	_room_id_pill_lbl.add_theme_font_size_override("font_size", 16)
	_room_id_pill_lbl.add_theme_color_override("font_color", UiThemeScript.GOLD_BRIGHT)
	_room_id_pill.add_child(_room_id_pill_lbl)

	_status_dot = ColorRect.new()
	_status_dot.custom_minimum_size = Vector2(10, 10)
	_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_dot.color = UiThemeScript.GOLD
	_status_dot.hide()
	header.add_child(_status_dot)

	# Step 2 header icon-only buttons (44x44)
	_change_key_btn = UiThemeScript.make_icon_btn("key_swap", "Change key", false, 44, 22)
	_change_key_btn.pressed.connect(func():
		_key_verified = false
		_listed_sig = ""
		_clear_rooms()
		if _key_edit != null:
			_key_edit.text = ""
		set_key_error("")
		_view_mode = "key_gate"
		_apply_view_mode()
		lobby_action.emit("change_key", {})
	)
	header.add_child(_change_key_btn)

	_refresh_btn = UiThemeScript.make_icon_btn("refresh", "Refresh rooms", false, 44, 22)
	_refresh_btn.pressed.connect(func(): lobby_action.emit("refresh", {}))
	header.add_child(_refresh_btn)

	_close_btn = UiThemeScript.make_icon_btn("close", "Close", false, 44, 22)
	_close_btn.pressed.connect(close_panel)
	header.add_child(_close_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)

	_build_key_gate(body)
	_build_directory(body)
	_build_room_view(body)

	# Footer actions (Step 3 only)
	_room_footer = HBoxContainer.new()
	_room_footer.add_theme_constant_override("separation", 8)
	frame.add_child(_room_footer)

	_retry_btn = Button.new()
	_retry_btn.text = "TLS 443"
	_retry_btn.tooltip_text = "Retry with Compatibility (TLS 443)"
	_retry_btn.custom_minimum_size.y = 44
	_retry_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiThemeScript.style_btn(_retry_btn, true)
	UiThemeScript.set_btn_icon(_retry_btn, "route", 18, Color.WHITE)
	_retry_btn.hide()
	_retry_btn.pressed.connect(func():
		_retry_btn.disabled = true
		lobby_action.emit("retry_tls", {})
	)
	_room_footer.add_child(_retry_btn)

	_play_now_btn = Button.new()
	_play_now_btn.text = "PLAY"
	_play_now_btn.custom_minimum_size.y = 44
	_play_now_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_now_btn.add_theme_font_size_override("font_size", 15)
	UiThemeScript.style_btn(_play_now_btn, true)
	UiThemeScript.set_btn_icon(_play_now_btn, "play", 18, Color.WHITE)
	_play_now_btn.pressed.connect(func(): lobby_action.emit("play_now", {}))
	_room_footer.add_child(_play_now_btn)

	_leave_btn = UiThemeScript.make_icon_btn("leave", "Leave room", false, 48, 22)
	UiThemeScript.style_btn(_leave_btn, false)
	var leave_st: StyleBoxFlat = UiThemeScript.panel_box(Color(0.32, 0.11, 0.09, 0.96), CORAL, 2, 8, 8)
	leave_st.shadow_size = 3
	leave_st.shadow_offset = Vector2(0, 2)
	_leave_btn.add_theme_stylebox_override("normal", leave_st)
	_leave_btn.pressed.connect(func(): lobby_action.emit("leave", {}))
	_room_footer.add_child(_leave_btn)


func _build_key_gate(parent: VBoxContainer) -> void:
	_key_gate_box = VBoxContainer.new()
	_key_gate_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_key_gate_box.add_theme_constant_override("separation", 10)
	parent.add_child(_key_gate_box)

	_key_prefill_label = Label.new()
	_key_prefill_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_key_prefill_label.add_theme_font_size_override("font_size", 12)
	_key_prefill_label.add_theme_color_override("font_color", UiThemeScript.GOLD)
	_key_prefill_label.hide()
	_key_gate_box.add_child(_key_prefill_label)

	var key_row := HBoxContainer.new()
	key_row.add_theme_constant_override("separation", 6)
	_key_gate_box.add_child(key_row)

	_key_edit = LineEdit.new()
	_key_edit.secret = true
	_key_edit.max_length = 128
	_key_edit.placeholder_text = "Playtest key…"
	_key_edit.custom_minimum_size.y = 44
	_key_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiThemeScript.style_input(_key_edit)
	_key_edit.text_submitted.connect(func(_val: String): _submit_key())
	key_row.add_child(_key_edit)

	_key_paste_btn = UiThemeScript.make_icon_btn("paste", "Paste key", false, 44, 20)
	_key_paste_btn.pressed.connect(func(): _paste_into(_key_edit, 128, Callable()))
	key_row.add_child(_key_paste_btn)

	_key_error_label = Label.new()
	_key_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_key_error_label.add_theme_font_size_override("font_size", 12)
	_key_error_label.add_theme_color_override("font_color", CORAL)
	_key_error_label.hide()
	_key_gate_box.add_child(_key_error_label)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	_key_gate_box.add_child(btn_row)

	_continue_btn = Button.new()
	_continue_btn.text = "GO"
	_continue_btn.tooltip_text = "Verify key and enter rooms"
	_continue_btn.custom_minimum_size.y = 44
	_continue_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_continue_btn.add_theme_font_size_override("font_size", 15)
	UiThemeScript.style_btn(_continue_btn, true)
	UiThemeScript.set_btn_icon(_continue_btn, "key", 18, Color.WHITE)
	_continue_btn.pressed.connect(_submit_key)
	btn_row.add_child(_continue_btn)

	_key_back_btn = UiThemeScript.make_icon_btn("back", "Back", false, 48, 22)
	_key_back_btn.pressed.connect(close_panel)
	btn_row.add_child(_key_back_btn)


func _build_directory(parent: VBoxContainer) -> void:
	_directory_box = VBoxContainer.new()
	_directory_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_directory_box.add_theme_constant_override("separation", 8)
	parent.add_child(_directory_box)

	# Player Name row: user icon + input + paste icon
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 6)
	_directory_box.add_child(name_row)

	var user_ico := TextureRect.new()
	user_ico.texture = UiIconsScript.get_icon("user", 20, UiThemeScript.GOLD)
	user_ico.custom_minimum_size = Vector2(22, 22)
	user_ico.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	user_ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	user_ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	name_row.add_child(user_ico)

	_player_name_edit = LineEdit.new()
	_player_name_edit.text = "Adventurer"
	_player_name_edit.placeholder_text = "Name…"
	_player_name_edit.max_length = 24
	_player_name_edit.custom_minimum_size.y = 44
	_player_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiThemeScript.style_input(_player_name_edit)
	_player_name_edit.text_changed.connect(func(val: String):
		lobby_action.emit("player_name", {"name": val})
	)
	name_row.add_child(_player_name_edit)

	_name_paste_btn = UiThemeScript.make_icon_btn("paste", "Paste name", false, 44, 20)
	_name_paste_btn.pressed.connect(func(): _paste_into(_player_name_edit, 24, Callable()))
	name_row.add_child(_name_paste_btn)

	_status_label = Label.new()
	_status_label.text = "Loading rooms…"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 11)
	_status_label.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
	_directory_box.add_child(_status_label)

	# Open Rooms list
	_rooms_list = VBoxContainer.new()
	_rooms_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rooms_list.add_theme_constant_override("separation", 6)
	_directory_box.add_child(_rooms_list)
	_rebuild_rooms([])

	# Subtle divider
	var div_create := ColorRect.new()
	div_create.color = UiThemeScript.GOLD_DIM
	div_create.custom_minimum_size.y = 1
	_directory_box.add_child(div_create)

	# Compact Room Name row
	var rname_row := HBoxContainer.new()
	rname_row.add_theme_constant_override("separation", 6)
	_directory_box.add_child(rname_row)

	_room_name_edit = LineEdit.new()
	_room_name_edit.text = "Ember Party"
	_room_name_edit.max_length = 32
	_room_name_edit.placeholder_text = "Room name…"
	_room_name_edit.custom_minimum_size.y = 40
	_room_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiThemeScript.style_input(_room_name_edit)
	rname_row.add_child(_room_name_edit)

	_room_name_paste_btn = UiThemeScript.make_icon_btn("paste", "Paste room name", false, 40, 18)
	_room_name_paste_btn.pressed.connect(func(): _paste_into(_room_name_edit, 32, Callable()))
	rname_row.add_child(_room_name_paste_btn)

	# Compact Create bar: 2P / 3P / 4P | Phone / TV | Gamepad | ember +
	var create_bar := HBoxContainer.new()
	create_bar.add_theme_constant_override("separation", 6)
	_directory_box.add_child(create_bar)

	var cap_row := HBoxContainer.new()
	cap_row.add_theme_constant_override("separation", 2)
	create_bar.add_child(cap_row)
	for mp in [2, 3, 4]:
		var cap_btn := Button.new()
		cap_btn.text = "%dP" % mp
		cap_btn.tooltip_text = "%d players" % mp
		cap_btn.custom_minimum_size = Vector2(44, 44)
		var cap_val: int = mp
		cap_btn.pressed.connect(func():
			_selected_max_players = cap_val
			_refresh_cap_buttons()
		)
		cap_row.add_child(cap_btn)
		_cap_buttons.append(cap_btn)
	_refresh_cap_buttons()

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	create_bar.add_child(spacer)

	_mode_direct_btn = UiThemeScript.make_icon_btn("phone", "Direct mode", false, 44, 20)
	_mode_direct_btn.pressed.connect(func():
		play_mode = "direct"
		_refresh_mode_buttons()
	)
	create_bar.add_child(_mode_direct_btn)

	_mode_shared_btn = UiThemeScript.make_icon_btn("tv", "Shared screen mode", false, 44, 20)
	_mode_shared_btn.pressed.connect(func():
		play_mode = "shared_screen"
		_refresh_mode_buttons()
	)
	create_bar.add_child(_mode_shared_btn)
	_refresh_mode_buttons()

	_controller_check = UiThemeScript.make_icon_btn("gamepad", "Join as phone controller", false, 44, 22)
	_controller_check.toggle_mode = true
	_controller_check.toggled.connect(func(on: bool):
		UiThemeScript.style_btn(_controller_check, false, on)
	)
	create_bar.add_child(_controller_check)

	_create_btn = UiThemeScript.make_icon_btn("plus", "Create room", true, 44, 22)
	_create_btn.pressed.connect(func():
		lobby_action.emit("create", {
			"name": _room_name_edit.text.strip_edges(),
			"playerName": _player_name_edit.text.strip_edges(),
			"maxPlayers": _selected_max_players,
			"mode": play_mode,
		})
	)
	create_bar.add_child(_create_btn)

	# Compact Room ID row: ID... + Paste + Join arrow
	var direct_row := HBoxContainer.new()
	direct_row.add_theme_constant_override("separation", 6)
	_directory_box.add_child(direct_row)

	_direct_join_edit = LineEdit.new()
	_direct_join_edit.placeholder_text = "ID…"
	_direct_join_edit.max_length = 8
	_direct_join_edit.custom_minimum_size.y = 44
	_direct_join_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiThemeScript.style_input(_direct_join_edit)
	_direct_join_edit.text_submitted.connect(func(_v: String): _submit_direct_join())
	direct_row.add_child(_direct_join_edit)

	_direct_join_paste_btn = UiThemeScript.make_icon_btn("paste", "Paste room ID", false, 44, 20)
	_direct_join_paste_btn.pressed.connect(func(): _paste_into(_direct_join_edit, 8, Callable()))
	direct_row.add_child(_direct_join_paste_btn)

	_direct_join_btn = UiThemeScript.make_icon_btn("play", "Join room ID", true, 44, 20)
	_direct_join_btn.pressed.connect(_submit_direct_join)
	direct_row.add_child(_direct_join_btn)


func _build_room_view(parent: VBoxContainer) -> void:
	_room_box = VBoxContainer.new()
	_room_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_box.add_theme_constant_override("separation", 10)
	parent.add_child(_room_box)

	_room_status_label = Label.new()
	_room_status_label.text = "Connecting…"
	_room_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_room_status_label.add_theme_font_size_override("font_size", 12)
	_room_status_label.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
	_room_box.add_child(_room_status_label)

	# 2x2 P1-P4 hero portrait seat grid
	_sheet_seats_grid = GridContainer.new()
	_sheet_seats_grid.columns = 2
	_sheet_seats_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sheet_seats_grid.add_theme_constant_override("h_separation", 8)
	_sheet_seats_grid.add_theme_constant_override("v_separation", 8)
	_room_box.add_child(_sheet_seats_grid)

	# Crisp QR frame + Copy-link icon button
	var qr_row := HBoxContainer.new()
	qr_row.alignment = BoxContainer.ALIGNMENT_CENTER
	qr_row.add_theme_constant_override("separation", 12)
	_room_box.add_child(qr_row)

	var qr_frame := PanelContainer.new()
	var qf_st: StyleBoxFlat = UiThemeScript.panel_box(Color.WHITE, UiThemeScript.GOLD, 2, 8, 6)
	qf_st.shadow_size = 4
	qr_frame.add_theme_stylebox_override("panel", qf_st)
	qr_row.add_child(qr_frame)

	_sheet_qr_view = QrCodeScript.new()
	_sheet_qr_view.custom_minimum_size = Vector2(128, 128)
	qr_frame.add_child(_sheet_qr_view)

	var qr_side := VBoxContainer.new()
	qr_side.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	qr_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	qr_side.add_theme_constant_override("separation", 6)
	qr_row.add_child(qr_side)

	var copy_btn: Button = UiThemeScript.make_icon_btn("copy", "Copy join link", false, 44, 22)
	copy_btn.pressed.connect(func():
		var rid: String = str(_last_state.get("room_id", ""))
		lobby_action.emit("copy_join_url", {"url": build_join_url(rid)})
	)
	qr_side.add_child(copy_btn)

	_sheet_room_label = Label.new()
	_sheet_room_label.add_theme_font_size_override("font_size", 13)
	_sheet_room_label.add_theme_color_override("font_color", UiThemeScript.GOLD)
	qr_side.add_child(_sheet_room_label)

	_sheet_url_label = Label.new()
	_sheet_url_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_sheet_url_label.add_theme_font_size_override("font_size", 10)
	_sheet_url_label.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
	qr_side.add_child(_sheet_url_label)


func _build_host_banner() -> void:
	_host_banner = PanelContainer.new()
	_host_banner.mouse_filter = Control.MOUSE_FILTER_STOP
	_host_banner.add_theme_stylebox_override("panel", UiThemeScript.panel_box(Color(0.055, 0.045, 0.040, 0.90), UiThemeScript.GOLD_DIM, 2, 10, 8))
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
	_banner_room_lbl.add_theme_color_override("font_color", UiThemeScript.GOLD_BRIGHT)
	top.add_child(_banner_room_lbl)

	_banner_toggle_btn = UiThemeScript.make_icon_btn("chevron_right", "Hide QR", false, 36, 18)
	_banner_toggle_btn.pressed.connect(func():
		set_banner_collapsed(not banner_collapsed)
		lobby_action.emit("toggle_banner", {"collapsed": banner_collapsed})
	)
	top.add_child(_banner_toggle_btn)

	_banner_body = VBoxContainer.new()
	_banner_body.add_theme_constant_override("separation", 6)
	col.add_child(_banner_body)

	var bqr_frame := PanelContainer.new()
	var bqr_st: StyleBoxFlat = UiThemeScript.panel_box(Color.WHITE, UiThemeScript.GOLD, 1, 6, 4)
	bqr_st.shadow_size = 0
	bqr_frame.add_theme_stylebox_override("panel", bqr_st)
	bqr_frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_body.add_child(bqr_frame)

	_banner_qr = QrCodeScript.new()
	_banner_qr.custom_minimum_size = Vector2(116, 116)
	bqr_frame.add_child(_banner_qr)

	_banner_url_lbl = Label.new()
	_banner_url_lbl.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_banner_url_lbl.add_theme_font_size_override("font_size", 9)
	_banner_url_lbl.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
	_banner_body.add_child(_banner_url_lbl)

	_banner_seats_row = HBoxContainer.new()
	_banner_seats_row.add_theme_constant_override("separation", 4)
	_banner_body.add_child(_banner_seats_row)


func _refresh_cap_buttons() -> void:
	for i in _cap_buttons.size():
		var btn: Button = _cap_buttons[i] as Button
		var mp: int = i + 2
		UiThemeScript.style_btn(btn, false, mp == _selected_max_players)


func _refresh_mode_buttons() -> void:
	if _mode_direct_btn != null:
		UiThemeScript.style_btn(_mode_direct_btn, false, play_mode != "shared_screen")
	if _mode_shared_btn != null:
		UiThemeScript.style_btn(_mode_shared_btn, false, play_mode == "shared_screen")


func _submit_key() -> void:
	if _verifying:
		return
	var key: String = _key_edit.text.strip_edges()
	set_key_error("")
	lobby_action.emit("verify_key", {"key": key})


func _submit_direct_join() -> void:
	var rid: String = _direct_join_edit.text.strip_edges().to_upper()
	if rid.length() == 8:
		lobby_action.emit("join", {
			"id": rid,
			"playerName": _player_name_edit.text.strip_edges(),
			"controllerOnly": _controller_check.button_pressed,
		})


func _paste_into(edit: LineEdit, limit: int, on_commit: Callable) -> void:
	if edit == null:
		return
	if _browser_paster.is_valid():
		_browser_paster.call(edit, limit, on_commit)
		return
	var txt: String = DisplayServer.clipboard_get().strip_edges()
	if txt.is_empty():
		edit.grab_focus()
		return
	edit.text = txt.left(limit)
	edit.text_changed.emit(edit.text)
	if on_commit.is_valid():
		on_commit.call(edit.text)


func _apply_view_mode() -> void:
	if _key_gate_box == null:
		return
	_key_gate_box.visible = (_view_mode == "key_gate")
	_directory_box.visible = (_view_mode == "directory")
	_room_box.visible = (_view_mode == "room")
	_room_footer.visible = (_view_mode == "room")
	_change_key_btn.visible = (_view_mode == "directory")
	_refresh_btn.visible = (_view_mode == "directory")
	_close_btn.visible = (_view_mode != "key_gate")
	_title_icon.visible = (_view_mode == "key_gate")
	_title_label.visible = (_view_mode != "room")
	_room_id_pill.visible = (_view_mode == "room")
	_status_dot.visible = (_view_mode == "room")
	match _view_mode:
		"key_gate":
			_title_icon.texture = UiIconsScript.get_icon("shield", 28, UiThemeScript.GOLD_BRIGHT)
			_title_label.text = "ACCESS"
			_update_prefill_label()
		"directory":
			_title_label.text = "ROOMS"
		"room":
			var rid: String = str(_last_state.get("room_id", ""))
			_room_id_pill_lbl.text = rid if not rid.is_empty() else "----"
	apply_responsive_layout(size)


func _update_prefill_label() -> void:
	if _key_prefill_label == null:
		return
	if _prefill_room.is_empty():
		_key_prefill_label.hide()
	else:
		var suffix: String = " · Controller" if _prefill_controller else ""
		_key_prefill_label.text = "Room %s%s" % [_prefill_room, suffix]
		_key_prefill_label.show()


func bind_browser_entries(binder: Callable, paster: Callable = Callable()) -> void:
	_browser_binder = binder
	_browser_paster = paster
	if not binder.is_valid():
		return
	if _key_edit != null:
		binder.call(_key_edit, "Playtest key", 128, true, func(_v: String): _submit_key())
	if _player_name_edit != null:
		binder.call(_player_name_edit, "Player name", 24, false, Callable())
	if _room_name_edit != null:
		binder.call(_room_name_edit, "Room name", 32, false, Callable())
	if _direct_join_edit != null:
		binder.call(_direct_join_edit, "Room ID", 8, false, func(_v: String): _submit_direct_join())


static func build_join_url(room_id: String, base_url: String = "") -> String:
	var base: String = base_url if not base_url.is_empty() else DEFAULT_JOIN_BASE
	if OS.has_feature("web") and base_url.is_empty():
		var origin_url = JavaScriptBridge.eval("globalThis.location.origin + globalThis.location.pathname")
		if origin_url is String and origin_url.begins_with("http"):
			base = origin_url
	var rid: String = room_id.strip_edges().to_upper()
	if rid.is_empty():
		return base
	var sep: String = "&" if base.contains("?") else "?"
	return "%s%sroom=%s&controller=1" % [base, sep, rid]


func set_mode(new_mode: String, new_role: String) -> void:
	play_mode = "shared_screen" if new_mode == "shared_screen" else "direct"
	shared_role = "controller" if new_role == "controller" else "host"
	_refresh_mode_buttons()
	if _controller_check != null:
		_controller_check.button_pressed = (play_mode == "shared_screen" and shared_role == "controller")
		UiThemeScript.style_btn(_controller_check, false, _controller_check.button_pressed)


func set_player_name(val: String) -> void:
	if _player_name_edit != null and _player_name_edit.text != val:
		_player_name_edit.text = val.left(24)


func set_key_verified(verified: bool) -> void:
	_key_verified = verified
	if verified and _key_edit != null:
		_key_edit.text = ""
	if not str(_last_state.get("room_id", "")).is_empty():
		_view_mode = "room"
	else:
		_view_mode = "directory" if verified else "key_gate"
	_apply_view_mode()


func set_key_error(msg: String) -> void:
	if _key_error_label == null:
		return
	_key_error_label.text = msg
	_key_error_label.visible = not msg.is_empty()


func set_verifying(is_verifying: bool) -> void:
	_verifying = is_verifying
	if _continue_btn != null:
		_continue_btn.disabled = is_verifying
		_continue_btn.text = "…" if is_verifying else "GO"


func open_panel() -> void:
	apply_responsive_layout(size)
	if not str(_last_state.get("room_id", "")).is_empty():
		_view_mode = "room"
	elif _key_verified:
		_view_mode = "directory"
	else:
		_view_mode = "key_gate"
	_apply_view_mode()
	_backdrop.show()
	_sheet.show()
	if _view_mode == "key_gate" and _key_edit != null and not OS.has_feature("web"):
		_key_edit.grab_focus()


func close_panel() -> void:
	if _sheet.visible:
		_sheet.hide()
		_backdrop.hide()
		closed.emit()


func set_prefill_room(room_id: String, as_controller: bool = false) -> void:
	_prefill_room = room_id.strip_edges().to_upper().left(8)
	_prefill_controller = as_controller if not _prefill_room.is_empty() else false
	if _direct_join_edit != null:
		_direct_join_edit.text = _prefill_room
	if _controller_check != null and not _prefill_room.is_empty():
		_controller_check.button_pressed = _prefill_controller
		UiThemeScript.style_btn(_controller_check, false, _controller_check.button_pressed)
	_update_prefill_label()


func get_prefill_room() -> String:
	return _prefill_room


func is_prefill_controller() -> bool:
	return _prefill_controller


func get_view_mode() -> String:
	return _view_mode


func get_key_edit() -> LineEdit:
	return _key_edit


func get_player_name_edit() -> LineEdit:
	return _player_name_edit


func get_room_name_edit() -> LineEdit:
	return _room_name_edit


func get_direct_join_edit() -> LineEdit:
	return _direct_join_edit


func get_rooms_list() -> VBoxContainer:
	return _rooms_list


func show_host_banner(should_show: bool) -> void:
	if _host_banner != null:
		_host_banner.visible = should_show
		apply_responsive_layout(size)


func set_banner_collapsed(collapsed: bool) -> void:
	banner_collapsed = collapsed
	if _banner_body != null:
		_banner_body.visible = not collapsed
	if _banner_toggle_btn != null:
		_banner_toggle_btn.tooltip_text = "Show QR" if collapsed else "Hide QR"
		_banner_toggle_btn.icon = UiIconsScript.get_icon("chevron_left" if collapsed else "chevron_right", 18, UiThemeScript.GOLD)
	apply_responsive_layout(size)


func get_qr_view() -> Control:
	if _host_banner != null and _host_banner.visible:
		return _banner_qr
	return _sheet_qr_view


func is_host_banner_visible() -> bool:
	return _host_banner != null and _host_banner.visible


func update_lobby(state: Dictionary) -> void:
	_last_state = state.duplicate(true)
	var room_id: String = str(state.get("room_id", ""))
	var in_room: bool = not room_id.is_empty()
	if state.has("key_verified"):
		var new_verified: bool = bool(state["key_verified"])
		if new_verified and not _key_verified and _key_edit != null:
			_key_edit.text = ""
		_key_verified = new_verified

	if in_room:
		_view_mode = "room"
	elif state.has("key_verified"):
		_view_mode = "directory" if _key_verified else "key_gate"
	_apply_view_mode()

	var status_text: String = str(state.get("status", ""))
	var err_text: String = str(state.get("error", ""))

	if _view_mode == "key_gate":
		if not err_text.is_empty():
			set_key_error(err_text)
	elif _view_mode == "directory":
		if not err_text.is_empty():
			_status_label.text = err_text
			_status_label.add_theme_color_override("font_color", CORAL)
			_listed_sig = ""
			_clear_rooms()
		elif not status_text.is_empty():
			_status_label.text = status_text
			_status_label.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
		var rooms: Array = state.get("rooms", [])
		var sig: String = JSON.stringify(rooms)
		if err_text.is_empty() and sig != _listed_sig:
			_listed_sig = sig
			_rebuild_rooms(rooms)
	else:
		if not err_text.is_empty():
			_room_status_label.text = err_text
			_room_status_label.add_theme_color_override("font_color", CORAL)
			_status_dot.color = UiThemeScript.CRIMSON
		elif not status_text.is_empty():
			_room_status_label.text = status_text
			_room_status_label.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
			var is_connected: bool = bool(state.get("transport_established", false)) or status_text.to_lower().contains("connected")
			_status_dot.color = STATUS_ONLINE if is_connected else UiThemeScript.GOLD
		var can_retry: bool = bool(state.get("retry_supported", false)) and bool(state.get("setup_failed", false))
		_retry_btn.visible = can_retry
		if can_retry:
			_retry_btn.disabled = false

	if in_room:
		var seats: Array = state.get("seats", [])
		var join_url: String = build_join_url(room_id)
		_room_id_pill_lbl.text = room_id
		_sheet_room_label.text = "Room %s" % room_id
		_sheet_url_label.text = join_url
		_sheet_qr_view.call("set_text", join_url, "L")
		_banner_room_lbl.text = "Room %s" % room_id
		_banner_url_lbl.text = join_url
		_banner_qr.call("set_text", join_url, "L")
		_rebuild_seat_grid(_sheet_seats_grid, seats)
		_rebuild_banner_seats(_banner_seats_row, seats)


func _clear_rooms() -> void:
	for child in _rooms_list.get_children():
		_rooms_list.remove_child(child)
		child.queue_free()


func _rebuild_seat_grid(grid: GridContainer, seats: Array) -> void:
	for child in grid.get_children():
		grid.remove_child(child)
		child.queue_free()
	for idx in 4:
		var slot: int = idx + 1
		var info: Dictionary = seats[idx] if (idx < seats.size() and seats[idx] is Dictionary) else {}
		var connected: bool = bool(info.get("connected", false))
		var is_ctrl: bool = bool(info.get("controller_only", false))
		var hero_idx: int = clampi(int(info.get("hero_class", idx)), 0, 3)
		var sc: Color = SLOT_COLORS[idx]

		var cell := PanelContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.custom_minimum_size = Vector2(96, 84)
		var border_col: Color = sc if connected else Color(0.55, 0.45, 0.30, 0.28)
		var bg_col: Color = Color(sc.r, sc.g, sc.b, 0.16) if connected else UiThemeScript.IRON_WELL
		cell.add_theme_stylebox_override("panel", UiThemeScript.panel_box(bg_col, border_col, 2 if connected else 1, 8, 6))

		var overlay := Control.new()
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cell.add_child(overlay)

		var tag_lbl := Label.new()
		tag_lbl.text = "P%d" % slot
		tag_lbl.add_theme_font_size_override("font_size", 11)
		tag_lbl.add_theme_color_override("font_color", sc if connected else UiThemeScript.TEXT_MUTED)
		tag_lbl.position = Vector2(2, 0)
		overlay.add_child(tag_lbl)

		if connected:
			var port := TextureRect.new()
			port.texture = UiIconsScript.hero_portrait(hero_idx)
			port.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			port.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			port.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			port.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			port.offset_left = 10
			port.offset_right = -10
			port.offset_top = 8
			port.offset_bottom = -2
			overlay.add_child(port)

			if is_ctrl:
				var gp := TextureRect.new()
				gp.texture = UiIconsScript.get_icon("gamepad", 16, UiThemeScript.GOLD_BRIGHT)
				gp.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
				gp.offset_left = -18
				gp.offset_right = -2
				gp.offset_top = 2
				gp.offset_bottom = 18
				overlay.add_child(gp)
		else:
			var plus := TextureRect.new()
			plus.texture = UiIconsScript.get_icon("plus", 22, Color(0.72, 0.66, 0.57, 0.42))
			plus.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
			plus.offset_left = -11
			plus.offset_right = 11
			plus.offset_top = -11
			plus.offset_bottom = 11
			overlay.add_child(plus)

		grid.add_child(cell)


func _rebuild_banner_seats(container: HBoxContainer, seats: Array) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
	for idx in 4:
		var slot: int = idx + 1
		var info: Dictionary = seats[idx] if (idx < seats.size() and seats[idx] is Dictionary) else {}
		var connected: bool = bool(info.get("connected", false))
		var is_ctrl: bool = bool(info.get("controller_only", false))
		var hero_idx: int = clampi(int(info.get("hero_class", idx)), 0, 3)
		var pill := PanelContainer.new()
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sc: Color = SLOT_COLORS[idx]
		pill.add_theme_stylebox_override("panel", UiThemeScript.panel_box(
			Color(sc.r, sc.g, sc.b, 0.24) if connected else UiThemeScript.IRON_WELL,
			sc if connected else Color(0.45, 0.42, 0.36, 0.28),
			1, 6, 4
		))
		var lbl := Label.new()
		if connected:
			lbl.text = "P%d %s" % [slot, "PAD" if is_ctrl else HERO_NAMES[hero_idx].left(3).to_upper()]
		else:
			lbl.text = "P%d" % slot
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", UiThemeScript.TEXT_MAIN if connected else UiThemeScript.TEXT_MUTED)
		pill.add_child(lbl)
		container.add_child(pill)


func _rebuild_rooms(rooms: Array) -> void:
	_clear_rooms()
	if rooms.is_empty():
		var empty := Label.new()
		empty.text = "No open rooms."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_theme_font_size_override("font_size", 12)
		empty.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
		_rooms_list.add_child(empty)
		return
	for item in rooms:
		if not item is Dictionary:
			continue
		var rid: String = str(item.get("id", ""))
		var rname: String = str(item.get("name", "Room"))
		var count: int = int(item.get("players", 1))
		var mp: int = int(item.get("capacity", item.get("maxPlayers", 4)))
		var rmode: String = str(item.get("mode", "direct"))
		var btn := Button.new()
		var tag: String = "TV" if rmode == "shared_screen" else "Direct"
		# Preserve exact summary format required by mobile_ui_test.gd
		btn.text = "Join %s · %d/%d · %s · %s" % [rid, count, mp, tag, rname]
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size.y = 44
		btn.clip_text = true
		btn.tooltip_text = btn.text
		UiThemeScript.style_btn(btn, false)
		UiThemeScript.set_btn_icon(btn, "tv" if rmode == "shared_screen" else "users", 18, UiThemeScript.GOLD)
		btn.pressed.connect(func():
			lobby_action.emit("join", {
				"id": rid,
				"playerName": _player_name_edit.text.strip_edges(),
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
	var v: Vector2 = vp
	if v.x <= 1.0 or v.y <= 1.0:
		var root_vp: Viewport = get_viewport()
		v = root_vp.get_visible_rect().size if root_vp != null else Vector2(960, 540)
	if _sheet != null:
		var avail_w: float = maxf(260.0, v.x - 24.0)
		var avail_h: float = maxf(220.0, v.y - 24.0)
		var w: float = avail_w
		var h: float = avail_h
		match _view_mode:
			"key_gate":
				w = minf(avail_w, 384.0)
				h = minf(avail_h, 248.0 if _prefill_room.is_empty() else 280.0)
			"room":
				w = minf(avail_w, 360.0)
				h = minf(avail_h, 520.0)
			_:
				w = minf(avail_w, 500.0)
				h = minf(avail_h, 520.0)
		_sheet.size = Vector2(w, h)
		_sheet.position = Vector2(floorf((v.x - w) * 0.5), floorf((v.y - h) * 0.5))
	if _host_banner != null:
		var bw: float = clampf(196.0 if not banner_collapsed else 160.0, 148.0, v.x - 24.0)
		_host_banner.size = Vector2(bw, 0.0)
		_host_banner.reset_size()
		_host_banner.position = Vector2(v.x - _host_banner.size.x - float(_safe_area["right"]) - 12.0, float(_safe_area["top"]) + 64.0)
