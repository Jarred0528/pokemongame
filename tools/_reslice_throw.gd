extends SceneTree

# TEMP tool: key out the magenta background of the player's pokeball-throw
# reference sheet and repack into a clean grid.
#   Source: sprites/PlayerCharacterWithPokeball.png -- 367x97, a single row of
#           5 throw frames (wind-up -> release), magenta background baked in.
#   Output: assets/sprites/sheets/PlayerThrow_grid.png -- uniform 5 cols x 1 row.
# Run: Godot --headless --script tools/_reslice_throw.gd
#
# Same pipeline as tools/_reslice_rival.gd: border-seeded BFS keys the bg to
# alpha, column gaps split the frames, each is bbox'd and repacked h-centered +
# bottom-aligned (planted feet) into an even grid. Falls back to an even 5-way
# split if gap detection doesn't find exactly 5 frames.

const FRAMES := 5
const PAD := 4
const ALPHA_THRESH := 0.35
const BG_TOL := 0.16
const MIN_COMPONENT_AREA := 40   # erase speckle/border noise smaller than this


func _init() -> void:
	_process_sheet()
	quit()


func _color_close(a: Color, b: Color, tol: float) -> bool:
	return absf(a.r - b.r) <= tol and absf(a.g - b.g) <= tol and absf(a.b - b.b) <= tol


# Border-seeded BFS: set background-colored, border-connected pixels to alpha 0.
func _key_background(img: Image, w: int, h: int) -> void:
	var bg := img.get_pixel(0, 0)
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


# Erase 8-connected opaque components smaller than MIN_COMPONENT_AREA, which
# clears the stray border stripe / specks left after keying so they don't
# pollute the frame bboxes.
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
			# BFS this component.
			var comp: Array[Vector2i] = []
			var stack: Array[Vector2i] = [start]
			seen[start] = true
			while not stack.is_empty():
				var p: Vector2i = stack.pop_back()
				comp.append(p)
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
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


# Tight bbox of opaque pixels in [x0,x1) x [y0,y1].
func _bbox(img: Image, x0: int, x1: int, y0: int, y1: int) -> Rect2i:
	var minx := x1
	var maxx := -1
	var miny := y1
	var maxy := y0
	for y in range(y0, y1 + 1):
		for x in range(x0, x1):
			if img.get_pixel(x, y).a > ALPHA_THRESH:
				minx = min(minx, x)
				maxx = max(maxx, x)
				miny = min(miny, y)
				maxy = max(maxy, y)
	if maxx < 0:
		return Rect2i(0, 0, 0, 0)
	return Rect2i(minx, miny, maxx - minx + 1, maxy - miny + 1)


const SRC := "res://sprites/PlayerCharacterThrowingAnimationLarger.png"

func _process_sheet() -> void:
	var src := ProjectSettings.globalize_path(SRC)
	var img := Image.load_from_file(src)
	if img == null:
		push_error("Could not load " + SRC)
		return
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	print("THROW size=%dx%d corner00=%s" % [w, h, str(img.get_pixel(0, 0))])

	_key_background(img, w, h)
	_remove_speckle(img, w, h)

	# After cleanup, the content vertical extent gives the row band.
	var content := _bbox(img, 0, w, 0, h - 1)
	var y0 := content.position.y
	var y1 := content.position.y + content.size.y - 1
	print("THROW content row y=[%d..%d] x=[%d..%d]"
		% [y0, y1, content.position.x, content.position.x + content.size.x - 1])

	# Prefer clean column-gap detection (no neighbor bleed). If the figures are
	# well separated this finds exactly FRAMES bands; if arms touch across the
	# magenta gap it won't, and we fall back to an even FRAMES-way split.
	var col_has := []
	for x in range(w):
		var any := false
		for y in range(y0, y1 + 1):
			if img.get_pixel(x, y).a > ALPHA_THRESH:
				any = true
				break
		col_has.append(any)
	var cbands := []
	var cin := false
	var cstart := 0
	for x in range(w):
		if col_has[x] and not cin:
			cin = true
			cstart = x
		elif not col_has[x] and cin:
			cin = false
			cbands.append([cstart, x - 1])
	if cin:
		cbands.append([cstart, w - 1])
	print("THROW column bands found=%d -> %s" % [cbands.size(), str(cbands)])

	var rects: Array[Rect2i] = []
	if cbands.size() == FRAMES:
		for cb in cbands:
			rects.append(_bbox(img, cb[0], cb[1] + 1, y0, y1))
	else:
		push_warning("expected %d bands, got %d -- using even split"
			% [FRAMES, cbands.size()])
		for i in range(FRAMES):
			var fx0 := int(round(float(i) * w / FRAMES))
			var fx1 := int(round(float(i + 1) * w / FRAMES)) - 1
			rects.append(_bbox(img, fx0, fx1 + 1, y0, y1))
	for i in range(rects.size()):
		print("THROW frame %d bbox=%s" % [i, str(rects[i])])

	# Uniform cell = largest frame + padding.
	var cell_w := 0
	var cell_h := 0
	for r in rects:
		cell_w = max(cell_w, r.size.x)
		cell_h = max(cell_h, r.size.y)
	cell_w += PAD * 2
	cell_h += PAD * 2

	# Pack into a uniform FRAMES-col x 1-row grid (h-centered, bottom-aligned).
	var sheet := Image.create(cell_w * FRAMES, cell_h, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	for col in range(FRAMES):
		var r: Rect2i = rects[col]
		if r.size.x == 0:
			continue
		var dst_x := col * cell_w + int((cell_w - r.size.x) / 2.0)
		var dst_y := cell_h - PAD - r.size.y
		sheet.blit_rect(img, r, Vector2i(dst_x, dst_y))

	var out_path := ProjectSettings.globalize_path(
		"res://assets/sprites/sheets/PlayerThrow_grid.png")
	var err := sheet.save_png(out_path)
	if err != OK:
		push_error("save failed (%d)" % err)
	else:
		print("RESLICE Throw -> cell %dx%d sheet %dx%d" % [
			cell_w, cell_h, sheet.get_width(), sheet.get_height()])
