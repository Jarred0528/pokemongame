class_name OverworldBattleLog
extends CanvasLayer

# ---------------------------------------------------------------------------
# OverworldBattleLog -- a small message log pinned to the lower-right corner of
# the screen for overworld combat results (no battle UI is up there). Lives as a
# CanvasLayer in the town scene and registers in the "overworld_battle_log"
# group; any system shows lines with:
#
#     get_tree().get_nodes_in_group("overworld_battle_log")[0].show_log([...])
#
# Used when an overworld move KOs a wild creature: "Wild X fainted!",
# "Mudkip gained 26 EXP!", "Mudkip grew to Lv 17!", "Mudkip learned Water Gun!",
# etc. Lines accumulate (newest at the bottom) and the panel fades after a few
# seconds of no new lines. Built entirely in code; the scene node is an empty
# CanvasLayer carrying this script.
# ---------------------------------------------------------------------------

const SHOW_DURATION: float = 5.0
const MAX_LINES: int = 8

var _panel: PanelContainer = null
var _vbox: VBoxContainer = null
var _timer: float = 0.0
var _lines: Array[String] = []


func _ready() -> void:
	add_to_group("overworld_battle_log")
	layer = 51
	_build_ui()


func _build_ui() -> void:
	_panel = PanelContainer.new()
	# Pin to the bottom-right corner and grow toward the top-left as content is
	# added (the container auto-sizes to its labels).
	_panel.anchor_left   = 1.0
	_panel.anchor_top    = 1.0
	_panel.anchor_right  = 1.0
	_panel.anchor_bottom = 1.0
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_panel.grow_vertical   = Control.GROW_DIRECTION_BEGIN
	_panel.offset_left   = -20.0
	_panel.offset_top    = -20.0
	_panel.offset_right  = -20.0
	_panel.offset_bottom = -20.0
	_panel.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	_panel.visible       = false

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.08, 0.82)
	style.set_corner_radius_all(8)
	style.content_margin_left   = 18.0
	style.content_margin_right  = 18.0
	style.content_margin_top    = 12.0
	style.content_margin_bottom = 12.0
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	_vbox = VBoxContainer.new()
	_vbox.add_theme_constant_override("separation", 4)
	_panel.add_child(_vbox)


func _process(delta: float) -> void:
	if _timer > 0.0:
		_timer -= delta
		if _timer <= 0.0:
			_panel.visible = false
			_lines.clear()
			_rebuild_labels()


# Appends one or more lines to the log (newest at the bottom) and shows the panel.
func show_log(lines: Array) -> void:
	if _panel == null:
		return
	for l: Variant in lines:
		_lines.append(str(l))
	while _lines.size() > MAX_LINES:
		_lines.pop_front()
	_rebuild_labels()
	_panel.visible = true
	_timer = SHOW_DURATION


func _rebuild_labels() -> void:
	for c: Node in _vbox.get_children():
		c.queue_free()
	for l: String in _lines:
		var lab: Label = Label.new()
		lab.text = l
		lab.add_theme_font_size_override("font_size", 18)
		lab.add_theme_color_override("font_color", Color.WHITE)
		_vbox.add_child(lab)
