extends SceneTree
## Synthetic ZIP fixture. Never executes the test files.
const Update := preload("res://scripts/game_update.gd")


func _initialize() -> void:
	var number := 9000000000000 + OS.get_process_id()
	var tag := "breach-" + str(number)
	var folder := Update.folder(number)
	assert(not DirAccess.dir_exists_absolute(folder))
	DirAccess.make_dir_recursive_absolute(Update.ROOT)
	var path := folder + ".zip"
	var zip := ZIPPacker.new()
	assert(zip.open(path) == OK)
	for name: String in Update.files() + ["../unexpected.txt"]:
		zip.start_file("Breach/" + name)
		zip.write_file(tag.to_utf8_buffer())
		zip.close_file()
	zip.close()
	var asset := {"name": Update.asset_name(), "size": FileAccess.open(path, FileAccess.READ).get_length(),
		"browser_download_url": Update.RELEASES + tag + "/" + Update.asset_name(),
		"digest": "sha256:" + FileAccess.get_sha256(path)}
	var release := {"tag_name": tag, "assets": [asset]}
	assert(Update.inspect(release, number).has("message"))
	assert(Update.inspect({"tag_name": "Release", "assets": []}, 1).has("message"))
	var offer := Update.inspect(release, 1)
	assert(offer.number == number)
	asset.browser_download_url = "https://example.org/fake.zip"
	assert(Update.inspect(release, 1).has("message"))
	var bad := offer.duplicate()
	bad.hash = "0".repeat(64)
	assert(Update.install(path, bad) != "")
	bad = offer.duplicate()
	bad.number += 1
	assert(Update.install(path, bad) != "")
	assert(not DirAccess.dir_exists_absolute(folder))
	assert(Update.install(path, offer) == "")
	assert(Update.installed(number))
	assert(not FileAccess.file_exists(Update.ROOT + "/unexpected.txt"))
	for name: String in Update.files():
		var item := folder.path_join(name)
		assert(FileAccess.get_file_as_string(item) == tag)
		DirAccess.remove_absolute(item)
	DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(path)
	print("Update checks passed")
	quit()
