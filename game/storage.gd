extends RefCounted
## Where the game keeps its files, and the save file's signature.
##
## Godot's user:// folder is the app's Documents folder on iPhone and iPad,
## which the Files app can show and edit. The game keeps its files in the
## app's private Library/Application Support folder instead: backed up with
## the device, but out of the player's way. On a desktop it uses user://.

const SAVE_NAME := "save.json"
## Files from builds that kept everything in user://.
const OLD_SAVE := "user://hollows.json"
const OLD_RUNS := "user://runs"
## Makes casual edits to the save show up. The key ships inside the app, so
## this stops a player with a text editor, not a determined one.
const SIGN_KEY := "drillbot-save-v1:7f3c9a51e2b84d06"

static var _root := ""


## The folder that holds the save and the recorded runs.
static func root() -> String:
	if _root == "":
		if OS.get_name() == "iOS":
			# Documents and Library sit side by side in the app's container.
			_root = OS.get_user_data_dir().get_base_dir().path_join("Library/Application Support/DrillBot")
		else:
			_root = "user://"
		DirAccess.make_dir_recursive_absolute(_root)
	return _root


static func save_path() -> String:
	return root().path_join(SAVE_NAME)


static func runs_dir() -> String:
	return root().path_join("runs")


static func signature(text: String) -> String:
	return Crypto.new().hmac_digest(HashingContext.HASH_SHA256, SIGN_KEY.to_utf8_buffer(), text.to_utf8_buffer()).hex_encode()


## Writes data with its signature, through a temporary file so that an
## interrupted write cannot leave half a save behind.
static func write_save(data: Dictionary) -> bool:
	var text := JSON.stringify(data)
	var path := save_path()
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"data": text, "sig": signature(text)}))
	file.close()
	return DirAccess.rename_absolute(path + ".tmp", path) == OK


## The saved data, {} when there is none, or {"rejected": true} when the
## file was changed outside the game. A rejected file is kept beside the
## save as save.json.rejected.
static func read_save() -> Dictionary:
	var path := save_path()
	if not FileAccess.file_exists(path):
		return {}
	var outer: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if outer is Dictionary and outer.get("data") is String and outer.get("sig") is String:
		if signature(outer.data) == outer.sig:
			var data: Variant = JSON.parse_string(outer.data)
			if data is Dictionary:
				return data
	DirAccess.rename_absolute(path, path + ".rejected")
	return {"rejected": true}


## Moves files an earlier build left in Documents. Their save was not signed,
## so it is accepted once, as it was, and signed from then on.
static func migrate() -> void:
	# Only iOS builds ever kept files elsewhere (in Documents).
	if OS.get_name() != "iOS" or root() == "user://":
		return
	if FileAccess.file_exists(OLD_SAVE):
		if not FileAccess.file_exists(save_path()):
			var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(OLD_SAVE))
			if data is Dictionary:
				write_save(data)
		DirAccess.remove_absolute(OLD_SAVE)
	if DirAccess.dir_exists_absolute(OLD_RUNS):
		DirAccess.make_dir_recursive_absolute(runs_dir())
		for name in DirAccess.get_files_at(OLD_RUNS):
			var to := runs_dir().path_join(name)
			if FileAccess.file_exists(to):
				DirAccess.remove_absolute(OLD_RUNS.path_join(name))
			else:
				DirAccess.rename_absolute(OLD_RUNS.path_join(name), to)
		DirAccess.remove_absolute(OLD_RUNS)
