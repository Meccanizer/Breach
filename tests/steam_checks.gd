extends SceneTree
func _initialize() -> void:
 run.call_deferred()
func run() -> void:
 var session = root.get_node("Session")
 assert(ClassDB.class_exists("SteamMultiplayerPeer"))
 assert(not session.steam_ready)
 assert(not session.host_steam())
 session.only_here = true
 assert(session.host(true))
 assert(session.is_online() and session.code != "")
 assert(JoinCode.read(session.code).home == "127.0.0.1")
 session.leave()
 assert(not session.is_online())
 assert(not session.find_steam_servers())
 change_scene_to_file("res://scenes/menu.tscn")
 await scene_changed
 var menu = current_scene
 assert(menu.steam_find_button.disabled)
 assert(menu.steam_public.button_pressed)
 menu._on_steam_servers([{"id": 123, "host": "Test host", "players": 2, "limit": 32}])
 assert(menu.steam_server_list.item_count == 1)
 assert("Test host" in menu.steam_server_list.get_item_text(0))
 print("Steam availability and code fallback checks passed")
 quit()
