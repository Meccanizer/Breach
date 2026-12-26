extends RefCounted
## The start menu. Everything in it is made by its script.


func build() -> Node:
	var root := Control.new()
	root.name = "Menu"
	root.set_script(load("res://scripts/menu.gd"))
	return root
