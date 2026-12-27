extends RefCounted
## Optional UDP introductions for routers that filter unsolicited inbound traffic.
## The room ID is separate from the authentication secret. See tools/rendezvous.py.

var room := PackedByteArray()
var address := ""
var port := 24580
var _socket: PacketPeerUDP
var _wait := 0.0


func _init() -> void:
	var config := ConfigFile.new()
	if config.load("res://network.cfg") == OK:
		address = config.get_value("introductions", "ipv4", "")
		port = config.get_value("introductions", "port", port)


func listen() -> bool:
	if not address.is_valid_ip_address() or port < 1 or port > 65535:
		return false
	_socket = PacketPeerUDP.new()
	if _socket.connect_to_host(address, port) != OK:
		close()
		return false
	room = Crypto.new().generate_random_bytes(JoinCode.ROOM_BYTES)
	_socket.put_packet("BRH1".to_ascii_buffer() + room)
	_wait = 4.0
	return true


func poll(peer: ENetMultiplayerPeer, delta: float, joining: bool) -> void:
	if room.is_empty():
		return
	_wait -= delta
	if joining and _wait <= 0 and address.is_valid_ip_address():
		# Use the same socket as the game so the helper sees the actual guest port.
		peer.host.socket_send(address, port, "BRJ1".to_ascii_buffer() + room)
		_wait = 0.5
	if not _socket:
		return
	if _wait <= 0:
		_socket.put_packet("BRH1".to_ascii_buffer() + room)
		_wait = 4.0
	for i in mini(16, _socket.get_available_packet_count()):
		var msg := _socket.get_packet()
		if msg.size() != 14 or msg.slice(0, 8) != room:
			continue
		var ip := "%d.%d.%d.%d" % [msg[8], msg[9], msg[10], msg[11]]
		var guest_port := msg[12] << 8 | msg[13]
		if guest_port and (ip == "127.0.0.1" and address == ip or msg[8] > 0 and msg[8] < 224 and msg[8] != 127):
			peer.host.socket_send(ip, guest_port, PackedByteArray([0]))


func close() -> void:
	if _socket:
		_socket.close()
		_socket = null
	room = PackedByteArray()
	_wait = 0.0
