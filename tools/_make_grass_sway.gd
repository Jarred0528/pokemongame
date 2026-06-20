extends SceneTree

# TEMP tool: turn the single hand-drawn grass tuft into a 3-frame wind-sway sheet.
#   Source: sprites/GrassSpriteMap.png -- one grass clump, background baked in
#           (keyed out here the same way as the other sheets).
#   Output: assets/sprites/sheets/Grass_sway.png
#           -- uniform 3 cols x 1 row, bottom-aligned (roots planted):
#              [0] neutral, [1] lean right, [2] lean left.
# Run: Godot --headless --script tools/_make_grass_sway.gd [--import]
#
# The two lean frames are generated from the neutral tuft by a *progressive
# horizontal shear*: each row is shifted sideways by an amount that grows from 0
# at the base to SWAY_PX at the top (eased), so the roots stay put and the blades
# bend -- one source sprite, no hand-drawn extra frames needed.

const PAD := 2
const SWAY_PX := 8          # max horizontal lean of the tip, in source pixels
const BEND_EXP := 1.6       # >1 concentrates the bend toward the top (blade-like)
const ALPHA_THRESH := 0.35
const BG_TOL := 0.16
const DEFRINGE_TOL := 0.32   # wider tol used only on the keyed edge ring
const DEFRINGE_PASSES := 2
const MIN_COMPONENT_AREA := 24   # erase speckle/border noise smaller than this

const SRC := "res://sprites/GrassSpriteMap.png"
const OUT := "res://assets/sprites/sheets/Grass_sway.png"


func _init() -> void:
	_run()
	quit()


func _color_close(a: Color, b: Color, tol: float) -> bool:
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


# Border-seeded BFS: set background-colored, border-connected pixels to alpha 0.
func _key_background(img: Image, w: int, h: int) -> void:
	var bg := img.get_pixel(0, 0)
	if bg.a <= ALPHA_THRESH:
		return   # already transparent background -- nothing to key
	var visited := {}
	var stack: Array[Vector2i] = []
	for x in range(w):
		stack.append(Vector2i(x, 0))
		stack.append(Vector2i(x, h - 1))
	for y in range(h):
		stack.append(Vector2i(0, y))
		stack.append(Vector2i(w - 1, y))
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		if visited.has(p):
			continue
		visited[p] = true
		if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
			continue
		var c := img.get_pixel(p.x, p.y)
		if not _color_close(c, bg, BG_TOL):
			continue
		img.set_pixel(p.x, p.y, Color(0, 0, 0, 0))
		stack.append(Vector2i(p.x + 1, p.y))
		stack.append(Vector2i(p.x - 1, p.y))
		stack.append(Vector2i(p.x, p.y + 1))
		stack.append(Vector2i(p.x, p.y - 1))


# Erase 8-connected opaque components smaller than MIN_COMPONENT_AREA.
func _remove_speckle(img: Image, w: int, h: int) -> void:
	var seen := {}
	for sy in range(h):
		for sx in range(w):
			var start := Vector2i(sx, sy)
			if seen.has(start):
				continue
			if img.get_pixel(sx, sy).a <= ALPHA_THRESH:
				seen[start] = true
				continue
			var comp: Array[Vector2i] = []
			var stack: Array[Vector2i] = [start]
			seen[start] = true
			while not stack.is_empty():
				var p: Vector2i = stack.pop_back()
				comp.append(p)
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
						Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
					var n: Vector2i = p + d
					if n.x < 0 or n.y < 0 or n.x >= w or n.y >= h:
						continue
					if seen.has(n):
						continue
					seen[n] = true
					if img.get_pixel(n.x, n.y).a > ALPHA_THRESH:
						stack.append(n)
			if comp.size() < MIN_COMPONENT_AREA:
				for p in comp:
					img.set_pixel(p.x, p.y, Color(0, 0, 0, 0))


# Shave the anti-aliased halo: opaque edge pixels (touching transparency) whose
# colour is a blend toward the background get cleared. Wider tol than the flood
# key, but only applied on the boundary so interior highlights are kept.
func _defringe(img: Image, w: int, h: int, bg: Color) -> void:
	for _pass in range(DEFRINGE_PASSES):
		var kill: Array[Vector2i] = []
		for y in range(h):
			for x in range(w):
				if img.get_pixel(x, y).a <= ALPHA_THRESH:
					continue
				var edge := false
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var n: Vector2i = Vector2i(x, y) + d
					if n.x < 0 or n.y < 0 or n.x >= w or n.y >= h:
						edge = true
						break
					if img.get_pixel(n.x, n.y).a <= ALPHA_THRESH:
						edge = true
						break
				if edge and _color_close(img.get_pixel(x, y), bg, DEFRINGE_TOL):
					kill.append(Vector2i(x, y))
		for p in kill:
			img.set_pixel(p.x, p.y, Color(0, 0, 0, 0))


# Tight bbox of opaque pixels in the whole image.
func _bbox(img: Image, w: int, h: int) -> Rect2i:
	var minx := w
	var maxx := -1
	var miny := h
	var maxy := -1
	for y in range(h):
		for x in range(w):
			if img.get_pixel(x, y).a > ALPHA_THRESH:
				minx = min(minx, x)
				maxx = max(maxx, x)
				miny = min(miny, y)
				maxy = max(maxy, y)
	if maxx < 0:
		return Rect2i(0, 0, 0, 0)
	return Rect2i(minx, miny, maxx - minx + 1, maxy - miny + 1)


# Blit `src` (a cropped tuft) into `dst` at base (dst_x_center, dst_bottom),
# applying a progressive horizontal shear: row at height fraction t (0=base,
# 1=top) is shifted by round(sway * t^BEND_EXP).
func _blit_sheared(dst: Image, src: Image, sw: int, sh: int,
		dst_cx: int, dst_bottom: int, sway: float) -> void:
	for y in range(sh):
		var t := 0.0 if sh <= 1 else float(sh - 1 - y) / float(sh - 1)
		var shift := int(round(sway * pow(t, BEND_EXP)))
		var dy := dst_bottom - (sh - 1 - y)
		for x in range(sw):
			var c := src.get_pixel(x, y)
			if c.a <= ALPHA_THRESH:
				continue
			var dx := dst_cx - int(sw / 2.0) + x + shift
			if dx < 0 or dx >= dst.get_width() or dy < 0 or dy >= dst.get_height():
				continue
			dst.set_pixel(dx, dy, c)


func _run() -> void:
	var img := Image.load_from_file(ProjectSettings.globalize_path(SRC))
	if img == null:
		push_error("Could not load " + SRC)
		return
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var bg := img.get_pixel(0, 0)
	_key_background(img, w, h)
	_defringe(img, w, h, bg)
	_remove_speckle(img, w, h)

	var bb := _bbox(img, w, h)
	if bb.size.x == 0:
		push_error("no opaque pixels after keying -- check BG_TOL")
		return
	print("GRASS source=%dx%d tuft bbox=%s" % [w, h, str(bb)])

	# Crop to the tuft so shear math is relative to the blades, not the canvas.
	var tuft := Image.create(bb.size.x, bb.size.y, false, Image.FORMAT_RGBA8)
	tuft.fill(Color(0, 0, 0, 0))
	tuft.blit_rect(img, bb, Vector2i.ZERO)
	var tw := tuft.get_width()
	var th := tuft.get_height()

	# Cell must hold the tuft plus the worst-case lean on either side.
	var cell_w := tw + SWAY_PX * 2 + PAD * 2
	var cell_h := th + PAD * 2
	var sways := [0.0, float(SWAY_PX), float(-SWAY_PX)]   # neutral, right, left
	var n := sways.size()

	var sheet := Image.create(cell_w * n, cell_h, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	for col in range(n):
		var cx := col * cell_w + int(cell_w / 2.0)
		var bottom := cell_h - 1 - PAD
		_blit_sheared(sheet, tuft, tw, th, cx, bottom, sways[col])

	var out_path := ProjectSettings.globalize_path(OUT)
	var err := sheet.save_png(out_path)
	if err != OK:
		push_error("save failed (%d)" % err)
	else:
		print("GRASS sway -> cell %dx%d sheet %dx%d (%d frames) -> %s" % [
			cell_w, cell_h, sheet.get_width(), sheet.get_height(), n, OUT])
