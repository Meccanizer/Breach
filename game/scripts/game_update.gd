extends RefCounted
## Published builds are immutable, numbered GitHub Releases. Never extract over
## the running program or the developer's project.
const API := "https://api.github.com/repos/Meccanizer/Breach/releases/latest"
const RELEASES := "https://github.com/Meccanizer/Breach/releases/download/"
const ROOT := "user://breach-updates"
const MAX_SIZE := 512 * 1024 * 1024
const WINDOWS := ["BreachGame.exe", "BreachGame.pck", "core.windows.template_release.x86_64.dll", "libgodotsteam.windows.template_release.x86_64.dll", "steam_api64.dll", "version.txt"]
const LINUX := ["Breach.x86_64", "Breach.pck", "core.linux.template_release.x86_64.so", "libgodotsteam.linux.template_release.x86_64.so", "libsteam_api.so", "version.txt"]

static func serial() -> int:
	var build := ConfigFile.new()
	build.load("res://build.cfg")
	return int(build.get_value("build", "serial", 0))


static func asset_name() -> String:
	match OS.get_name():
		"Windows": return "Breach.zip"
		"Linux": return "Breach-linux.zip"
	return ""


static func files() -> Array:
	return WINDOWS if OS.get_name() == "Windows" else LINUX


static func folder(number: int) -> String:
	return ROOT.path_join(str(number))


static func inspect(info: Variant, current: int) -> Dictionary:
	if not info is Dictionary or not info.get("tag_name") is String or not info.get("assets") is Array:
		return {"message": "GitHub returned an unexpected response."}
	var tag: String = info.tag_name
	if tag == "Release": # the original manual release predates the updater
		return {"message": "No newer build has been published."}
	var number := tag.trim_prefix("breach-").to_int()
	if number <= 0 or tag != "breach-" + str(number):
		return {"message": "The latest release doesn't support in-game installation."}
	if number <= current:
		return {"message": "You're up to date."}
	var url := RELEASES + tag + "/" + asset_name()
	for asset in info.assets:
		if not asset is Dictionary or asset.get("name") != asset_name() or asset.get("browser_download_url") != url:
			continue
		var digest := str(asset.get("digest", ""))
		var size := int(asset.get("size", 0))
		if size > 0 and size <= MAX_SIZE and digest.begins_with("sha256:") and digest.length() == 71 and digest.substr(7).is_valid_hex_number():
			return {"number": number, "url": url, "size": size, "hash": digest.substr(7).to_lower()}
	return {"message": "No verified download is available for this system."}


static func install(path: String, offer: Dictionary) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() != offer.size:
		return "The download was incomplete."
	file.close()
	if FileAccess.get_sha256(path) != offer.hash:
		return "The download failed verification. Your game is unchanged."
	var zip := ZIPReader.new()
	if zip.open(path) != OK:
		return "Couldn't open the update."
	var stage := path + ".stage"
	if DirAccess.make_dir_recursive_absolute(stage) != OK:
		return "Couldn't create the update folder."
	var problem := _unpack(zip, stage, offer.number)
	zip.close()
	if not problem and DirAccess.rename_absolute(stage, folder(offer.number)) != OK:
		problem = "Couldn't finish installing. Check free space and permissions."
	if problem:
		for name: String in files():
			DirAccess.remove_absolute(stage.path_join(name))
		DirAccess.remove_absolute(stage)
	return problem


static func _unpack(zip: ZIPReader, stage: String, number: int) -> String:
	var names := zip.get_files()
	for name: String in files():
		var entry := "Breach/" + name
		if names.count(entry) != 1:
			return "A required game file is missing or duplicated."
		var data := zip.read_file(entry)
		if data.is_empty() or data.size() > MAX_SIZE:
			return "Invalid game file."
		if name == "version.txt" and data.get_string_from_utf8().strip_edges() != "breach-" + str(number):
			return "The build number doesn't match this release."
		var dest := stage.path_join(name)
		var out := FileAccess.open(dest, FileAccess.WRITE)
		if not out or not out.store_buffer(data):
			return "Couldn't save the update. Check free disk space."
		out.flush()
		if out.get_error() != OK:
			return "Couldn't write the update."
		out.close()
		if name == "Breach.x86_64" and FileAccess.set_unix_permissions(dest, 493) != OK:
			return "Couldn't mark the game executable."
	return ""


static func installed(number: int) -> bool:
	var directory := folder(number)
	for name: String in files():
		if not FileAccess.file_exists(directory.path_join(name)):
			return false
	return FileAccess.get_file_as_string(directory.path_join("version.txt")).strip_edges() == "breach-" + str(number)


static func launch(number: int) -> bool:
	if not installed(number):
		return false
	var exe := ProjectSettings.globalize_path(folder(number).path_join(files()[0]))
	if exe.simplify_path() == OS.get_executable_path().simplify_path():
		return false
	var args := PackedStringArray()
	if DisplayServer.get_name() == "headless":
		args.append("--headless")
	args.append("--")
	args.append_array(OS.get_cmdline_user_args())
	return OS.create_process(exe, args) > 0


static func _active() -> int:
	var pointer := ROOT.path_join("active.txt")
	return FileAccess.get_file_as_string(pointer).strip_edges().to_int() if FileAccess.file_exists(pointer) else 0


static func startup() -> bool:
	if OS.has_feature("editor") or "--skip-update" in OS.get_cmdline_user_args() or Input.is_key_pressed(KEY_SHIFT):
		return false
	var active := _active()
	return active > serial() and launch(active)


## Commit only after the new copy has built the main menu.
static func activate() -> void:
	var current := serial()
	var exe := ProjectSettings.globalize_path(folder(current).path_join(files()[0]))
	if current <= _active() or OS.get_executable_path().simplify_path() != exe.simplify_path():
		return
	var pointer := ROOT.path_join("active.txt")
	var file := FileAccess.open(pointer + ".new", FileAccess.WRITE)
	if file:
		file.store_line(str(current))
		file.close()
		DirAccess.rename_absolute(pointer + ".new", pointer)
