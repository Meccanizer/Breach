extends PanelContainer
## Use the same clipped plate and registration stripes as the in-game HUD.
var accent := HudLook.BRASS


func _draw() -> void:
	HudLook.panel(self, Rect2(Vector2.ZERO, size), accent)
