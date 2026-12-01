extends Node

## Gestionnaire multijoueur P2P — WebRTC+STUN (Internet) / ENet (LAN) + pooling.

signal room_created(code: String, room: Dictionary)
signal room_joined(code: String, room: Dictionary)
signal room_left
signal room_closed(room_code: String, reason: String)
signal room_updated(room: Dictionary)
signal lobby_rooms_updated(rooms: Array)
signal p2p_connected(peer_id: int)
signal p2p_disconnected(peer_id: int)
signal p2p_host_started(address: String)
signal p2p_error(message: String)
signal game_started(game_id: String, state: Dictionary)
signal game_state_received(state: Dictionary)
signal log_entry_received(entry: Dictionary)
signal dice_result_received(result: Dictionary, formatted: String)
signal map_op_received(map_id: String, op: Dictionary)
signal map_op_rejected(map_id: String, op: Dictionary, sender_player_id: String)

const ENET_PORT := 7777
const SETTINGS_PATH := "user://multiplayer_settings.cfg"
const WebRTCP2PScript := preload("res://scripts/multiplayer/webrtc_p2p.gd")

@export var pooling_url: String = "ws://127.0.0.1:8080"
@export var player_name: String = "Joueur"
@export var player_role: String = "player"  ## "gm" (MJ) ou "player" (joueur)
## auto = WebRTC+STUN (défaut) ; webrtc / enet forcent le transport.
@export var p2p_transport: String = "auto"
## Force 127.0.0.1 pour une table locale ENet sur la même machine.
var force_loopback_p2p: bool = false

var player_id: String = ""
var room_code: String = ""
var last_room_code: String = ""
var current_room: Dictionary = {}
var is_room_host: bool = false
var is_gm: bool = false
var p2p_host_address: String = ""
var lobby_rooms: Array = []
var ice_servers: Array = []

var _socket: WebSocketPeer = WebSocketPeer.new()
var _is_pooling_connected: bool = false
var _enet_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
var _webrtc: RefCounted = null ## WebRTCP2P
var _is_p2p_active: bool = false
var _transport_active: String = "" ## "webrtc" | "enet"

## Délai avant de considérer une requête pooling sans réponse (secondes).
const REQUEST_TIMEOUT := 8.0

## Marge de sécurité sous laquelle un ticket de session est considéré expiré (ms).
const TICKET_MARGIN_MS := 5000.0

## Codes d'erreur du protocole v2 → texte joueur.
const POOLING_ERRORS := {
	"BAD_JSON": "Message réseau invalide.",
	"UNKNOWN_TYPE": "Requête inconnue du serveur.",
	"INVALID_PAYLOAD": "Données de requête invalides.",
	"RATE_LIMITED": "Trop de requêtes — patientez un instant.",
	"GM_ONLY": "Seul le MJ peut faire cela.",
	"JOIN_FAILED": "Impossible de rejoindre la partie.",
	"ROOM_FULL": "La partie est complète.",
	"ROOM_NOT_FOUND": "Partie introuvable — vérifiez le code.",
	"NOT_IN_ROOM": "Vous n'êtes dans aucune partie.",
	"TARGET_NOT_FOUND": "Joueur introuvable.",
	"TICKET_INVALID": "Session expirée — reconnectez-vous.",
	"TICKET_EXPIRED": "Session expirée — reconnectez-vous.",
	"ALREADY_IN_ROOM": "Vous êtes déjà dans une partie.",
	"INTERNAL": "Erreur interne du serveur.",
}

## Ticket de reprise remis par le serveur de pooling (identité + salon).
var session_ticket: String = ""
var session_ticket_expires_at: float = 0.0
## Version du protocole annoncée par le serveur (0 = pas de serveur v2).
var protocol_version: int = 0

var _req_counter: int = 0
## req_id → { "type": String, "at": int, "deadline": int } (millisecondes moteur).
var _pending_requests: Dictionary = {}

func _ready() -> void:
	load_settings()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		_apply_profile_role_default()
		return
	pooling_url = str(cfg.get_value("multiplayer", "pooling_url", pooling_url))
	player_name = str(cfg.get_value("multiplayer", "player_name", player_name))
	player_role = str(cfg.get_value("multiplayer", "player_role", player_role))
	p2p_transport = str(cfg.get_value("multiplayer", "p2p_transport", p2p_transport))
	last_room_code = str(cfg.get_value("multiplayer", "last_room_code", last_room_code))
	session_ticket = str(cfg.get_value("multiplayer", "session_ticket", session_ticket))
	session_ticket_expires_at = float(
		cfg.get_value("multiplayer", "session_ticket_expires_at", session_ticket_expires_at)
	)
	_normalize_player_role()

func _apply_profile_role_default() -> void:
	var user_dir := OS.get_user_data_dir()
	if user_dir.contains("OpenQuest_MJ"):
		player_role = "gm"
	elif user_dir.contains("OpenQuest_Player"):
		player_role = "player"

func _normalize_player_role() -> void:
	if player_role == "gm" or player_role == "player":
		return
	_apply_profile_role_default()
	save_settings()

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("multiplayer", "pooling_url", pooling_url)
	cfg.set_value("multiplayer", "player_name", player_name)
	cfg.set_value("multiplayer", "player_role", player_role)
	cfg.set_value("multiplayer", "p2p_transport", p2p_transport)
	if not last_room_code.is_empty():
		cfg.set_value("multiplayer", "last_room_code", last_room_code)
	if not session_ticket.is_empty():
		cfg.set_value("multiplayer", "session_ticket", session_ticket)
		cfg.set_value("multiplayer", "session_ticket_expires_at", session_ticket_expires_at)
	cfg.save(SETTINGS_PATH)

func set_player_role(role: String) -> void:
	player_role = "gm" if role == "gm" else "player"
	save_settings()

func is_mj() -> bool:
	return player_role == "gm"

func is_game_master() -> bool:
	return is_gm

func connect_pooling(url: String = "", name: String = "") -> void:
	if not url.is_empty():
		pooling_url = url.strip_edges()
	if not name.is_empty():
		player_name = name.strip_edges()
	save_settings()
	disconnect_pooling()
	_socket = WebSocketPeer.new()
	var err := _socket.connect_to_url(pooling_url)
	if err != OK:
		p2p_error.emit("Connexion pooling impossible (%s)" % pooling_url)

func disconnect_pooling() -> void:
	if _is_pooling_connected:
		leave_room()
		_socket.close()
		_is_pooling_connected = false
	stop_p2p()

func is_pooling_connected() -> bool:
	return _is_pooling_connected

func is_in_room() -> bool:
	return not room_code.is_empty()

func is_p2p_active() -> bool:
	return _is_p2p_active

func is_p2p_host() -> bool:
	return is_room_host and _is_p2p_active and multiplayer.is_server()

func get_p2p_transport() -> String:
	return _transport_active

func get_room_players() -> Array:
	return current_room.get("players", [])

func _wants_webrtc() -> bool:
	var mode := p2p_transport.strip_edges().to_lower()
	if mode == "enet":
		return false
	if mode == "webrtc":
		return true
	# auto : WebRTC sauf si on force explicitement le LAN ENet loopback.
	return not force_loopback_p2p

func _is_webrtc_address(address: String) -> bool:
	var a := address.strip_edges().to_lower()
	return a == "webrtc" or a.begins_with("webrtc:")

func start_p2p_host() -> bool:
	stop_p2p()
	if _wants_webrtc():
		if _start_webrtc_host():
			return true
		var forced := p2p_transport.strip_edges().to_lower() == "webrtc"
		if forced:
			p2p_error.emit("WebRTC indisponible (transport forcé, pas de repli ENet).")
			return false
		push_warning("[P2P] WebRTC indisponible — repli ENet LAN")
	return _start_enet_host()

func connect_p2p(address: String = "") -> bool:
	var target := address if not address.is_empty() else p2p_host_address
	stop_p2p()
	# WebRTC si demandé / annoncé, sinon ENet sur IP:port.
	if _is_webrtc_address(target) or (target.is_empty() and _wants_webrtc()) or (
		_wants_webrtc() and (target.is_empty() or _is_webrtc_address(target))
	):
		return _start_webrtc_client()
	if target.is_empty():
		p2p_error.emit("Aucune adresse P2P disponible.")
		return false
	if _wants_webrtc() and not target.contains(":"):
		# Annonce ambiguë → tenter WebRTC
		return _start_webrtc_client()
	return _start_enet_client(target)

func _start_webrtc_host() -> bool:
	_webrtc = WebRTCP2PScript.new()
	if not ice_servers.is_empty():
		_webrtc.configure_ice(ice_servers)
	_webrtc.signal_out.connect(_on_webrtc_signal_out)
	_webrtc.error.connect(func(msg: String): p2p_error.emit(msg))
	var err: Error = _webrtc.start_host()
	if err != OK:
		_webrtc = null
		return false
	multiplayer.multiplayer_peer = _webrtc.get_multiplayer_peer()
	_is_p2p_active = true
	_transport_active = "webrtc"
	p2p_host_address = "webrtc"
	print("[P2P] host started transport=webrtc address=webrtc")
	_send({ "type": "set_p2p_host", "address": p2p_host_address })
	p2p_host_started.emit(p2p_host_address)
	return true

func _start_webrtc_client() -> bool:
	var host_id := str(current_room.get("hostId", current_room.get("gmId", "")))
	if host_id.is_empty():
		p2p_error.emit("Hôte WebRTC introuvable dans le salon.")
		return false
	_webrtc = WebRTCP2PScript.new()
	if not ice_servers.is_empty():
		_webrtc.configure_ice(ice_servers)
	_webrtc.signal_out.connect(_on_webrtc_signal_out)
	_webrtc.error.connect(func(msg: String): p2p_error.emit(msg))
	_webrtc.peer_ready.connect(_on_webrtc_peer_ready)
	_webrtc.start_client_request(host_id)
	_is_p2p_active = true
	_transport_active = "webrtc"
	return true

func _on_webrtc_peer_ready() -> void:
	if _webrtc == null:
		return
	var peer = _webrtc.get_multiplayer_peer()
	if peer != null:
		multiplayer.multiplayer_peer = peer
		request_state_resync_from_host.call_deferred()

func _on_webrtc_signal_out(target_player_id: String, signal_type: String, payload: Dictionary) -> void:
	_send({
		"type": "signal",
		"targetPlayerId": target_player_id,
		"signalType": signal_type,
		"payload": payload,
	})

func _start_enet_host() -> bool:
	var err := _enet_peer.create_server(ENET_PORT, 8)
	if err != OK:
		p2p_error.emit("Impossible de démarrer l'hôte ENet (port %d)" % ENET_PORT)
		return false
	multiplayer.multiplayer_peer = _enet_peer
	_is_p2p_active = true
	_transport_active = "enet"
	var address := _detect_local_ip()
	p2p_host_address = "%s:%d" % [address, ENET_PORT]
	print("[P2P] host started transport=enet address=%s" % p2p_host_address)
	_send({ "type": "set_p2p_host", "address": p2p_host_address })
	p2p_host_started.emit(p2p_host_address)
	return true

func _start_enet_client(target: String) -> bool:
	var host := target
	var port := ENET_PORT
	if ":" in target:
		var parts := target.split(":")
		host = parts[0]
		port = int(parts[1])
	var err := _enet_peer.create_client(host, port)
	if err != OK:
		p2p_error.emit("Connexion ENet impossible (%s:%d)" % [host, port])
		return false
	multiplayer.multiplayer_peer = _enet_peer
	_is_p2p_active = true
	_transport_active = "enet"
	return true

func stop_p2p() -> void:
	if _webrtc != null:
		_webrtc.stop()
		_webrtc = null
	if _is_p2p_active:
		multiplayer.multiplayer_peer = null
		_enet_peer = ENetMultiplayerPeer.new()
		_is_p2p_active = false
		_transport_active = ""

func get_my_party_member(state: Dictionary) -> Dictionary:
	for member in state.get("party", []):
		if member.get("clientId", "") == player_id:
			return member
	return {}

func create_room(room_name: String = "") -> void:
	if not is_mj():
		p2p_error.emit("Seul le MJ peut créer une partie.")
		return
	_send_request("create_room", {
		"role": "gm",
		"roomName": room_name if not room_name.is_empty() else "Partie de %s" % player_name,
	})

func join_room(code: String) -> void:
	var normalized := code.strip_edges()
	last_room_code = normalized
	save_settings()
	_send_request("join_room", { "code": normalized })

func rejoin_room() -> void:
	if last_room_code.is_empty():
		p2p_error.emit("Aucun salon mémorisé pour reconnexion.")
		return
	_send_request("rejoin_room", { "code": last_room_code })

func leave_room() -> void:
	if is_in_room():
		_send({ "type": "leave_room" })
	clear_session_ticket()
	_reset_room_state()
	room_left.emit()

func _reset_room_state() -> void:
	room_code = ""
	current_room = {}
	is_room_host = false
	is_gm = false
	p2p_host_address = ""
	stop_p2p()

func register_character(character: Dictionary) -> void:
	_send_request("register_character", { "character": character })

func list_rooms() -> void:
	_send_request("list_rooms")

# ---------------------------------------------------------------------------
# Protocole pooling v2 : corrélation req_id, tickets de session, erreurs typées
# ---------------------------------------------------------------------------

## Prochain identifiant de requête (unique par session de pooling).
func _next_req_id() -> String:
	_req_counter += 1
	var prefix := player_id.left(8) if not player_id.is_empty() else "local"
	return "%s-%d" % [prefix, _req_counter]

## Envoie une requête corrélée et mémorise son échéance.
## Retourne le `req_id`, ou "" si le pooling n'est pas connecté.
func _send_request(type: String, data: Dictionary = {}) -> String:
	if not _is_pooling_connected:
		return ""
	var req_id := _next_req_id()
	var payload := data.duplicate()
	payload["type"] = type
	payload["req_id"] = req_id
	_send(payload)
	_track_request(req_id, type)
	return req_id

func _track_request(req_id: String, type: String, now_ms: int = -1) -> void:
	var now := Time.get_ticks_msec() if now_ms < 0 else now_ms
	_pending_requests[req_id] = {
		"type": type,
		"at": now,
		"deadline": now + int(REQUEST_TIMEOUT * 1000.0),
	}

## Nombre de requêtes en attente de réponse (tests / debug).
func pending_request_count() -> int:
	return _pending_requests.size()

## Purge les requêtes sans réponse ; émet une erreur par requête expirée.
func _expire_pending(now_ms: int = -1) -> int:
	var now := Time.get_ticks_msec() if now_ms < 0 else now_ms
	var expired: Array = []
	for req_id in _pending_requests.keys():
		if now >= int(_pending_requests[req_id]["deadline"]):
			expired.append(req_id)
	for req_id in expired:
		var pending: Dictionary = _pending_requests[req_id]
		_pending_requests.erase(req_id)
		p2p_error.emit(
			"Pas de réponse du serveur pour « %s » (requête %s)." % [
				str(pending.get("type", "?")), req_id,
			]
		)
	return expired.size()

## Marque une requête comme répondue (le serveur renvoie son req_id).
func _resolve_request(req_id: String) -> void:
	if not req_id.is_empty():
		_pending_requests.erase(req_id)

## Texte joueur correspondant à un code d'erreur serveur.
func _pooling_error_text(code: String, fallback: String) -> String:
	var text := str(POOLING_ERRORS.get(code, ""))
	return fallback if text.is_empty() else text

func store_session_ticket(ticket: String, expires_at: float, persist: bool = true) -> void:
	session_ticket = ticket.strip_edges()
	session_ticket_expires_at = expires_at
	if persist:
		save_settings()

func has_valid_session_ticket(now_unix: float = -1.0) -> bool:
	if session_ticket.is_empty():
		return false
	var now_ms := (
		now_unix * 1000.0 if now_unix >= 0.0 else Time.get_unix_time_from_system() * 1000.0
	)
	return now_ms < session_ticket_expires_at - TICKET_MARGIN_MS

func clear_session_ticket() -> void:
	session_ticket = ""
	session_ticket_expires_at = 0.0

# --- API client Phase 3 ---

func client_request_start_game(
	scenario_id: String,
	party: Array,
	mode: String,
	gm_type: String,
	quest_format: String,
	party_size: int,
	map_ids: Array = []
) -> void:
	if not is_p2p_active():
		p2p_error.emit("P2P non actif — rejoignez un salon d'abord.")
		return
	if is_p2p_host():
		_host_start_game(scenario_id, party, mode, gm_type, quest_format, party_size, map_ids)
	else:
		request_start_game.rpc_id(1, scenario_id, party, mode, gm_type, quest_format, party_size, map_ids, player_id)

func client_submit_action(action_text: String) -> void:
	if not is_p2p_active():
		return
	if is_p2p_host():
		_host_process_action(action_text, player_id)
	else:
		submit_action.rpc_id(1, action_text, player_id)

func client_request_dice_roll(formula: String) -> void:
	if not is_p2p_active():
		return
	if is_p2p_host():
		_host_process_dice_roll(formula, player_id)
	else:
		request_dice_roll.rpc_id(1, formula, player_id)

func client_advance_scene() -> void:
	if not is_p2p_host():
		return
	if GameData.advance_scene():
		broadcast_state()

func client_go_to_scene(scene_id: String, reason: String = "") -> void:
	if not is_p2p_host():
		return
	if GameData.go_to_scene(scene_id, reason):
		broadcast_state()

func client_complete_scenario(reason: String = "") -> void:
	if not is_p2p_host():
		return
	GameData.complete_scenario(reason)
	broadcast_state()

func client_advance_turn() -> void:
	if not is_p2p_active():
		return
	if is_p2p_host():
		_host_advance_turn()
	else:
		request_advance_turn.rpc_id(1, player_id)

func _host_advance_turn() -> void:
	if not is_p2p_host() or GameData.active_game.is_empty():
		return
	GameData.advance_player_turn()
	broadcast_state()

func client_gm_broadcast(author: String, text: String, log_type: String = "gm") -> void:
	if not is_p2p_active():
		return
	if is_p2p_host():
		_host_gm_broadcast(author, text, log_type)
	else:
		gm_broadcast.rpc_id(1, author, text, log_type, player_id)

func _host_gm_broadcast(author: String, text: String, log_type: String) -> void:
	if not is_p2p_host() or GameData.active_game.is_empty():
		return
	GameData.add_log_entry(author, text, log_type)
	GameData.set_waiting_for_gm(false)
	broadcast_state()

func broadcast_state() -> void:
	if not is_p2p_host() or GameData.active_game.is_empty():
		return
	var state := GameData.active_game.duplicate(true)
	sync_game_state.rpc(state)

func _process(delta: float) -> void:
	_flush_pending_save(delta)
	_socket.poll()
	if _webrtc != null:
		_webrtc.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _is_pooling_connected:
				_is_pooling_connected = true
				_send_request("register_player", { "playerName": player_name })
			_expire_pending()
			_handle_incoming()
		WebSocketPeer.STATE_CLOSED:
			if _is_pooling_connected:
				_is_pooling_connected = false

# ---------------------------------------------------------------------------
# Sauvegarde étagée (P0.2) — `saved_games.json` est un snapshot complet :
# l'écrire à CHAQUE op de carte ou entrée de journal est un I/O inutile et un
# risque de corruption. Les mutations fréquentes sont ratissées au plus une fois
# par seconde ; `_exit_tree` vide la file pour ne rien perdre à la fermeture.
# Les moments structurants (création de partie, fin de partie) restent immédiats.
# ---------------------------------------------------------------------------
const SAVE_THROTTLE_SEC := 1.0

var _save_pending := false
var _save_elapsed := 0.0

func _queue_save() -> void:
	_save_pending = true

func _flush_pending_save(delta: float) -> void:
	if not _save_pending:
		return
	_save_elapsed += delta
	if _save_elapsed < SAVE_THROTTLE_SEC:
		return
	_save_pending = false
	_save_elapsed = 0.0
	GameData.save_active_game()

func _exit_tree() -> void:
	if _save_pending:
		_save_pending = false
		GameData.save_active_game()

func _send(data: Dictionary) -> void:
	if not _is_pooling_connected:
		return
	_socket.send_text(JSON.stringify(data))

func _handle_incoming() -> void:
	while _socket.get_available_packet_count() > 0:
		var raw := _socket.get_packet().get_string_from_utf8()
		var data = JSON.parse_string(raw)
		if typeof(data) != TYPE_DICTIONARY:
			continue
		_handle_message(data)

func _handle_message(data: Dictionary) -> void:
	# Protocole pooling v2 : le serveur échoie le `req_id` de la requête sur
	# TOUTE réponse (`withReqId()` côté serveur — `server/src/pooling/server.ts`),
	# succès comme erreur. On résout donc la requête dès la réception, AVANT le
	# dispatch : sinon un succès laisse son entrée dans `_pending_requests`, qui
	# expirerait en faux « Pas de réponse du serveur » après REQUEST_TIMEOUT
	# (8 s) — et les entrées s'accumuleraient (fuite). Résolu avant le `match`
	# pour couvrir aussi les branches à retour anticipé (ex. `room_update` vide).
	_resolve_request(str(data.get("req_id", "")))
	match data.get("type", ""):
		"welcome":
			player_id = data.get("playerId", "")
			protocol_version = int(data.get("protocol", protocol_version))
			if data.get("iceServers") is Array and not data["iceServers"].is_empty():
				ice_servers = data["iceServers"]
			# Reprise de session : le serveur nous rendra identité + place si le
			# ticket est encore valide (voir `session_ticket`/`resumed`).
			if has_valid_session_ticket():
				_send_request("resume_session", { "ticket": session_ticket })
		"lobby_update":
			lobby_rooms = data.get("rooms", [])
			lobby_rooms_updated.emit(lobby_rooms)
		"room_update":
			var room: Dictionary = data.get("room", {})
			if room.is_empty() or room.get("code", "").is_empty():
				return
			current_room = room
			room_code = room.get("code", "")
			last_room_code = room_code
			save_settings()
			is_room_host = room.get("hostId", "") == player_id
			is_gm = room.get("gmId", "") == player_id
			p2p_host_address = room.get("p2pHost", "") if room.get("p2pHost") else ""
			room_updated.emit(room)
			if is_gm and not _is_p2p_active:
				start_p2p_host()
			elif not is_gm and not _is_p2p_active:
				if _is_webrtc_address(p2p_host_address) or (
					p2p_host_address.is_empty() and _wants_webrtc()
				):
					connect_p2p("webrtc")
				elif not p2p_host_address.is_empty():
					connect_p2p(p2p_host_address)
		"room_closed":
			var closed_code: String = data.get("roomCode", room_code)
			var reason: String = data.get("reason", "gm_left")
			clear_session_ticket()
			_reset_room_state()
			room_closed.emit(closed_code, reason)
		"session_ticket":
			store_session_ticket(
				str(data.get("ticket", "")),
				float(data.get("expiresAt", 0.0))
			)
		"resumed":
			player_id = str(data.get("playerId", player_id))
			var resumed_room = data.get("room", null)
			if resumed_room is Dictionary and not (resumed_room as Dictionary).is_empty():
				var room: Dictionary = resumed_room
				current_room = room
				room_code = str(room.get("code", ""))
				last_room_code = room_code
				is_room_host = str(room.get("hostId", "")) == player_id
				is_gm = str(room.get("gmId", "")) == player_id
				p2p_host_address = str(room.get("p2pHost", "")) if room.get("p2pHost") else ""
				room_updated.emit(room)
				room_joined.emit(room_code, room)
				if not is_gm and not _is_p2p_active:
					if _is_webrtc_address(p2p_host_address) or (
						p2p_host_address.is_empty() and _wants_webrtc()
					):
						connect_p2p("webrtc")
					elif not p2p_host_address.is_empty():
						connect_p2p(p2p_host_address)
				request_state_resync_from_host.call_deferred()
		"host_assigned":
			is_room_host = data.get("hostId", "") == player_id
			is_gm = is_room_host
			p2p_host_address = data.get("p2pHost", "") if data.get("p2pHost") else p2p_host_address
			if is_gm and not _is_p2p_active:
				start_p2p_host()
		"signal":
			if _webrtc != null:
				_webrtc.handle_signal(
					str(data.get("fromPlayerId", "")),
					str(data.get("signalType", "")),
					data.get("payload", {})
				)
		"player_joined", "player_left":
			if is_in_room():
				pass
			list_rooms()
		"error":
			var code := str(data.get("code", ""))
			# La requête (si req_id) est déjà résolue en tête de `_handle_message`.
			p2p_error.emit(_pooling_error_text(code, str(data.get("message", "Erreur réseau"))))

func _on_room_created_side_effects(room: Dictionary) -> void:
	room_code = room.get("code", "")
	current_room = room
	is_room_host = true
	room_created.emit(room_code, room)

func _on_room_joined_side_effects(room: Dictionary) -> void:
	room_code = room.get("code", "")
	current_room = room
	is_room_host = room.get("hostId", "") == player_id
	room_joined.emit(room_code, room)

func _detect_local_ip() -> String:
	# Même machine / URL loopback → forcer 127.0.0.1 (évite VPN / mauvaise NIC).
	if force_loopback_p2p or pooling_url.contains("127.0.0.1") or pooling_url.contains("localhost"):
		return "127.0.0.1"
	var addresses := IP.get_local_addresses()
	for addr in addresses:
		if addr.begins_with("192.168.") or addr.begins_with("10."):
			return addr
	for addr in addresses:
		if not addr.begins_with("127.") and addr.find(":") == -1:
			return addr
	return "127.0.0.1"

func _on_peer_connected(peer_id: int) -> void:
	p2p_connected.emit(peer_id)

func _on_peer_disconnected(peer_id: int) -> void:
	p2p_disconnected.emit(peer_id)

func _on_connected_to_server() -> void:
	p2p_connected.emit(multiplayer.get_unique_id())
	request_state_resync_from_host.call_deferred()

func _on_connection_failed() -> void:
	p2p_error.emit("Connexion P2P ENet échouée.")
	stop_p2p()

func _on_server_disconnected() -> void:
	stop_p2p()

# --- Logique hôte Phase 3 ---

func _host_start_game(
	scenario_id: String,
	party: Array,
	mode: String,
	gm_type: String,
	quest_format: String,
	_party_size: int,
	map_ids: Array = []
) -> void:
	if not is_p2p_host():
		return
	var final_party := _merge_party_with_room(party)
	var created := GameData.create_new_game(scenario_id, mode, gm_type, quest_format, final_party, map_ids)
	if created.is_empty():
		p2p_error.emit("Impossible de lancer : une partie exige au moins une carte.")
		return
	if gm_type == "human":
		GameData.active_game["gmName"] = player_name if not player_name.is_empty() else "MJ"
		GameData.active_game["waitingForGm"] = false
		GameData.save_active_game()
	var state := GameData.active_game.duplicate(true)
	sync_game_state.rpc(state)
	game_started.emit(state.get("id", ""), state)

func _merge_party_with_room(host_party: Array) -> Array:
	if host_party.is_empty():
		return _build_party_from_room()
	var merged: Array = host_party.duplicate(true)
	var seen_ids: Dictionary = {}
	for m in merged:
		var mid := str(m.get("id", ""))
		if not mid.is_empty():
			seen_ids[mid] = true
	for room_player in get_room_players():
		var pid: String = room_player.get("playerId", "")
		if room_player.get("isGm", false):
			continue
		var raw_char = room_player.get("character", {})
		var char_data: Dictionary = raw_char if raw_char is Dictionary else {}
		if char_data.is_empty():
			continue
		var already := false
		for m in merged:
			if m.get("clientId", "") == pid:
				already = true
				break
		var cid := str(char_data.get("id", ""))
		if not cid.is_empty() and seen_ids.has(cid):
			# Même fiche déjà prise : clone avec id unique pour ce client.
			var member_dup: Dictionary = char_data.duplicate(true)
			member_dup["id"] = "%s-%s" % [cid, str(pid).substr(0, 8)]
			member_dup["isPlayer"] = true
			member_dup["isHuman"] = true
			member_dup["isBot"] = false
			member_dup["clientId"] = pid
			seen_ids[str(member_dup["id"])] = true
			merged.append(member_dup)
			continue
		if already:
			continue
		var member: Dictionary = char_data.duplicate(true)
		member["isPlayer"] = true
		member["isHuman"] = true
		member["isBot"] = false
		member["clientId"] = pid
		if not cid.is_empty():
			seen_ids[cid] = true
		merged.append(member)
	# Retire les humains fantômes sans clientId réseau (ex. vieux Kael injecté).
	if is_p2p_active():
		var cleaned: Array = []
		for m in merged:
			if bool(m.get("isHuman", false)) and not bool(m.get("isBot", false)):
				if str(m.get("clientId", "")).is_empty() or str(m.get("clientId", "")).begins_with("joueur-"):
					# IDs locaux de démo : invalides en P2P.
					if not get_room_players().is_empty():
						continue
			cleaned.append(m)
		if not cleaned.is_empty():
			merged = cleaned
	return merged

func _build_party_from_room() -> Array:
	var party: Array = []
	for room_player in get_room_players():
		if room_player.get("isGm", false):
			continue
		var raw_char = room_player.get("character", {})
		var char_data: Dictionary = raw_char if raw_char is Dictionary else {}
		var member: Dictionary
		if char_data.is_empty():
			# Joueur connecté sans fiche enregistrée : héros vierge nommé d'après
			# son pseudo — sinon il reste invisible dans le groupe (« Groupe 0 »).
			member = GameData.create_blank_character()
			member["name"] = str(room_player.get("playerName", "Joueur")).strip_edges()
		else:
			member = char_data.duplicate(true)
		member["isPlayer"] = true
		member["isHuman"] = true
		member["isBot"] = false
		member["clientId"] = room_player.get("playerId", "")
		party.append(member)
	if party.is_empty() and not is_mj():
		var fallback := GameData.create_blank_character()
		fallback["name"] = player_name
		fallback["isPlayer"] = true
		fallback["isHuman"] = true
		fallback["isBot"] = false
		fallback["clientId"] = player_id
		party.append(fallback)
	return party

func _resolve_player_name(sender_player_id: String) -> String:
	for room_player in get_room_players():
		if room_player.get("playerId", "") == sender_player_id:
			var char_data = room_player.get("character")
			if char_data is Dictionary and not char_data.is_empty():
				return char_data.get("name", room_player.get("playerName", "Joueur"))
			return room_player.get("playerName", "Joueur")
	for member in GameData.active_game.get("party", []):
		if member.get("clientId", "") == sender_player_id:
			return member.get("name", "Joueur")
	return "Joueur"

func _host_process_action(action_text: String, sender_player_id: String) -> void:
	if not is_p2p_host() or GameData.active_game.is_empty():
		return
	if GameData.active_game.get("gmType", "ai") == "human":
		if not GameData.can_member_act(sender_player_id):
			return
	var author := _resolve_player_name(sender_player_id)
	GameData.apply_player_action(author, action_text)
	if GameData.active_game.get("gmType", "ai") == "ai":
		_host_simulate_ai_response(action_text)
	broadcast_state()

func _host_simulate_ai_response(player_action: String) -> void:
	var gm_replies := [
		"Le Maître du Jeu écoute attentivement votre décision. Les ombres s'étirent et le vent murmure...",
		"Votre initiative porte ses fruits. La situation évolue et révèle de nouveaux détails.",
		"Vous observez l'environnement avec vigilance. Quelque chose attire votre attention...",
		"Une tension palpable s'installe. Le destin semble attendre l'issue de vos choix."
	]
	var gm_text: String = str(gm_replies[randi() % gm_replies.size()]) + "\n[i]« %s »[/i]" % player_action
	GameData.add_log_entry("MJ (IA)", gm_text, "gm")

	var party: Array = GameData.active_game.get("party", [])
	var bots_in_party: Array = []
	for member in party:
		if member.get("isBot", false):
			bots_in_party.append(member)
	if not bots_in_party.is_empty():
		var bot: Dictionary = bots_in_party[randi() % bots_in_party.size()]
		var bot_replies: Array[String] = [
			"approuve votre idée et couvre vos arrières.",
			"scrute les alentours l'arme au poing.",
			"prend des notes et garde le silence.",
			"prépare un sortilège en prévision du danger."
		]
		var b_text: String = "%s %s" % [bot.get("name", "Bot"), bot_replies[randi() % bot_replies.size()]]
		GameData.add_log_entry(bot.get("name", "Bot"), b_text, "bot")

func _host_process_dice_roll(formula: String, sender_player_id: String) -> void:
	if not is_p2p_host() or GameData.active_game.is_empty():
		return
	var res := GameData.roll_dice(formula)
	if res.has("error"):
		return
	var formatted := GameData.format_dice_result(res)
	var author := _resolve_player_name(sender_player_id)
	GameData.add_log_entry("Dé (%s)" % author, formatted, "dice")
	broadcast_state()
	sync_dice_result.rpc(res, formatted)

# --- RPC ENet Phase 3 ---

@rpc("any_peer", "call_remote", "reliable")
func request_start_game(
	scenario_id: String,
	party: Array,
	mode: String,
	gm_type: String,
	quest_format: String,
	party_size: int,
	map_ids: Array,
	sender_player_id: String
) -> void:
	if not is_p2p_host():
		return
	if sender_player_id != player_id and not _is_gm_peer(sender_player_id):
		return
	_host_start_game(scenario_id, party, mode, gm_type, quest_format, party_size, map_ids)

func _is_gm_peer(pid: String) -> bool:
	for room_player in get_room_players():
		if room_player.get("playerId", "") == pid and room_player.get("isGm", false):
			return true
	return pid == player_id and is_gm

@rpc("any_peer", "call_remote", "reliable")
func submit_action(action_text: String, sender_player_id: String) -> void:
	if not is_p2p_host():
		return
	_host_process_action(action_text, sender_player_id)

@rpc("any_peer", "call_remote", "reliable")
func request_dice_roll(formula: String, sender_player_id: String) -> void:
	if not is_p2p_host():
		return
	_host_process_dice_roll(formula, sender_player_id)

@rpc("any_peer", "call_remote", "reliable")
func gm_broadcast(author: String, text: String, log_type: String, sender_player_id: String) -> void:
	if not is_p2p_host():
		return
	if not _is_gm_peer(sender_player_id):
		return
	_host_gm_broadcast(author, text, log_type)

@rpc("any_peer", "call_remote", "reliable")
func request_advance_turn(sender_player_id: String) -> void:
	if not is_p2p_host():
		return
	if not _is_gm_peer(sender_player_id):
		return
	_host_advance_turn()

@rpc("authority", "call_local", "reliable")
func sync_game_state(state: Dictionary) -> void:
	var needs_launch := not GameData.has_active_game()
	GameData.apply_server_state(state)
	game_state_received.emit(state)
	if needs_launch:
		game_started.emit(state.get("id", ""), state)

@rpc("authority", "call_remote", "reliable")
func sync_log_entry(entry: Dictionary) -> void:
	if GameData.active_game.is_empty():
		return
	GameData.active_game["log"].append(entry)
	_queue_save()
	log_entry_received.emit(entry)

@rpc("authority", "call_local", "reliable")
func sync_dice_result(result: Dictionary, formatted: String) -> void:
	dice_result_received.emit(result, formatted)

# ===========================================================================
# Opérations de carte
# ===========================================================================
#
# Une opération pèse quelques dizaines d'octets, là où `broadcast_state()`
# rediffuse toute la partie. Le MJ reste seul juge de ce qui est appliqué.

## Le joueur soumet une opération au MJ.
func client_request_map_op(map_id: String, op: Dictionary) -> void:
	if not _is_p2p_active or is_p2p_host():
		return
	request_map_op.rpc_id(1, map_id, op, player_id)

## Le MJ rediffuse une opération déjà appliquée chez lui.
func host_broadcast_map_op(map_id: String, op: Dictionary) -> void:
	if not _is_p2p_active or not is_p2p_host():
		return
	sync_map_op.rpc(map_id, op)

func is_gm_peer(pid: String) -> bool:
	return _is_gm_peer(pid)

@rpc("any_peer", "call_remote", "reliable")
func request_map_op(map_id: String, op: Dictionary, sender_player_id: String) -> void:
	if not is_p2p_host():
		return
	if not GameData.can_apply_map_op(map_id, op, sender_player_id):
		map_op_rejected.emit(map_id, op, sender_player_id)
		return
	if not GameData.apply_map_op(map_id, op):
		return
	_queue_save()
	sync_map_op.rpc(map_id, op)

@rpc("authority", "call_local", "reliable")
func sync_map_op(map_id: String, op: Dictionary) -> void:
	# L'hôte a déjà appliqué l'opération avant de la diffuser.
	if not is_p2p_host():
		GameData.apply_map_op(map_id, op)
		_queue_save()
	map_op_received.emit(map_id, op)

func notify_room_created(room: Dictionary) -> void:
	_on_room_created_side_effects(room)

func notify_room_joined(room: Dictionary) -> void:
	_on_room_joined_side_effects(room)

# ---------------------------------------------------------------------------
# Resynchronisation d'état après coupure (hôte → joueur)
# ---------------------------------------------------------------------------

## Demande de resynchronisation envoyée par un joueur ; l'hôte rediffuse l'état.
@rpc("any_peer", "call_remote", "reliable")
func request_state_resync(sender_player_id: String) -> void:
	if not is_p2p_host() or GameData.active_game.is_empty():
		return
	if str(sender_player_id).is_empty():
		return
	broadcast_state()

## Côté joueur : demande au MJ l'état complet (après (re)connexion P2P).
func request_state_resync_from_host() -> bool:
	if not _is_p2p_active or is_p2p_host() or GameData.active_game.is_empty():
		return false
	if multiplayer.multiplayer_peer == null:
		return false
	request_state_resync.rpc_id(1, player_id)
	return true
