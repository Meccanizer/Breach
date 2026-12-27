extends SceneTree
## Run alongside python3 tools/rendezvous.py on the same machine.
func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var session = root.get_node("Session")
	session.only_here = true
	session._rendezvous.address = "127.0.0.1"
	assert(session.host())
	session._show_code("", "127.0.0.1", session._port, "direct")
	var invite = load("res://scripts/join_code.gd").read(session.code)
	assert(invite.room.size() == 8 and invite.secret == session._secret)
	var guest := PacketPeerUDP.new()
	assert(guest.bind(0, "127.0.0.1") == OK)
	guest.set_dest_address("127.0.0.1", 24580)
	guest.put_packet("BRJ1".to_ascii_buffer() + invite.room)
	await create_timer(0.3).timeout
	assert(guest.get_available_packet_count() > 0)
	assert(guest.get_packet() == PackedByteArray([0]))
	assert(guest.get_packet_port() == session._port)
	# Check the other half using an ENet joining socket and an independent listener.
	var listener := PacketPeerUDP.new()
	assert(listener.connect_to_host("127.0.0.1", 24580) == OK)
	var id := Crypto.new().generate_random_bytes(8)
	listener.put_packet("BRH1".to_ascii_buffer() + id)
	var peer := ENetMultiplayerPeer.new()
	peer.set_bind_ip("127.0.0.1")
	assert(peer.create_client("127.0.0.1", session._port) == OK)
	var helper = load("res://scripts/rendezvous.gd").new()
	helper.address = "127.0.0.1"
	helper.room = id
	helper.poll(peer, 0.1, true)
	await create_timer(0.3).timeout
	assert(listener.get_available_packet_count() > 0)
	var reply := listener.get_packet()
	assert(reply.slice(0, 8) == id)
	assert((reply[12] << 8 | reply[13]) == peer.host.get_local_port())
	peer.close()
	session.leave()
	print("Introductions passed")
	quit()
