class_name MoveWheel
extends Control

# ---------------------------------------------------------------------------
# MoveWheel -- a radial move-selection menu for overworld move use.
#
# Built and shown by OverworldMove (on the player). The player holds R to open
# it; the mouse angle from screen center selects a wedge. Each wedge is one of
# the lead creature's unlocked moves; STATUS moves render greyed and can't be
# selected. The whole thing is drawn in _draw(); the owner feeds it the move
# list and pushes the live mouse position each frame.
#
# Entry dict shape (one per wedge):
#   { "name": String, "color": Color, "usable": bool }
# ---------------------------------------------------------------------------

const OUTER_RADIUS: float = 165.0
const INNER_RADIUS: float = 72.0
const DEADZONE_RADIUS: float = 46.0   # mouse inside this picks nothing
const ARC_SEGMENTS: int = 10          # polygon resolution per wedge edge

var _entries: Array[Dictionary] = []
var _selected: int = -1
var _center: Vector2 = Vector2.ZERO

# When set (by the owner each frame), the wheel centers on this viewport point --
# the player's on-screen position -- instead of the screen center.
var _center_value: Vector2 = Vector2.ZERO
var _has_center: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# Pins the wheel center to a viewport point (e.g. the player's screen position).
func set_center(point: Vector2) -> void:
	_center_value = point
	_has_center = true


func _resolve_center() -> Vector2:
	return _center_value if _has_center else size * 0.5


# Replaces the wheel contents and resets the highlight.
func set_moves(entries: Array[Dictionary]) -> void:
	_entries = entries
	_selected = -1
	queue_redraw()


# Feeds the live mouse position; recomputes the highlighted wedge and redraws.
# Returns the selected index (-1 when the cursor is in the dead center).
func update_selection(mouse_pos: Vector2) -> int:
	_center = _resolve_center()
	var n: int = _entries.size()
	if n == 0:
		_selected = -1
		queue_redraw()
		return -1

	var offset: Vector2 = mouse_pos - _center
	if offset.length() < DEADZONE_RADIUS:
		_selected = -1
		queue_redraw()
		return -1

	# Wedge 0 is centered at the top (-90 deg); angles increase clockwise.
	var wedge: float = TAU / float(n)
	var ang: float = offset.angle() + PI * 0.5      # 0 at top
	ang = fposmod(ang + wedge * 0.5, TAU)            # shift so wedge 0 straddles top
	_selected = int(ang / wedge) % n
	queue_redraw()
	return _selected


func get_selected() -> int:
	return _selected


func _draw() -> void:
	_center = _resolve_center()
	var n: int = _entries.size()
	if n == 0:
		return

	var font: Font = ThemeDB.fallback_font
	var wedge: float = TAU / float(n)

	for i: int in range(n):
		var entry: Dictionary = _entries[i]
		var usable: bool = entry.get("usable", true)
		var is_sel: bool = (i == _selected) and usable

		# Wedge 0 is centered at the top; first wedge spans [-90-half, -90+half].
		var a0: float = -PI * 0.5 - wedge * 0.5 + wedge * float(i)
		var a1: float = a0 + wedge
		var outer: float = OUTER_RADIUS + (12.0 if is_sel else 0.0)

		var base: Color = entry.get("color", Color(0.6, 0.6, 0.6, 1.0))
		var fill: Color
		if not usable:
			fill = Color(0.18, 0.18, 0.2, 0.78)        # greyed status move
		elif is_sel:
			fill = Color(base.r, base.g, base.b, 0.95)
		else:
			fill = Color(base.r * 0.55, base.g * 0.55, base.b * 0.55, 0.82)

		_draw_wedge(a0, a1, INNER_RADIUS, outer, fill)

		# Label at the wedge's mid-angle.
		var mid: float = (a0 + a1) * 0.5
		var label_r: float = (INNER_RADIUS + outer) * 0.5
		var lpos: Vector2 = _center + Vector2(cos(mid), sin(mid)) * label_r
		var text: String = String(entry.get("name", "?"))
		var fsize: int = 16
		var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, fsize).x
		var tcol: Color = Color(0.5, 0.5, 0.55, 1.0) if not usable else Color.WHITE
		draw_string(font, lpos - Vector2(tw * 0.5, -6.0), text,
			HORIZONTAL_ALIGNMENT_CENTER, -1, fsize, tcol)

	# Center hub.
	draw_circle(_center, DEADZONE_RADIUS - 6.0, Color(0.08, 0.08, 0.1, 0.85))
	var hint: String = "Release R" if _selected >= 0 else "Pick a move"
	var hw: float = font.get_string_size(hint, HORIZONTAL_ALIGNMENT_CENTER, -1, 13).x
	draw_string(font, _center - Vector2(hw * 0.5, -4.0), hint,
		HORIZONTAL_ALIGNMENT_CENTER, -1, 13, Color(0.85, 0.85, 0.9, 1.0))


# Filled annular sector between [r_inner, r_outer] over the angle span [a0, a1].
func _draw_wedge(a0: float, a1: float, r_inner: float, r_outer: float, col: Color) -> void:
	var pts: PackedVector2Array = PackedVector2Array()
	# Outer arc forward, inner arc backward -> closed ring slice.
	for s: int in range(ARC_SEGMENTS + 1):
		var t: float = float(s) / float(ARC_SEGMENTS)
		var a: float = lerpf(a0, a1, t)
		pts.append(_center + Vector2(cos(a), sin(a)) * r_outer)
	for s: int in range(ARC_SEGMENTS + 1):
		var t: float = float(s) / float(ARC_SEGMENTS)
		var a: float = lerpf(a1, a0, t)
		pts.append(_center + Vector2(cos(a), sin(a)) * r_inner)
	draw_colored_polygon(pts, col)
