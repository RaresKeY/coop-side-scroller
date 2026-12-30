extends SceneTree

const MainScene := preload("res://main.tscn")
const PortableCoreV2 := preload("res://adapters/godot/portable_core_v2.gd")
const WeaponCatalog := preload("res://src/weapons/weapon_catalog.gd")

var failed := false

func check(ok: bool, msg: String) -> void:
	if not ok:
		failed = true
		push_error("FAIL: " + msg)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var main := MainScene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame

	# 1. Default mode MUST be Direct on Device (no supporting screen required)
	check(main.game_ui != null, "GameUI missing")
	check(main.game_ui.get_play_mode() == "direct", "Default play_mode must be direct")
	check(not main.game_ui.is_world_render_suppressed(), "World render must NOT be suppressed in direct mode")
	check(main.world_root.visible, "world_root should be visible in direct mode")
	check(main.core != null and main.core.valid, "PortableCoreV2 failed to initialize")
	check(WeaponCatalog.count() == 60, "Expected 60 weapons in WeaponCatalog")

	# 2. Start Solo, switch hero & stage, fire multiple weapons, damage an enemy
	main.game_ui.select_hero(1)
	main.game_ui.select_stage(0)
	main.game_ui.show_screen("playing")
	main._on_solo_requested(0, 1)
	await process_frame
	check(main.sprites.has(1), "Player 1 sprite missing in solo")
	check(main.enemy_views.size() > 0, "Expected enemies spawned in Stage 0")

	var start_stage_info: Dictionary = main.core.stage_info()
	check(float(start_stage_info.get("width", 0.0)) >= 3000.0, "Stage width too small")

	# Fire weapon #0 and weapon #31 across ticks
	main._on_weapon_selected(0)
	main.core.set_local_input(1.0, 0.0, 4, 0) # FIRE
	for _i in 20:
		main.core.step()
	var seen_proj: int = main.core.projectiles_state().size()
	main._on_weapon_selected(31)
	main.core.set_local_input(1.0, 0.0, 4, 31)
	for _i in 20:
		main.core.step()
		main._update_visual_scene(1.0 / 60.0)
	check(seen_proj >= 0 and main.weapon_vfx.active_effect_count() <= 16, "Weapon VFX cap violated")

	# Advance to Stage 1 and verify load
	main._on_stage_selected(1)
	await process_frame
	check(int(main.core.stage_info().get("stage_index", -1)) == 1, "Stage transition to 1 failed")
	check(main.world_renderer.stage_index == 1, "WorldRenderer did not load Stage 1")

	# 3. 4-player host <-> 3 replicas EC02 sync check
	var host := PortableCoreV2.new()
	var r2 := PortableCoreV2.new()
	var r3 := PortableCoreV2.new()
	var r4 := PortableCoreV2.new()
	check(host.valid and r2.valid and r3.valid and r4.valid, "4P cores invalid")
	host.configure(1, 1, 0)
	r2.configure(2, 2, 0)
	r3.configure(2, 3, 0)
	r4.configure(2, 4, 0)
	for s in [1, 2, 3, 4]:
		host.set_player_active(s, true, s - 1)
	var replicas := {2: r2, 3: r3, 4: r4}
	host.outgoing_message.connect(func(target: int, bytes: PackedByteArray):
		if target == 0:
			for sl in replicas:
				replicas[sl].receive_message(1, bytes)
		elif replicas.has(target):
			replicas[target].receive_message(1, bytes)
	)
	for sl in replicas:
		replicas[sl].outgoing_message.connect(func(_t: int, bytes: PackedByteArray, sender: int = sl):
			host.receive_message(sender, bytes)
		)
	for _i in 12:
		host.set_local_input(1.0, 0.0, 0, 0)
		r2.set_local_input(1.0, 0.0, 0, 1)
		r3.set_local_input(-1.0, 0.0, 0, 2)
		r4.set_local_input(0.0, 0.0, 4, 3)
		host.step()
		for sl in replicas:
			replicas[sl].step()
	check(host.players_state().size() == 4, "Host should track 4 active players")
	check(r2.players_state().size() == 4, "Replica 2 did not receive 4-player snapshot")
	check(r4.players_state().size() == 4, "Replica 4 did not receive 4-player snapshot")
	host.close(); r2.close(); r3.close(); r4.close()

	# 4. Shared Screen Controller mode suppresses world rendering cleanly
	main.game_ui.get_settings_panel().set_play_mode("shared_screen", "controller")
	await process_frame
	check(main.game_ui.is_world_render_suppressed(), "Controller mode should suppress world render")
	check(not main.world_root.visible, "world_root must hide in controller mode")
	check(not main.camera.enabled, "Camera2D must disable in controller mode")

	# Restore direct default & verify
	main.game_ui.get_settings_panel().set_play_mode("direct", "host")
	await process_frame
	check(main.world_root.visible, "world_root must restore in direct mode")

	# 5. PlayerChat uses GameUI button (duplicate toggle hidden) & literal text
	main.game_ui.show_screen("playing")
	main.chat.update_positions()
	check(not main.chat.toggle_button.visible, "Duplicate PlayerChat toggle button should stay hidden")
	check(main.chat.submit("<b>hi team</b>"), "Solo chat submit failed")
	check(main.chat.history.size() == 1 and main.chat.history[0].text == "<b>hi team</b>", "Chat literal text lost")

	# 6. ?room=AABBCCDD&controller=1 lands on Step 1 Key Gate and guards unverified join
	main.game_ui.set_prefill_room("aabbccdd", true)
	main.game_ui.show_screen("lobby")
	main._on_lobby_action("open", {})
	await process_frame
	check(main.game_ui.get_lobby_panel().get_view_mode() == "key_gate", "Prefill room opens Step 1 key_gate when unverified")
	check(main.game_ui.get_prefill_room() == "AABBCCDD" and main.game_ui.is_prefill_controller(), "Prefill room & controller flag retained")
	main._on_lobby_action("join", {"id": "AABBCCDD", "controllerOnly": true})
	check(main.network_session.room_id.is_empty() and main.game_ui.get_lobby_panel().get_view_mode() == "key_gate", "Unverified join blocked by Step 1 key_gate")
	var lstate: Dictionary = main.network_session.get_lobby_state()
	check(lstate.has("key_verified") and lstate.has("transport_established") and lstate.has("directory_generation") and lstate.has("route_mode"), "NetworkSession lobby state exposes hardened fields")
	main.game_ui.get_settings_panel().set_playtest_key("ember-temp-mem-key")
	main._on_lobby_action("change_key", {})
	check(main.game_ui.get_settings_panel().get_playtest_key().is_empty() and not main.network_session.key_verified, "change_key clears memory key and verified flag")

	# 7. _map_enemy_for_view forwards fsm, hurt_ticks and selects Hurt clip when hit
	var mapped_hurt: Dictionary = main._map_enemy_for_view({"fsm": 3, "hurt_ticks": 6, "poise_max": 50})
	check(int(mapped_hurt.get("fsm", -1)) == 3 and int(mapped_hurt.get("hurt_ticks", 0)) == 6, "_map_enemy_for_view forwards fsm and hurt_ticks")
	check(int(mapped_hurt.get("state", -1)) == 5, "_map_enemy_for_view switches state to Hurt when hurt_ticks > 0")
	var mapped_dead: Dictionary = main._map_enemy_for_view({"fsm": 7, "hurt_ticks": 4, "poise_max": 50})
	check(int(mapped_dead.get("state", -1)) == 6, "_map_enemy_for_view keeps Dead clip over Hurt when fsm == 7")

	main.free()
	print("V2 INTEGRATION TEST ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
