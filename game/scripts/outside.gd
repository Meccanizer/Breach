class_name Outside
## How this computer looks from the internet: asks two public helpers (STUN) which address and port a message from here
## seems to come from. They only answer that question; no account, and nothing about the game is sent.
## Meanwhile the port must not be in use. ask() waits, so call it on a thread.

const HELPERS := [["stun.l.google.com", 19302], ["stun.cloudflare.com", 3478]]
const WAIT := 2500 ## milliseconds
const AGAIN := 400
const COOKIE := 0x2112A442
const MAPPED := 0x0001
const XOR_MAPPED := 0x0020


## {address, port, strict, helper: [address, port]}, or nothing when nobody answers. strict: the router shows a different port
## to everyone, so nobody can be told where to send to.
static func ask(port: int, helpers := HELPERS, bind := "*") -> Dictionary:
	var socket := PacketPeerUDP.new()
	if socket.bind(port, bind) != OK:
		return {}
	var asked := [] # [address, port, question]
	for helper: Array in helpers:
		var address := IP.resolve_hostname(helper[0], IP.TYPE_IPV4)
		if address:
			asked.append([address, helper[1], question()])
	var said := {} # by question
	var began := Time.get_ticks_msec()
	var next := 0
	while said.size() < asked.size() and Time.get_ticks_msec() - began < WAIT:
		if Time.get_ticks_msec() - began >= next:
			next += AGAIN
			for one: Array in asked:
				if not said.has(one[2]):
					socket.set_dest_address(one[0], one[1])
					socket.put_packet(one[2])
		while socket.get_available_packet_count() > 0:
			var packet := socket.get_packet()
			for one: Array in asked:
				var found := answer(packet, one[2])
				if found:
					said[one[2]] = found
		OS.delay_msec(10)
	socket.close()
	if said.is_empty():
		return {}
	var all := said.values()
	var first: Dictionary = all[0]
	var by := asked.filter(func(one: Array) -> bool: return said.has(one[2]))
	return {"address": first.address, "port": first.port, "helper": [by[0][0], by[0][1]],
			"strict": all.any(func(one: Dictionary) -> bool: return one.port != first.port or one.address != first.address)}


static func question() -> PackedByteArray:
	var out := PackedByteArray([0, 1, 0, 0, 0x21, 0x12, 0xA4, 0x42])
	out.append_array(Crypto.new().generate_random_bytes(12))
	return out


## {address, port} out of what a helper sent back, or nothing when it doesn't belong to this question.
static func answer(packet: PackedByteArray, to: PackedByteArray) -> Dictionary:
	if packet.size() < 20 or packet[0] != 1 or packet[1] != 1 or packet.slice(4, 20) != to.slice(4, 20):
		return {}
	var plain := {}
	var at := 20
	while at + 4 <= packet.size():
		var kind := packet[at] << 8 | packet[at + 1]
		var length := packet[at + 2] << 8 | packet[at + 3]
		if at + 4 + length > packet.size():
			break
		if (kind == MAPPED or kind == XOR_MAPPED) and length >= 8 and packet[at + 5] == 1:
			var part := packet.slice(at + 6, at + 12)
			if kind == XOR_MAPPED:
				for i in 6:
					part[i] ^= packet[4 + i % 2] if i < 2 else packet[4 + i - 2]
			var found := {"address": "%d.%d.%d.%d" % [part[2], part[3], part[4], part[5]], "port": part[0] << 8 | part[1]}
			if kind == XOR_MAPPED:
				return found
			plain = found
		at += 4 + (length + 3) / 4 * 4
	return plain
