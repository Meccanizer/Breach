class_name JoinCode
## The code a host gives to friends: where the host's game can be reached, at home and over the internet, and a secret
## that only somebody with the code knows. 25 letters and digits, without any that are easily mixed up.
## When the host's router lets in only those the host has written to first, the guest sends back an answer: where the guest is.

const LETTERS := "0123456789ABCDEFGHJKMNPQRSTVWXYZ" ## 5 bits each
const ALIKE := {"O": "0", "I": "1", "L": "1", "U": "V"}
const BYTES := 15
const ANSWER_BYTES := 6
const GROUP := 5 ## letters between two dashes
const NEEDS_ANSWER := 0x800000 ## in the secret


## home and internet: addresses like "192.168.0.5", "" for none. outer: the port on the internet, where it is another one.
static func make(home: String, internet: String, port: int, secret: int, outer := 0, needs_answer := false) -> String:
	outer = outer if outer else port
	secret = secret & (NEEDS_ANSWER - 1) | (NEEDS_ANSWER if needs_answer else 0)
	var bytes := _bytes_of(home) + _bytes_of(internet)
	bytes.append_array([port >> 8, port & 255, outer >> 8, outer & 255, secret >> 16 & 255, secret >> 8 & 255, secret & 255])
	return _write(bytes)


## {home, internet, port, outer, secret, needs_answer}, or nothing when it can't be right. Spaces, dashes and small letters don't matter.
static func read(code: String) -> Dictionary:
	var bytes := _read(code, BYTES)
	if bytes.is_empty():
		return {}
	var port := bytes[8] << 8 | bytes[9]
	var outer := bytes[10] << 8 | bytes[11]
	if port == 0 or outer == 0:
		return {}
	var secret := bytes[12] << 16 | bytes[13] << 8 | bytes[14]
	return {"home": _address(bytes, 0), "internet": _address(bytes, 4), "port": port, "outer": outer, "secret": secret & (NEEDS_ANSWER - 1), "needs_answer": secret & NEEDS_ANSWER != 0}


static func make_answer(address: String, port: int) -> String:
	var bytes := _bytes_of(address)
	bytes.append_array([port >> 8, port & 255])
	return _write(bytes)


## {address, port}, or nothing.
static func read_answer(code: String) -> Dictionary:
	var bytes := _read(code, ANSWER_BYTES)
	if bytes.is_empty() or _address(bytes, 0) == "" or bytes[4] + bytes[5] == 0:
		return {}
	return {"address": _address(bytes, 0), "port": bytes[4] << 8 | bytes[5]}


static func _write(bytes: PackedByteArray) -> String:
	var letters := ""
	for i in range(0, bytes.size() * 8, 5):
		var value := 0
		for bit in 5:
			value = value << 1 | _bit(bytes, i + bit)
		letters += LETTERS[value]
	letters += LETTERS[_check(bytes)]
	var out := ""
	for i in letters.length():
		out += ("-" if i > 0 and i % GROUP == 0 else "") + letters[i]
	return out


static func _read(code: String, size: int) -> PackedByteArray:
	var letters := PackedInt32Array()
	for letter in code.to_upper():
		if letter in "- \t\n\r":
			continue
		var value := LETTERS.find(ALIKE.get(letter, letter))
		if value < 0:
			return PackedByteArray()
		letters.append(value)
	if letters.size() != ceili(size * 8 / 5.0) + 1:
		return PackedByteArray()
	var bytes := PackedByteArray()
	bytes.resize(size)
	for i in size * 8:
		if letters[i / 5] >> (4 - i % 5) & 1:
			bytes[i / 8] |= 128 >> (i % 8)
	return bytes if letters[-1] == _check(bytes) else PackedByteArray()


static func _bytes_of(address: String) -> PackedByteArray:
	var parts := address.split(".")
	var bytes := PackedByteArray()
	for i in 4:
		bytes.append(int(parts[i]) if parts.size() == 4 else 0)
	return bytes


static func _bit(bytes: PackedByteArray, i: int) -> int:
	return bytes[i / 8] >> (7 - i % 8) & 1 if i < bytes.size() * 8 else 0


static func _address(bytes: PackedByteArray, from: int) -> String:
	if bytes.slice(from, from + 4) == PackedByteArray([0, 0, 0, 0]):
		return ""
	return "%d.%d.%d.%d" % [bytes[from], bytes[from + 1], bytes[from + 2], bytes[from + 3]]


## Notices a letter that was typed wrong or two that changed places.
static func _check(bytes: PackedByteArray) -> int:
	var sum := 7
	for byte in bytes:
		sum = (sum * 33 + byte) % 65521
	return sum % 31
