extends RefCounted
## The notices the game must carry for what it is built with. Godot brings its
## own list of everything inside it, so that part always matches the engine
## the build was made with; the rest are kept in data/licenses.json.


## Parts to a piece.
const PIECE := 15


## The license of something other than Godot, by its id in the data.
static func license(id: String) -> String:
	for row: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://data/licenses.json")).licenses:
		if row.id == id:
			return String(row.text)
	return ""


## Who made each part inside Godot, and the license it is under.
## In pieces, so the list can be put on screen a little at a time.
static func parts() -> Array[String]:
	var out: Array[String] = []
	for part: Dictionary in Engine.get_copyright_info():
		var who: Array[String] = [String(part.name)]
		for piece: Dictionary in part.parts:
			for holder: String in piece.copyright:
				var line := "© " + holder.replace("\\'", "'").replace("\\\"", "\"")
				if not who.has(line):
					who.append(line)
			var under := "(%s)" % piece.license
			if not who.has(under):
				who.append(under)
		out.append("\n".join(who))
	var pieces: Array[String] = []
	for i in range(0, out.size(), PIECE):
		pieces.append("\n\n".join(out.slice(i, i + PIECE)))
	return pieces


## The full text of every license named in parts(), by name.
static func part_licenses() -> Dictionary:
	return Engine.get_license_info()


## Licenses come wrapped at 70 or 80 letters, too wide for a phone. Joins the
## lines of each paragraph so they wrap to the card. Rules are dropped, and
## list items and headings in capitals keep a line of their own.
static func reflow(text: String) -> String:
	var item := RegEx.create_from_string("^([-*•©]|\\(?[0-9a-zA-Z]{1,2}[.)] |Copyright )")
	var out: Array[String] = []
	var open := false
	for raw in text.split("\n"):
		var line := raw.strip_edges()
		if line == "" or line.lstrip("-=*_ ") == "":
			open = false
		elif open and item.search(line) == null and not _heading(out[-1]):
			out[-1] += " " + line
		else:
			if not open and not out.is_empty():
				out.append("")
			out.append(line)
			open = true
	return "\n".join(out)


static func _heading(line: String) -> bool:
	return line.length() < 50 and line == line.to_upper() and line != line.to_lower()
