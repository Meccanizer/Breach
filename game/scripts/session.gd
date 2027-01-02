extends Node
## Playing together: hosts a game or joins one by its code, knows who is there, and starts the rounds.
## The host's game is the server. Match owns the current round and reports damage here so totals survive scene changes.

signal changed ## who is here, in which team, and their scores
signal code_made(code: String, reach: String) ## reach: how others get in, see `reach`
signal answer_made(answer: String) ## for a guest: the host has to type this in
signal joined
signal ended(why: String) ## the game with the others is over; why: for people to read
signal steam_servers_found(servers: Array)
signal profile_picture_changed(steam_id: int)
signal round_begins(round: Dictionary)

const PORT := 24565
const PORTS := 10 ## tries this many from there on
const MOST := 32
const PROTOCOL := "r14/" ## frag/flash hand grenades; voice chat; package objective; revised house loot, shotgun wall damage and wood fracture; a smoke grenade shows in the hand; playtest controls and map selection, and furniture is carried and put down
const TRY_TIME := 3.0 ## seconds for each address
const PATIENCE := 600.0 ## seconds a guest waits for the host to type in the answer
const CALL_TIME := 90.0 ## seconds the host calls out to a guest
const CALL_EVERY := 0.25
const STAY_EVERY := 12.0
const PLAY := "res://scenes/play.tscn"
const MAPS := [PLAY, "res://scenes/play_hallway.tscn"]
const MENU := "res://scenes/menu.tscn"
const WINS := 4 ## rounds a team needs to win the match
const SWAPS: Array[int] = [3, 6] ## the teams change sides after these rounds
const ATTACKERS := 0
const DEFENDERS := 1

var players := {} ## by number: {name, team}
var round := {} ## {number, dice, teams: {player: team}, practice, score}; empty while no round is on
var score := [0, 0] ## rounds won by those who attack now, and by those who defend
var stats := {} ## by player id: kills, deaths and assists across rounds
var _damaged_by := {} ## host only: set of enemy contributors for each remaining life
const NO_SCORE := {"kills": 0, "deaths": 0, "assists": 0}
var my_name := "Player"
var build := _read_build() ## a name for exactly this state of the game, made by tools/stamp.py; everyone needs the same
var code := ""
var reach := "" ## "internet"; "answer": approved guests; "vpn": shared VPN; "lan": skipped discovery; "home"; "strict": home due to router
var answer := "" ## what a guest has to send back to the host
var obeyed := false ## what the game was started with has been done
var last_words := "" ## why the last game ended, for the menu
var match_node: Node ## the round's Match, once its map is there. It has `hears`: what it understands
var only_here := false ## for tests: nobody from outside, and the router is left alone
var changes_scene := true ## tests don't
var helpers: Array = Outside.HELPERS ## tests have their own
var first_port := PORT ## tests take others, so that several can run at once
var trace_controls := "--trace-controls" in OS.get_cmdline_user_args()
var _traced_loads := {}
var _traced_phase := -1

var steam: Object
var steam_ready := false
var steam_lobby := 0
var _profile_pictures := {}
var _profile_requests := {}
var _steam_pending := ""
var _steam_target := 0
var _steam_active := false
var _steam_wait := 0.0
var _steam_list_pending := false
var _steam_list_wait := 0.0

var _secret := 0
var _addresses: Array = [] ## still to try
var _port := 0
var _wait := 0.0
var _joining := false
var _refused := ""
var _router: Thread
var _opening := false ## asks around before the port is taken
var _helper: Array = [] ## [address, port]: hears from us now and then, so that the router keeps our place
var _calls: Array = [] ## [address, port, seconds left]: guests we write to, so that the router lets them in
var _call_wait := 0.0
var _stay_wait := 0.0
var _own_port := 0 ## a guest's, the same for every try once it has sent an answer
var _host_at: Array = [] ## [address, port] of a host that has to let us in first
var _patience := 0.0
var _opened := 0 ## port on the router


func _ready() -> void:
	only_here = only_here or OS.has_environment("BREACH_QUIET") or DisplayServer.get_name() == "headless"
	var api := multiplayer as SceneMultiplayer
	api.auth_callback = _on_auth
	api.auth_timeout = 4.0
	api.server_relay = false
	api.peer_authenticating.connect(_on_authenticating)
	api.peer_connected.connect(_on_connected)
	api.peer_disconnected.connect(_on_left)
	api.peer_authentication_failed.connect(_on_left)
	api.connected_to_server.connect(_on_joined)
	api.connection_failed.connect(_try_next)
	api.server_disconnected.connect(func() -> void: leave("The host has left the game."))
	_setup_steam()


func _exit_tree() -> void:
	_close_steam() # first: the router may take seconds, and Steam shows the game as running until then
	_close_router()


func is_host() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()


func is_online() -> bool:
	return _opening or _steam_pending != "" or _steam_active or multiplayer.multiplayer_peer is ENetMultiplayerPeer


func me() -> int:
	return multiplayer.get_unique_id() if multiplayer.multiplayer_peer else 1


# --- Steam friends-only lobbies ---

func _setup_steam() -> void:
	if only_here or not Engine.has_singleton("Steam") or not ClassDB.class_exists("SteamMultiplayerPeer"):
		return
	steam = Engine.get_singleton("Steam")
	OS.set_environment("SteamAppId", "480")
	OS.set_environment("SteamGameId", "480")
	steam_ready = steam.steamInit(480, false)
	if not steam_ready:
		return
	steam.avatar_loaded.connect(_avatar_loaded)
	steam.lobby_created.connect(_steam_created)
	steam.lobby_joined.connect(_steam_joined)
	steam.join_requested.connect(_steam_invited)
	steam.lobby_match_list.connect(_steam_server_list)
	var args := OS.get_cmdline_args() + OS.get_cmdline_user_args()
	var index := args.find("+connect_lobby")
	if index >= 0 and index + 1 < args.size():
		_steam_invited.call_deferred(int(args[index + 1]), 0)


## Resolve identities from the Steam transport, never from a player-supplied profile ID.
func profile_id(id: int) -> int:
	if not steam_ready:
		return 0
	if id == me():
		return steam.getSteamID()
	if not _steam_active or not multiplayer.multiplayer_peer:
		return 0
	return multiplayer.multiplayer_peer.call("get_steam_id_for_peer_id", id)


func profile_picture(id: int) -> Texture2D:
	var account := profile_id(id)
	if account == 0:
		return null
	if not _profile_requests.has(account):
		_profile_requests[account] = true
		steam.getPlayerAvatar(2, account)
	return _profile_pictures.get(account)


func _avatar_loaded(account: int, width: int, buffer: PackedByteArray) -> void:
	if width <= 0 or width > 256 or buffer.size() != width * width * 4:
		return
	var image := Image.create_from_data(width, width, false, Image.FORMAT_RGBA8, buffer)
	_profile_pictures[account] = ImageTexture.create_from_image(image)
	profile_picture_changed.emit(account)


## Tells Steam that the game is over, so that it doesn't go on showing it as running.
func _close_steam() -> void:
	if not steam_ready:
		return
	if steam_lobby:
		steam.leaveLobby(steam_lobby)
		steam_lobby = 0
	if _steam_active and multiplayer.multiplayer_peer: # its connections need Steam to close
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_steam_active = false
	steam_ready = false
	steam.steamShutdown()


func host_steam(public := true) -> bool:
	if not steam_ready:
		return false
	leave()
	_steam_pending = "host"
	_steam_wait = 30.0
	steam.createLobby(2 if public else 1, MOST) # public or friends-only
	changed.emit()
	return true


func _steam_created(result: int, lobby_id: int) -> void:
	if _steam_pending != "host":
		if result == 1:
			steam.leaveLobby(lobby_id)
		return
	if result != 1:
		leave("Steam couldn't create the lobby. Try the code-based option.")
		return
	steam_lobby = lobby_id
	steam.setLobbyData(lobby_id, "game", "breach-prototype")
	steam.setLobbyData(lobby_id, "build", PROTOCOL + build)
	steam.setLobbyData(lobby_id, "host", _clean(my_name))
	var peer: MultiplayerPeer = ClassDB.instantiate("SteamMultiplayerPeer")
	if peer.call("create_host", 0) != OK:
		leave("Steam couldn't start the connection. Try the code-based option.")
		return
	_secret = 0
	_steam_pending = ""
	_steam_active = true
	multiplayer.multiplayer_peer = peer
	players = {1: {"name": my_name, "team": ATTACKERS}}
	reach = "steam"
	changed.emit()


func find_steam_servers() -> bool:
	if not steam_ready or _steam_list_pending:
		return false
	_steam_list_pending = true
	_steam_list_wait = 20.0
	steam.addRequestLobbyListStringFilter("game", "breach-prototype", 0)
	steam.addRequestLobbyListStringFilter("build", PROTOCOL + build, 0)
	steam.addRequestLobbyListDistanceFilter(3) # worldwide
	steam.requestLobbyList()
	return true


func _steam_server_list(lobbies: Array) -> void:
	if not _steam_list_pending:
		return
	_steam_list_pending = false
	var servers := []
	for lobby_id in lobbies:
		if steam.getLobbyData(lobby_id, "game") == "breach-prototype" and steam.getLobbyData(lobby_id, "build") == PROTOCOL + build:
			servers.append({"id": lobby_id, "host": _clean(steam.getLobbyData(lobby_id, "host")), "players": steam.getNumLobbyMembers(lobby_id), "limit": steam.getLobbyMemberLimit(lobby_id)})
	steam_servers_found.emit(servers)


func join_steam(lobby_id: int) -> void:
	_steam_invited(lobby_id, 0)


func invite_steam() -> void:
	if steam_ready and steam_lobby and _steam_active and is_host():
		steam.activateGameOverlayInviteDialog(steam_lobby)


func _steam_invited(lobby_id: int, _friend_id: int) -> void:
	if not steam_ready or lobby_id == 0 or (steam_lobby == lobby_id and _steam_active):
		return
	leave()
	_steam_pending = "join"
	_steam_target = lobby_id
	_steam_wait = 30.0
	steam.joinLobby(lobby_id)
	changed.emit()


func _steam_joined(lobby_id: int, _permissions: int, _locked: bool, response: int) -> void:
	if _steam_pending == "host" or (_steam_active and lobby_id == steam_lobby):
		return
	if _steam_pending != "join" or lobby_id != _steam_target:
		if response == 1 and lobby_id != steam_lobby:
			steam.leaveLobby(lobby_id)
		return
	if response != 1:
		leave("Couldn't join the Steam lobby. Ask for another invite or use a code.")
		return
	steam_lobby = lobby_id
	if steam.getLobbyData(lobby_id, "game") != "breach-prototype" or steam.getLobbyData(lobby_id, "build") != PROTOCOL + build:
		leave("This Steam lobby is for another game or build of Breach.")
		return
	var owner: int = steam.getLobbyOwner(lobby_id)
	var peer: MultiplayerPeer = ClassDB.instantiate("SteamMultiplayerPeer")
	if owner == 0 or peer.call("create_client", owner, 0) != OK:
		leave("Couldn't connect through Steam. Try the code-based option.")
		return
	_secret = 0
	_refused = ""
	_steam_pending = ""
	_steam_active = true
	_steam_wait = 30.0
	multiplayer.multiplayer_peer = peer
	changed.emit()


# --- hosting ---

## Opens a game for others. Skip discovery for a LAN or shared VPN invite.
func host(skip_router := false) -> bool:
	leave()
	var peer := ENetMultiplayerPeer.new()
	if only_here:
		peer.set_bind_ip("127.0.0.1")
	for i in PORTS:
		if peer.create_server(first_port + i, MOST - 1) == OK:
			_port = first_port + i
			break
		peer = ENetMultiplayerPeer.new()
		if only_here:
			peer.set_bind_ip("127.0.0.1")
	if peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return false
	_secret = randi_range(1, JoinCode.NEEDS_ANSWER - 1)
	players = {1: {"name": my_name, "team": ATTACKERS}}
	if only_here or skip_router:
		# Keep the bound socket. No STUN, UPnP, or discovery thread.
		var addresses := PackedStringArray() if only_here else IP.get_local_addresses()
		var home := "127.0.0.1" if only_here else _home_address(addresses)
		var virtual := _virtual_address(addresses)
		if not home and not virtual:
			peer.close()
			leave("No LAN or VPN address found. Connect to a network or uncheck Skip router check.")
			return false
		multiplayer.multiplayer_peer = peer
		_show_code(home, virtual, _port, "vpn" if virtual else "lan")
		changed.emit()
	else:
		peer.close() # the port has to be free to ask how it looks from outside
		_opening = true
		changed.emit()
		_router = Thread.new()
		_router.start(_find_ways.bind(_port))
	return true


func _open(port: int) -> void:
	if not _opening:
		return
	_opening = false
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(port, MOST - 1) != OK:
		leave("Hosting didn't work: another program has taken the port.")
		return
	multiplayer.multiplayer_peer = peer


## Alone, with the same rules as together.
func practice(team: int) -> void:
	leave()
	players = {1: {"name": my_name, "team": team}}
	begin_round(true)


## Runs on its own thread, since each question can take seconds: how do we look from outside, and does the router let friends in?
func _find_ways(port: int) -> void:
	var seen := Outside.ask(port, helpers)
	_open.call_deferred(port)
	var home := _home_address(IP.get_local_addresses())
	var internet := ""
	var router := UPNP.new()
	if router.discover(2000, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS and router.get_gateway() and router.get_gateway().is_valid_gateway():
		if router.get_gateway().igd_our_addr:
			home = router.get_gateway().igd_our_addr
		if router.add_port_mapping(port, port, "Game", "UDP", 0) == UPNP.UPNP_RESULT_SUCCESS:
			_opened = port
			internet = router.query_external_address()
	var virtual := _virtual_address(IP.get_local_addresses())
	if _is_public(internet):
		_show_code.call_deferred(home, internet, port, "internet")
	elif virtual:
		_show_code.call_deferred(home, virtual, port, "vpn")
	elif seen and not seen.strict and _is_public(seen.address):
		_helper = seen.helper
		_show_code.call_deferred(home, seen.address, seen.port, "answer")
	else:
		_show_code.call_deferred(home, "", port, "strict" if seen else "home")


func _show_code(home: String, internet: String, outer: int, how: String) -> void:
	if not is_online() or code: # left or already hosted again while discovery finished
		return
	code = JoinCode.make(home, internet, _port, _secret, outer, how == "answer")
	reach = how
	print("Hosting, build %s, reachable by: %s" % [build, reach])
	code_made.emit(code, reach)


## The host types in what a guest sent back. Our router lets in whoever we have written to, so we write there for a while.
func let_in(with_answer: String) -> bool:
	var at := JoinCode.read_answer(with_answer)
	if at.is_empty() or not is_host() or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return false
	_calls.append([at.address, at.port, CALL_TIME])
	_call_wait = 0.0
	return true


## The host writes a few bytes to guests who are on their way, and to the helper. ENet throws such messages away.
func _call_out(delta: float) -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer == null or not multiplayer.is_server():
		return
	_call_wait -= delta
	if _calls and _call_wait <= 0.0:
		_call_wait = CALL_EVERY
		for call: Array in _calls.duplicate():
			peer.host.socket_send(call[0], call[1], PackedByteArray([0]))
			call[2] -= CALL_EVERY
			if call[2] <= 0.0:
				_calls.erase(call)
	_stay_wait -= delta
	if _helper and _stay_wait <= 0.0:
		_stay_wait = STAY_EVERY
		peer.host.socket_send(_helper[0], _helper[1], Outside.question())


func _close_router() -> void:
	if _router:
		_router.wait_to_finish()
		_router = null
	if _opened:
		var port := _opened
		_opened = 0
		var router := UPNP.new()
		if router.discover(1000, 2, "InternetGatewayDevice") == UPNP.UPNP_RESULT_SUCCESS and router.get_gateway():
			router.delete_port_mapping(port, "UDP")


static func _home_address(addresses: PackedStringArray) -> String:
	var best := ""
	for address in addresses:
		if address.begins_with("192.168.") or address.begins_with("10.") and best == "" or _is_172(address) and best == "":
			best = address
			if address.begins_with("192.168.") and not address.ends_with(".1"): # those are mostly made up by other programs
				return address
	return best


## This computer's place in a virtual network that friends share, such as Radmin VPN (26.), Hamachi (25.) or Tailscale (100.64. and up).
static func _virtual_address(all: PackedStringArray) -> String:
	for address in all:
		var second := int(address.get_slice(".", 1))
		if address.count(".") == 3 and (address.begins_with("26.") or address.begins_with("25.") or address.begins_with("100.") and second >= 64 and second < 128):
			return address
	return ""


static func _is_172(address: String) -> bool:
	return address.begins_with("172.") and int(address.get_slice(".", 1)) >= 16 and int(address.get_slice(".", 1)) < 32


## Reachable from everywhere. Some internet providers give their customers one that isn't.
static func _is_public(address: String) -> bool:
	if address.count(".") != 3 or address == "0.0.0.0":
		return false
	var second := int(address.get_slice(".", 1))
	return not (address.begins_with("192.168.") or address.begins_with("10.") or address.begins_with("127.") or _is_172(address)
			or address.begins_with("169.254.") or address.begins_with("100.") and second >= 64 and second < 128)


# --- joining ---

## False when the code can't be right. Otherwise `joined` or `ended` follows.
func join(with_code: String) -> bool:
	var at := JoinCode.read(with_code)
	if at.is_empty():
		return false
	leave()
	_secret = at.secret
	_port = at.port
	_refused = ""
	_own_port = 0
	_host_at = [at.internet, at.outer] if at.needs_answer else []
	_addresses = [[at.home, at.port], [at.internet, at.outer]]
	if not _is_near(at.home):
		_addresses.reverse()
	_addresses = _addresses.filter(func(one: Array) -> bool: return one[0] != "" and not (at.needs_answer and one[0] == at.internet))
	if at.needs_answer and not _is_near(at.home):
		_addresses = [] # somebody else's home: no use trying
	_joining = true
	_try_next()
	return true


## In the same house, as far as one can tell.
static func _is_near(address: String) -> bool:
	if address == "127.0.0.1":
		return true
	var house := address.get_base_dir() if address == "" else address.rsplit(".", true, 1)[0] + "."
	return address != "" and Array(IP.get_local_addresses()).any(func(mine: String) -> bool: return mine.begins_with(house))


func _try_next() -> void:
	if not _joining:
		if _steam_active and not multiplayer.is_server():
			leave(_refused if _refused else "Steam connection failed. Try another invite or use a code.")
		return
	if _addresses.is_empty() and _host_at and not _refused:
		if _own_port == 0:
			_ask_for_answer()
			return
		if _patience > 0.0:
			_addresses = [_host_at]
	if _refused or _addresses.is_empty():
		leave(_refused if _refused else "Nobody answers. Is the host still there, and is the code up to date?")
		return
	var peer := ENetMultiplayerPeer.new()
	if only_here:
		peer.set_bind_ip("127.0.0.1")
	var at: Array = _addresses.pop_front()
	if peer.create_client(at[0], at[1], 0, 0, 0, _own_port) != OK:
		if _own_port: # Windows gives a port back a moment later
			_addresses = []
			_wait = 0.2
			return
		_try_next()
		return
	multiplayer.multiplayer_peer = peer
	_wait = TRY_TIME


## The host's router keeps us out until the host has written to us. So we find out where we are, and the host has to be told.
func _ask_for_answer() -> void:
	_own_port = randi_range(30000, 60000)
	_wait = INF
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_close_router()
	_router = Thread.new()
	_router.start(func() -> void: _show_answer.call_deferred(Outside.ask(_own_port, helpers, "127.0.0.1" if only_here else "*")))


func _show_answer(seen: Dictionary) -> void:
	if not _joining or _host_at.is_empty():
		return
	if seen.is_empty() or seen.strict:
		leave("Your router or internet provider doesn't allow a direct connection. A free virtual network such as Radmin VPN gets around that: when both of you are in it, host again and use the new code.")
		return
	answer = JoinCode.make_answer(seen.address, seen.port)
	_patience = PATIENCE
	answer_made.emit(answer)
	_try_next() # from now on without a break, which also keeps our router open


func _process(delta: float) -> void:
	if steam_ready:
		steam.run_callbacks()
	if _steam_list_pending:
		_steam_list_wait -= delta
		if _steam_list_wait <= 0:
			_steam_list_pending = false
			steam_servers_found.emit([])
	if _steam_pending != "" or (_steam_active and not multiplayer.is_server() and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING):
		_steam_wait -= delta
		if _steam_wait <= 0:
			leave("Steam connection timed out. Try another invite or use a code.")
	_call_out(delta)
	if _joining:
		_wait -= delta
		_patience -= delta
		if _wait <= 0:
			multiplayer.multiplayer_peer.close()
			_try_next()


## Before anyone is let in they have to show the secret from the code, and speak the same version.
func _on_authenticating(id: int) -> void:
	if not multiplayer.is_server():
		(multiplayer as SceneMultiplayer).send_auth(id, var_to_bytes([PROTOCOL + build, _secret, my_name]))


func _on_auth(id: int, data: PackedByteArray) -> void:
	var api := multiplayer as SceneMultiplayer
	var said: Variant = bytes_to_var(data)
	if not multiplayer.is_server():
		if said is String and said != "":
			_refused = said
		else:
			api.complete_auth(id)
		return
	var why := "That is not a game of the same kind."
	if said is Array and said.size() == 3 and (said[0] is String or said[0] is int) and said[1] is int and said[2] is String:
		if said[0] is int or said[0] != PROTOCOL + build:
			why = "You have another version of the game (%s) than the host (%s). Both of you need the newest one." % [str(said[0]).left(24), PROTOCOL + build]
		elif said[1] != _secret:
			why = "This code is no longer right. Ask the host for the new one."
		elif _steam_active and not _steam_member(id):
			why = "Join the Steam lobby before connecting."
		elif players.size() >= MOST:
			why = "The game is full."
		else:
			why = ""
			players[id] = {"name": _clean(said[2]), "team": _smaller_team(), "here": false}
	api.send_auth(id, var_to_bytes(why))
	if why == "":
		api.complete_auth(id)


func _steam_member(id: int) -> bool:
	if not steam_ready or not steam_lobby:
		return false
	var steam_id: int = multiplayer.multiplayer_peer.call("get_steam_id_for_peer_id", id)
	for index in steam.getNumLobbyMembers(steam_lobby):
		if steam_id != 0 and steam.getLobbyMemberByIndex(steam_lobby, index) == steam_id:
			return true
	return false


static func _read_build() -> String:
	var file := ConfigFile.new()
	file.load("res://build.cfg")
	return str(file.get_value("build", "id", "unknown"))


## How long a message to the host and back takes, in milliseconds.
func delay() -> int:
	if is_host() or not multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		return 0
	var host_peer: ENetPacketPeer = multiplayer.multiplayer_peer.get_peer(1)
	return roundi(host_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)) if host_peer else 0


static func _clean(name: String) -> String:
	var out := ""
	for letter in name.strip_edges().left(20):
		if letter.unicode_at(0) >= 32:
			out += letter
	return out if out else "Player"


func _smaller_team() -> int:
	var count := [0, 0]
	for one: Dictionary in players.values():
		count[one.team] += 1
	return DEFENDERS if count[1] < count[0] else ATTACKERS


func _on_connected(id: int) -> void:
	var peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if peer and peer.get_peer(id):
		peer.get_peer(id).set_timeout(32, 6000, 15000) # loading a map may take a while
		peer.get_peer(id).throttle_configure(5000, 32, 0) # else ENet throws away most of what may get lost as soon as answers take a little longer
	if multiplayer.is_server():
		players[id].erase("here")
		if round:
			stats[id] = NO_SCORE.duplicate() # waiting for the next round
		_share()


func _on_joined() -> void:
	_joining = false
	print("Joined, build %s, ping %d ms" % [build, delay()])
	joined.emit()


func _on_left(id: int) -> void:
	if not multiplayer.is_server() or not players.has(id): # or never let in
		return
	print("%s has left" % players[id].name)
	players.erase(id)
	stats.erase(id)
	_damaged_by.erase(id)
	for contributors: Dictionary in _damaged_by.values():
		contributors.erase(id)
	if match_node:
		match_node.player_left(id)
	_share()


func leave(why := "") -> void:
	var in_round := not round.is_empty()
	var was_on := is_online() or in_round
	_joining = false
	_opening = false
	_steam_pending = ""
	_steam_target = 0
	_steam_active = false
	if steam_ready and steam_lobby:
		steam.leaveLobby(steam_lobby)
	steam_lobby = 0
	_addresses = []
	_host_at = []
	_calls = []
	answer = ""
	if multiplayer.multiplayer_peer and not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_close_router()
	_helper = []
	players = {}
	round = {}
	score = [0, 0]
	stats.clear()
	_damaged_by.clear()
	code = ""
	reach = ""
	match_node = null
	if was_on or why:
		print("Not connected any more: ", why)
		ended.emit(why)
	if in_round and changes_scene:
		last_words = why
		get_tree().change_scene_to_file(MENU)


# --- who is in which team ---

func _share() -> void:
	changed.emit()
	if is_online():
		# ENet can close two peers before SceneMultiplayer reports either departure.
		for id in multiplayer.get_peers():
			if _connected(id):
				_know.rpc_id(id, players, stats)


func _connected(id: int) -> bool:
	if _steam_active:
		return id in multiplayer.get_peers()
	var peer: ENetPacketPeer = multiplayer.multiplayer_peer.get_peer(id)
	return peer != null and peer.get_state() == ENetPacketPeer.STATE_CONNECTED


@rpc("authority", "reliable")
func _know(all: Dictionary, totals: Dictionary) -> void:
	players = all
	stats = totals
	changed.emit()


## Goes over to the other team, from the next round on.
func change_team(team: int) -> void:
	if is_host():
		_set_team(me(), team)
	else:
		_ask_team.rpc_id(1, team)


@rpc("any_peer", "reliable")
func _ask_team(team: int) -> void:
	if multiplayer.is_server():
		_set_team(multiplayer.get_remote_sender_id(), team)


func _set_team(id: int, team: int) -> void:
	if players.has(id) and team in [ATTACKERS, DEFENDERS]:
		players[id].team = team
		_share()


var _serial := 0 ## Keep packets from an abandoned match out of the next one.

# --- rounds ---

## Only Match on the host reports actual health loss. Team changes apply at the next spawn.
func record_damage(id: int, by: int, lost: float, lethal: bool, phase: int) -> void:
	if not is_host() or phase != ClassDB.class_get_integer_constant("MatchRules", "FIGHT") or lost <= 0 or not _damaged_by.has(id):
		return
	var contributors: Dictionary = _damaged_by[id]
	var teams: Dictionary = round.teams
	var enemy: bool = stats.has(by) and teams.has(by) and teams[by] != teams[id]
	if not lethal:
		if enemy:
			contributors[by] = true
		return
	_damaged_by.erase(id) # a duplicate hit or death cannot count this life twice
	stats[id].deaths += 1
	if enemy:
		stats[by].kills += 1
		for other: int in contributors:
			if other != by and teams[other] == teams[by]:
				stats[other].assists += 1
	_share()


## Only the host starts one. swap: the teams change sides.
func begin_round(alone := false, swap := false, restart := false, map_index := -1) -> void:
	if not is_host():
		return
	if map_index < 0:
		map_index = round.get("map", 0)
	if map_index >= MAPS.size():
		return
	var teams := {}
	_damaged_by.clear()
	for id: int in players:
		if swap:
			players[id].team = 1 - players[id].team
		if players[id].get("here", true): # the others are still connecting and would miss it
			teams[id] = players[id].team
			_damaged_by[id] = {}
			if not stats.has(id):
				stats[id] = NO_SCORE.duplicate()
	if swap:
		score.reverse()
	_share()
	_serial += 1
	var next := {"serial": _serial, "number": round.get("number", 0) + (0 if restart else 1), "map": map_index, "dice": round.dice if restart and round else randi_range(1, 0x7fffffff), "teams": teams, "practice": alone, "score": score}
	if is_online():
		_begin.rpc(next)
	_begin(next)


@rpc("authority", "reliable")
func _begin(next: Dictionary) -> void:
	round = next
	score = next.score.duplicate()
	match_node = null
	if trace_controls:
		_traced_loads.clear()
		_traced_phase = -1
		print("Round start peer=%d serial=%d round=%d teams=%s" % [me(), round.serial, round.number, round.teams])
	round_begins.emit(round)
	if changes_scene:
		get_tree().change_scene_to_file(MAPS[next.get("map", 0)])


## For the host's Match: this team has won a round.
func count_win(team: int) -> void:
	score[team] += 1


## After a round: the next one, or back to where everyone waits when the match is won or a team is empty.
func next_round() -> void:
	if not is_host():
		return
	var teams := [0, 0]
	for one: Dictionary in players.values():
		teams[one.team] += 1 if one.get("here", true) else 0
	if round.practice:
		begin_round(true)
	elif score.max() >= WINS or teams.min() == 0:
		to_lobby()
	else:
		begin_round(false, round.number in SWAPS)


## Ends the match for everybody; they stay together.
func to_lobby() -> void:
	if not is_host() or round.is_empty():
		return
	if is_online():
		_gather.rpc()
	_gather()


@rpc("authority", "reliable")
func _gather() -> void:
	stats.clear()
	_damaged_by.clear()
	if round.is_empty():
		return # guests waiting for the next round are already in the lobby
	round = {}
	score = [0, 0]
	match_node = null
	changed.emit()
	if changes_scene:
		get_tree().change_scene_to_file(MENU)


# --- messages within a round ---

## Sends something to the Match of another computer, or of all others (to = 0). Lost when no map is there yet.
func tell(to: int, what: StringName, about: Array, surely := true) -> void:
	if not is_online() or round.is_empty():
		return
	for id in multiplayer.get_peers() if to == 0 else PackedInt32Array([to]):
		if not _connected(id):
			continue
		if surely:
			_hear.rpc_id(id, round.serial, what, about)
		else:
			_hear_maybe.rpc_id(id, round.serial, what, about)


@rpc("any_peer", "reliable", "call_remote", 1)
func _hear(number: int, what: StringName, about: Array) -> void:
	_pass_on(multiplayer.get_remote_sender_id(), number, what, about)


@rpc("any_peer", "unreliable", "call_remote", 2)
func _hear_maybe(number: int, what: StringName, about: Array) -> void:
	_pass_on(multiplayer.get_remote_sender_id(), number, what, about)


func _pass_on(from: int, number: int, what: StringName, about: Array) -> void:
	if match_node == null or number != round.get("serial", 0) or not match_node.hears.has(what):
		if trace_controls and what in [&"loaded", &"phase"]:
			print("Round dropped peer=%d serial=%d map=%s message=%s from=%d packet_serial=%d" % [me(), round.get("serial", 0), match_node != null, what, from, number])
		return
	if trace_controls:
		if what == &"loaded" and is_host() and not _traced_loads.has(from):
			_traced_loads[from] = true
			print("Round loaded peer=%d serial=%d from=%d" % [me(), number, from])
		elif what == &"phase" and from == 1 and about and about[0] != _traced_phase:
			_traced_phase = about[0]
			print("Round phase peer=%d serial=%d phase=%d" % [me(), number, _traced_phase])
	match_node.hears[what].call(from, about)
