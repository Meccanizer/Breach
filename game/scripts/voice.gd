extends Node
## Proximity voice chat. The microphone's sound goes in frames of 40 ms to the host, which passes each on to those who
## should hear it: everybody in the lobby, in a round those nearby, and of the dead only the dead. Nothing is recorded. The
## microphone is open only while voice chat is on and somebody is there to hear it, or its settings page shows.

signal sent(number: int, data: PackedByteArray) ## a frame that goes out

enum { PUSH_TO_TALK, ACTIVATED } ## how one talks
enum { SILENT, FLAT, PLACED } ## how one is heard: not at all, right in the ears, from where they are

const Gate := preload("res://scripts/voice_gate.gd")
const Speaker := preload("res://scripts/voice_speaker.gd")
const Overlay := preload("res://scripts/voice_hud.gd")

const RANGE := 25.0 ## meters: further away a voice is silent
const FULL := 2.0 ## meters up to which it is at full volume
const ROLLOFF := 0.6
const FADE_FROM := 12.0 ## meters from where it is faded out towards RANGE
const SLACK := 3.0 ## meters the host sends beyond RANGE, since what it knows is a moment old
const WALL := 9.0 ## decibels a wall takes from a voice, besides what Sounds does to everything
const BLEND := 0.1 ## seconds for that to settle
const TAIL := 2 ## frames sent after the key is let go
const HANG := 10 ## frames voice activation stays open after it is quiet again: 0.4 s
const ROLL := 3 ## frames from before it opened: 0.12 s
const RATE := 30.0 ## packets a second anybody may send; speaking takes 25
const BURST := 15.0
const QUIETEST := -80.0 ## decibels
const DEFAULTS := {"enabled": true, "mode": PUSH_TO_TALK, "input": "Default", "output": "Default", "volume": 100, "gain": 100, "threshold": -40}


## The real microphone. Tests put something in its place that makes up its sound.
class Mic:
	func start(device: String) -> bool:
		AudioServer.input_device = device
		var opened := AudioServer.set_input_device_active(true) == OK
		if opened:
			read() # what is left from before is not to be sent
		return opened

	func stop() -> void:
		AudioServer.set_input_device_active(false)

	func read() -> PackedVector2Array:
		var count := mini(AudioServer.get_input_frames_available(), AudioServer.get_input_buffer_length_frames())
		return AudioServer.get_input_frames(count) if count > 0 else PackedVector2Array()

	func rate() -> float:
		return AudioServer.get_input_mix_rate()


var enabled := true
var mode := PUSH_TO_TALK
var gain := 1.0
var threshold := -40.0 ## decibels
var mic: Object ## none where nobody sits: headless, and under tools/quiet.py
var mic_open := false
var level := QUIETEST ## of the microphone after the gain, decibels
var gate := Gate.new()
var speakers := {} ## by player

var _codec := VoiceCodec.new()
var _device := "Default" ## to capture from
var _asked := "" ## the device the microphone was last told to open, "" when it was told to close
var _pending := PackedFloat32Array() ## captured and not yet a whole frame
var _number := 0
var _allow := {} ## by sender: [packets they may still send, when that was counted]
var _watch := {} ## on the host: whom each of the dead watches
var _told_watch := 0
var _turn := 0


func _ready() -> void:
	if AudioServer.get_bus_index("Voice") < 0:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, "Voice")
		AudioServer.set_bus_send(AudioServer.bus_count - 1, &"Master")
	if not OS.has_environment("BREACH_QUIET") and DisplayServer.get_name() != "headless":
		mic = Mic.new()
	var layer := CanvasLayer.new()
	layer.layer = 11 # over the HUD, under the settings
	add_child(layer)
	var overlay := Overlay.new()
	overlay.name = "Overlay"
	overlay.voice = self
	layer.add_child(overlay)
	Settings.voice_changed.connect(apply)
	Session.changed.connect(_forget_gone)
	Session.ended.connect(func(_why: String) -> void: _forget_all())
	Session.round_begins.connect(func(_round: Dictionary) -> void:
		_watch.clear()
		_told_watch = 0)
	apply()


func _exit_tree() -> void:
	_close()


static func setting(what: String) -> Variant:
	return Settings.value("voice", what, DEFAULTS[what])


## A saved device that isn't there any more is kept in the settings, and the default used meanwhile.
static func pick_device(saved: String, there: PackedStringArray) -> String:
	return saved if saved in there else "Default"


## Takes over what the settings say.
func apply() -> void:
	enabled = bool(setting("enabled"))
	mode = clampi(int(setting("mode")), PUSH_TO_TALK, ACTIVATED)
	gain = clampf(float(setting("gain")) / 100.0, 0.0, 3.0)
	threshold = clampf(float(setting("threshold")), -60.0, 0.0)
	_device = pick_device(str(setting("input")), AudioServer.get_input_device_list())
	var bus := AudioServer.get_bus_index("Voice")
	var volume := clampf(float(setting("volume")) / 100.0, 0.0, 2.0)
	AudioServer.set_bus_volume_linear(bus, volume)
	AudioServer.set_bus_mute(bus, volume == 0.0)
	var out := pick_device(str(setting("output")), AudioServer.get_output_device_list())
	if AudioServer.output_device != out:
		AudioServer.output_device = out
	if not enabled:
		_close()
		_forget_all()


## Somebody else is there to talk with.
func others() -> bool:
	return Session.is_online() and Session.players.size() > 1


func transmitting() -> bool:
	return mic_open and gate.open and others()


## The microphone should be open, but couldn't be.
func mic_failed() -> bool:
	return _asked != "" and not mic_open


func in_round() -> bool:
	return _match() != null


## Who is heard right now.
func speaking() -> Array[int]:
	var all: Array[int] = []
	for who: int in speakers:
		if speakers[who].talking > 0.0:
			all.append(who)
	return all


# --- talking ---

func _process(delta: float) -> void:
	_capture()
	_play(delta)
	_tell_watched()


func _capture() -> void:
	var wanted := _device if mic != null and enabled and (others() or Settings.voice_shown()) else ""
	if wanted != _asked:
		_close()
		_asked = wanted
		mic_open = wanted != "" and mic.start(wanted)
		_codec = VoiceCodec.new()
	if not mic_open:
		return
	var got: PackedVector2Array = mic.read()
	if got:
		_pending.append_array(_codec.resample(got, mic.rate()))
	var at := 0
	while _pending.size() - at >= VoiceCodec.FRAME:
		_frame(_pending.slice(at, at + VoiceCodec.FRAME))
		at += VoiceCodec.FRAME
	if at:
		_pending = _pending.slice(at)


func _close() -> void:
	if mic_open:
		mic.stop()
	mic_open = false
	_asked = ""
	level = QUIETEST
	_pending.clear()
	gate.reset()


func _frame(frame: PackedFloat32Array) -> void:
	var sum := 0.0
	for i in frame.size():
		var value := clampf(frame[i] * gain, -1.0, 1.0)
		frame[i] = value
		sum += value * value
	level = clampf(linear_to_db(sqrt(sum / frame.size())), QUIETEST, 0.0)
	var loud := mode == ACTIVATED
	var talk := level >= threshold if loud else _key_held()
	for one in gate.step(frame, talk, HANG if loud else TAIL, ROLL if loud else 0):
		_send(_codec.encode(one))


func _key_held() -> bool:
	return Settings.pressed(KEY_B) and not get_viewport().gui_get_focus_owner() is LineEdit


func _send(data: PackedByteArray) -> void:
	_number += 1
	sent.emit(_number, data)
	if not others():
		return
	if multiplayer.is_server():
		_relay(Session.me(), _number, data)
	elif Session._connected(1):
		_say.rpc_id(1, _number, data)


# --- over the network ---

## Nothing that comes in is taken on trust: its size, who it is from and how often.
func _accept(from: int, number: int, data: PackedByteArray) -> bool:
	if data.size() != VoiceCodec.BYTES or number < 0 or not Session.players.has(from) or not Session.players[from].get("here", true):
		return false
	var now := Time.get_ticks_msec()
	var before: Array = _allow.get(from, [BURST, now])
	var may := minf(BURST, before[0] + (now - before[1]) * 0.001 * RATE)
	_allow[from] = [may - 1.0 if may >= 1.0 else may, now]
	return may >= 1.0


@rpc("any_peer", "unreliable", "call_remote", 3)
func _say(number: int, data: PackedByteArray) -> void:
	var from := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and _accept(from, number, data):
		_relay(from, number, data)


func _relay(from: int, number: int, data: PackedByteArray) -> void:
	var speaker := _about(from, false)
	for id: int in Session.players:
		if id == from or not Session.players[id].get("here", true) or not hears(speaker, _about(id, true)):
			continue
		if id == 1:
			_heard(from, number, data)
		elif Session._connected(id):
			_hear.rpc_id(id, from, number, data)


@rpc("authority", "unreliable", "call_remote", 3)
func _hear(who: int, number: int, data: PackedByteArray) -> void:
	if not multiplayer.is_server() and multiplayer.get_remote_sender_id() == 1 and _accept(who, number, data):
		_heard(who, number, data)


## Where somebody is, for the host: in the round or waiting for the next, dead, and where they speak or hear.
func _about(id: int, listening: bool) -> Dictionary:
	var game := _match()
	if game == null or not game.teams.has(id):
		return {"round": false, "dead": false, "at": Vector3.ZERO}
	var dead: bool = game.is_dead(id)
	var at := id
	if listening and dead: # the dead hear the living near whom they watch, which is one of their own team
		var whom: int = _watch.get(id, id)
		if game.teams.get(whom) == game.teams[id]:
			at = whom
	return {"round": true, "dead": dead, "at": game.head_of(at)}


## Whether the host passes on a voice. Both from _about().
static func hears(from: Dictionary, to: Dictionary) -> bool:
	if from.round != to.round:
		return false
	if not from.round:
		return true
	if from.dead:
		return to.dead
	return (from.at as Vector3).distance_to(to.at) <= RANGE + SLACK


## The dead tell the host whom they watch.
func _tell_watched() -> void:
	var game := _match()
	if game == null or multiplayer.is_server() or not game.is_dead():
		return
	var watcher: Node = game.get_parent().get_node_or_null("Watcher")
	if watcher and watcher.on and watcher.whom != _told_watch and Session._connected(1):
		_told_watch = watcher.whom
		_watching.rpc_id(1, _told_watch)


@rpc("any_peer", "reliable")
func _watching(whom: int) -> void:
	var from := multiplayer.get_remote_sender_id()
	if multiplayer.is_server() and Session.players.has(from):
		_watch[from] = whom


# --- hearing ---

func _match() -> Node:
	var game: Variant = Session.match_node
	if Session.round.is_empty() or not is_instance_valid(game) or not game.is_inside_tree() or not game.has_method("head_of"):
		return null
	return game


## How this one is heard here.
func way(who: int) -> int:
	var game := _match()
	if game == null:
		return FLAT
	var playing: bool = game.teams.has(who)
	if playing != game.teams.has(Session.me()):
		return SILENT
	if not playing:
		return FLAT
	if game.is_dead(who):
		return FLAT if game.is_dead() else SILENT
	return PLACED


## Share of the full volume at this many meters.
static func loudness(distance: float) -> float:
	return pow(FULL / maxf(distance, FULL), ROLLOFF) * clampf((RANGE - distance) / (RANGE - FADE_FROM), 0.0, 1.0)


func _heard(who: int, number: int, data: PackedByteArray) -> void:
	if not enabled or who == Session.me() or way(who) == SILENT:
		return
	var frame := VoiceCodec.decode(data)
	if frame.is_empty():
		return
	if not speakers.has(who):
		speakers[who] = Speaker.new()
		speakers[who].name = "Speaker%d" % who
		add_child(speakers[who])
	speakers[who].jitter.push(number, frame)


func _play(delta: float) -> void:
	var game := _match()
	var sounds: Sounds = game.get_parent().get_node_or_null("Sounds") if game else null
	for who: int in speakers.keys():
		var how := way(who)
		if how == SILENT:
			_forget(who)
			continue
		var one: Speaker = speakers[who]
		one.place(how == PLACED)
		if how == PLACED:
			_put(one, game.bodies.get(who), sounds, delta)
		one.gain = player_volume(who) / 100.0
		one.feed(delta)


## At the speaker's head, as loud as the distance and the walls let it be.
func _put(one: Speaker, body: Node3D, sounds: Sounds, delta: float) -> void:
	if body:
		one.near.global_position = body.head() if body.has_method("head") else body.global_position + Vector3.UP * 1.6
	var camera := get_viewport().get_camera_3d()
	var ear: Vector3 = sounds.ear() if sounds else camera.global_position if camera else one.near.global_position
	var volume := linear_to_db(maxf(loudness(ear.distance_to(one.near.global_position)), 0.0001))
	one.closed = lerpf(one.closed, one.goal_closed, 1.0 - exp(-delta / BLEND))
	if sounds:
		sounds.muffle(one.near, volume - WALL * one.closed, one.closed)
	else:
		one.near.volume_db = volume


## One way along the walls per step, those first that haven't been looked along.
func _physics_process(_delta: float) -> void:
	var game := _match()
	var sounds: Sounds = game.get_parent().get_node_or_null("Sounds") if game else null
	if sounds == null:
		return
	var near: Array = speakers.values().filter(func(one: Speaker) -> bool: return one.placed and one.talking > 0.0)
	if near.is_empty():
		return
	var fresh: Array = near.filter(func(one: Speaker) -> bool: return not one.looked)
	_turn += 1
	var one: Speaker = fresh[0] if fresh else near[_turn % near.size()]
	one.goal_closed = 1.0 - sounds.openness(sounds.ear(), one.near.global_position)
	if not one.looked:
		one.closed = one.goal_closed
		one.looked = true


func _forget(who: int) -> void:
	if speakers.has(who):
		speakers[who].queue_free()
		speakers.erase(who)


func _forget_all() -> void:
	for who: int in speakers.keys():
		_forget(who)
	_allow.clear()
	_watch.clear()


func _forget_gone() -> void:
	for who: int in speakers.keys():
		if not Session.players.has(who):
			_forget(who)
	for who: int in _allow.keys():
		if not Session.players.has(who):
			_allow.erase(who)


## Local listening preference, shared by positional and spectator playback.
func player_volume(who: int) -> float:
	return clampf(float(Settings.value("player_volume", str(who), 100.0)), 0.0, 200.0)


func set_player_volume(who: int, volume: float) -> void:
	Settings.keep("player_volume", str(who), clampf(volume, 0.0, 200.0))
