class_name StarterSelect
extends CanvasLayer

# ---------------------------------------------------------------------------
# StarterSelect -- Birch's-bag starter picker (Treecko / Torchic / Mudkip).
#
# Opened by BirchBag.open(on_closed). Keys 1-3 or arrows + Enter/E confirm;
# there is intentionally NO cancel -- the game needs a starter to proceed.
# On confirm: appends a Lv5 CreatureInstance to the party, sets
# GameState.starter_id, and calls on_closed.
#
# UI is built in code: three panels (name, types, color swatch).
# ---------------------------------------------------------------------------

const STARTER_LEVEL: int = 5

var _panels: Array[PanelContainer] = []
var _ids: Array[String] = ["treecko", "torchic", "mudkip"]
var _species: Array[SpeciesData] = []
var _cursor: int = 0
var _on_closed: Callable = Callable()
var _is_open: bool = false


func _ready() -> void:
	add_to_group("starter_select")
	visible = false
	_build_ui()


func open(on_closed: Callable) -> void:
	if GameState.has_starter():
		return
	_on_closed = on_closed
	_cursor = 0
	_is_open = true
	visible = true
	_refresh_highlight()


func _build_ui() -> void:
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	center.add_child(vbox)

	var title: Label = Label.new()
	title.text = "Choose your first Pokemon!"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	vbox.add_child(title)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 18)
	vbox.add_child(hbox)

	for i: int in range(_ids.size()):
		var sp: SpeciesData = load(GameState.STARTERS[_ids[i]]) as SpeciesData
		_species.append(sp)

		var panel: PanelContainer = PanelContainer.new()
		var inner: VBoxContainer = VBoxContainer.new()
		inner.add_theme_constant_override("separation", 6)
		inner.custom_minimum_size = Vector2(170, 0)
		panel.add_child(inner)

		var swatch: ColorRect = ColorRect.new()
		swatch.custom_minimum_size = Vector2(0, 90)
		swatch.color = sp.body_color if sp != null else Color(0.4, 0.4, 0.4)
		inner.add_child(swatch)

		var name_lbl: Label = Label.new()
		name_lbl.text = "(%d) %s" % [i + 1, sp.species_name if sp != null else "???"]
		name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lbl.add_theme_font_size_override("font_size", 20)
		inner.add_child(name_lbl)

		var type_lbl: Label = Label.new()
		var type_text: String = ""
		if sp != null:
			type_text = TypeChart.type_name(sp.type_1)
			if sp.type_2 != TypeChart.Type.NONE:
				type_text += " / " + TypeChart.type_name(sp.type_2)
		type_lbl.text = type_text
		type_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		type_lbl.modulate = TypeChart.type_color(sp.type_1) if sp != null else Color.WHITE
		inner.add_child(type_lbl)

		hbox.add_child(panel)
		_panels.append(panel)

		# Mouse support: click a panel to pick it.
		var captured: int = i
		panel.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
				_cursor = captured
				_confirm()
		)

	var hint: Label = Label.new()
	hint.text = "Arrows / 1-3 to select   Enter to confirm"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.modulate = Color(0.85, 0.85, 0.85)
	vbox.add_child(hint)


func _unhandled_input(event: InputEvent) -> void:
	if not _is_open:
		return

	if event is InputEventKey and event.pressed:
		var keycode: int = (event as InputEventKey).physical_keycode
		if keycode >= KEY_1 and keycode <= KEY_3:
			_cursor = keycode - KEY_1
			_refresh_highlight()
			_confirm()
			get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed("ui_right"):
		_cursor = (_cursor + 1) % _panels.size()
		_refresh_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_left"):
		_cursor = (_cursor - 1 + _panels.size()) % _panels.size()
		_refresh_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("battle_interact"):
		_confirm()
		get_viewport().set_input_as_handled()


func _refresh_highlight() -> void:
	for i: int in range(_panels.size()):
		_panels[i].modulate = Color(1.35, 1.35, 0.9, 1.0) if i == _cursor \
		                    else Color(0.82, 0.82, 0.82, 1.0)


func _confirm() -> void:
	if not _is_open:
		return
	var sp: SpeciesData = _species[_cursor] if _cursor < _species.size() else null
	if sp == null:
		return

	BattleManager.player_party.append(CreatureInstance.make(sp, STARTER_LEVEL))
	GameState.starter_id = _ids[_cursor]

	_is_open = false
	visible = false
	if _on_closed.is_valid():
		_on_closed.call()
