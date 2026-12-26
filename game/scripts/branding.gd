extends Node
## Puts the game's name from branding.cfg on the window.


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("res://branding.cfg") == OK:
		get_window().title = cfg.get_value("game", "title", "")
