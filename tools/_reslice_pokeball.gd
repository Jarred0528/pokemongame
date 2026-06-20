extends SceneTree

# TEMP tool: key out the green background of the hand-drawn Poke Ball sheets and
# repack the three capture frames into one clean grid.
#   Sources (green background baked in):
#     sprites/Pokeballspritemap.png        -- 1 col x 2 rows: closed (top),
#                                             half-open (bottom)
#     sprites/FullyOpenPokeballSpriteMap.png -- single fully-open frame
#   Output: assets/sprites/sheets/Pokeball_grid.png
#           -- uniform 3 cols x 1 row: [closed, half-open, fully-open],
#              h-centered + bottom-aligned (the ball's base stays planted while
#              the lid opens upward).
# Run: Godot --headless --script tools/_reslice_pokeball.gd [--import]
#
# Same pipeline as tools/_reslice_throw.gd: border-seeded BFS keys the bg to
# alpha, then 8-connected speckle removal, then per-frame bbox + repack.

const PAD := 3
const ALPHA_THRESH := 0.35
const BG_TOL := 0.18
const MIN_COMPONENT_AREA := 30   # erase speckle/border noise smaller than this

const SRC_MAIN := "res://sprites/Pokeballspritemap.png"
const SRC_OPEN := "res://sprites/FullyOpenPokeballSpriteMap.png"
const OUT := "res://assets/sprites/sheets/Pokeball_grid.png"


func _init() -> void:
	_process_sheets()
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


# Splits an image into horizontal row bands (rows with any opaque pixel).
func _row_bands(img: Image, w: int, h: int) -> Array:
	var row_has := []
	for y in range(h):
		var any := false
		for x in range(w):
			if img.get_pixel(x, y).a > ALPHA_THRESH:
				any = true
				break
		row_has.append(any)
	var bands := []
	var rin := false
	var rstart := 0
	for y in range(h):
		if row_has[y] and not rin:
			rin = true
			rstart = y
		elif not row_has[y] and rin:
			rin = false
			bands.append([rstart, y - 1])
	if rin:
		bands.append([rstart, h - 1])
	return bands


func _load_clean(path: String) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null:
		push_error("Could not load " + path)
		return null
	img.convert(Image.FORMAT_RGBA8)
	_key_background(img, img.get_width(), img.get_height())
	_remove_speckle(img, img.get_width(), img.get_height())
	return img


func _process_sheets() -> void:
	# --- frames 0 (closed) & 1 (half-open) come from the stacked main sheet ---
	var main := _load_clean(SRC_MAIN)
	if main == null:
		return
	var mw := main.get_width()
	var mh := main.get_height()
	var bands := _row_bands(main, mw, mh)
	print("POKEBALL main=%dx%d row bands=%d -> %s" % [mw, mh, bands.size(), str(bands)])
	if bands.size() != 2:
		push_warning("expected 2 row bands in main sheet, got %d" % bands.size())

	# --- frame 2 (fully open) from its own sheet ---
	var openimg := _load_clean(SRC_OPEN)
	if openimg == null:
		return
	var ow := openimg.get_width()
	var oh := openimg.get_height()

	# Collect (image, rect) for the three frames in order.
	var frames := []   # each: [Image, Rect2i]
	for b in bands:
		frames.append([main, _bbox(main, 0, mw, b[0], b[1])])
	frames.append([openimg, _bbox(openimg, 0, ow, 0, oh - 1)])
	for i in range(frames.size()):
		print("POKEBALL frame %d bbox=%s" % [i, str(frames[i][1])])

	var n := frames.size()

	# Uniform cell = largest frame + padding.
	var cell_w := 0
	var cell_h := 0
	for f in frames:
		var r: Rect2i = f[1]
		cell_w = max(cell_w, r.size.x)
		cell_h = max(cell_h, r.size.y)
	cell_w += PAD * 2
	cell_h += PAD * 2

	# Pack into an n-col x 1-row grid (h-centered, bottom-aligned).
	var sheet := Image.create(cell_w * n, cell_h, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	for col in range(n):
		var src: Image = frames[col][0]
		var r: Rect2i = frames[col][1]
		if r.size.x == 0:
			continue
		var dst_x := col * cell_w + int((cell_w - r.size.x) / 2.0)
		var dst_y := cell_h - PAD - r.size.y
		sheet.blit_rect(src, r, Vector2i(dst_x, dst_y))

	var out_path := ProjectSettings.globalize_path(OUT)
	var err := sheet.save_png(out_path)
	if err != OK:
		push_error("save failed (%d)" % err)
	else:
		print("RESLICE Pokeball -> cell %dx%d sheet %dx%d (%d frames)" % [
			cell_w, cell_h, sheet.get_width(), sheet.get_height(), n])
