class_name PartyPanel
extends CanvasLayer

# ---------------------------------------------------------------------------
# PartyPanel -- overworld party viewer (P key).
#
# Read-only summary of BattleManager.player_party: each member's name, level,
# types and an HP bar. Opens only when BattleManager is INACTIVE; freezes the
# overworld player while open (same mechanism as the bag / battles).
# Closes on P or Esc.
#
# UI is built entirely in code (like StarterSelect) -- the scene is just a
# CanvasLayer with this script, so there are no node paths to keep in sync.
# ---------------------------------------------------------------------------

var _is_open: bool = false
var _root: Control = null          # Rebuilt on each open so stats stay current.


func _ready() -> void:
	add_to_group("party_panel")
	layer = 14   # Below the bag (15) so the bag wins if both ever overlap.
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if _is_open:
		if event.is_action_pressed("open_party") or event.is_action_pressed("ui_cancel"):
			_close()
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("open_party"):
		if BattleManager.get_state() == BattleManager.State.INACTIVE:
			_open()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Open / close
# ---------------------------------------------------------------------------
func _open() -> void:
	_is_open = true
	visible = true
	_freeze_player(true)
	_build_ui()


func _close() -> void:
	_is_open = false
	visible = false
	_freeze_player(false)


func _freeze_player(frozen: bool) -> void:
	for p: Node in get_tree().get_nodes_in_group("player"):
		p.set_physics_process(not frozen)


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------
func _build_ui() -> void:
	if _root != null and is_instance_valid(_root):
		_root.queue_free()

	# Dim backdrop.
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)

	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	var pstyle: StyleBoxFlat = StyleBoxFlat.new()
	pstyle.bg_color = Color(0.07, 0.07, 0.11, 0.92)
	pstyle.set_corner_radius_all(8)
	pstyle.set_content_margin_all(16.0)
	panel.add_theme_stylebox_override("panel", pstyle)
	_root.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	vbox.custom_minimum_size = Vector2(360, 0)
	panel.add_child(vbox)

	var title: Label = Label.new()
	title.text = "PARTY"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3))
	vbox.add_child(title)

	var party: Array = BattleManager.player_party
	if party.is_empty():
		var empty: Label = Label.new()
		empty.text = "No Pokemon yet.\nPick a starter at Birch's bag!"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
		vbox.add_child(empty)
	else:
		for inst: CreatureInstance in party:
			if inst == null or inst.species == null:
				continue
			vbox.add_child(_build_card(inst))

	var hint: Label = Label.new()
	hint.text = "P / Esc to close"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.modulate = Color(0.7, 0.7, 0.7)
	vbox.add_child(hint)


func _build_card(inst: CreatureInstance) -> PanelContainer:
	var card: PanelContainer = PanelContainer.new()
	var cstyle: StyleBoxFlat = StyleBoxFlat.new()
	cstyle.bg_color = Color(0.14, 0.14, 0.22, 1.0)
	cstyle.set_corner_radius_all(6)
	cstyle.set_content_margin_all(8.0)
	card.add_theme_stylebox_override("panel", cstyle)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	# Colour swatch (species body colour).
	var swatch: ColorRect = ColorRect.new()
	swatch.custom_minimum_size = Vector2(44, 44)
	swatch.color = inst.species.body_color
	row.add_child(swatch)

	var info: VBoxContainer = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 3)
	row.add_child(info)

	# Name + level.
	var name_lbl: Label = Label.new()
	name_lbl.text = "%s   Lv %d" % [inst.species.species_name, inst.level]
	name_lbl.add_theme_font_size_override("font_size", 17)
	info.add_child(name_lbl)

	# Types.
	var type_lbl: Label = Label.new()
	var type_text: String = TypeChart.type_name(inst.species.type_1)
	if inst.species.type_2 != TypeChart.Type.NONE:
		type_text += " / " + TypeChart.type_name(inst.species.type_2)
	type_lbl.text = type_text
	type_lbl.add_theme_font_size_override("font_size", 13)
	type_lbl.modulate = TypeChart.type_color(inst.species.type_1)
	info.add_child(type_lbl)

	# HP bar + numbers.
	var max_hp: int = inst.calc_max_hp()
	var cur_hp: int = int(round(inst.current_hp))
	var ratio: float = clampf(float(cur_hp) / float(max(max_hp, 1)), 0.0, 1.0)

	var bar: ProgressBar = ProgressBar.new()
	bar.min_value = 0
	bar.max_value = max_hp
	bar.value = cur_hp
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	var bar_bg: StyleBoxFlat = StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.05, 0.05, 0.08, 1.0)
	bar_bg.set_corner_radius_all(4)
	var bar_fg: StyleBoxFlat = StyleBoxFlat.new()
	bar_fg.bg_color = _hp_color(ratio)
	bar_fg.set_corner_radius_all(4)
	bar.add_theme_stylebox_override("background", bar_bg)
	bar.add_theme_stylebox_override("fill", bar_fg)
	info.add_child(bar)

	var hp_lbl: Label = Label.new()
	hp_lbl.text = "HP  %d / %d" % [cur_hp, max_hp]
	hp_lbl.add_theme_font_size_override("font_size", 12)
	hp_lbl.modulate = Color(0.85, 0.85, 0.85)
	info.add_child(hp_lbl)

	return card


func _hp_color(ratio: float) -> Color:
	if ratio > 0.5:
		return Color(0.3, 0.85, 0.35)   # green
	elif ratio > 0.2:
		return Color(0.95, 0.8, 0.2)    # yellow
	return Color(0.9, 0.25, 0.2)        # red
