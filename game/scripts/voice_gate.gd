extends RefCounted
## Which frames of the microphone are sent: while there is a reason to talk and a short while after it, and for voice
## activation a little of what came just before, so the first sound of a word isn't lost.

var open := false

var _left := 0 ## frames it stays open without a reason
var _before: Array[PackedFloat32Array] = []


## talk: the key is held, or it is loud enough. hang: frames it goes on after that. roll: frames from before.
func step(frame: PackedFloat32Array, talk: bool, hang: int, roll: int) -> Array[PackedFloat32Array]:
	var out: Array[PackedFloat32Array] = []
	if talk:
		_left = hang
		if not open:
			open = true
			out.assign(_before.slice(maxi(0, _before.size() - roll)) if roll > 0 else [])
			_before.clear()
		out.append(frame)
		return out
	if open and _left > 0:
		_left -= 1
		out.append(frame)
		return out
	open = false
	_before.append(frame)
	if _before.size() > roll:
		_before.pop_front()
	return out


func reset() -> void:
	open = false
	_left = 0
	_before.clear()
