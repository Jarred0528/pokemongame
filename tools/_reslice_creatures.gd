extends SceneTree

# TEMP tool: repacks each keyed creature sheet into a clean directional sheet.
#
# Source layout (keyed sheets, 2 cols x 4 rows, transparent gutters):
#   col 0 (left):  rows 1-2 = BACK,  rows 3-4 = FRONT   (vertical facing)
#   col 1 (right): rows 1-2 = LEFT,  rows 3-4 = RIGHT    (horizontal facing)
#   each direction is a 2-frame walk/bob anim.
#
# Output: assets/sprites/sheets/<Name>_dir.png  -- a 2 (cols) x 4 (rows) grid:
#   row 0 = FRONT (toward camera), row 1 = BACK (away),
#   row 2 = LEFT, row 3 = RIGHT.  Each row holds the 2 anim frames.
# Consumers set hframes=2, vframes=4 and index frame = dir_row*2 + anim.
#
# Run: Godot --headless --script tools/_reslice_creatures.gd

const PAD := 4
const ALPHA_THRESH := 0.35

func _init() -> void:
	for name in ["Torchic", "Mudkip", "Treecko"]:
		_process_sheet(name)
	quit()


# Returns the tight bbox of opaque pixels within [x0,x1) x [y0,y1], or a zero-size
# Rect2i if the region is empty.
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


func _process_sheet(name: String) -> void:
	var src_path := "res://assets/sprites/sheets/%sSpriteMap.png" % name
	var img := Image.load_from_file(ProjectSettings.globalize_path(src_path))
	if img == null:
		push_error("Could not load " + src_path)
		return
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var half := int(w / 2.0)

	# 1) Detect the 4 row bands by transparent horizontal gaps (full width).
	var row_has := []
	for y in range(h):
		var any := false
		for x in range(w):
			if img.get_pixel(x, y).a > ALPHA_THRESH:
				any = true
				break
		row_has.append(any)

	var bands := []  # [y0, y1] inclusive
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

	if bands.size() < 4:
		push_error("%s: expected 4 bands, found %d" % [name, bands.size()])
		return

	# 2) Pull the source rects per directional view.
	#    front = left col, rows 3-4 (bands 2,3); back = left col, rows 1-2 (0,1);
	#    left  = right col, rows 1-2 (0,1);       right = right col, rows 3-4 (2,3).
	var views := {
		"front": [_bbox(img, 0, half, bands[2][0], bands[2][1]),
				  _bbox(img, 0, half, bands[3][0], bands[3][1])],
		"back":  [_bbox(img, 0, half, bands[0][0], bands[0][1]),
				  _bbox(img, 0, half, bands[1][0], bands[1][1])],
		"left":  [_bbox(img, half, w, bands[0][0], bands[0][1]),
				  _bbox(img, half, w, bands[1][0], bands[1][1])],
		"right": [_bbox(img, half, w, bands[2][0], bands[2][1]),
				  _bbox(img, half, w, bands[3][0], bands[3][1])],
	}

	# 3) Uniform cell sized to the largest frame across every view.
	var cell_w := 0
	var cell_h := 0
	for key in views:
		for r in views[key]:
			cell_w = max(cell_w, r.size.x)
			cell_h = max(cell_h, r.size.y)
	cell_w += PAD * 2
	cell_h += PAD * 2

	# 4) Pack into a 2 (cols) x 4 (rows) grid: front, back, left, right.
	var order := ["front", "back", "left", "right"]
	var sheet := Image.create(cell_w * 2, cell_h * 4, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0, 0, 0, 0))
	for row in range(order.size()):
		var frames: Array = views[order[row]]
		for col in range(2):
			var r: Rect2i = frames[col]
			if r.size.x == 0:
				continue
			# Horizontally centered, bottom-aligned (feet planted) in the cell.
			var dst_x := col * cell_w + int((cell_w - r.size.x) / 2.0)
			var dst_y := row * cell_h + (cell_h - PAD - r.size.y)
			sheet.blit_rect(img, r, Vector2i(dst_x, dst_y))

	var out_path := ProjectSettings.globalize_path(
		"res://assets/sprites/sheets/%s_dir.png" % name)
	var err := sheet.save_png(out_path)
	if err != OK:
		push_error("%s: save failed (%d)" % [name, err])
	else:
		print("RESLICE %s -> cell %dx%d sheet %dx%d (front/back/side x2)" % [
			name, cell_w, cell_h, sheet.get_width(), sheet.get_height()])
