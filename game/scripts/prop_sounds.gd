class_name PropSounds
## The sounds of props, all worked out by code when the first map starts, on another thread. Rough and quiet, as from an
## old sound card. The little waltz and the piano phrases were made up for this game.

const RATE := 11025 ## samples per second
const LOOPS: Array[String] = ["water", "gas", "hum", "snow", "waltz", "dial", "alarm", "washer", "creak"] ## the others play once
const ALL: Array[String] = ["water", "gas", "hum", "snow", "waltz", "dial", "alarm", "washer", "creak", "light", "flush", "piano_1", "piano_2", "piano_3",
	"piano_4", "sewing", "clunk", "sparks"]
const SEAM := 1200 ## samples over which the end of a loop turns into its start
## The waltz: note and length in quarters; below it what the left hand plays in each bar. 69 is the A of a tuning fork.
const WALTZ := [[76, 2], [74, 1], [72, 2], [69, 1], [71, 1], [72, 1], [74, 1], [72, 3], [77, 2], [76, 1], [74, 2], [71, 1], [68, 1], [71, 1], [74, 1], [69, 3]]
const LEFT_HAND := [[45, 60, 64], [45, 60, 64], [40, 59, 62], [45, 60, 64], [50, 62, 65], [47, 62, 65], [40, 56, 62], [45, 60, 64]]
const PHRASES := [ ## of the piano: [start in seconds, note]
	[[0.0, 57], [0.0, 64], [0.35, 69], [0.7, 72], [1.05, 71], [1.4, 64]],
	[[0.0, 53], [0.0, 60], [0.3, 65], [0.6, 69], [0.9, 67], [1.5, 60]],
	[[0.0, 52], [0.0, 68], [0.25, 71], [0.5, 74], [1.0, 72], [1.0, 45]],
	[[0.0, 50], [0.4, 62], [0.4, 65], [0.8, 69], [1.2, 65], [1.6, 62], [1.6, 38]],
]

static var even_headless := false ## for tests; nobody hears anything there
static var _data := {} ## by name, filled by the thread
static var _waves := {}
static var _task := -1
static var _stop := false
static var _done := false


static func begin() -> void:
	if _done or _task >= 0 or not even_headless and DisplayServer.get_name() == "headless":
		return
	_stop = false
	_task = WorkerThreadPool.add_task(_make_all, false, "sounds of props")


static func are_made() -> bool:
	if not _done and _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_done = _data.size() == ALL.size()
	return _done


## Before the program ends.
static func finish() -> void:
	if _task >= 0:
		_stop = true
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_done = _data.size() == ALL.size()


## Null as long as it is not ready.
static func wave(name: String) -> AudioStreamWAV:
	if not are_made() or not _data.has(name):
		return null
	if not _waves.has(name):
		var made := AudioStreamWAV.new()
		made.format = AudioStreamWAV.FORMAT_16_BITS
		made.mix_rate = RATE
		made.data = _data[name]
		if name in LOOPS:
			made.loop_mode = AudioStreamWAV.LOOP_FORWARD
			made.loop_end = made.data.size() / 2
		_waves[name] = made
	return _waves[name]


static func _make_all() -> void:
	for name in ALL:
		if _stop:
			return
		if not _data.has(name):
			_data[name] = _pack(_make(name), name in LOOPS and name not in ["dial", "alarm", "hum"])


## As loud as it goes, 16 bits each. seam: blends the end into the start.
static func _pack(sound: PackedFloat32Array, seam: bool) -> PackedByteArray:
	var size := sound.size()
	if seam:
		size -= SEAM
		for i in SEAM:
			var share := float(i) / SEAM
			sound[i] = sound[i] * sqrt(share) + sound[size + i] * sqrt(1.0 - share)
	var most := 0.001
	for i in size:
		most = maxf(most, absf(sound[i]))
	var bytes := PackedByteArray()
	bytes.resize(size * 2)
	for i in size:
		bytes.encode_s16(i * 2, int(sound[i] / most * 26000.0))
	return bytes


static func _make(name: String) -> PackedFloat32Array:
	var dice := RandomNumberGenerator.new()
	dice.seed = hash(name)
	match name:
		"water": return _water(dice, 2.4)
		"gas": return _hiss(dice, 1.6, 0.16, 0.02, 0.15)
		"snow": return _hiss(dice, 1.5, 0.55, 0.10, 0.10)
		"light": return _puff(dice)
		"hum": return _tones([[50, 1.0], [100, 0.8], [150, 0.35], [200, 0.3]], 0.4)
		"dial": return _tones([[425, 1.0], [850, 0.06]], 0.4)
		"alarm": return _bell(dice)
		"creak": return _creak(dice)
		"washer": return _washer(dice)
		"waltz": return _waltz(dice)
		"flush": return _flush(dice)
		"sewing": return _knocks(dice, 1.5, 15.0, 0.5)
		"clunk": return _knocks(dice, 0.3, 1.0, 1.0)
		"sparks": return _sparks(dice)
	return _phrase(PHRASES[int(name.right(1)) - 1])


static func _empty(seconds: float) -> PackedFloat32Array:
	var sound := PackedFloat32Array()
	sound.resize(int(seconds * RATE))
	return sound


## Noise between two filters; high and low say how much of it passes, from 0 to 1. It swells a little.
static func _hiss(dice: RandomNumberGenerator, seconds: float, high: float, low: float, swell: float) -> PackedFloat32Array:
	var sound := _empty(seconds + float(SEAM) / RATE)
	var a := 0.0
	var b := 0.0
	for i in sound.size():
		a += (dice.randf_range(-1, 1) - a) * high
		b += (a - b) * low
		sound[i] = (a - b) * (1.0 + swell * sin(i * TAU / RATE * 3.0))
	return sound


## A hiss with many small bubbles in it.
static func _water(dice: RandomNumberGenerator, seconds: float) -> PackedFloat32Array:
	var sound := _hiss(dice, seconds, 0.45, 0.12, 0.1)
	for bubble in int(seconds * 34):
		var start := dice.randi_range(0, sound.size() - 700)
		var pitch := dice.randf_range(380, 1300)
		var loud := dice.randf_range(0.05, 0.22)
		for i in 600:
			var fade := sin(i / 600.0 * PI)
			sound[start + i] += sin(i * TAU / RATE * pitch * (1.0 + i * 0.0006)) * loud * fade * fade
	return sound


static func _tones(tones: Array, seconds: float) -> PackedFloat32Array:
	var sound := _empty(seconds)
	for tone: Array in tones:
		for i in sound.size():
			sound[i] += sin(i * TAU / RATE * tone[0]) * tone[1]
	return sound


## Gas catches fire.
static func _puff(dice: RandomNumberGenerator) -> PackedFloat32Array:
	var sound := _empty(0.35)
	var a := 0.0
	for i in sound.size():
		var time := float(i) / RATE
		a += (dice.randf_range(-1, 1) - a) * 0.12
		sound[i] = a * minf(time * 60, 1.0) * exp(-time * 13) + sin(time * TAU * 70) * 0.18 * minf(time * 80, 1.0) * exp(-time * 18)
	return sound


## The hammer of an alarm clock between its two bells.
static func _bell(dice: RandomNumberGenerator) -> PackedFloat32Array:
	const STROKES := 16
	var each := RATE / 20
	var sound := _empty(0)
	sound.resize(STROKES * each)
	for stroke in STROKES:
		var pitch := 2050.0 if stroke % 2 else 2290.0
		var loud := dice.randf_range(0.8, 1.0)
		for i in each * 5: # rings on into the next strokes, and from the end into the start
			var time := float(i) / RATE
			var ring := sin(time * TAU * pitch) * 0.6 + sin(time * TAU * pitch * 1.51) * 0.3 + sin(time * TAU * pitch * 2.13) * 0.15
			sound[(stroke * each + i) % sound.size()] += ring * exp(-time * 16) * loud * minf(time * 800, 1.0)
	return sound


## An iron hinge that wants oil, once on the way there and once on the way back.
static func _creak(dice: RandomNumberGenerator) -> PackedFloat32Array:
	var sound := _empty(PropEffects.SWING + float(SEAM) / RATE)
	for squeak: Array in [[0.25, 0.55, 610.0], [1.45, 0.5, 540.0]]:
		var first := int(squeak[0] * RATE)
		var count := int(squeak[1] * RATE)
		var at := 0.0
		for i in count:
			var share := float(i) / count
			at += TAU * squeak[2] * (1.0 + 0.22 * sin(share * PI)) * dice.randf_range(0.9, 1.1) / RATE
			var rough := 0.6 + 0.4 * sin(i * TAU * 38.0 / RATE)
			sound[first + i] += (sin(at) + 0.5 * sin(at * 2.6) + 0.25 * sin(at * 4.1)) * sin(share * PI) * rough
	return sound


## A motor, and wet laundry that falls over once a second.
static func _washer(dice: RandomNumberGenerator) -> PackedFloat32Array:
	var sound := _empty(3.0 + float(SEAM) / RATE)
	var a := 0.0
	var b := 0.0
	for i in sound.size():
		var time := float(i) / RATE
		a += (dice.randf_range(-1, 1) - a) * 0.10
		b += (a - b) * 0.02
		var slosh := pow(maxf(0.0, sin(time * TAU)), 3.0)
		sound[i] = sin(time * TAU * 48) * 0.16 + sin(time * TAU * 97) * 0.10 * (1 + 0.3 * sin(time * TAU * 4)) + (a - b) * (0.25 + 1.1 * slosh)
	return sound


## Water rushes down, gurgles, and the tank fills up again.
static func _flush(dice: RandomNumberGenerator) -> PackedFloat32Array:
	var sound := _empty(6.0)
	var a := 0.0
	var b := 0.0
	for i in sound.size():
		var time := float(i) / RATE
		var rush := smoothstep(0.0, 0.25, time) * (1.0 - smoothstep(1.6, 3.0, time))
		var fill := smoothstep(2.0, 3.2, time) * (1.0 - smoothstep(4.8, 5.9, time))
		a += (dice.randf_range(-1, 1) - a) * (0.16 + 0.12 * rush + 0.3 * fill)
		b += (a - b) * 0.04
		var gurgle := 1.0 + 0.7 * sin(time * TAU * 11 + sin(time * TAU * 3) * 3) * smoothstep(1.2, 2.2, time) * rush
		sound[i] = (a - b) * (rush * gurgle + fill * 0.14)
	return sound


## Wood or metal that knocks a few times a second.
static func _knocks(dice: RandomNumberGenerator, seconds: float, often: float, dull: float) -> PackedFloat32Array:
	var sound := _empty(seconds)
	var count := maxi(1, int((seconds - 0.2) * often))
	for knock in count:
		var start := int(knock / often * RATE)
		var a := 0.0
		var pitch := lerpf(420, 130, dull) * dice.randf_range(0.93, 1.07)
		for i in mini(1500, sound.size() - start):
			var time := float(i) / RATE
			a += (dice.randf_range(-1, 1) - a) * 0.4
			sound[start + i] += (a * 0.9 * exp(-time * 120) + sin(time * TAU * pitch) * 0.6 * exp(-time * 45)) * (1.0 if knock % 2 == 0 else 0.7)
	return sound


static func _sparks(dice: RandomNumberGenerator) -> PackedFloat32Array:
	var sound := _empty(1.4)
	for snap in 26:
		var start := int(pow(dice.randf(), 1.6) * (sound.size() - 500))
		var loud := dice.randf_range(0.2, 1.0) * (1.0 - float(start) / sound.size())
		for i in 400:
			sound[start + i] += dice.randf_range(-1, 1) * loud * exp(-i * 0.02)
	return sound


## A small accordion on the radio, with some crackling.
static func _waltz(dice: RandomNumberGenerator) -> PackedFloat32Array:
	const BEAT := 0.46
	var sound := _empty(24 * BEAT + float(SEAM) / RATE)
	var beat := 0.0
	for note: Array in WALTZ:
		_accordion(sound, beat * BEAT, note[1] * BEAT * 0.94, note[0], 0.34)
		beat += note[1]
	for bar in LEFT_HAND.size():
		_accordion(sound, bar * 3 * BEAT, BEAT * 0.7, LEFT_HAND[bar][0], 0.30)
		for later in [1, 2]:
			for i in [1, 2]:
				_accordion(sound, (bar * 3 + later) * BEAT, BEAT * 0.35, LEFT_HAND[bar][i], 0.10)
	var low := 0.0
	var high := 0.0
	for i in sound.size(): # through a small loudspeaker
		var crackle := dice.randf_range(-1, 1) * (0.9 if dice.randf() < 0.0006 else 0.035)
		low += (sound[i] + crackle - low) * 0.55
		high += (low - high) * 0.14
		sound[i] = low - high
	return sound


static func _accordion(sound: PackedFloat32Array, start: float, seconds: float, note: int, loud: float) -> void:
	var first := int(start * RATE)
	var turn := TAU * 440.0 * pow(2.0, (note - 69) / 12.0) / RATE
	var count := int(seconds * RATE)
	for i in mini(count, sound.size() - first):
		var swell := minf(minf(i / 260.0, (count - i) / 400.0), 1.0) * loud
		var at := i * turn
		sound[first + i] += (sin(at) + 0.55 * sin(at * 2.0) + 0.38 * sin(at * 3.012) + 0.16 * sin(at * 5.0)) * swell * (1.0 + 0.12 * sin(i * TAU * 5.5 / RATE))


## A few notes on an old piano.
static func _phrase(notes: Array) -> PackedFloat32Array:
	var sound := _empty(3.2)
	for note: Array in notes:
		var first := int(note[0] * RATE)
		var turn := TAU * 440.0 * pow(2.0, (note[1] - 69) / 12.0) / RATE
		var fade: float = 1.6 + (note[1] - 40) * 0.04
		for i in sound.size() - first:
			var time := float(i) / RATE
			var at := i * turn
			var tone := sin(at) + 0.5 * sin(at * 2.002) * exp(-time * 2) + 0.3 * sin(at * 3.006) * exp(-time * 4) + 0.12 * sin(at * 1.006) # not quite in tune
			sound[first + i] += tone * minf(i / 30.0, 1.0) * exp(-time * fade) * minf((sound.size() - first - i) / 1500.0, 1.0)
	return sound
