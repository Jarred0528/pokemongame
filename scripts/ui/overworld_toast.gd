class_name OverworldToast
extends CanvasLayer

# ---------------------------------------------------------------------------
# OverworldToast -- a lightweight bottom-of-screen message banner for the
# overworld (no battle UI is visible there). Lives as a CanvasLayer in the
# town scene and registers in the "overworld_toast" group; any system can call
#
#     get_tree().get_nodes_in_group("overworld_toast")[0].show_toast("...")
#
# Currently used by WildEncounter to announce overworld captures
# ("X was caught!" / "X broke free!"). The whole banner is built in code so the
# scene file is just an empty CanvasLayer carrying this script.
# ---------------------------------------------------------------------------

const SHOW_DURATION: float = 2.5

var _root: Control = null
var _label: Label  = null
var _timer: float  = 0.0


func _ready() -> void:
	add_to_group("overworld_toast")
	layer = 50
	_build_ui()


func _build_ui() -> void:
	_root = CenterContainer.new()
	_root.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_root.offset_top    = -130.0
	_root.offset_bottom = -50.0
	_root.mouse_filter  = Control.MOUSE_FILTER_IGNORE
	_root.visible       = false
	add_child(_root)

	var panel: PanelContainer = PanelContainer.new()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.08, 0.82)
	style.set_corner_radius_all(8)
	style.content_margin_left   = 22.0
	style.content_margin_right  = 22.0
	style.content_margin_top    = 12.0
	style.content_margin_bottom = 12.0
	panel.add_theme_stylebox_override("panel", style)
	_root.add_child(panel)

	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_color", Color.WHITE)
	panel.add_child(_label)


func _process(delta: float) -> void:
	if _timer > 0.0:
		_timer -= delta
		if _timer <= 0.0 and _root != null:
			_root.visible = false


func show_toast(text: String) -> void:
	if _label == null or _root == null:
		return
	_label.text   = text
	_root.visible = true
	_timer        = SHOW_DURATION
