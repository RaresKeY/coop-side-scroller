class_name NetworkSession
extends Node

## 4-player star WebRTC + Cloudflare /v1/lobby signaling client.
## Host owns peer 1 and manages up to 3 WebRTCPeerConnection peers (slots 2..4).
## Guests connect strictly to peer 1 with their assigned slot (2..4).
## Backward-compatible with legacy 2-player single-signal sync payloads.

signal lobby_state_changed(state: Dictionary)
signal peer_connected(slot: int, controller_only: bool)
signal peer_disconnected(slot: int)
signal gameplay_packet(sender_slot: int, bytes: PackedByteArray)
signal chat_packet(sender_slot: int, packet: Dictionary)
signal connection_status(text: String)

const RelayCredentials := preload("res://src/relay_credentials.gd")
const ConnectionCodes := preload("res://src/connection_codes.gd")

const LOBBY_ENDPOINT := "https://ember-coop-credentials.ember-bridge-playtests.workers.dev/v1/lobby"
const MAX_PLAYERS := 4
const MIN_KEY_LENGTH := 8
const MAX_KEY_LENGTH := 128
const POLL_LIST_MS := 5000
const POLL_SYNC_MS := 2000
const ICE_SETTLE_MS := 2500
const GATHER_TIMEOUT_MS := 30000
const CONNECT_TIMEOUT_MS := 60000
const DISCONNECT_GRACE_MS := 10000
const MAX_ICE_CANDIDATES := 64
const RETRY_SOURCES := ["rtc_terminal", "connect_timeout", "gather_timeout", "no_candidates", "disconnect_timeout", "multiplayer_connect_failed"]

const KNOWN_CODES := [
	"access_denied", "origin_denied", "rate_limited", "limiter_unavailable",
	"issuer_not_configured", "lobby_not_configured", "lobby_unavailable",
	"invalid_lobby_request", "relay_provider_failed", "room_expired",
	"room_full", "own_room", "signal_already_set", "session_mismatch",
	"seat_denied", "invitation_expired", "invalid_request", "invalid_seat",
	"invalid_room", "invalid_name", "invalid_signal", "invalid_ready",
	"rooms_full", "retry_unsupported",
]

var play_mode := "direct" # "direct" | "shared_screen"
var max_players := 4
var controller_only := false
var route_mode := 0 # 0=Direct+Relay, 1=Relay only, 2=Direct only, 3=TLS 443
var playtest_key := "" # memory only
var key_verified := false
var diagnostics

var active := false
var busy := false
var listing_busy := false
var generation := 0
var directory_generation := 0
var room_id := ""
var seat := ""
var role := "" # "" | "host" | "client"
var local_slot := 1
var epoch := 0
var retry_supported := false
var retry_requested := false
var setup_failed := false
var transport_established := false
var failures := 0
var next_poll_ms := 0
var last_status := ""
var last_error := ""
var _last_error_status := 0
var _last_error_code := ""
var rooms: Array = []

# Seat table (indices 0..3 -> slots 1..4)
var seats: Array = []

# Host star WebRTC peers: slot (2..4) -> Dictionary
var host_peers: Dictionary = {}
# Guest WebRTC peer (connects to peer 1)
var guest_rtc: WebRTCPeerConnection
var guest_session := ""
var guest_signal_out := ""
var guest_signal_finished := false
var guest_accepted := false
var guest_published := false
var guest_connected := false
var _guest_state: Dictionary = {}
var multiplayer_peer: WebRTCMultiplayerPeer
var _ice_servers: Array = []
var _ice_expires_at := 0.0
var _next_sync_slot := 2


func _init() -> void:
	_reset_seats()
	_reset_guest_state()


func _reset_seats() -> void:
	seats = []
	for i in MAX_PLAYERS:
		seats.append({
			"slot": i + 1,
			"connected": false,
			"ready": false,
			"controller_only": false,
			"hero_class": i,
		})


func _reset_guest_state() -> void:
	_guest_state = {
		"pending_sdp": "",
		"ice": [],
		"signal_finished": false,
		"gather_started_ms": 0,
		"first_usable_ms": 0,
		"remote_set_ms": 0,
		"disconnected_since_ms": 0,
		"ever_connected": false,
	}


static func validate_key(key: String) -> bool:
	var k := key.strip_edges()
	if k.length() < MIN_KEY_LENGTH or k.length() > MAX_KEY_LENGTH:
		return false
	for i in k.length():
		var code := k.unicode_at(i)
		if code < 33 or code > 126:
			return false
	return true


static func safe_code(code) -> String:
	if code is String and (code in KNOWN_CODES or code == "ok"):
		return code
	return "unknown_error"


static func service_error(status: int, code) -> String:
	var reason := safe_code(code)
	if reason == "retry_unsupported":
		return "Both players must reload the game before a compatibility retry (HTTP %d · %s)" % [status, reason]
	var message := "Playtest key invalid or expired" if status in [401, 403] else (
		"Too many requests; wait a minute" if status == 429 else (
			"Room full, closed or expired; refresh and try again" if status in [404, 409] else "Room service unavailable"
		)
	)
	return "%s (HTTP %d · %s)" % [message, status, reason]


static func requires_relay_only(p_route_mode: int, p_epoch: int) -> bool:
	return p_route_mode in [1, 3] or p_epoch == 1


static func requires_tls_only(p_route_mode: int, p_epoch: int) -> bool:
	return p_route_mode == 3 or p_epoch == 1


static func build_rtc_config(servers: Array, p_route_mode: int, p_epoch: int) -> Dictionary:
	var use_tls := requires_tls_only(p_route_mode, p_epoch)
	var use_relay := requires_relay_only(p_route_mode, p_epoch)
	var final_servers := RelayCredentials.tls_only(servers) if use_tls else servers
	if use_tls and final_servers.is_empty():
		return {"error": "Compatibility (TLS 443) relay credentials unavailable; no UDP fallback.", "code": "relay_provider_failed"}
	if use_relay and final_servers.is_empty():
		return {"error": "Relay credentials unavailable.", "code": "relay_provider_failed"}
	return {
		"iceServers": final_servers,
		"iceTransportPolicy": "relay" if use_relay else "all",
	}


static func has_relay_candidate(ice_list: Array) -> bool:
	for cand in ice_list:
		if cand is Array and cand.size() == 3:
			var s := str(cand[2])
			if s.contains(" typ relay ") or s.ends_with(" typ relay"):
				return true
	return false


static func should_finalize_gathering(entry: Dictionary, gathering_complete: bool, now_ms: int, p_route_mode: int, p_epoch: int) -> bool:
	if bool(entry.get("signal_finished", false)):
		return false
	var sdp := str(entry.get("pending_sdp", ""))
	if sdp.is_empty():
		return false
	var ice_list: Array = entry.get("ice", [])
	if ice_list.is_empty():
		return false
	var need_relay := requires_relay_only(p_route_mode, p_epoch)
	var usable := has_relay_candidate(ice_list) if need_relay else (ice_list.size() >= 1)
	if gathering_complete:
		return usable
	if not usable:
		return false
	var first_usable := int(entry.get("first_usable_ms", 0))
	if first_usable <= 0:
		return false
	return (now_ms - first_usable) >= ICE_SETTLE_MS


func set_playtest_key(key: String) -> void:
	# Strictly memory-only.
	var trimmed := key.strip_edges().left(MAX_KEY_LENGTH)
	if trimmed != playtest_key:
		key_verified = false
	playtest_key = trimmed


func clear_verified_key() -> void:
	key_verified = false
	playtest_key = ""
	rooms = []
	directory_generation += 1
	listing_busy = false
	_last_error_status = 0
	_last_error_code = ""
	if room_id.is_empty():
		active = false
	_emit_status("", "")


func configure_mode(new_mode: String, new_max_players: int = 4, new_controller_only: bool = false, new_route_mode: int = 0) -> void:
	play_mode = "shared_screen" if new_mode == "shared_screen" else "direct"
	max_players = clampi(new_max_players, 2, MAX_PLAYERS)
	controller_only = new_controller_only
	route_mode = clampi(new_route_mode, 0, 3)


func _record_diag(kind: String, values: Dictionary = {}) -> void:
	if diagnostics == null:
		return
	var diag_game = diagnostics.get("game")
	var diag_id := str(diagnostics.get("id"))
	if diag_game != null and not diag_id.is_empty() and diagnostics.has_method("record"):
		diagnostics.record(kind, values)
		return
	var evs = diagnostics.get("events")
	if evs is Array:
		var item := {"event": kind, "role": role, "ms": Time.get_ticks_msec()}
		item.merge(values)
		evs.append(item)
		if evs.size() > 64:
			evs.pop_front()


func build_request_payload(action: String, params: Dictionary = {}) -> Dictionary:
	var payload := {"version": 1, "action": action, "retryCapable": true}
	if diagnostics != null and not str(diagnostics.get("id")).is_empty():
		payload["diagnostic"] = str(diagnostics.get("id"))
	match action:
		"list":
			pass
		"create":
			payload["name"] = str(params.get("name", "Ember Party")).strip_edges().left(32)
			payload["seat"] = str(params.get("seat", seat))
			payload["maxPlayers"] = clampi(int(params.get("maxPlayers", max_players)), 2, MAX_PLAYERS)
			var m := str(params.get("mode", play_mode))
			payload["mode"] = "shared_screen" if m == "shared_screen" else "direct"
		"join":
			payload["id"] = str(params.get("id", room_id)).strip_edges().to_upper()
			payload["seat"] = str(params.get("seat", seat))
			payload["controllerOnly"] = bool(params.get("controllerOnly", controller_only))
		"sync":
			payload["id"] = room_id
			payload["seat"] = seat
			payload["epoch"] = epoch
			payload["retryTls"] = bool(params.get("retryTls", retry_requested))
			payload["ready"] = bool(params.get("ready", transport_established))
			if params.has("targetSlot"):
				var ts := int(params["targetSlot"])
				if ts >= 2 and ts <= MAX_PLAYERS:
					payload["targetSlot"] = ts
			var sig := str(params.get("signal", ""))
			if not sig.is_empty():
				payload["signal"] = sig
		"leave":
			payload["id"] = str(params.get("id", room_id))
			payload["seat"] = str(params.get("seat", seat))
	return payload


func apply_sync_response(resp: Dictionary) -> Dictionary:
	# Supports 4-seat `peers` array AND legacy 2-player single-peer top-level fields.
	retry_supported = resp.get("retrySupported", false) == true
	var server_epoch := int(resp.get("epoch", 0))
	var epoch_bumped := (server_epoch == 1 and epoch == 0)
	var updated_slots: Array = []
	var incoming_signals: Dictionary = {} # slot -> signal string

	if resp.has("peers") and resp["peers"] is Array:
		var seen_slots := {}
		for entry in resp["peers"]:
			if not entry is Dictionary:
				continue
			var slot := clampi(int(entry.get("slot", 0)), 1, MAX_PLAYERS)
			if slot <= 1:
				continue
			seen_slots[slot] = true
			var idx := slot - 1
			var was_conn := bool(seats[idx]["connected"])
			var now_conn := bool(entry.get("occupied", false)) or bool(entry.get("connected", false)) or bool(entry.get("ready", false))
			seats[idx]["connected"] = now_conn
			seats[idx]["ready"] = bool(entry.get("ready", false))
			seats[idx]["controller_only"] = bool(entry.get("controllerOnly", false))
			updated_slots.append(slot)
			var sig := str(entry.get("signal", ""))
			if not sig.is_empty():
				incoming_signals[slot] = sig
			if now_conn and not was_conn:
				peer_connected.emit(slot, bool(seats[idx]["controller_only"]))
			elif not now_conn and was_conn and role == "host":
				_teardown_host_peer(slot)
				peer_disconnected.emit(slot)
		# Clear unoccupied slots
		for s in range(2, MAX_PLAYERS + 1):
			if not seen_slots.has(s) and bool(seats[s - 1]["connected"]):
				seats[s - 1]["connected"] = false
				seats[s - 1]["ready"] = false
				seats[s - 1]["controller_only"] = false
				if role == "host":
					_teardown_host_peer(s)
				peer_disconnected.emit(s)
	else:
		# Legacy 2-player fallback
		var players_count := clampi(int(resp.get("players", 1)), 1, MAX_PLAYERS)
		var partner_slot := 2 if role == "host" else 1
		var was_p2 := bool(seats[1]["connected"])
		var now_p2 := players_count >= 2
		seats[0]["connected"] = true
		seats[1]["connected"] = now_p2
		seats[1]["ready"] = bool(resp.get("complete", false))
		var legacy_sig := str(resp.get("signal", ""))
		if not legacy_sig.is_empty():
			incoming_signals[partner_slot] = legacy_sig
		if now_p2 and not was_p2 and role == "host":
			peer_connected.emit(2, false)
		elif not now_p2 and was_p2 and role == "host":
			_teardown_host_peer(2)
			peer_disconnected.emit(2)

	return {
		"epoch_bumped": epoch_bumped,
		"server_epoch": server_epoch,
		"incoming_signals": incoming_signals,
		"complete": bool(resp.get("complete", false)),
		"updated_slots": updated_slots,
	}


func get_connected_slots() -> Array:
	var out: Array = []
	for s in seats:
		if bool(s["connected"]):
			out.append(int(s["slot"]))
	return out


func get_lobby_state() -> Dictionary:
	return {
		"room_id": room_id,
		"role": role,
		"local_slot": local_slot,
		"max_players": max_players,
		"mode": play_mode,
		"controller_only": controller_only,
		"epoch": epoch,
		"retry_supported": retry_supported,
		"setup_failed": setup_failed,
		"key_verified": key_verified,
		"active": active,
		"busy": busy,
		"listing_busy": listing_busy,
		"transport_established": transport_established,
		"directory_generation": directory_generation,
		"route_mode": route_mode,
		"connected_slots": get_connected_slots(),
		"seats": seats.duplicate(true),
		"rooms": rooms.duplicate(true),
		"status": last_status,
		"error": last_error,
		"last_error_status": _last_error_status,
		"last_error_code": _last_error_code,
	}


func _emit_status(text: String, error_text: String = "", status_code: int = 0, code: String = "") -> void:
	last_status = text
	last_error = error_text
	_last_error_status = status_code
	_last_error_code = code
	connection_status.emit(error_text if not error_text.is_empty() else text)
	lobby_state_changed.emit(get_lobby_state())


func verify_and_open_lobby(key: String) -> Dictionary:
	var trimmed := key.strip_edges()
	if not validate_key(trimmed):
		key_verified = false
		var msg := "Enter a valid playtest key (8–128 ASCII characters)."
		_emit_status("", msg, 0, "invalid_key")
		return {"ok": false, "status": 0, "code": "invalid_key", "error": msg}
	# Strictly memory-only; retire any stale directory read before verifying.
	playtest_key = trimmed
	directory_generation += 1
	listing_busy = false
	active = true
	next_poll_ms = 1 << 60
	var attempt := generation
	var dir_attempt := directory_generation
	listing_busy = true
	var resp := await _post_lobby(build_request_payload("list"), attempt)
	if attempt != generation or dir_attempt != directory_generation:
		return {"ok": false, "stale": true}
	listing_busy = false
	if resp.is_empty():
		return {"ok": false, "stale": true}
	if resp.has("error"):
		var status := int(resp.get("status", 0))
		var code := safe_code(resp.get("code", "unknown_error"))
		var err_msg := str(resp["error"])
		rooms = []
		if status in [401, 403]:
			key_verified = false
			next_poll_ms = 1 << 60
		elif status == 429:
			next_poll_ms = 1 << 60
		else:
			next_poll_ms = Time.get_ticks_msec() + POLL_LIST_MS
		_emit_status("", err_msg, status, code)
		return {"ok": false, "status": status, "code": code, "error": err_msg}
	key_verified = true
	var listed = resp.get("rooms", [])
	rooms = listed if listed is Array else []
	next_poll_ms = Time.get_ticks_msec() + POLL_LIST_MS
	_emit_status("Choose an open room or create yours." if not rooms.is_empty() else "No open rooms · create one to start.")
	return {"ok": true, "status": 200, "rooms": rooms.duplicate(true)}


func open_lobby() -> bool:
	if not validate_key(playtest_key) or not key_verified:
		_emit_status("", "Enter your playtest key to view and join rooms.")
		return false
	active = true
	last_error = ""
	_last_error_status = 0
	_last_error_code = ""
	_emit_status("Loading private rooms…")
	refresh_rooms()
	return true


func refresh_rooms() -> void:
	if not active or busy or listing_busy or not room_id.is_empty() or not key_verified:
		return
	listing_busy = true
	var dir_attempt := directory_generation
	var attempt := generation
	var resp := await _post_lobby(build_request_payload("list"), attempt)
	if attempt != generation or dir_attempt != directory_generation:
		return
	listing_busy = false
	if resp.is_empty():
		return
	next_poll_ms = Time.get_ticks_msec() + POLL_LIST_MS
	if resp.has("error"):
		var status := int(resp.get("status", 0))
		var code := safe_code(resp.get("code", "unknown_error"))
		rooms = []
		if status in [401, 403]:
			key_verified = false
			next_poll_ms = 1 << 60
		elif status == 429:
			next_poll_ms = 1 << 60
		var suffix := "" if status in [401, 403, 429] else " · refreshing…"
		_emit_status("", str(resp["error"]) + suffix, status, code)
		return
	var listed = resp.get("rooms", [])
	rooms = listed if listed is Array else []
	_emit_status("Choose an open room or create yours." if not rooms.is_empty() else "No open rooms · create one to start.")


func create_room(room_name: String, req_max_players: int = 4, mode_override: String = "") -> void:
	if busy or not room_id.is_empty():
		return
	if not validate_key(playtest_key) or not key_verified:
		_emit_status("", "Enter your playtest key first.")
		return
	# Retire any in-flight list refresh before starting membership.
	directory_generation += 1
	listing_busy = false
	active = true
	busy = true
	var attempt := generation
	play_mode = "shared_screen" if mode_override == "shared_screen" else (play_mode if mode_override.is_empty() else "direct")
	max_players = clampi(req_max_players, 2, MAX_PLAYERS)
	seat = Crypto.new().generate_random_bytes(16).hex_encode()
	_emit_status("Creating %d-player room…" % max_players)
	var resp := await _post_lobby(build_request_payload("create", {
		"name": room_name if not room_name.is_empty() else "Ember Party",
		"seat": seat,
		"maxPlayers": max_players,
		"mode": play_mode,
	}), attempt)
	if attempt != generation:
		return
	busy = false
	if resp.is_empty():
		return
	if resp.has("error"):
		var status := int(resp.get("status", 0))
		var code := safe_code(resp.get("code", "unknown_error"))
		if status in [401, 403]:
			key_verified = false
		_emit_status("", str(resp["error"]), status, code)
		return
	room_id = str(resp.get("id", "")).to_upper()
	role = "host"
	local_slot = 1
	epoch = int(resp.get("epoch", 0))
	retry_supported = resp.get("retrySupported", false) == true
	transport_established = false
	failures = 0
	setup_failed = false
	_reset_seats()
	seats[0]["connected"] = true
	seats[0]["ready"] = true
	_ensure_host_multiplayer_peer()
	_record_diag("room", {"room": room_id, "role": role, "slot": local_slot})
	next_poll_ms = 0
	_emit_status("Room %s ready · waiting for players…" % room_id)


func join_room(target_room_id: String, as_controller: bool = false) -> void:
	if busy or not room_id.is_empty():
		return
	if not validate_key(playtest_key) or not key_verified:
		_emit_status("", "Enter your playtest key first.")
		return
	var rid := target_room_id.strip_edges().to_upper()
	if rid.length() != 8 or not rid.is_valid_hex_number(false):
		_emit_status("", "Invalid room ID (expected 8 hex characters).")
		return
	# Retire any in-flight list refresh before starting membership.
	directory_generation += 1
	listing_busy = false
	active = true
	busy = true
	var attempt := generation
	controller_only = as_controller
	seat = Crypto.new().generate_random_bytes(16).hex_encode()
	_emit_status("Joining room %s…" % rid)
	var resp := await _post_lobby(build_request_payload("join", {
		"id": rid,
		"seat": seat,
		"controllerOnly": controller_only,
	}), attempt)
	if attempt != generation:
		return
	busy = false
	if resp.is_empty():
		return
	if resp.has("error"):
		var status := int(resp.get("status", 0))
		var code := safe_code(resp.get("code", "unknown_error"))
		if status in [401, 403]:
			key_verified = false
		if code == "room_expired":
			rooms = []
			next_poll_ms = 0
		_emit_status("", str(resp["error"]), status, code)
		return
	room_id = str(resp.get("id", rid)).to_upper()
	role = "client"
	local_slot = clampi(int(resp.get("slot", 2)), 2, MAX_PLAYERS)
	max_players = clampi(int(resp.get("maxPlayers", MAX_PLAYERS)), 2, MAX_PLAYERS)
	play_mode = str(resp.get("mode", play_mode))
	epoch = int(resp.get("epoch", 0))
	retry_supported = resp.get("retrySupported", false) == true
	transport_established = false
	failures = 0
	setup_failed = false
	_reset_seats()
	_reset_guest_state()
	seats[0]["connected"] = true
	seats[local_slot - 1]["connected"] = true
	seats[local_slot - 1]["controller_only"] = controller_only
	_record_diag("room", {"room": room_id, "role": role, "slot": local_slot})
	next_poll_ms = 0
	_emit_status("Joined room %s as P%d · connecting…" % [room_id, local_slot])


func request_tls_retry() -> void:
	if room_id.is_empty() or not retry_supported or epoch != 0 or route_mode == 3:
		return
	retry_requested = true
	setup_failed = false
	next_poll_ms = 0
	_emit_status("Requesting Compatibility (TLS 443) retry…")


func _sample_transport_established() -> void:
	if guest_connected:
		transport_established = true
		_guest_state["ever_connected"] = true
		return
	if guest_rtc != null and guest_rtc.get_connection_state() == WebRTCPeerConnection.STATE_CONNECTED:
		transport_established = true
		_guest_state["ever_connected"] = true
		return
	for slot in host_peers:
		var entry: Dictionary = host_peers[slot]
		if bool(entry.get("connected", false)):
			transport_established = true
			entry["ever_connected"] = true
			return
		var rtc: WebRTCPeerConnection = entry.get("rtc", null)
		if rtc != null and rtc.get_connection_state() == WebRTCPeerConnection.STATE_CONNECTED:
			transport_established = true
			entry["ever_connected"] = true
			return


func _process(_delta: float) -> void:
	_poll_webrtc()
	_sample_transport_established()
	_check_rtc_lifecycle(Time.get_ticks_msec())
	if not active or busy or listing_busy or Time.get_ticks_msec() < next_poll_ms:
		return
	if room_id.is_empty():
		refresh_rooms()
	else:
		_sync_step()


func _check_rtc_lifecycle(now_ms: int) -> void:
	if role == "host":
		for slot_key in host_peers.keys():
			var slot := int(slot_key)
			if not host_peers.has(slot):
				continue
			var entry: Dictionary = host_peers[slot]
			var rtc: WebRTCPeerConnection = entry.get("rtc", null)
			if rtc == null:
				continue
			var gstate := rtc.get_gathering_state()
			var complete := (gstate == WebRTCPeerConnection.GATHERING_STATE_COMPLETE)
			if not bool(entry.get("signal_finished", false)):
				if should_finalize_gathering(entry, complete, now_ms, route_mode, epoch):
					_finalize_host_offer(slot)
				elif int(entry.get("gather_started_ms", 0)) > 0 and (now_ms - int(entry["gather_started_ms"])) >= GATHER_TIMEOUT_MS:
					var src := "no_candidates" if (entry.get("ice", []) as Array).is_empty() else "gather_timeout"
					_handle_peer_failure(src, "Connection setup timed out gathering network candidates.", slot)
					continue
			var cstate := rtc.get_connection_state()
			if cstate == WebRTCPeerConnection.STATE_CONNECTED:
				entry["disconnected_since_ms"] = 0
				entry["ever_connected"] = true
			elif cstate == WebRTCPeerConnection.STATE_DISCONNECTED and bool(entry.get("ever_connected", false)):
				if int(entry.get("disconnected_since_ms", 0)) <= 0:
					entry["disconnected_since_ms"] = now_ms
				elif (now_ms - int(entry["disconnected_since_ms"])) >= DISCONNECT_GRACE_MS:
					_handle_peer_failure("disconnect_timeout", "Player P%d disconnected (grace timeout)." % slot, slot)
					continue
			elif cstate == WebRTCPeerConnection.STATE_FAILED or cstate == WebRTCPeerConnection.STATE_CLOSED:
				_handle_peer_failure("rtc_terminal", "Connection to player P%d failed." % slot, slot)
				continue
			elif int(entry.get("remote_set_ms", 0)) > 0 and not bool(entry.get("ever_connected", false)) and (now_ms - int(entry["remote_set_ms"])) >= CONNECT_TIMEOUT_MS:
				_handle_peer_failure("connect_timeout", "Connection to player P%d timed out." % slot, slot)
	elif role == "client" and guest_rtc != null:
		var gstate := guest_rtc.get_gathering_state()
		var complete := (gstate == WebRTCPeerConnection.GATHERING_STATE_COMPLETE)
		if not guest_signal_finished:
			if should_finalize_gathering(_guest_state, complete, now_ms, route_mode, epoch):
				_finalize_guest_answer()
			elif int(_guest_state.get("gather_started_ms", 0)) > 0 and (now_ms - int(_guest_state["gather_started_ms"])) >= GATHER_TIMEOUT_MS:
				var src := "no_candidates" if (_guest_state.get("ice", []) as Array).is_empty() else "gather_timeout"
				_handle_peer_failure(src, "Connection setup timed out gathering network candidates.", 1)
				return
		var cstate := guest_rtc.get_connection_state()
		if cstate == WebRTCPeerConnection.STATE_CONNECTED:
			_guest_state["disconnected_since_ms"] = 0
			_guest_state["ever_connected"] = true
		elif cstate == WebRTCPeerConnection.STATE_DISCONNECTED and bool(_guest_state.get("ever_connected", false)):
			if int(_guest_state.get("disconnected_since_ms", 0)) <= 0:
				_guest_state["disconnected_since_ms"] = now_ms
			elif (now_ms - int(_guest_state["disconnected_since_ms"])) >= DISCONNECT_GRACE_MS:
				_handle_peer_failure("disconnect_timeout", "Disconnected from host (grace timeout).", 1)
		elif cstate == WebRTCPeerConnection.STATE_FAILED or cstate == WebRTCPeerConnection.STATE_CLOSED:
			_handle_peer_failure("rtc_terminal", "Connection to host failed.", 1)
		elif int(_guest_state.get("remote_set_ms", 0)) > 0 and not bool(_guest_state.get("ever_connected", false)) and (now_ms - int(_guest_state["remote_set_ms"])) >= CONNECT_TIMEOUT_MS:
			_handle_peer_failure("connect_timeout", "Connection to host timed out.", 1)


func _handle_peer_failure(source: String, message: String, slot: int) -> void:
	_sample_transport_established()
	_record_diag("failure", {"source": source, "slot": slot, "established": transport_established})
	if role == "host" and slot >= 2 and transport_established and source in ["rtc_terminal", "disconnect_timeout"]:
		# Keep other established peers alive; only drop the failed slot.
		_teardown_host_peer(slot)
		seats[slot - 1]["connected"] = false
		seats[slot - 1]["ready"] = false
		peer_disconnected.emit(slot)
		_emit_status(message)
		return
	_teardown_all_rtc()
	setup_failed = true
	if not transport_established and retry_supported and epoch == 0 and route_mode != 3 and source in RETRY_SOURCES:
		_emit_status("", message + "\nRetry switches both players to Compatibility (TLS 443).", 0, source)
	else:
		_emit_status("", message, 0, source)


func _poll_webrtc() -> void:
	if multiplayer_peer == null:
		return
	multiplayer_peer.poll()
	while multiplayer_peer.get_available_packet_count() > 0:
		var sender := int(multiplayer_peer.get_packet_peer())
		var pkt: PackedByteArray = multiplayer_peer.get_packet()
		if pkt.size() < 2:
			continue
		var tag := int(pkt[0])
		var body := pkt.slice(1)
		if tag == 1:
			gameplay_packet.emit(sender, body)
		elif tag == 2:
			var parsed = JSON.parse_string(body.get_string_from_utf8())
			if parsed is Dictionary:
				chat_packet.emit(sender, parsed)


func _connect_multiplayer_signals() -> void:
	if multiplayer_peer == null:
		return
	if not multiplayer_peer.peer_connected.is_connected(_on_rtc_peer_connected):
		multiplayer_peer.peer_connected.connect(_on_rtc_peer_connected)
	if not multiplayer_peer.peer_disconnected.is_connected(_on_rtc_peer_disconnected):
		multiplayer_peer.peer_disconnected.connect(_on_rtc_peer_disconnected)


func _on_rtc_peer_connected(peer_id: int) -> void:
	transport_established = true
	if role == "host" and host_peers.has(peer_id):
		host_peers[peer_id]["connected"] = true
		host_peers[peer_id]["ever_connected"] = true
		host_peers[peer_id]["disconnected_since_ms"] = 0
		if peer_id >= 2 and peer_id <= MAX_PLAYERS:
			seats[peer_id - 1]["connected"] = true
			seats[peer_id - 1]["ready"] = true
			peer_connected.emit(peer_id, bool(host_peers[peer_id].get("controller_only", false)))
		next_poll_ms = 0
		_emit_status("Player P%d connected!" % peer_id)
	elif role == "client" and peer_id == 1:
		guest_connected = true
		_guest_state["ever_connected"] = true
		_guest_state["disconnected_since_ms"] = 0
		seats[0]["connected"] = true
		seats[0]["ready"] = true
		peer_connected.emit(1, false)
		next_poll_ms = 0
		_emit_status("Connected to host as P%d!" % local_slot)


func _on_rtc_peer_disconnected(peer_id: int) -> void:
	if role == "host":
		if host_peers.has(peer_id):
			host_peers[peer_id]["connected"] = false
		if peer_id >= 2 and peer_id <= MAX_PLAYERS:
			seats[peer_id - 1]["connected"] = false
			seats[peer_id - 1]["ready"] = false
			_teardown_host_peer(peer_id)
			peer_disconnected.emit(peer_id)
	elif role == "client" and peer_id == 1:
		guest_connected = false
		seats[0]["connected"] = false
		seats[0]["ready"] = false
		peer_disconnected.emit(1)


func social_peers() -> PackedInt32Array:
	var out := PackedInt32Array()
	if multiplayer_peer == null:
		return out
	if role == "host":
		for slot in host_peers:
			if bool(host_peers[slot].get("connected", false)):
				out.append(int(slot))
	elif role == "client" and guest_connected:
		out.append(1)
	return out


func send_gameplay(target_slot: int, bytes: PackedByteArray) -> bool:
	if multiplayer_peer == null or bytes.is_empty():
		return false
	if role == "client":
		if not guest_connected:
			return false
		target_slot = 1
	elif role == "host":
		if target_slot > 0 and (not host_peers.has(target_slot) or not bool(host_peers[target_slot].get("connected", false))):
			return false
		if target_slot <= 0:
			var sent := false
			for slot in host_peers:
				if bool(host_peers[slot].get("connected", false)):
					if send_gameplay(int(slot), bytes):
						sent = true
			return sent
	else:
		return false
	var framed := PackedByteArray()
	framed.resize(bytes.size() + 1)
	framed[0] = 1
	for i in bytes.size():
		framed[i + 1] = bytes[i]
	multiplayer_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	multiplayer_peer.set_target_peer(target_slot)
	return multiplayer_peer.put_packet(framed) == OK


func send_chat(target_slot: int, packet: Dictionary) -> bool:
	if multiplayer_peer == null:
		return false
	var raw := JSON.stringify(packet).to_utf8_buffer()
	if raw.is_empty() or raw.size() > 16384:
		return false
	var framed := PackedByteArray()
	framed.resize(raw.size() + 1)
	framed[0] = 2
	for i in raw.size():
		framed[i + 1] = raw[i]
	multiplayer_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	multiplayer_peer.set_target_peer(target_slot)
	return multiplayer_peer.put_packet(framed) == OK


func _sync_step() -> void:
	if room_id.is_empty() or role.is_empty():
		return
	busy = true
	var attempt := generation
	_sample_transport_established()
	var params := {"retryTls": retry_requested, "ready": transport_established}
	var target_slot := 0
	if role == "host":
		target_slot = _pick_next_sync_slot()
		params["targetSlot"] = target_slot
		if host_peers.has(target_slot):
			var p: Dictionary = host_peers[target_slot]
			if bool(p.get("signal_finished", false)) and not bool(p.get("published", false)):
				params["signal"] = str(p.get("signal_out", ""))
	else:
		if guest_signal_finished and not guest_published:
			params["signal"] = guest_signal_out

	var resp := await _post_lobby(build_request_payload("sync", params), attempt)
	if attempt != generation:
		return
	_sample_transport_established()
	busy = false
	next_poll_ms = Time.get_ticks_msec() + POLL_SYNC_MS
	if resp.is_empty():
		return
	if resp.has("error"):
		var status := int(resp.get("status", 0))
		var code := safe_code(resp.get("code", "unknown_error"))
		if transport_established:
			_record_diag("lobby_end", {"cause": "error_after_connected"})
			active = false
			lobby_state_changed.emit(get_lobby_state())
			return
		failures += 1
		if code == "room_expired":
			close()
			_emit_status("", "Room expired or closed · choose another or create one.", status, code)
			return
		_emit_status("", str(resp["error"]), status, code)
		if failures >= 3:
			setup_failed = true
			_emit_status("", "Setup failed: " + str(resp["error"]), status, code)
		return

	failures = 0
	if params.has("signal"):
		if role == "host" and host_peers.has(target_slot):
			host_peers[target_slot]["published"] = true
		elif role == "client":
			guest_published = true

	var delta := apply_sync_response(resp)
	if bool(delta["epoch_bumped"]):
		epoch = 1
		retry_requested = false
		setup_failed = false
		transport_established = false
		_teardown_all_rtc()
		if role == "host":
			_ensure_host_multiplayer_peer()
		_emit_status("Retrying with Compatibility (TLS 443)…")
		next_poll_ms = 0
		return

	if transport_established and bool(delta.get("complete", false)):
		_record_diag("lobby_end", {"cause": "complete"})
		active = false
		lobby_state_changed.emit(get_lobby_state())
		return

	if setup_failed:
		if not retry_supported:
			_emit_status("", "Both players must reload the game before a compatibility retry.", 0, "retry_unsupported")
		return

	var incoming: Dictionary = delta["incoming_signals"]
	if role == "host":
		for slot in get_connected_slots():
			if slot <= 1:
				continue
			if not host_peers.has(slot):
				_start_host_offer_for(slot)
		for slot_key in incoming:
			var slot := int(slot_key)
			if host_peers.has(slot) and not bool(host_peers[slot].get("accepted", false)):
				var decoded := ConnectionCodes.decode(str(incoming[slot_key]))
				if not decoded.is_empty() and str(decoded.get("type", "")) == "answer" and str(decoded.get("session", "")) == str(host_peers[slot].get("session", "")):
					host_peers[slot]["accepted"] = true
					host_peers[slot]["remote_set_ms"] = Time.get_ticks_msec()
					_apply_remote_signal(host_peers[slot]["rtc"], decoded)
	else:
		if incoming.has(1) and not guest_accepted:
			var decoded := ConnectionCodes.decode(str(incoming[1]))
			if not decoded.is_empty() and str(decoded.get("type", "")) == "offer":
				guest_accepted = true
				_start_guest_answer(decoded)

	lobby_state_changed.emit(get_lobby_state())


func _pick_next_sync_slot() -> int:
	var candidate := _next_sync_slot
	for _i in 3:
		_next_sync_slot = 2 + ((_next_sync_slot - 1) % 3)
		if bool(seats[candidate - 1]["connected"]):
			return candidate
		candidate = _next_sync_slot
	return 2


func _ensure_host_multiplayer_peer() -> void:
	if multiplayer_peer != null:
		return
	multiplayer_peer = WebRTCMultiplayerPeer.new()
	multiplayer_peer.create_server()
	_connect_multiplayer_signals()


func _fetch_ice_servers(attempt: int) -> Array:
	if route_mode == 2 and epoch == 0: # Direct only (no relay)
		return [{"urls": ["stun:stun.cloudflare.com:3478"]}]
	if not _ice_servers.is_empty() and _ice_expires_at - Time.get_unix_time_from_system() > 120.0:
		return _ice_servers
	var req := HTTPRequest.new()
	req.timeout = 8
	req.body_size_limit = 65536
	req.max_redirects = 0
	add_child(req)
	var err := req.request(
		RelayCredentials.ENDPOINT,
		["Authorization: Bearer " + playtest_key, "Content-Type: application/json"],
		HTTPClient.METHOD_POST,
		JSON.stringify({"version": 1})
	)
	if err != OK:
		req.queue_free()
		return []
	var res: Array = await req.request_completed
	req.queue_free()
	if attempt != generation or res[0] != HTTPRequest.RESULT_SUCCESS or int(res[1]) != 200:
		return []
	var decoded := RelayCredentials.decode(res[3], Time.get_unix_time_from_system())
	if decoded.is_empty():
		return []
	_ice_servers = decoded["iceServers"]
	_ice_expires_at = float(decoded["expiresAt"])
	return _ice_servers


func _finalize_host_offer(slot: int) -> void:
	if not host_peers.has(slot):
		return
	var entry: Dictionary = host_peers[slot]
	if bool(entry.get("signal_finished", false)):
		return
	var sdp := str(entry.get("pending_sdp", ""))
	var ice_list: Array = entry.get("ice", [])
	if sdp.is_empty() or ice_list.is_empty():
		return
	entry["signal_out"] = ConnectionCodes.encode({
		"game": "ember-coop",
		"version": ConnectionCodes.VERSION,
		"protocol": ConnectionCodes.PROTOCOL,
		"type": "offer",
		"session": entry["session"],
		"sdp": sdp,
		"ice": ice_list,
	})
	entry["signal_finished"] = true
	next_poll_ms = 0


func _finalize_guest_answer() -> void:
	if guest_signal_finished:
		return
	var sdp := str(_guest_state.get("pending_sdp", ""))
	var ice_list: Array = _guest_state.get("ice", [])
	if sdp.is_empty() or ice_list.is_empty():
		return
	guest_signal_out = ConnectionCodes.encode({
		"game": "ember-coop",
		"version": ConnectionCodes.VERSION,
		"protocol": ConnectionCodes.PROTOCOL,
		"type": "answer",
		"session": guest_session,
		"sdp": sdp,
		"ice": ice_list,
	})
	guest_signal_finished = true
	_guest_state["signal_finished"] = true
	next_poll_ms = 0


func _start_host_offer_for(slot: int) -> void:
	var attempt := generation
	var now_ms := Time.get_ticks_msec()
	var entry := {
		"rtc": WebRTCPeerConnection.new(),
		"session": Crypto.new().generate_random_bytes(16).hex_encode(),
		"signal_out": "",
		"signal_finished": false,
		"pending_sdp": "",
		"accepted": false,
		"published": false,
		"connected": false,
		"ever_connected": false,
		"gather_started_ms": now_ms,
		"first_usable_ms": 0,
		"remote_set_ms": 0,
		"disconnected_since_ms": 0,
		"ice": [],
		"controller_only": bool(seats[slot - 1]["controller_only"]),
	}
	host_peers[slot] = entry
	var servers := await _fetch_ice_servers(attempt)
	if attempt != generation or not host_peers.has(slot):
		return
	var rtc_cfg := build_rtc_config(servers, route_mode, epoch)
	if rtc_cfg.has("error"):
		_handle_peer_failure("no_candidates", str(rtc_cfg["error"]), slot)
		return
	if route_mode != 2 and servers.is_empty():
		_handle_peer_failure("no_candidates", "Relay credentials unavailable.", slot)
		return
	var rtc: WebRTCPeerConnection = entry["rtc"]
	if rtc.initialize(rtc_cfg) != OK:
		_handle_peer_failure("rtc_terminal", "Could not initialize WebRTC connection.", slot)
		return
	rtc.session_description_created.connect(func(type: String, sdp: String):
		if attempt != generation or not host_peers.has(slot):
			return
		rtc.set_local_description(type, sdp)
		entry["pending_sdp"] = sdp
		var ice_now: Array = entry["ice"]
		var need_relay := requires_relay_only(route_mode, epoch)
		var usable := has_relay_candidate(ice_now) if need_relay else (not ice_now.is_empty())
		if usable and int(entry["first_usable_ms"]) <= 0:
			entry["first_usable_ms"] = Time.get_ticks_msec()
		if rtc.get_gathering_state() == WebRTCPeerConnection.GATHERING_STATE_COMPLETE and usable:
			_finalize_host_offer(slot)
	)
	rtc.ice_candidate_created.connect(func(mid: String, idx: int, name: String):
		if attempt != generation or not host_peers.has(slot):
			return
		var ice_list: Array = entry["ice"]
		if ice_list.size() < MAX_ICE_CANDIDATES:
			ice_list.append([mid, idx, name])
		var need_relay := requires_relay_only(route_mode, epoch)
		var usable := has_relay_candidate(ice_list) if need_relay else (not ice_list.is_empty())
		if usable and not str(entry["pending_sdp"]).is_empty() and int(entry["first_usable_ms"]) <= 0:
			entry["first_usable_ms"] = Time.get_ticks_msec()
		var gcomplete := rtc.get_gathering_state() == WebRTCPeerConnection.GATHERING_STATE_COMPLETE
		if should_finalize_gathering(entry, gcomplete, Time.get_ticks_msec(), route_mode, epoch):
			_finalize_host_offer(slot)
	)
	_ensure_host_multiplayer_peer()
	multiplayer_peer.add_peer(rtc, slot)
	entry["gather_started_ms"] = Time.get_ticks_msec()
	rtc.create_offer()


func _start_guest_answer(offer: Dictionary) -> void:
	var attempt := generation
	guest_session = str(offer.get("session", ""))
	guest_signal_out = ""
	guest_signal_finished = false
	guest_published = false
	_reset_guest_state()
	_guest_state["gather_started_ms"] = Time.get_ticks_msec()
	var servers := await _fetch_ice_servers(attempt)
	if attempt != generation:
		return
	var rtc_cfg := build_rtc_config(servers, route_mode, epoch)
	if rtc_cfg.has("error"):
		_handle_peer_failure("no_candidates", str(rtc_cfg["error"]), 1)
		return
	if route_mode != 2 and servers.is_empty():
		_handle_peer_failure("no_candidates", "Relay credentials unavailable.", 1)
		return
	guest_rtc = WebRTCPeerConnection.new()
	if guest_rtc.initialize(rtc_cfg) != OK:
		_handle_peer_failure("rtc_terminal", "Could not initialize WebRTC connection.", 1)
		return
	guest_rtc.session_description_created.connect(func(type: String, sdp: String):
		if attempt != generation or guest_rtc == null:
			return
		guest_rtc.set_local_description(type, sdp)
		_guest_state["pending_sdp"] = sdp
		var ice_now: Array = _guest_state["ice"]
		var need_relay := requires_relay_only(route_mode, epoch)
		var usable := has_relay_candidate(ice_now) if need_relay else (not ice_now.is_empty())
		if usable and int(_guest_state["first_usable_ms"]) <= 0:
			_guest_state["first_usable_ms"] = Time.get_ticks_msec()
		if guest_rtc.get_gathering_state() == WebRTCPeerConnection.GATHERING_STATE_COMPLETE and usable:
			_finalize_guest_answer()
	)
	guest_rtc.ice_candidate_created.connect(func(mid: String, idx: int, name: String):
		if attempt != generation or guest_rtc == null:
			return
		var ice_list: Array = _guest_state["ice"]
		if ice_list.size() < MAX_ICE_CANDIDATES:
			ice_list.append([mid, idx, name])
		var need_relay := requires_relay_only(route_mode, epoch)
		var usable := has_relay_candidate(ice_list) if need_relay else (not ice_list.is_empty())
		if usable and not str(_guest_state["pending_sdp"]).is_empty() and int(_guest_state["first_usable_ms"]) <= 0:
			_guest_state["first_usable_ms"] = Time.get_ticks_msec()
		var gcomplete := guest_rtc.get_gathering_state() == WebRTCPeerConnection.GATHERING_STATE_COMPLETE
		if should_finalize_gathering(_guest_state, gcomplete, Time.get_ticks_msec(), route_mode, epoch):
			_finalize_guest_answer()
	)
	multiplayer_peer = WebRTCMultiplayerPeer.new()
	multiplayer_peer.create_client(local_slot)
	_connect_multiplayer_signals()
	multiplayer_peer.add_peer(guest_rtc, 1)
	_guest_state["gather_started_ms"] = Time.get_ticks_msec()
	_guest_state["remote_set_ms"] = Time.get_ticks_msec()
	_apply_remote_signal(guest_rtc, offer)


func _apply_remote_signal(rtc: WebRTCPeerConnection, decoded: Dictionary) -> void:
	if rtc == null:
		return
	rtc.set_remote_description(str(decoded["type"]), str(decoded["sdp"]))
	for cand in decoded.get("ice", []):
		if cand is Array and cand.size() == 3:
			rtc.add_ice_candidate(str(cand[0]), int(cand[1]), str(cand[2]))


func _post_lobby(payload: Dictionary, attempt: int) -> Dictionary:
	var action := str(payload.get("action", "unknown"))
	var req := HTTPRequest.new()
	req.timeout = 10
	req.body_size_limit = 70000
	req.max_redirects = 0
	add_child(req)
	var err := req.request(
		LOBBY_ENDPOINT,
		["Authorization: Bearer " + playtest_key, "Content-Type: application/json"],
		HTTPClient.METHOD_POST,
		JSON.stringify(payload)
	)
	if err != OK:
		req.queue_free()
		_record_diag("http", {"action": action, "status": -1, "code": "unknown_error"})
		return {"error": "Network unavailable", "status": -1, "code": "unknown_error"}
	var res: Array = await req.request_completed
	req.queue_free()
	if attempt != generation:
		return {}
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		_record_diag("http", {"action": action, "status": -1, "code": "unknown_error"})
		return {"error": "Network unavailable", "status": -1, "code": "unknown_error"}
	var parsed = JSON.parse_string(res[3].get_string_from_utf8())
	var http_status := int(res[1])
	if not parsed is Dictionary:
		_record_diag("http", {"action": action, "status": http_status, "code": "unknown_error"})
		return {"error": "Room service unavailable", "status": http_status, "code": "unknown_error"}
	var code := safe_code(parsed.get("error", "ok"))
	_record_diag("http", {"action": action, "status": http_status, "code": code})
	if http_status != 200:
		return {"error": service_error(http_status, code), "status": http_status, "code": code}
	if int(parsed.get("version", 0)) != 1:
		return {"error": "Incompatible room service", "status": http_status, "code": "unknown_error"}
	return parsed


func _teardown_host_peer(slot: int) -> void:
	if not host_peers.has(slot):
		return
	var entry: Dictionary = host_peers[slot]
	var rtc: WebRTCPeerConnection = entry.get("rtc", null)
	if rtc != null:
		rtc.close()
	if multiplayer_peer != null and multiplayer_peer.has_peer(slot):
		multiplayer_peer.remove_peer(slot)
	host_peers.erase(slot)


func _teardown_all_rtc() -> void:
	for slot in host_peers.keys():
		_teardown_host_peer(int(slot))
	if guest_rtc != null:
		guest_rtc.close()
		guest_rtc = null
	if multiplayer_peer != null:
		multiplayer_peer.close()
		multiplayer_peer = null
	guest_accepted = false
	guest_published = false
	guest_signal_finished = false
	guest_signal_out = ""
	guest_connected = false
	_reset_guest_state()


func close() -> void:
	var old_room := room_id
	var old_seat := seat
	generation += 1
	directory_generation += 1
	listing_busy = false
	active = false
	busy = false
	room_id = ""
	seat = ""
	role = ""
	local_slot = 1
	epoch = 0
	retry_supported = false
	retry_requested = false
	setup_failed = false
	transport_established = false
	failures = 0
	_teardown_all_rtc()
	_reset_seats()
	if not old_room.is_empty() and not old_seat.is_empty() and validate_key(playtest_key):
		# Best-effort room leave; server seat leases handle tab close/loss.
		_post_lobby(build_request_payload("leave", {"id": old_room, "seat": old_seat}), generation)
	lobby_state_changed.emit(get_lobby_state())
