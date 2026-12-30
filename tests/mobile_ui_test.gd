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
	for wid in [0, 29, 59]:
		var btn: Button = drawer.get_weapon_button(wid)
		check(btn != null, "ArsenalDrawer card exists for weapon #%02d" % wid)
		if btn != null:
			btn.pressed.emit()
	check(picked == [0, 29, 59], "ArsenalDrawer emits weapon_selected for 0, 29, 59 (got %s)" % str(picked))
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
	ui.queue_free()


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
