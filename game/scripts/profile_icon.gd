extends Control
## Shared profile tile. Session owns downloaded textures across menu / match changes.
var session: Node
var peer_id := 0
var player_name := "Player"
var accent := HudLook.BRASS
var picture: Texture2D


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_LINEAR
	session.profile_picture_changed.connect(_picture_changed)
	picture = session.profile_picture(peer_id)
	queue_redraw()


func _picture_changed(account: int) -> void:
	if account == session.profile_id(peer_id):
		picture = session.profile_picture(peer_id)
		queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, HudLook.DARK)
	if picture:
		draw_texture_rect(picture, rect.grow(-2), false)
	else:
		draw_rect(rect.grow(-2), Color(accent, 0.16))
		var letters := player_name.strip_edges().left(2).to_upper()
		var font_size := maxi(10, roundi(size.y * 0.38))
		var width := HudLook.font().get_string_size(letters, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		draw_string(HudLook.font(), Vector2((size.x - width) / 2, size.y * 0.65), letters, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, HudLook.PAPER)
	draw_rect(rect.grow(-0.5), Color(accent, 0.7), false, 1)
