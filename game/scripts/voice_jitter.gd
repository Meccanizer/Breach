extends RefCounted
## Holds one speaker's frames for a moment and hands them out in order, however unevenly they arrive.

const DEPTH := 2 ## frames collected before playing starts
const WAIT := 0.08 ## seconds after which it starts anyway, for a very short word
const MOST := 12 ## frames held; more and the oldest go

var playing := false

var _held := {} ## by number
var _next := 0
var _waited := 0.0


func push(number: int, frame: PackedFloat32Array) -> void:
	if playing and number < _next and _next - number <= MOST: # too late
		return
	if playing and absi(number - _next) > MOST: # far off: start over from here
		playing = false
		_held.clear()
	_held[number] = frame
	while _held.size() > MOST:
		_held.erase(_held.keys().min())
		if playing:
			_next = _held.keys().min()


## The next frame, or nothing yet. starving: what is already playing is about to run out.
func pull(delta: float, starving: bool) -> PackedFloat32Array:
	if not playing:
		if _held.is_empty():
			_waited = 0.0
			return PackedFloat32Array()
		_waited += delta
		if _held.size() < DEPTH and _waited < WAIT:
			return PackedFloat32Array()
		playing = true
		_waited = 0.0
		_next = _held.keys().min()
	var frame := PackedFloat32Array()
	if _held.has(_next):
		frame = _held[_next]
		_held.erase(_next)
	elif not starving: # it may still come
		return frame
	elif _held.is_empty(): # the end of what was said
		playing = false
		return frame
	else:
		frame.resize(VoiceCodec.FRAME) # lost on the way
	_next += 1
	return frame
