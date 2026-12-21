extends SceneTree
## Renders art/app_icon.png, the App Store icon: icon.svg at 1024 x 1024,
## square (iOS rounds the corners itself) and with no alpha channel, which
## App Store Connect requires.
##
##   godot --headless --path . --script res://tools/make_icon.gd


func _initialize() -> void:
	var svg := FileAccess.get_file_as_string("res://icon.svg")
	# Full bleed: drop the rounded corners of the in-editor icon.
	svg = svg.replace('rx="28" ', "")
	var img := Image.new()
	var err := img.load_svg_from_string(svg, 1024.0 / 128.0)
	if err != OK:
		push_error("could not render icon.svg: %d" % err)
		quit(1)
		return
	img.convert(Image.FORMAT_RGB8)
	img.save_png("res://art/app_icon.png")
	print("art/app_icon.png: %dx%d" % [img.get_width(), img.get_height()])
	quit()
