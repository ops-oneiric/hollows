extends RefCounted
## Keeps every run as its seed and input log, which is enough to replay it
## exactly. tools/gate1.gd reads these to see how players dig.
##
## The folder is private to the app (see storage.gd). On a test device,
## copy it off with Xcode's device tools, as the README describes.

const Storage = preload("res://game/storage.gd")
const KEEP := 300
const FORMAT := 1


## A finished run.
static func finished(w: RefCounted) -> Dictionary:
	return {
		"format": FORMAT, "cfg": w.config(), "log": w.history, "ticks": w.tick,
		"result": w.result, "banked": w.banked, "waves": w.stat_waves, "dug": w.stat_dug,
		"hash": w.state_hash(), "ended": Time.get_datetime_string_from_system(true),
	}


## A run left unfinished: a saved run the player replaced with a new drop.
static func abandoned(saved: Dictionary) -> Dictionary:
	return {
		"format": FORMAT, "cfg": saved.cfg, "log": saved.log, "ticks": int(saved.tick),
		"result": "abandoned", "ended": Time.get_datetime_string_from_system(true),
	}


## Writes a run to the folder and trims the oldest beyond KEEP. Returns the
## file's path, or "" if it could not be written.
static func save(rec: Dictionary, dir: String = "") -> String:
	if dir == "":
		dir = Storage.runs_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := String(rec.ended).replace(":", "-").replace("T", "_")
	var path := dir.path_join("%s_seed%d.json" % [stamp, int(rec.cfg.seed)])
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return ""
	file.store_string(JSON.stringify(rec))
	file.close()
	var names := list(dir)
	for i in maxi(0, names.size() - KEEP):
		DirAccess.remove_absolute(dir.path_join(names[i]))
	return path


## Run files in a folder, oldest first.
static func list(dir: String = "") -> PackedStringArray:
	if dir == "":
		dir = Storage.runs_dir()
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for name in DirAccess.get_files_at(dir):
		if name.ends_with(".json"):
			out.append(name)
	out.sort()
	return out


static func load_run(path: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary and data.has("cfg") and data.has("log"):
		return data
	return {}
