extends SceneTree

const QrCodeScript := preload("res://src/ui/qr_code.gd")
const TouchControlsScript := preload("res://src/touch_controls.gd")
const ArsenalDrawerScript := preload("res://src/ui/arsenal_drawer.gd")
const SettingsPanelScript := preload("res://src/ui/settings_panel.gd")
const LobbyPanelScript := preload("res://src/ui/lobby_panel.gd")
const HudOverlayScript := preload("res://src/ui/hud_overlay.gd")
const ControllerModeScript := preload("res://src/controller_mode.gd")
const GameUIScript := preload("res://src/ui/game_ui.gd")
const NetworkSessionScript := preload("res://src/network_session.gd")
const ChatScript := preload("res://src/player_chat.gd")

const TEST_SETTINGS_PATH := "user://test_mobile_ui_settings.json"


class ChatFixture extends Node2D:
	var mode := "host"
	var local_slot := 1
	var player_name := "Terra"
	var setup_menu := Control.new()
	var signal_panel := Control.new()
	var lobby = null
	var sprites := {}
	var local_signal := {}
	var peers := PackedInt32Array()
	var slot_map := {}

	func social_peers() -> PackedInt32Array:
		return peers

	func peer_slot(pid: int) -> int:
		return int(slot_map.get(pid, -1))


class ClockedChat extends "res://src/player_chat.gd":
	var clock := 1000

	func now_ms() -> int:
		return clock


var failed := false
var checks := 0


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		failed = true
		push_error("FAIL: " + msg)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# Clean any leftover test settings file before starting.
	if FileAccess.file_exists(TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS_PATH))

	await _test_qr_code()
	await _test_touch_controls()
	await _test_arsenal_drawer()
	await _test_settings_and_secret_hygiene()
	await _test_game_ui_modes_and_layouts()
	await _test_lobby_panel_3_step_flow()
	await _test_network_session_4p()
	await _test_player_chat_4p()

	if FileAccess.file_exists(TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS_PATH))

	print("MOBILE UI TESTS: %d checks, %s" % [checks, "FAIL" if failed else "PASS"])
	quit(1 if failed else 0)


func _check_finder_pattern(matrix: Array, ox: int, oy: int, label: String) -> void:
	for dy in 7:
		for dx in 7:
			var outer := dx == 0 or dx == 6 or dy == 0 or dy == 6
			var center := dx >= 2 and dx <= 4 and dy >= 2 and dy <= 4
			var expected := 1 if (outer or center) else 0
			var actual := int(matrix[oy + dy][ox + dx])
			if actual != expected:
				check(false, "%s finder mismatch at (%d,%d)" % [label, dx, dy])
				return
	check(true, label + " finder intact")


func _test_qr_code() -> void:
	var url := "https://rareskey.github.io/coop-side-scroller/?room=ABCD1234&controller=1"
	var res := QrCodeScript.encode_matrix(url, "L")
	check(bool(res.get("ok", false)), "QR encodes join URL at EC-L")
	var v := int(res.get("version", 0))
	var dim := int(res.get("dimension", 0))
	var mat: Array = res.get("modules", [])
	check(v == 4 and dim == 33, "71-byte URL fits Version 4 (33x33), got V%d (%dx%d)" % [v, dim, dim])
	check(mat.size() == dim, "QR matrix row count equals dimension")
	for r in mat:
		check(r.size() == dim, "QR matrix row width equals dimension")
	_check_finder_pattern(mat, 0, 0, "top-left")
	_check_finder_pattern(mat, dim - 7, 0, "top-right")
	_check_finder_pattern(mat, 0, dim - 7, "bottom-left")
	# Timing patterns
	var timing_ok := true
	for i in range(8, dim - 8):
		var exp := 1 if (i % 2 == 0) else 0
		if int(mat[6][i]) != exp or int(mat[i][6]) != exp:
			timing_ok = false
	check(timing_ok, "QR timing patterns valid")
	# Mandatory dark module
	check(int(mat[4 * v + 9][8]) == 1, "QR mandatory dark module set")

	# Also verify EC-M multi-block (V5-M handles 71 bytes across 2 RS blocks)
	var res_m := QrCodeScript.encode_matrix(url, "M")
	check(bool(res_m.get("ok", false)) and int(res_m.get("version", 0)) == 5, "QR encodes join URL at EC-M V5")

	# Verify QrCodeView control API
	var qr := QrCodeScript.new()
	root.add_child(qr)
	await process_frame
	check(qr.set_text(url, "L"), "QrCodeView.set_text returns true")
	check(qr.get_dimension() == 33 and qr.get_quiet_zone() == 4, "QrCodeView dimensions and quiet zone match")
	check(qr.get_matrix().size() == 33, "QrCodeView matrix exposed")
	qr.queue_free()


func _test_touch_controls() -> void:
	var tc := TouchControlsScript.new()
	tc.size = Vector2(844, 390)
	tc.set_mode("on")
	root.add_child(tc)
	await process_frame
	tc.size = Vector2(844, 390)
	tc._layout_controls()

	check(tc.is_controls_visible(), "TouchControls visible in 'on' mode")
	# Dead zone check (move stick < 16% radius -> zero output)
	var sc: Vector2 = tc.stick_center
	var sr: float = tc.stick_radius
	check(tc.simulate_touch(0, true, sc + Vector2(sr * 0.10, 0.0)), "Stick claims touch 0")
	var dz_state := tc.get_input_state()
	check(absf(float(dz_state["axis"])) < 0.001, "16% radial dead zone suppresses tiny jitter")

	# Off-control drag preservation while finger 1 simultaneously presses Jump + finger 2 Melee
	tc.simulate_drag(0, sc + Vector2(sr * 2.4, 0.0)) # far outside stick ring!
	var jump_c: Vector2 = tc.get_button_rect("jump").get_center()
	var melee_c: Vector2 = tc.get_button_rect("melee").get_center()
	check(tc.simulate_touch(1, true, jump_c), "Finger 1 claims Jump independently")
	check(tc.simulate_touch(2, true, melee_c), "Finger 2 claims Melee independently")
	var multi := tc.get_input_state()
	check(float(multi["axis"]) > 0.98, "Off-control drag keeps driving stick at full deflection")
	check(bool(multi["jump"]) and bool(multi["melee"]) and not bool(multi["fire"]), "Multi-touch buttons isolated per finger")
	check((int(multi["flags"]) & 3) == 3, "Flags encode Jump|Melee bits correctly")

	# Release only finger 1 -> stick & melee stay held!
	tc.simulate_touch(1, false, jump_c + Vector2(80, -80)) # released outside button!
	var partial := tc.get_input_state()
	check(not bool(partial["jump"]) and bool(partial["melee"]) and float(partial["axis"]) > 0.98, "Off-button release frees only owning finger")

	# Cancel finger 2 -> melee releases cleanly
	tc.simulate_touch(2, false, melee_c, true)
	check(not bool(tc.get_input_state()["melee"]), "Touch cancel releases melee")

	# Modal block releases held stick instantly
	tc.set_blocked(true)
	check(absf(float(tc.get_input_state()["axis"])) < 0.001, "Blocking controls releases active stick")
	check(not tc.simulate_touch(3, true, jump_c), "Blocked controls reject new presses")

	# Safe-area inset shifts stick inward
	tc.set_blocked(false)
	var old_x := tc.stick_center.x
	tc.apply_safe_area({"left": 44.0, "right": 34.0, "top": 12.0, "bottom": 21.0})
	check(tc.stick_center.x > old_x + 30.0, "Safe-area inset shifts stick clear of notch")
	# Icon-only button textures present for all 4 forged controls
	for bid in ["jump", "melee", "fire", "ping"]:
		check(tc.get_button_icon(bid) != null, "TouchControls caches icon texture for '%s'" % bid)
	tc.queue_free()


func _test_arsenal_drawer() -> void:
	var drawer := ArsenalDrawerScript.new()
	drawer.size = Vector2(960, 540)
	root.add_child(drawer)
	await process_frame
	check(drawer.get_weapon_count() == 60, "ArsenalDrawer exposes all 60 weapons")
	var picked: Array = []
	drawer.weapon_selected.connect(func(wid: int): picked.append(wid))
	drawer.open_drawer(0)
	check(drawer.visible, "ArsenalDrawer opens")
	check(drawer.get_grid_columns() == 3, "ArsenalDrawer uses 3 columns on desktop >= 720px")
	var close_btn: Button = drawer.get_close_button()
	check(close_btn != null and close_btn.text.is_empty() and close_btn.icon != null, "ArsenalDrawer close button is icon-only with texture")
	for wid in [0, 29, 59]:
		var btn: Button = drawer.get_weapon_button(wid)
		check(btn != null, "ArsenalDrawer card exists for weapon #%02d" % wid)
		if btn != null:
			var emb := btn.get_meta("emblem_icon", null) as TextureRect
			check(emb != null and emb.texture != null, "Weapon card #%02d displays emblem icon texture" % wid)
			btn.pressed.emit()
	check(picked == [0, 29, 59], "ArsenalDrawer emits weapon_selected for 0, 29, 59 (got %s)" % str(picked))
	# Equipped star badge moves to last selected card (#59)
	var b0: Button = drawer.get_card_button(0)
	var b59: Button = drawer.get_card_button(59)
	check(b0 != null and not (b0.get_meta("star_badge") as Control).visible, "Unequipped card #00 hides gold star badge")
	check(b59 != null and (b59.get_meta("star_badge") as Control).visible, "Equipped card #59 shows gold star badge")
	# Responsive 2-column layout on mobile portrait
	drawer.size = Vector2(390, 844)
	drawer._apply_layout()
	check(drawer.get_grid_columns() == 2, "ArsenalDrawer uses 2 columns on mobile portrait")
	var filter_id := str(drawer._categories[1]["id"]) if drawer._categories.size() > 1 else "homing"
	drawer.set_category_filter(filter_id)
	var filtered_count := drawer.get_visible_weapon_count()
	check(filtered_count > 0 and filtered_count < 60, "Category filter '%s' narrows visible cards (%d)" % [filter_id, filtered_count])
	drawer.set_category_filter("all")
	check(drawer.get_visible_weapon_count() == 60, "Resetting filter restores all 60 cards")
	drawer.queue_free()


func _test_settings_and_secret_hygiene() -> void:
	var sp := SettingsPanelScript.new()
	sp.settings_path = TEST_SETTINGS_PATH
	root.add_child(sp)
	await process_frame
	check(sp.play_mode == "direct", "Default play mode is 'direct'")
	# Icon-only Done & Paste buttons
	var done_btn: Button = sp.get_done_button()
	check(done_btn != null and done_btn.text.is_empty() and done_btn.icon != null, "Settings Done button is icon-only with check texture")
	var paste_btn: Button = sp.get_paste_name_button()
	check(paste_btn != null and paste_btn.text.is_empty() and paste_btn.icon != null, "Settings Paste button is icon-only with texture")
	# 2x2 icon toggle tiles + Touch cycling Auto -> On -> Off -> Auto
	check(sp.get_audio_button() != null and sp.get_audio_button().icon != null, "Audio tile has icon texture")
	check(sp.get_shake_button() != null and sp.get_shake_button().icon != null, "Shake tile has icon texture")
	check(sp.get_low_flash_button() != null and sp.get_low_flash_button().icon != null, "Low Flash tile has icon texture")
	check(sp.touch_mode == "auto", "Touch mode defaults to 'auto'")
	sp.get_touch_button().pressed.emit()
	check(sp.touch_mode == "on", "Touch tile tap 1 cycles auto -> on")
	sp.get_touch_button().pressed.emit()
	check(sp.touch_mode == "off", "Touch tile tap 2 cycles on -> off")
	sp.get_touch_button().pressed.emit()
	check(sp.touch_mode == "auto", "Touch tile tap 3 cycles off -> auto")
	sp.get_audio_button().pressed.emit()
	check(not sp.audio_enabled, "Audio tile toggles audio_enabled off")
	sp.get_shake_button().pressed.emit()
	check(not sp.screen_shake, "Shake tile toggles screen_shake off")
	sp.get_low_flash_button().pressed.emit()
	check(sp.low_flash, "Low Flash tile toggles low_flash on")
	# Segmented route pills
	var tls_btn: Button = sp.get_route_button(3)
	check(tls_btn != null, "Route pill for TLS (3) exists")
	if tls_btn != null:
		tls_btn.pressed.emit()
		check(sp.route_mode == 3, "Route pill updates route_mode to 3 (TLS)")
	# bind_browser_entries supports 1-arg and 2-arg (with paster)
	var bound_edits: Array = []
	sp.bind_browser_entries(func(edit, _ph, _ml, _sec, _cb): bound_edits.append(edit))
	check(bound_edits.size() == 1, "SettingsPanel binds only player name edit (key gate handles secret key)")
	sp.bind_browser_entries(
		func(_e, _ph, _ml, _sec, _cb): pass,
		func(edit: LineEdit, limit: int, on_commit: Callable):
			edit.text = "EmberPal".left(limit)
			edit.text_changed.emit(edit.text)
			if on_commit.is_valid():
				on_commit.call(edit.text)
	)
	sp.get_paste_name_button().pressed.emit()
	check(sp.player_name == "EmberPal", "1-tap Paste icon button calls (edit, limit, on_commit) paster contract")
	# Memory-only playtest key contract & zero persistence
	sp.set_playtest_key("ember-secret-test-key-99")
	check(sp.get_playtest_key() == "ember-secret-test-key-99", "Playtest key held in memory")
	sp.set_play_mode("shared_screen", "host")
	sp.save_settings(TEST_SETTINGS_PATH)
	var raw := FileAccess.get_file_as_string(TEST_SETTINGS_PATH)
	check(not raw.contains("ember-secret-test-key-99") and not raw.contains("playtest_key"), "Playtest key NEVER persisted to settings.json")

	var sp2 := SettingsPanelScript.new()
	sp2.settings_path = TEST_SETTINGS_PATH
	root.add_child(sp2)
	await process_frame
	check(sp2.play_mode == "shared_screen" and sp2.shared_role == "host", "Non-secret play mode persists across reload")
	check(sp2.get_playtest_key().is_empty(), "Playtest key resets empty on reload")
	sp.queue_free()
	sp2.queue_free()


func _test_game_ui_modes_and_layouts() -> void:
	if FileAccess.file_exists(TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS_PATH))
	var ui := GameUIScript.new()
	root.add_child(ui)
	# Ensure isolated clean default settings state
	ui.get_settings_panel().settings_path = TEST_SETTINGS_PATH
	ui.get_settings_panel().play_mode = "direct"
	ui.get_settings_panel().shared_role = "host"
	await process_frame

	check(ui.get_play_mode() == "direct", "GameUI default play mode is 'direct'")
	check(not ui.is_world_render_suppressed(), "Direct mode renders 2D world")

	# Responsive checks across required phone/desktop viewports
	for vp in [Vector2(390, 844), Vector2(844, 390), Vector2(960, 540), Vector2(1280, 720)]:
		ui.size = vp
		ui.get_touch_controls().size = vp
		ui.get_touch_controls().set_mode("on")
		ui.get_hud_overlay().size = vp
		ui.get_hud_overlay().apply_responsive_layout(vp)
		ui.get_controller_mode().size = vp
		ui.get_controller_mode().apply_responsive_layout(vp)
		ui.get_lobby_panel().size = vp
		ui.get_lobby_panel().apply_responsive_layout(vp)
		ui.show_screen("playing")
		await process_frame
		# Ensure weapon bar and touch stick/buttons stay within viewport bounds
		var hud_rects: Array = ui.get_hud_overlay().get_interactive_rects()
		for r in hud_rects:
			var rect: Rect2 = r
			check(rect.position.x >= -1.0 and rect.end.x <= vp.x + 1.0 and rect.position.y >= -1.0 and rect.end.y <= vp.y + 1.0,
				"HUD interactive rect %s fits viewport %s" % [str(rect), str(vp)])
		var stick_r: Rect2 = ui.get_touch_controls().get_stick_rect()
		check(stick_r.position.x >= -1.0 and stick_r.end.x <= vp.x + 1.0 and stick_r.position.y >= -1.0 and stick_r.end.y <= vp.y + 1.0,
			"Stick rect %s fits viewport %s" % [str(stick_r), str(vp)])
		for bid in ["jump", "melee", "fire", "ping"]:
			var br: Rect2 = ui.get_touch_controls().get_button_rect(bid)
			check(br.size.x >= 44.0 and br.size.y >= 44.0, "Button %s meets >=44x44 minimum at %s" % [bid, str(vp)])

	# Toggle to Shared Screen Host -> QR banner visible with valid matrix
	ui.get_settings_panel().set_play_mode("shared_screen", "host")
	ui.show_screen("playing")
	ui.update_lobby({
		"room_id": "ABCD1234",
		"seats": [
			{"slot": 1, "connected": true, "controller_only": false, "hero_class": 0},
			{"slot": 2, "connected": true, "controller_only": true, "hero_class": 1},
		],
	})
	await process_frame
	check(ui.get_lobby_panel().is_host_banner_visible(), "Shared Screen Host shows QR banner")
	var qr = ui.get_lobby_panel().get_qr_view()
	check(qr != null and qr.call("get_dimension") == 33, "Shared Screen Host QR encodes valid matrix")
	check(not ui.is_world_render_suppressed(), "Shared Screen Host renders world")

	# Toggle to Shared Screen Controller -> dedicated gamepad + world render suppressed
	ui.get_settings_panel().set_play_mode("shared_screen", "controller")
	await process_frame
	check(ui.is_world_render_suppressed(), "Phone Controller requests skipping 2D world rendering")
	check(ui.get_controller_mode().visible, "Phone Controller gamepad view visible")
	check(not ui.get_hud_overlay().visible, "Desktop HUD hidden in Phone Controller mode")
	# Verify icon-only HUD & Controller controls + portrait textures loaded
	var hud: Control = ui.get_hud_overlay()
	check(hud.call("get_portrait_texture", 0) != null, "HUD loads CraftPix/fallback hero portrait texture")
	check(hud.call("get_stage_icon_texture") != null, "HUD loads stage biome icon texture")
	check(hud.call("get_weapon_icon_texture") != null, "HUD loads weapon emblem icon texture")
	var hud_chat: Button = hud.call("get_chat_button")
	var hud_menu: Button = hud.call("get_menu_button")
	var hud_ars: Button = hud.call("get_arsenal_button")
	check(hud_chat != null and hud_chat.text.is_empty() and hud_chat.icon != null, "HUD Chat button is icon-only with texture")
	check(hud_menu != null and hud_menu.text.is_empty() and hud_menu.icon != null, "HUD Menu button is icon-only with texture")
	check(hud_ars != null and hud_ars.text.is_empty() and hud_ars.icon != null, "HUD Arsenal button is icon-only with texture")
	var ctrl: Control = ui.get_controller_mode()
	check(ctrl.call("get_portrait_texture") != null, "ControllerMode loads hero portrait texture")
	for getter in ["get_chat_button", "get_menu_button", "get_arsenal_button", "get_ping_button"]:
		var cb: Button = ctrl.call(getter)
		check(cb != null and cb.text.is_empty() and cb.icon != null, "ControllerMode %s is icon-only with texture" % getter)
	ui.queue_free()


func _test_lobby_panel_3_step_flow() -> void:
	var lp := LobbyPanelScript.new()
	lp.size = Vector2(960, 540)
	root.add_child(lp)
	await process_frame

	var actions: Array = []
	lp.lobby_action.connect(func(a: String, p: Dictionary): actions.append({"action": a, "payload": p}))

	# Step 1: opens on Playtest Key Gate when unverified
	lp.open_panel()
	check(lp.get_view_mode() == "key_gate", "LobbyPanel opens on Step 1 key_gate when unverified")
	check(lp._key_gate_box.visible and not lp._directory_box.visible and not lp._room_box.visible, "Only Step 1 visible initially")

	# Prefill room badge on Step 1
	lp.set_prefill_room("aabbccdd", true)
	lp._apply_view_mode()
	check(lp.get_prefill_room() == "AABBCCDD" and lp.is_prefill_controller(), "LobbyPanel stores uppercased prefill room & controller flag")
	check(lp._key_prefill_label.visible and lp._key_prefill_label.text.contains("AABBCCDD"), "Step 1 shows prefill room notice")

	# Invalid key error stays on Step 1
	lp.update_lobby({"key_verified": false, "room_id": "", "error": "Playtest key invalid or expired (HTTP 401 · access_denied)"})
	check(lp.get_view_mode() == "key_gate", "Invalid key keeps user on Step 1")
	check(lp._key_error_label.visible and lp._key_error_label.text.contains("401"), "Step 1 displays inline 401 error")

	# Submitting key emits verify_key
	lp.get_key_edit().text = "ember-verify-1234"
	lp._continue_btn.pressed.emit()
	check(actions.size() == 1 and str(actions[0]["action"]) == "verify_key", "Continue button emits verify_key")

	# Step 2: verified -> Open Rooms directory, key field cleared
	var rooms_data := [
		{"id": "A1B2C3D4", "name": "Ruins Run", "players": 1, "maxPlayers": 4, "mode": "direct"},
		{"id": "DEADBEEF", "name": "Couch Party", "players": 2, "maxPlayers": 4, "mode": "shared_screen"},
	]
	lp.update_lobby({"key_verified": true, "room_id": "", "rooms": rooms_data, "status": "Choose an open room or create yours."})
	check(lp.get_view_mode() == "directory", "Verified key transitions directly to Step 2 directory")
	check(lp.get_key_edit().text.is_empty(), "Verified key cleared from hidden LineEdit")
	check(not lp._key_gate_box.visible and lp._directory_box.visible and not lp._room_box.visible, "Only Step 2 visible after verify")
	check(lp.get_rooms_list().get_child_count() == 2, "Directory lists both open rooms")
	var first_btn: Button = lp.get_rooms_list().get_child(0) as Button
	check(first_btn != null and first_btn.text.contains("Join A1B2C3D4 · 1/4 · Direct · Ruins Run"), "Join button formats room summary cleanly")
	var second_btn: Button = lp.get_rooms_list().get_child(1) as Button
	check(second_btn != null and second_btn.text.contains("TV"), "Shared screen room tagged TV")

	# Unchanged list preserves existing button instance (focus safe)
	lp.update_lobby({"key_verified": true, "room_id": "", "rooms": rooms_data, "status": "Choose an open room or create yours."})
	check(lp.get_rooms_list().get_child(0) == first_btn, "Unchanged room list preserves existing button node")

	# Error refresh clears stale buttons
	lp.update_lobby({"key_verified": true, "room_id": "", "rooms": rooms_data, "error": "Room service unavailable (HTTP 503 · lobby_unavailable)"})
	check(lp.get_rooms_list().get_child_count() == 0, "Failed refresh clears stale room Join buttons")

	# Step 3: Active Room hides directory clutter & shows TLS retry when offered
	lp.update_lobby({
		"key_verified": true,
		"room_id": "A1B2C3D4",
		"seats": [{"slot": 1, "connected": true, "controller_only": false, "hero_class": 0}],
		"retry_supported": true,
		"setup_failed": true,
		"error": "Connection timed out.",
	})
	check(lp.get_view_mode() == "room", "Room ID transitions to Step 3 active room view")
	check(not lp._directory_box.visible and lp._room_box.visible, "Directory clutter hidden during Step 3")
	check(lp._retry_btn.visible and not lp._retry_btn.disabled, "TLS 443 retry button shown after setup failure")

	# Returning to directory and clicking Change Key returns to Step 1
	lp.update_lobby({"key_verified": true, "room_id": "", "rooms": [], "status": "No open rooms"})
	check(lp.get_view_mode() == "directory" and lp._change_key_btn.visible, "Change Key button visible in directory")
	lp._change_key_btn.pressed.emit()
	check(lp.get_view_mode() == "key_gate", "Change Key returns to Step 1 key_gate")
	check(str(actions[actions.size() - 1]["action"]) == "change_key", "Change Key emits change_key action")
	lp.queue_free()


func _test_network_session_4p() -> void:
	var ns := NetworkSessionScript.new()
	root.add_child(ns)
	await process_frame
	check(not NetworkSessionScript.validate_key("short"), "Rejects playtest key < 8 chars")
	check(NetworkSessionScript.validate_key("ember-2026-test"), "Accepts 8-128 char simple key")
	ns.configure_mode("shared_screen", 4, true, 0)
	var create_p := ns.build_request_payload("create", {"name": "Squad", "seat": "abc", "maxPlayers": 4, "mode": "shared_screen"})
	check(int(create_p["maxPlayers"]) == 4 and str(create_p["mode"]) == "shared_screen", "Create payload sends maxPlayers & mode")
	var join_p := ns.build_request_payload("join", {"id": "abcd1234", "seat": "def", "controllerOnly": true})
	check(str(join_p["id"]) == "ABCD1234" and bool(join_p["controllerOnly"]), "Join payload uppercases room ID & sets controllerOnly")

	ns.role = "host"
	ns.room_id = "ABCD1234"
	var connected_events: Array = []
	var disconnected_events: Array = []
	ns.peer_connected.connect(func(slot: int, ctrl: bool): connected_events.append([slot, ctrl]))
	ns.peer_disconnected.connect(func(slot: int): disconnected_events.append(slot))

	# 4-seat peers sync
	ns.apply_sync_response({
		"epoch": 0,
		"retrySupported": true,
		"peers": [
			{"slot": 2, "connected": true, "ready": true, "controllerOnly": true, "signal": ""},
			{"slot": 3, "connected": true, "ready": false, "controllerOnly": false, "signal": ""},
			{"slot": 4, "connected": true, "ready": true, "controllerOnly": true, "signal": ""},
		],
	})
	check(connected_events.size() == 3, "4P sync connects slots 2, 3, 4")
	check(connected_events[0] == [2, true] and connected_events[1] == [3, false], "controllerOnly tracked per seat")

	# Slot 3 disconnects, slots 2 and 4 remain
	ns.apply_sync_response({
		"epoch": 0,
		"retrySupported": true,
		"peers": [
			{"slot": 2, "connected": true, "ready": true, "controllerOnly": true, "signal": ""},
			{"slot": 4, "connected": true, "ready": true, "controllerOnly": true, "signal": ""},
		],
	})
	check(disconnected_events == [3], "Dropping slot 3 emits disconnect only for slot 3")

	# ICE transport policy & strict TLS 443 enforcement
	var mixed_servers := [
		{"urls": ["stun:stun.cloudflare.com:3478"]},
		{"urls": ["turn:turn.cloudflare.com:3478?transport=udp", "turns:turn.cloudflare.com:443?transport=tcp"], "username": "u", "credential": "c"},
	]
	var udp_only_servers := [
		{"urls": ["turn:turn.cloudflare.com:3478?transport=udp"], "username": "u", "credential": "c"},
	]
	var cfg_r0 := NetworkSessionScript.build_rtc_config(mixed_servers, 0, 0)
	check(str(cfg_r0.get("iceTransportPolicy", "")) == "all", "Route 0 uses iceTransportPolicy=all")
	var cfg_r2 := NetworkSessionScript.build_rtc_config(mixed_servers, 2, 0)
	check(str(cfg_r2.get("iceTransportPolicy", "")) == "all", "Route 2 uses iceTransportPolicy=all")
	var cfg_r1 := NetworkSessionScript.build_rtc_config(mixed_servers, 1, 0)
	check(str(cfg_r1.get("iceTransportPolicy", "")) == "relay", "Route 1 enforces iceTransportPolicy=relay")
	var cfg_r3 := NetworkSessionScript.build_rtc_config(mixed_servers, 3, 0)
	check(str(cfg_r3.get("iceTransportPolicy", "")) == "relay", "Route 3 enforces iceTransportPolicy=relay")
	check(cfg_r3.get("iceServers", []).size() == 1 and cfg_r3["iceServers"][0]["urls"] == ["turns:turn.cloudflare.com:443?transport=tcp"], "Route 3 retains only turns:443")
	var cfg_r3_fail := NetworkSessionScript.build_rtc_config(udp_only_servers, 3, 0)
	check(cfg_r3_fail.has("error"), "Route 3 fails explicitly when TLS 443 credentials missing")
	var cfg_e1_fail := NetworkSessionScript.build_rtc_config(udp_only_servers, 0, 1)
	check(cfg_e1_fail.has("error"), "Epoch 1 fails explicitly when TLS 443 credentials missing")

	# ICE gathering completion / 2.5s settle / relay requirement checks
	var entry_host_only := {
		"pending_sdp": "v=0\r\n",
		"ice": [["0", 0, "candidate:1 1 udp 2130706431 192.168.1.2 50000 typ host"]],
		"signal_finished": false,
		"first_usable_ms": 1000,
	}
	check(not NetworkSessionScript.should_finalize_gathering(entry_host_only, false, 1100, 0, 0), "Does NOT finalize on first non-relay candidate before settle")
	check(NetworkSessionScript.should_finalize_gathering(entry_host_only, false, 3600, 0, 0), "Finalizes route 0 after 2.5s settle window")
	check(NetworkSessionScript.should_finalize_gathering(entry_host_only, true, 1100, 0, 0), "Finalizes route 0 immediately when gathering complete")
	check(not NetworkSessionScript.should_finalize_gathering(entry_host_only, false, 9000, 1, 0), "Relay-only route waits for relay candidate even after settle")
	check(not NetworkSessionScript.should_finalize_gathering(entry_host_only, true, 9000, 3, 1), "TLS/relay-only does not finalize with zero relay candidates")

	var entry_with_relay := {
		"pending_sdp": "v=0\r\n",
		"ice": [
			["0", 0, "candidate:1 1 udp 2130706431 192.168.1.2 50000 typ host"],
			["0", 0, "candidate:2 1 udp 16777215 198.51.100.1 40000 typ relay raddr 192.168.1.2 rport 50000"],
		],
		"signal_finished": false,
		"first_usable_ms": 1000,
	}
	check(not NetworkSessionScript.should_finalize_gathering(entry_with_relay, false, 2000, 1, 0), "Relay route waits 2.5s settle after relay candidate arrives")
	check(NetworkSessionScript.should_finalize_gathering(entry_with_relay, false, 3600, 1, 0), "Relay route finalizes after 2.5s settle with relay candidate")
	check(NetworkSessionScript.should_finalize_gathering(entry_with_relay, true, 1200, 3, 1), "TLS route finalizes immediately on gathering complete with relay")

	# Key verification, directory_generation & sticky transport_established
	var bad_res: Dictionary = await ns.verify_and_open_lobby("short")
	check(not bool(bad_res.get("ok", false)) and not ns.key_verified, "Short key fails verification cleanly")
	ns.key_verified = true
	ns.set_playtest_key("ember-test-key-999")
	ns.key_verified = true
	var gen_before := ns.directory_generation
	ns.clear_verified_key()
	check(not ns.key_verified and ns.playtest_key.is_empty() and ns.directory_generation > gen_before, "clear_verified_key clears state and bumps directory_generation")

	# Verify directory_generation is retired when close() runs and transport_established resets
	ns.transport_established = true
	check(bool(ns.get_lobby_state().get("transport_established", false)), "Lobby state exposes transport_established")
	var gen2 := ns.directory_generation
	ns.close()
	check(not ns.transport_established and ns.directory_generation > gen2, "close() resets transport_established and retires directory_generation")
	ns.queue_free()


func _test_player_chat_4p() -> void:
	check(ChatScript.clean_text("  Nova  ", 24) == "Nova", "Chat trims names")
	check(ChatScript.clean_text("bad\nline", 24).is_empty(), "Chat rejects control characters")

	var host := ChatFixture.new()
	host.mode = "host"
	host.local_slot = 1
	host.player_name = "Terra"
	host.peers = PackedInt32Array([10, 20, 30])
	host.slot_map = {10: 2, 20: 3, 30: 4}
	root.add_child(host)
	host.add_child(host.setup_menu)
	host.setup_menu.hide()
	host.add_child(host.signal_panel)
	host.signal_panel.hide()
	for s in [1, 2, 3, 4]:
		var node := Node2D.new()
		node.position = Vector2(100 + s * 140, 420)
		host.add_child(node)
		host.sprites[s] = node

	var hc := ClockedChat.new()
	host.add_child(hc)
	var layer := CanvasLayer.new()
	host.add_child(layer)
	hc.setup(host, layer)
	await process_frame

	hc.connected()
	check(hc.names.size() == 4, "PlayerChat stores 4-element names array")
	hc.receive(10, {"v": 1, "kind": "name", "session": hc.session, "name": "Rae"})
	hc.receive(20, {"v": 1, "kind": "name", "session": hc.session, "name": "Kai"})
	hc.receive(30, {"v": 1, "kind": "name", "session": hc.session, "name": "Mina"})
	check(hc.names == ["Terra", "Rae", "Kai", "Mina"], "4 players registered across slots 1..4")

	# Mobile collapse toggle + unread badge increment on incoming remote message
	hc.set_collapsed(true)
	check(hc.toggle_button.visible or not hc.panel.visible, "Collapsed mobile chat hides panel")
	hc.receive(30, {"v": 1, "kind": "submit", "session": hc.session, "id": 1, "text": "<b>[b]hi![/b]</b>"})
	check(hc.unread_count == 1, "Unread badge increments while collapsed")
	check(hc.history.size() == 1 and int(hc.history[0]["slot"]) == 4 and str(hc.history[0]["name"]) == "Mina", "Slot 4 message preserves identity")
	check(hc.log_view.get_parsed_text().contains("<b>[b]hi![/b]</b>"), "Chat text rendered literally without markup")
	check(hc.bubbles.has(4), "Speech bubble spawned for slot 4")

	# Spoof from unknown peer rejected
	hc.receive(999, {"v": 1, "kind": "submit", "session": hc.session, "id": 9, "text": "spoof"})
	check(hc.history.size() == 1, "Unknown peer rejected")

	# Peer 3 leaves -> only slot 3 cleared
	hc.peer_left(20)
	check(hc.names[2].is_empty() and hc.names[1] == "Rae" and hc.names[3] == "Mina", "Leaving slot 3 preserves slots 2 and 4")
	host.queue_free()
