extends SceneTree
func _initialize() -> void:
	var out := Image.create(1200, 1000, false, Image.FORMAT_RGBA8)
	var y := 0
	for name in ["04_changed_second", "08_credit_first"]:
		var i := Image.load_from_file("build-loop-tools/film/%s.png" % name)
		i.convert(Image.FORMAT_RGBA8)
		var part := i.get_region(Rect2i(420, 470, 240, 150)); part.resize(800, 500, Image.INTERPOLATE_NEAREST)
		out.blit_rect(part, Rect2i(0, 0, 800, 500), Vector2i(0, y)); y += 500
		print(name, " top ", i.get_pixel(545, 570).to_html(false), " teal ", i.get_pixel(520, 495).to_html(false))
	print("swatches ", Color("#dd817a").to_html(false), load("res://cube_sandbox/cube_sandbox_schemes.gd").CUBE_COLORS[6].to_html(false))
	out.save_png("build-loop-tools/crop.png"); quit()
