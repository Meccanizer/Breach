extends Node3D
## Somebody else's voice: from their head when they stand somewhere, right in the ears otherwise.

const Jitter := preload("res://scripts/voice_jitter.gd")
const BUFFER := 0.4 ## seconds the generator can hold
const AHEAD := 2 ## frames it is kept ahead
const SHOWS := 0.3 ## seconds the name stays after the last sound

var gain := 1.0
var jitter := Jitter.new()
var placed := false
var talking := 0.0 ## seconds the HUD still names this one
var closed := 0.0 ## how much is in the way
var goal_closed := 0.0
var looked := false ## whether the way to it has been looked along
var frames_played := 0
var near := AudioStreamPlayer3D.new()
var flat := AudioStreamPlayer.new()

var _room := 0 ## frames the playing generator holds when empty


func _init() -> void:
	Sounds.configure_voice(near)
	near.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED # Voice fades it by distance itself
	near.volume_db = -80.0
	for player: Node in [near, flat]:
		var stream := AudioStreamGenerator.new()
		stream.mix_rate = VoiceCodec.RATE
		stream.buffer_length = BUFFER
		player.stream = stream
		player.bus = &"Voice"
		add_child(player)


func place(there: bool) -> void:
	if there != placed:
		placed = there
		looked = false
		_stop()


func feed(delta: float) -> void:
	talking = maxf(0.0, talking - delta)
	var playback := _playback()
	var queued := _room - playback.get_frames_available() if playback else 0
	while queued < AHEAD * VoiceCodec.FRAME:
		var frame := jitter.pull(delta, queued < VoiceCodec.FRAME / 2)
		delta = 0.0
		if frame.is_empty():
			return
		if playback == null:
			var player: Node = near if placed else flat
			player.play()
			playback = player.get_stream_playback()
			if playback == null:
				return
			_room = playback.get_frames_available()
		var both := PackedVector2Array()
		both.resize(frame.size())
		for i in frame.size():
			both[i] = Vector2(frame[i], frame[i]) * gain
		playback.push_buffer(both)
		queued += frame.size()
		frames_played += 1
		talking = SHOWS


func _playback() -> AudioStreamGeneratorPlayback:
	var player: Node = near if placed else flat
	return player.get_stream_playback() if player.playing else null


func _stop() -> void:
	near.stop()
	flat.stop()
