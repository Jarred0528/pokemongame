extends SceneTree

# TEMP tool: key out the rival sheet's baked background and repack into a clean
# grid. Source RivalSpriteMap.png is a 3-col (walk frames) x 4-row (directions)
# character sheet with an opaque background. Output:
#   assets/sprites/sheets/Rival_grid.png -- uniform 3 cols x 4 rows grid.
# Run: Godot --headless --script tools/_reslice_rival.gd

const PAD := 4
const ALPHA_THRESH := 0.35
const BG_TOL := 0.16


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


func _process_sheet() -> void:
	var src := ProjectSettings.globalize_path("res://sprites/RivalSpriteMap.png")
	var img := Image.load_from_file(src)
	if img == null:
		push_error("Could not load RivalSpriteMap.png")
		return
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	print("RIVAL size=%dx%d corner00=%s" % [w, h, str(img.get_pixel(0, 0))])

	_key_background(img, w, h)

	# Detect row bands by full-width transparent gaps.
	var row_has := []
	for y in range(h):
		var any := false
		for x in range(w):
			if img.get_pixel(x, y).a > ALPHA_THRESH:
				any = true
				break
		row_has.append(any)
	var bands := []
	var in_band := false
	var start := 0
	for y in range(h):
		if row_has[y] and not in_band:
			in_band = true
			start = y
		elif not row_has[y] and in_band:
			in_band = false
			bands.append([start, y - 1])
	if in_band:
		bands.append([start, h - 1])
	print("RIVAL row bands found=%d -> %s" % [bands.size(), str(bands)])
	if bands.size() < 4:
		push_error("expected 4 row bands")
		return

	# Within each of the 4 rows, detect up to 3 column frames by vertical gaps.
	var grid := []  # grid[row] = Array of Rect2i (one per detected frame)
	for b in range(4):
		var y0: int = bands[b][0]
		var y1: int = bands[b][1]
		var col_has := []
		for x in range(w):
			var any2 := false
			for y in range(y0, y1 + 1):
				if img.get_pixel(x, y).a > ALPHA_THRESH:
					any2 = true
					break
			col_has.append(any2)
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
		var rects: Array = []
		for cb in cbands:
			rects.append(_bbox(img, cb[0], cb[1] + 1, y0, y1))
		grid.append(rects)
		print("RIVAL row %d frames=%d" % [b, rects.size()])

	# Uniform cell = largest frame across the sheet + padding.
	var cell_w := 0
	var cell_h := 0
	for rects in grid:
		for r in rects:
			cell_w = max(cell_w, r.size.x)
			cell_h = max(cell_h, r.size.y)
	cell_w += PAD * 2
	cell_h += PAD * 2

	# Pack into a uniform 3-col x 4-row grid (h-centered, bottom-aligned).
	var sheet := Image.create(cell_w * 3, cell_h * 4, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	for row in range(4):
		var rects: Array = grid[row]
		for col in range(min(3, rects.size())):
			var r: Rect2i = rects[col]
			if r.size.x == 0:
				continue
			var dst_x := col * cell_w + int((cell_w - r.size.x) / 2.0)
			var dst_y := row * cell_h + (cell_h - PAD - r.size.y)
			sheet.blit_rect(img, r, Vector2i(dst_x, dst_y))

	var out_path := ProjectSettings.globalize_path(
		"res://assets/sprites/sheets/Rival_grid.png")
	var err := sheet.save_png(out_path)
	if err != OK:
		push_error("save failed (%d)" % err)
	else:
		print("RESLICE Rival -> cell %dx%d sheet %dx%d" % [
			cell_w, cell_h, sheet.get_width(), sheet.get_height()])
