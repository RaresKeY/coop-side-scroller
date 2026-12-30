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
var diagnostics

var active := false
var busy := false
var generation := 0
var room_id := ""
var seat := ""
var role := "" # "" | "host" | "client"
var local_slot := 1
var epoch := 0
var retry_supported := false
var retry_requested := false
var setup_failed := false
var failures := 0
var next_poll_ms := 0
var last_status := ""
var last_error := ""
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
var multiplayer_peer: WebRTCMultiplayerPeer
var _ice_servers: Array = []
var _ice_expires_at := 0.0
var _next_sync_slot := 2


func _init() -> void:
	_reset_seats()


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


func set_playtest_key(key: String) -> void:
	# Strictly memory-only.
	playtest_key = key.strip_edges().left(MAX_KEY_LENGTH)


func configure_mode(new_mode: String, new_max_players: int = 4, new_controller_only: bool = false, new_route_mode: int = 0) -> void:
	play_mode = "shared_screen" if new_mode == "shared_screen" else "direct"
	max_players = clampi(new_max_players, 2, MAX_PLAYERS)
	controller_only = new_controller_only
	route_mode = clampi(new_route_mode, 0, 3)


func build_request_payload(action: String, params: Dictionary = {}) -> Dictionary:
	var payload := {"version": 1, "action": action, "retryCapable": true}
	if diagnostics != null and not str(diagnostics.id).is_empty():
		payload["diagnostic"] = str(diagnostics.id)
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
			payload["ready"] = bool(params.get("ready", guest_connected))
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
		"connected_slots": get_connected_slots(),
		"seats": seats.duplicate(true),
		"rooms": rooms.duplicate(true),
		"status": last_status,
		"error": last_error,
	}


func _emit_status(text: String, error_text: String = "") -> void:
	last_status = text
	last_error = error_text
	connection_status.emit(error_text if not error_text.is_empty() else text)
	lobby_state_changed.emit(get_lobby_state())


func open_lobby() -> bool:
	if not validate_key(playtest_key):
		_emit_status("", "Enter a valid playtest key (8–128 characters) first.")
		return false
	active = true
	last_error = ""
	_emit_status("Loading private rooms…")
	refresh_rooms()
	return true


func refresh_rooms() -> void:
	if not active or busy or not room_id.is_empty():
		return
	busy = true
	var attempt := generation
	var resp := await _post_lobby(build_request_payload("list"), attempt)
	if attempt != generation:
		return
	busy = false
	next_poll_ms = Time.get_ticks_msec() + POLL_LIST_MS
	if resp.has("error"):
		rooms = []
		_emit_status("", str(resp["error"]))
		return
	var listed = resp.get("rooms", [])
	rooms = listed if listed is Array else []
	_emit_status("Choose an open room or create yours." if not rooms.is_empty() else "No open rooms · create one to start.")


func create_room(room_name: String, req_max_players: int = 4, mode_override: String = "") -> void:
	if busy or not validate_key(playtest_key):
		if not validate_key(playtest_key):
			_emit_status("", "Enter a valid playtest key (8–128 characters) first.")
		return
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
	if resp.has("error"):
		_emit_status("", str(resp["error"]))
		return
	room_id = str(resp.get("id", "")).to_upper()
	role = "host"
	local_slot = 1
	epoch = int(resp.get("epoch", 0))
	retry_supported = resp.get("retrySupported", false) == true
	failures = 0
	setup_failed = false
	_reset_seats()
	seats[0]["connected"] = true
	seats[0]["ready"] = true
	_ensure_host_multiplayer_peer()
	next_poll_ms = 0
	_emit_status("Room %s ready · waiting for players…" % room_id)


func join_room(target_room_id: String, as_controller: bool = false) -> void:
	if busy or not validate_key(playtest_key):
		if not validate_key(playtest_key):
			_emit_status("", "Enter a valid playtest key (8–128 characters) first.")
		return
	var rid := target_room_id.strip_edges().to_upper()
	if rid.length() != 8 or not rid.is_valid_hex_number(false):
		_emit_status("", "Invalid room ID (expected 8 hex characters).")
		return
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
	if resp.has("error"):
		_emit_status("", str(resp["error"]))
		return
	room_id = str(resp.get("id", rid)).to_upper()
	role = "client"
	local_slot = clampi(int(resp.get("slot", 2)), 2, MAX_PLAYERS)
	max_players = clampi(int(resp.get("maxPlayers", MAX_PLAYERS)), 2, MAX_PLAYERS)
	play_mode = str(resp.get("mode", play_mode))
	epoch = int(resp.get("epoch", 0))
	retry_supported = resp.get("retrySupported", false) == true
	failures = 0
	setup_failed = false
	_reset_seats()
	seats[0]["connected"] = true
	seats[local_slot - 1]["connected"] = true
	seats[local_slot - 1]["controller_only"] = controller_only
	next_poll_ms = 0
	_emit_status("Joined room %s as P%d · connecting…" % [room_id, local_slot])


func request_tls_retry() -> void:
	if room_id.is_empty() or not retry_supported or epoch != 0:
		return
	retry_requested = true
	setup_failed = false
	next_poll_ms = 0
	_emit_status("Requesting Compatibility (TLS 443) retry…")


func _process(_delta: float) -> void:
	_poll_webrtc()
	if not active or busy or Time.get_ticks_msec() < next_poll_ms:
		return
	if room_id.is_empty():
		refresh_rooms()
	else:
		_sync_step()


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
	if role == "host" and host_peers.has(peer_id):
		host_peers[peer_id]["connected"] = true
		if peer_id >= 2 and peer_id <= MAX_PLAYERS:
			seats[peer_id - 1]["connected"] = true
			seats[peer_id - 1]["ready"] = true
			peer_connected.emit(peer_id, bool(host_peers[peer_id].get("controller_only", false)))
		next_poll_ms = 0
		_emit_status("Player P%d connected!" % peer_id)
	elif role == "client" and peer_id == 1:
		guest_connected = true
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
	var params := {"retryTls": retry_requested, "ready": _local_ready()}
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
	busy = false
	next_poll_ms = Time.get_ticks_msec() + POLL_SYNC_MS
	if resp.has("error"):
		if _local_ready():
			active = false
			return
		failures += 1
		if resp.get("code", "") == "room_expired":
			close()
			_emit_status("", "Room expired or closed.")
			return
		_emit_status("", str(resp["error"]))
		if failures >= 3:
			setup_failed = true
			_emit_status("", "Setup failed: " + str(resp["error"]))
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
		_teardown_all_rtc()
		if role == "host":
			_ensure_host_multiplayer_peer()
		_emit_status("Retrying with Compatibility (TLS 443)…")
		next_poll_ms = 0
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
				if not decoded.is_empty():
					host_peers[slot]["accepted"] = true
					_apply_remote_signal(host_peers[slot]["rtc"], decoded)
	else:
		if incoming.has(1) and not guest_accepted:
			var decoded := ConnectionCodes.decode(str(incoming[1]))
			if not decoded.is_empty():
				guest_accepted = true
				_start_guest_answer(decoded)

	lobby_state_changed.emit(get_lobby_state())


func _local_ready() -> bool:
	if role == "client":
		return guest_connected
	if role == "host":
		for slot in host_peers:
			if bool(host_peers[slot].get("connected", false)):
				return true
	return false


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
	if route_mode == 2: # Direct only (no relay)
		return [{"urls": ["stun:stun.cloudflare.com:3478"]}]
	if not _ice_servers.is_empty() and _ice_expires_at - Time.get_unix_time_from_system() > 120.0:
		return RelayCredentials.tls_only(_ice_servers) if (epoch == 1 or route_mode == 3) else _ice_servers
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
	return RelayCredentials.tls_only(_ice_servers) if (epoch == 1 or route_mode == 3) else _ice_servers


func _start_host_offer_for(slot: int) -> void:
	var attempt := generation
	var entry := {
		"rtc": WebRTCPeerConnection.new(),
		"session": Crypto.new().generate_random_bytes(16).hex_encode(),
		"signal_out": "",
		"signal_finished": false,
		"accepted": false,
		"published": false,
		"connected": false,
		"ice": [],
		"controller_only": bool(seats[slot - 1]["controller_only"]),
	}
	host_peers[slot] = entry
	var servers := await _fetch_ice_servers(attempt)
	if attempt != generation or not host_peers.has(slot):
		return
	var rtc: WebRTCPeerConnection = entry["rtc"]
	rtc.initialize({"iceServers": servers})
	rtc.session_description_created.connect(func(type: String, sdp: String):
		if attempt != generation or not host_peers.has(slot):
			return
		rtc.set_local_description(type, sdp)
		entry["pending_sdp"] = sdp
	)
	rtc.ice_candidate_created.connect(func(mid: String, idx: int, name: String):
		if attempt != generation or not host_peers.has(slot):
			return
		entry["ice"].append([mid, idx, name])
		if entry["ice"].size() >= 1 and entry.has("pending_sdp") and not bool(entry["signal_finished"]):
			entry["signal_out"] = ConnectionCodes.encode({
				"game": "ember-coop",
				"version": ConnectionCodes.VERSION,
				"protocol": ConnectionCodes.PROTOCOL,
				"type": "offer",
				"session": entry["session"],
				"sdp": entry["pending_sdp"],
				"ice": entry["ice"],
			})
			entry["signal_finished"] = true
			next_poll_ms = 0
	)
	_ensure_host_multiplayer_peer()
	multiplayer_peer.add_peer(rtc, slot)
	rtc.create_offer()


func _start_guest_answer(offer: Dictionary) -> void:
	var attempt := generation
	guest_session = str(offer.get("session", ""))
	guest_signal_out = ""
	guest_signal_finished = false
	guest_published = false
	var servers := await _fetch_ice_servers(attempt)
	if attempt != generation:
		return
	guest_rtc = WebRTCPeerConnection.new()
	guest_rtc.initialize({"iceServers": servers})
	var ice_list: Array = []
	var pending := {}
	guest_rtc.session_description_created.connect(func(type: String, sdp: String):
		if attempt != generation or guest_rtc == null:
			return
		guest_rtc.set_local_description(type, sdp)
		pending["sdp"] = sdp
	)
	guest_rtc.ice_candidate_created.connect(func(mid: String, idx: int, name: String):
		if attempt != generation or guest_rtc == null:
			return
		ice_list.append([mid, idx, name])
		if ice_list.size() >= 1 and pending.has("sdp") and not guest_signal_finished:
			guest_signal_out = ConnectionCodes.encode({
				"game": "ember-coop",
				"version": ConnectionCodes.VERSION,
				"protocol": ConnectionCodes.PROTOCOL,
				"type": "answer",
				"session": guest_session,
				"sdp": pending["sdp"],
				"ice": ice_list,
			})
			guest_signal_finished = true
			next_poll_ms = 0
	)
	multiplayer_peer = WebRTCMultiplayerPeer.new()
	multiplayer_peer.create_client(local_slot)
	_connect_multiplayer_signals()
	multiplayer_peer.add_peer(guest_rtc, 1)
	_apply_remote_signal(guest_rtc, offer)


func _apply_remote_signal(rtc: WebRTCPeerConnection, decoded: Dictionary) -> void:
	if rtc == null:
		return
	rtc.set_remote_description(str(decoded["type"]), str(decoded["sdp"]))
	for cand in decoded.get("ice", []):
		if cand is Array and cand.size() == 3:
			rtc.add_ice_candidate(str(cand[0]), int(cand[1]), str(cand[2]))


func _post_lobby(payload: Dictionary, attempt: int) -> Dictionary:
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
		return {"error": "Network unavailable", "code": "unknown_error"}
	var res: Array = await req.request_completed
	req.queue_free()
	if attempt != generation:
		return {}
	if res[0] != HTTPRequest.RESULT_SUCCESS:
		return {"error": "Network unavailable", "code": "unknown_error"}
	var parsed = JSON.parse_string(res[3].get_string_from_utf8())
	if not parsed is Dictionary:
		return {"error": "Room service unavailable", "code": "unknown_error"}
	if int(res[1]) != 200:
		var code := safe_code(parsed.get("error", "unknown_error"))
		return {"error": "Room error (HTTP %d · %s)" % [int(res[1]), code], "status": int(res[1]), "code": code}
	if int(parsed.get("version", 0)) != 1:
		return {"error": "Incompatible room service", "code": "unknown_error"}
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


func close() -> void:
	var old_room := room_id
	var old_seat := seat
	generation += 1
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
	failures = 0
	_teardown_all_rtc()
	_reset_seats()
	if not old_room.is_empty() and not old_seat.is_empty() and validate_key(playtest_key):
		# Best-effort room leave; server seat leases handle tab close/loss.
		_post_lobby(build_request_payload("leave", {"id": old_room, "seat": old_seat}), generation)
	lobby_state_changed.emit(get_lobby_state())
