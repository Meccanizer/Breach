extends Control
## Whether my microphone is sending, and who is speaking. Above health and armor in a round, in the top corner otherwise.

const WIDTH := 216.0
const HIGH := 30.0
const STEP := 32.0
const MOST := 6 ## names

var voice: Node

var _shown := []


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _process(_delta: float) -> void:
	var now := [voice.enabled and voice.others(), voice.transmitting(), voice.mic_failed(), voice.mode, voice.speaking(), voice.in_round(), size,
			Settings.label_for("K")]
	if now != _shown:
		_shown = now
		queue_redraw()


func _draw() -> void:
	if not voice.enabled or not voice.others():
		return
	var zoom := HudLook.ui_scale(size)
	var bounds := size / zoom
	HudLook.layout(self, Vector2.ZERO, Vector2.ONE * zoom)
	var below: bool = not voice.in_round()
	var at := Vector2(bounds.x - HudLook.EDGE - WIDTH, HudLook.EDGE) if below else Vector2(HudLook.EDGE, bounds.y - HudLook.EDGE - 62 - 8 - HIGH)
	var on: bool = voice.transmitting()
	HudLook.plate(self, Rect2(at, Vector2(WIDTH, HIGH)), 0.72 if on else 0.52)
	var color := HudLook.RED if on or voice.mic_failed() else HudLook.MUTED
	draw_circle(at + Vector2(16, HIGH / 2), 5.0, color, on or voice.mic_failed(), -1.0 if on or voice.mic_failed() else 1.5, true)
	var text := "NO MICROPHONE" if voice.mic_failed() else "ON AIR" if on else "VOICE ACTIVATED" if voice.mode == voice.ACTIVATED else "%s TO TALK" % Settings.label_for("K").to_upper()
	HudLook.write(self, at + Vector2(30, 20), HudLook.fit(text, 14, WIDTH - 38), 14, HudLook.PAPER if on else color, HORIZONTAL_ALIGNMENT_LEFT, false)
	var names: Array = voice.speaking()
	for i in mini(names.size(), MOST):
		var row := at + Vector2(0, (i + 1) * (STEP if below else -STEP))
		HudLook.plate(self, Rect2(row, Vector2(WIDTH, HIGH)), 0.52)
		for bar in 3:
			draw_rect(Rect2(row + Vector2(10 + bar * 5, HIGH / 2 - 3 - bar * 2), Vector2(3, 6 + bar * 4)), HudLook.BRASS)
		var who: String = Session.players.get(names[i], {}).get("name", "Somebody")
		HudLook.write(self, row + Vector2(30, 20), HudLook.fit(who, 15, WIDTH - 38), 15, HudLook.PAPER, HORIZONTAL_ALIGNMENT_LEFT, false)
