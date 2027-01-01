class_name AmmoView
extends Control
## Bottom right: the magazine in the gun with every round in it, the one in the chamber, and the spare magazines.

const SIZE := Vector2(400, 118)
const HIGH := 100.0 ## of the magazine
const LOW := 0.25 ## share of a magazine from which the number turns red

var rifle: Rifle
var game: Match

var _shown := [] ## what is drawn now


static func make() -> AmmoView:
	var view := AmmoView.new()
	view.name = "Ammo"
	view.mouse_filter = MOUSE_FILTER_IGNORE
	view.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
	view.offset_left = -SIZE.x - 28
	view.offset_top = -SIZE.y - 28
	view.offset_right = -28
	view.offset_bottom = -28
	return view


func _process(_delta: float) -> void:
	visible = rifle.is_armed() and not rifle.stowed
	var now := [rifle.stats, rifle.ammo, rifle.spares(rifle.stats).duplicate(), snappedf(rifle.reload_share(), 0.01), game.pack.room() if game else 0, game.pack.count_magazines() if game else 0]
	if now != _shown:
		_shown = now
		queue_redraw()


## Rounds in the magazine; the one in the chamber is apart.
func in_magazine() -> int:
	return rifle.ammo - mini(rifle.ammo, rifle.stats.chamber)


func _draw() -> void:
	var gun := Match.gun_name(rifle.stats.gun)
	var lean := SIZE.y * HudLook.SLANT
	HudLook.plate(self, Rect2(Vector2.ZERO, SIZE), Vector2(lean, 0))
	HudLook.bar(self, Rect2(Vector2(-7, 0), Vector2(7, SIZE.y)), HudLook.RED, lean)
	# the old one leaves downwards, the new one comes up from there
	var share := rifle.reload_share()
	var at := Vector2(SIZE.x - 34, 14)
	if share > 0.0:
		var away := smoothstep(0.1, 0.4, share) if share < 0.45 else 1.0 - smoothstep(0.45, 0.7, share)
		var rounds := in_magazine()
		if share >= 0.45:
			var spare := rifle.spares(rifle.stats)
			rounds = spare[0] if spare else rifle.stats.magazine
		HudLook.magazine(self, at + Vector2(0, away * 60), HIGH, gun, rounds, 1.0 - away)
	else:
		HudLook.magazine(self, at, HIGH, gun, in_magazine())
	if rifle.stats.chamber > 0: # the round in the chamber
		var ready := rifle.ammo > 0
		draw_rect(Rect2(at + Vector2(-9, -8), Vector2(18, 5)), HudLook.BRASS if ready else Color(HudLook.PAPER, 0.4), ready, -1.0 if ready else 1.0)
	var number := HudLook.RED.lightened(0.25) if rifle.ammo <= rifle.stats.magazine * LOW else HudLook.PAPER
	HudLook.write(self, Vector2(SIZE.x - 118, 74), str(rifle.ammo), 62, number, HORIZONTAL_ALIGNMENT_RIGHT)
	HudLook.write(self, Vector2(SIZE.x - 112, 74), "/%d" % rifle.stats.magazine, 22, Color(HudLook.PAPER, 0.7))
	HudLook.write(self, Vector2(lean + 14, 30), rifle.stats.title, 22)
	HudLook.write(self, Vector2(SIZE.x - 72, 104), "ПАТРОНЫ", 13, Color(HudLook.BRASS, 0.9), HORIZONTAL_ALIGNMENT_RIGHT)
	var spares := rifle.spares(rifle.stats)
	var free := maxi(0, game.pack.room() - game.pack.count_magazines()) if game else 0
	var x := 40.0
	var squeeze := minf(1.0, (SIZE.x - 150.0) / maxf(spares.size() * 23.0 + free * 17.0, 1.0)) # a deep load stands closer
	for left: int in spares:
		HudLook.magazine(self, Vector2(x, 66), 38, gun, left)
		x += 23 * squeeze
	for i in free:
		HudLook.pouch(self, Vector2(x, 68), 34, 0.28)
		x += 17 * squeeze
