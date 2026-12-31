extends Node
# Presentation/session metadata travels reliably beside opaque simulation bytes.
# Expanded for up to 4 players with mobile touch toggle & Send button.
# The portable core never receives names, chat text or UI state.
const SpeechBubble = preload("res://src/speech_bubble.gd")
const UiIconsScript := preload("res://src/ui/ui_icons.gd")
const UiThemeScript := preload("res://src/ui/ui_theme.gd")
const MAX_PLAYERS := 4
const MAX_NAME := 24
const MAX_TEXT := 200
const MAX_HISTORY := 100
const SEND_INTERVAL_MS := 500
const SLOT_COLORS := ["e8b954", "68c4d8", "e07b5a", "8cd47e"]

signal outgoing(peer: int, packet: Dictionary)
signal unread_changed(count: int)

var game
var panel: PanelContainer
var log_view: RichTextLabel
var entry: LineEdit
var send_button: Button
var toggle_button: Button
var composer_row: HBoxContainer
var footer: Label
var composing := false
var collapsed := false
var unread_count := 0

var names := ["", "", "", ""]
var history: Array = []
var tags := {}
var bubbles := {}
var session := ""
var next_id := 0
var seen_id := 0
var client_id := 0
var last_send_ms := -100000

# Per-peer host tracking (slots 2..4)
var peer_to_slot: Dictionary = {} # peer_id -> slot (2..4)
var guest_named: Dictionary = {} # slot -> bool
var seen_client_id: Dictionary = {} # slot -> int
var last_guest_ms: Dictionary = {} # slot -> int
var guest_budget: Dictionary = {} # slot -> float

var observer
var browser_composer
var native_input_iface
var _native_binder: Callable = Callable()
var composer_callback
var composer_rect := Rect2()
var compose_generation := 0


static func clean_text(value, limit: int) -> String:
	if not value is String:
		return ""
	var text: String = value.strip_edges()
	if text.is_empty() or text.length() > limit or text.to_utf8_buffer().size() > limit * 4:
		return ""
	for i in text.length():
		var code = text.unicode_at(i)
		if code < 32 or (code >= 127 and code < 160) or (code >= 0x202a and code <= 0x202e) or (code >= 0x2066 and code <= 0x2069):
			return ""
	return text


static func shape(packet: Dictionary, fields: Array) -> bool:
	if packet.size() != fields.size():
		return false
	for key in fields:
		if not packet.has(key):
			return false
	return true


func now_ms() -> int:
	return Time.get_ticks_msec()


func local_slot() -> int:
	if game != null and game.get("local_slot") != null:
		var s := int(game.get("local_slot"))
		if s >= 1 and s <= MAX_PLAYERS:
			return s
	return 2 if (game != null and game.mode == "client") else 1


func display_name(slot: int) -> String:
	if slot < 1 or slot > MAX_PLAYERS:
		return "Player"
	if slot == local_slot() and game != null:
		return str(game.player_name)
	return names[slot - 1] if not names[slot - 1].is_empty() else "P%d" % slot


func plate(alpha := 0.90) -> StyleBoxFlat:
	return UiThemeScript.panel_box(Color(0.055, 0.045, 0.040, alpha), UiThemeScript.GOLD_DIM, 2, 10, 8)


func setup(owner_game, canvas) -> void:
	game = owner_game
	var root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)

	# Touch toggle button (>= 44x44) anchored top-right
	toggle_button = Button.new()
	toggle_button.text = "Chat"
	toggle_button.custom_minimum_size = Vector2(68, 44)
	toggle_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	toggle_button.offset_left = -80
	toggle_button.offset_right = -12
	toggle_button.offset_top = 12
	toggle_button.offset_bottom = 56
	UiThemeScript.style_btn(toggle_button, false)
	UiThemeScript.set_btn_icon(toggle_button, "chat", 18, UiThemeScript.GOLD)
	toggle_button.pressed.connect(toggle_panel)
	root.add_child(toggle_button)

	panel = PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -336
	panel.offset_right = -16
	panel.offset_top = 62
	panel.add_theme_stylebox_override("panel", plate())
	root.add_child(panel)

	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	var header = HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	column.add_child(header)

	var chat_ico := TextureRect.new()
	chat_ico.texture = UiIconsScript.get_icon("chat", 18, UiThemeScript.GOLD)
	chat_ico.custom_minimum_size = Vector2(18, 18)
	chat_ico.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chat_ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chat_ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	header.add_child(chat_ico)

	var heading = Label.new()
	heading.text = "CHAT"
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_theme_font_size_override("font_size", 14)
	heading.add_theme_color_override("font_color", UiThemeScript.GOLD_BRIGHT)
	header.add_child(heading)

	var close_btn: Button = UiThemeScript.make_icon_btn("close", "Hide chat", false, 36, 16)
	close_btn.pressed.connect(func(): set_collapsed(true))
	header.add_child(close_btn)

	log_view = RichTextLabel.new()
	log_view.name = "ChatHistory"
	log_view.bbcode_enabled = false
	log_view.custom_minimum_size = Vector2(0, 112)
	log_view.selection_enabled = true
	log_view.scroll_active = true
	log_view.add_theme_font_size_override("normal_font_size", 14)
	log_view.add_theme_color_override("default_color", UiThemeScript.TEXT_MAIN)
	column.add_child(log_view)

	composer_row = HBoxContainer.new()
	composer_row.add_theme_constant_override("separation", 6)
	composer_row.hide()
	column.add_child(composer_row)

	entry = LineEdit.new()
	entry.name = "ChatInput"
	entry.placeholder_text = "Message…"
	entry.max_length = MAX_TEXT
	entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.add_theme_font_size_override("font_size", 14)
	entry.custom_minimum_size.y = 40
	UiThemeScript.style_input(entry)
	composer_row.add_child(entry)

	send_button = UiThemeScript.make_icon_btn("send", "Send message", true, 40, 18)
	send_button.pressed.connect(func():
		if submit(entry.text):
			entry.clear()
			finish_composing()
	)
	composer_row.add_child(send_button)

	footer = Label.new()
	footer.text = "Enter to chat"
	footer.add_theme_font_size_override("font_size", 11)
	footer.add_theme_color_override("font_color", UiThemeScript.TEXT_MUTED)
	column.add_child(footer)

	if OS.has_feature("web"):
		observer = JavaScriptBridge.get_interface("EmberSocialObserver")
		native_input_iface = JavaScriptBridge.get_interface("EmberNativeInput")
		if native_input_iface == null:
			browser_composer = JavaScriptBridge.get_interface("EmberChatComposer")
			if browser_composer != null:
				entry.editable = false
				entry.focus_mode = Control.FOCUS_NONE
	panel.hide()
	toggle_button.hide()
	publish_observation()


func bind_browser_entry(binder: Callable) -> void:
	_native_binder = binder
	if binder.is_valid() and entry != null:
		binder.call(entry, "Chat message", MAX_TEXT, false, func(val: String):
			if submit(val):
				entry.clear()
				finish_composing()
		)


func available() -> bool:
	if game == null:
		return false
	if game.get("game_ui") != null:
		var scr := str(game.game_ui.get_current_screen())
		if scr not in ["playing", "controller"]:
			return false
		var st = game.game_ui.get_settings_panel()
		var ar = game.game_ui.get_arsenal_drawer()
		return (st == null or not st.visible) and (ar == null or not ar.visible)
	var menu_vis: bool = game.setup_menu != null and game.setup_menu.visible
	var sig_vis: bool = game.signal_panel != null and game.signal_panel.visible
	var lobby_vis: bool = game.lobby != null and game.lobby.panel != null and game.lobby.panel.visible
	return not menu_vis and not sig_vis and not lobby_vis


func toggle_panel() -> void:
	set_collapsed(not collapsed)
	if not collapsed and not composing:
		open_composer()


func set_collapsed(is_collapsed: bool) -> void:
	collapsed = is_collapsed
	if not collapsed:
		unread_count = 0
		unread_changed.emit(0)
	if collapsed and composing:
		finish_composing()
	if panel != null:
		panel.visible = available() and not collapsed
	if toggle_button != null:
		toggle_button.text = "Chat" if unread_count <= 0 else "Chat (%d)" % mini(unread_count, 99)
	publish_observation()


func open_composer() -> void:
	if not available():
		return
	collapsed = false
	unread_count = 0
	unread_changed.emit(0)
	if panel != null:
		panel.show()
	composing = true
	composer_row.show()
	entry.show()
	if browser_composer == null:
		entry.grab_focus()
	footer.text = "Enter to send · Esc to cancel"
	if browser_composer != null:
		call_deferred("open_browser_composer")
	publish_observation()


func _input(event) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if composing and event.keycode == KEY_ESCAPE:
		finish_composing()
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_ENTER, KEY_KP_ENTER] and available():
		if composing:
			if browser_composer != null:
				browser_composer.focus()
			elif submit(entry.text):
				entry.clear()
				finish_composing()
		else:
			open_composer()
		get_viewport().set_input_as_handled()


func open_browser_composer() -> void:
	if not composing or browser_composer == null:
		return
	var generation = compose_generation
	composer_callback = JavaScriptBridge.create_callback(func(args):
		if not composing or generation != compose_generation or args.size() < 2:
			return
		if str(args[0]) == "cancel":
			finish_composing()
		elif str(args[0]) == "send" and submit(str(args[1])):
			finish_composing()
	)
	browser_composer.open(composer_callback, MAX_TEXT)
	place_browser_composer()


func place_browser_composer() -> void:
	if browser_composer == null or not composing:
		return
	var rect = entry.get_global_rect()
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	var viewport = get_viewport().get_visible_rect().size
	browser_composer.place(rect.position.x, rect.position.y, rect.size.x, rect.size.y, viewport.x, viewport.y)
	composer_rect = rect


func finish_composing() -> void:
	compose_generation += 1
	if browser_composer != null:
		browser_composer.close()
	composing = false
	if entry != null:
		entry.clear()
		entry.release_focus()
		entry.hide()
	if composer_row != null:
		composer_row.hide()
	if footer != null:
		footer.text = "Tap Chat or Enter to type"
	publish_observation()


func clear_session() -> void:
	if entry != null:
		entry.clear()
		finish_composing()
	names = ["", "", "", ""]
	history.clear()
	session = ""
	peer_to_slot.clear()
	guest_named.clear()
	seen_client_id.clear()
	last_guest_ms.clear()
	guest_budget.clear()
	next_id = 0
	seen_id = 0
	client_id = 0
	unread_count = 0
	unread_changed.emit(0)
	last_send_ms = -100000
	for tag in tags.values():
		tag.queue_free()
	tags.clear()
	for bubble in bubbles.values():
		bubble.node.queue_free()
	bubbles.clear()
	if log_view != null:
		log_view.clear()
	publish_observation()


func _assign_peer_slot(peer_id: int) -> int:
	if peer_to_slot.has(peer_id):
		return int(peer_to_slot[peer_id])
	if game != null and game.has_method("peer_slot"):
		var s := int(game.peer_slot(peer_id))
		if s >= 2 and s <= MAX_PLAYERS:
			peer_to_slot[peer_id] = s
			return s
	var used := {}
	for existing in peer_to_slot.values():
		used[int(existing)] = true
	for candidate in range(2, MAX_PLAYERS + 1):
		if not used.has(candidate):
			peer_to_slot[peer_id] = candidate
			return candidate
	return -1


func connected(peer_id: int = -1, explicit_slot: int = -1) -> void:
	if game == null or game.mode != "host":
		return
	if session.is_empty():
		session = str(game.local_signal.get("session", ""))
	if session.is_empty():
		session = Crypto.new().generate_random_bytes(16).hex_encode()
	names[0] = game.player_name
	if peer_id >= 0:
		var slot := explicit_slot if (explicit_slot >= 2 and explicit_slot <= MAX_PLAYERS) else _assign_peer_slot(peer_id)
		if slot >= 2:
			peer_to_slot[peer_id] = slot
			names[slot - 1] = "P%d" % slot
			guest_named[slot] = false
			seen_client_id[slot] = 0
			last_guest_ms[slot] = -100000
			guest_budget[slot] = 8.0
	else:
		# Legacy single-peer call binds currently connected social peers.
		for p in game.social_peers():
			var slot := _assign_peer_slot(int(p))
			if slot >= 2 and names[slot - 1].is_empty():
				names[slot - 1] = "P%d" % slot
				guest_named[slot] = false
				seen_client_id[slot] = 0
				last_guest_ms[slot] = -100000
				guest_budget[slot] = 8.0
	send_state()
	publish_observation()


func peer_left(slot_or_peer: int = 2) -> void:
	var slot := slot_or_peer
	if peer_to_slot.has(slot_or_peer):
		slot = int(peer_to_slot[slot_or_peer])
		peer_to_slot.erase(slot_or_peer)
	else:
		for pid in peer_to_slot.keys():
			if int(peer_to_slot[pid]) == slot:
				peer_to_slot.erase(pid)
	if slot < 2 or slot > MAX_PLAYERS:
		return
	names[slot - 1] = ""
	guest_named.erase(slot)
	seen_client_id.erase(slot)
	last_guest_ms.erase(slot)
	guest_budget.erase(slot)
	if tags.has(slot):
		tags[slot].queue_free()
		tags.erase(slot)
	if bubbles.has(slot):
		bubbles[slot].node.queue_free()
		bubbles.erase(slot)
	send_state()
	publish_observation()


func send_state() -> void:
	if game == null:
		return
	var packet := {"v": 1, "kind": "state", "session": session, "names": names.duplicate()}
	for peer in game.social_peers():
		outgoing.emit(peer, packet)


func receive(sender: int, packet: Dictionary) -> void:
	if game == null or sender not in game.social_peers() or packet.get("v") != 1:
		return
	var kind = packet.get("kind", "")
	if game.mode == "client":
		if sender != 1:
			return
		if kind == "state":
			if not shape(packet, ["v", "kind", "session", "names"]):
				return
			if not packet.session is String or packet.session.length() != 32 or not packet.session.is_valid_hex_number(false):
				return
			var expected = str(game.local_signal.get("session", ""))
			if not expected.is_empty() and packet.session != expected:
				return
			if not session.is_empty() and session != packet.session:
				return
			if not packet.names is Array or packet.names.size() < 2 or packet.names.size() > MAX_PLAYERS:
				return
			var parsed_names := ["", "", "", ""]
			for i in packet.names.size():
				var raw = packet.names[i]
				if not raw is String:
					return
				if raw.is_empty():
					if i == 0:
						return
					parsed_names[i] = ""
				else:
					var cleaned := clean_text(raw, MAX_NAME)
					if cleaned.is_empty():
						return
					parsed_names[i] = cleaned
			var first_state = session.is_empty()
			session = packet.session
			names = parsed_names
			if first_state:
				outgoing.emit(1, {"v": 1, "kind": "name", "session": session, "name": game.player_name})
			publish_observation()
		elif kind == "message":
			if not shape(packet, ["v", "kind", "session", "id", "slot", "name", "text"]):
				return
			if session.is_empty() or packet.session != session:
				return
			if not packet.id is int or packet.id <= seen_id or packet.id > 0x7fffffff:
				return
			if not packet.slot is int or packet.slot < 1 or packet.slot > MAX_PLAYERS:
				return
			var author = clean_text(packet.name, MAX_NAME)
			var text = clean_text(packet.text, MAX_TEXT)
			if author.is_empty() or author != names[packet.slot - 1] or text.is_empty():
				return
			seen_id = packet.id
			append_message(packet.id, packet.slot, author, text)
		return

	if game.mode != "host" or session.is_empty() or packet.get("session") != session:
		return
	var slot := _assign_peer_slot(sender)
	if slot < 2 or slot > MAX_PLAYERS:
		return
	if kind == "name":
		if not shape(packet, ["v", "kind", "session", "name"]):
			return
		var chosen = clean_text(packet.name, MAX_NAME)
		if chosen.is_empty() or (bool(guest_named.get(slot, false)) and chosen != names[slot - 1]):
			return
		names[slot - 1] = chosen
		guest_named[slot] = true
		send_state()
		publish_observation()
	elif kind == "submit":
		if not shape(packet, ["v", "kind", "session", "id", "text"]) or not bool(guest_named.get(slot, false)):
			return
		if not packet.id is int or packet.id <= int(seen_client_id.get(slot, 0)) or packet.id > 0x7fffffff:
			return
		var text = clean_text(packet.text, MAX_TEXT)
		if text.is_empty():
			return
		var now = now_ms()
		var last_ms := int(last_guest_ms.get(slot, -100000))
		var budget := minf(8.0, float(guest_budget.get(slot, 8.0)) + maxi(0, now - last_ms) / float(SEND_INTERVAL_MS))
		last_guest_ms[slot] = now
		if budget < 1.0:
			guest_budget[slot] = budget
			return
		guest_budget[slot] = budget - 1.0
		seen_client_id[slot] = packet.id
		broadcast(slot, names[slot - 1], text)


func submit(value: String) -> bool:
	var text = clean_text(value, MAX_TEXT)
	if text.is_empty():
		if footer != null:
			footer.text = "Use 1–%d characters" % MAX_TEXT
		return false
	if now_ms() - last_send_ms < SEND_INTERVAL_MS:
		if footer != null:
			footer.text = "Wait a moment before sending"
		return false
	if game != null and game.mode == "client":
		if session.is_empty() or game.social_peers().is_empty():
			if footer != null:
				footer.text = "Waiting for host…"
			return false
		client_id += 1
		outgoing.emit(1, {"v": 1, "kind": "submit", "session": session, "id": client_id, "text": text})
	elif game != null and game.mode == "host":
		broadcast(1, game.player_name, text)
	else:
		next_id += 1
		append_message(next_id, local_slot(), game.player_name if game != null else "Adventurer", text)
	last_send_ms = now_ms()
	return true


func broadcast(slot: int, author: String, text: String) -> void:
	next_id += 1
	append_message(next_id, slot, author, text)
	var packet = {"v": 1, "kind": "message", "session": session, "id": next_id, "slot": slot, "name": author, "text": text}
	for peer in game.social_peers():
		outgoing.emit(peer, packet)


func append_message(id: int, slot: int, author: String, text: String) -> void:
	history.append({"id": id, "slot": slot, "name": author, "text": text})
	while history.size() > MAX_HISTORY:
		history.pop_front()
	if collapsed and slot != local_slot():
		unread_count += 1
		unread_changed.emit(unread_count)
		if toggle_button != null:
			toggle_button.text = "Chat (%d)" % mini(unread_count, 99)
	if log_view != null:
		var scroll = log_view.get_v_scroll_bar()
		var follow = scroll.value >= scroll.max_value - scroll.page - 2
		var saved = scroll.value
		# Literal text only: player strings never pass through a markup parser.
		log_view.clear()
		for message in history:
			var scol := Color(SLOT_COLORS[clampi(int(message.slot) - 1, 0, 3)])
			log_view.push_color(scol)
			log_view.add_text(message.name + ": ")
			log_view.pop()
			log_view.add_text(message.text + "\n")
		if follow:
			log_view.call_deferred("scroll_to_line", maxi(0, log_view.get_line_count() - 1))
		else:
			scroll.set_deferred("value", saved)
	if game != null:
		if bubbles.has(slot):
			bubbles[slot].node.queue_free()
		var bubble = SpeechBubble.new()
		bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bubble.z_index = 20
		bubble.configure(plate(0.72))
		var label = Label.new()
		label.text = text
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_size_override("font_size", 14)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var font = label.get_theme_font("font")
		label.custom_minimum_size.x = clampf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x, 56, 216)
		bubble.add_child(label)
		game.add_child(bubble)
		bubbles[slot] = {"node": bubble, "until": now_ms() + clampi(4000 + text.length() * 30, 4000, 10000)}
	publish_observation()


func _arena_bounds() -> Vector2:
	var vp := get_viewport().get_visible_rect().size if get_viewport() != null else Vector2(960, 540)
	return vp if (vp.x > 64 and vp.y > 64) else Vector2(960, 540)


func update_positions() -> void:
	if panel == null:
		return
	if composing and browser_composer != null and entry.get_global_rect() != composer_rect:
		place_browser_composer()
	var visible_now = available()
	if toggle_button != null:
		toggle_button.visible = visible_now and (game == null or game.get("game_ui") == null)
	var show_panel := visible_now and not collapsed
	if panel.visible != show_panel:
		panel.visible = show_panel
		if composing and not visible_now:
			finish_composing()
		publish_observation()

	var suppressed: bool = game != null and game.get("game_ui") != null and bool(game.game_ui.is_world_render_suppressed())
	if suppressed:
		for tag in tags.values():
			tag.visible = false
		for bubble in bubbles.values():
			bubble.node.visible = false
		return

	var view_rect := Rect2(Vector2.ZERO, _arena_bounds())
	if game != null and game.has_method("camera_view_rect"):
		view_rect = game.camera_view_rect()
	var min_x := view_rect.position.x + 4.0
	var min_y := view_rect.position.y + 4.0
	var max_x := view_rect.end.x - 4.0
	var max_y := view_rect.end.y - 4.0

	for slot in tags.keys():
		if not game.sprites.has(slot) or slot == local_slot():
			tags[slot].queue_free()
			tags.erase(slot)
	for slot in game.sprites:
		var sprite = game.sprites[slot]
		var feet = sprite.position + (Vector2(0, 17) if sprite is Sprite2D else Vector2.ZERO)
		if slot != local_slot():
			if not tags.has(slot):
				var label = Label.new()
				label.mouse_filter = Control.MOUSE_FILTER_IGNORE
				label.add_theme_font_size_override("font_size", 13)
				label.add_theme_color_override("font_color", Color(SLOT_COLORS[clampi(int(slot) - 1, 0, 3)]))
				label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
				label.add_theme_constant_override("shadow_offset_x", 1)
				label.add_theme_constant_override("shadow_offset_y", 1)
				label.z_index = 15
				game.add_child(label)
				tags[slot] = label
			var label = tags[slot]
			label.visible = true
			label.text = display_name(slot)
			label.reset_size()
			label.position = Vector2(clampf(feet.x - label.size.x / 2, min_x, maxf(min_x, max_x - label.size.x)), feet.y - 92)
		if bubbles.has(slot):
			var bubble = bubbles[slot].node
			bubble.visible = true
			bubble.reset_size()
			bubble.position = Vector2(
				clampf(feet.x - bubble.size.x / 2, min_x, maxf(min_x, max_x - bubble.size.x)),
				clampf(feet.y - 102 - bubble.size.y, min_y, maxf(min_y, max_y - bubble.size.y - SpeechBubble.TAIL_LENGTH))
			)
	for slot in bubbles.keys():
		if now_ms() >= bubbles[slot].until or not game.sprites.has(slot):
			bubbles[slot].node.queue_free()
			bubbles.erase(slot)

	var occupied: Array[Rect2] = []
	var slots = bubbles.keys()
	slots.sort()
	for slot in slots:
		var bubble = bubbles[slot].node
		var rect = bubble.footprint()
		for other in occupied:
			if not rect.grow(4).intersects(other):
				continue
			var options = [
				Vector2(rect.position.x, other.position.y - rect.size.y - 8),
				Vector2(other.end.x + 8, rect.position.y),
				Vector2(other.position.x - rect.size.x - 8, rect.position.y),
			]
			var best = rect.position
			var distance = INF
			for option in options:
				if option.x < min_x or option.y < min_y or option.x + rect.size.x > max_x:
					continue
				var candidate = Rect2(option, rect.size)
				if candidate.grow(4).intersects(other):
					continue
				var delta = rect.position.distance_squared_to(option)
				if delta < distance:
					best = option
					distance = delta
			bubble.position = best
			rect.position = best
		occupied.append(rect)
		var sprite = game.sprites[slot]
		var feet = sprite.position + (Vector2(0, 17) if sprite is Sprite2D else Vector2.ZERO)
		bubble.point_to(feet + Vector2(0, -76) - bubble.position)


func _process(_dt) -> void:
	update_positions()


func publish_observation() -> void:
	if observer != null:
		observer.publish(JSON.stringify({
			"localSlot": local_slot(),
			"names": [display_name(1), display_name(2), display_name(3), display_name(4)],
			"messages": history,
			"composing": composing,
			"available": available(),
		}))
