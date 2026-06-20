class_name OverworldBag
extends CanvasLayer

# ---------------------------------------------------------------------------
# OverworldBag -- bag menu accessible from the overworld (B key).
#
# Opens only when BattleManager is INACTIVE.
# Freezes overworld player movement while open (same mechanism as battles).
# Closes on Esc or B.
#
# Item behaviour:
#   Poke Ball   -- listed but not usable (message: "Use in battle only.")
#   Rare Candy  -- opens a party picker; using one levels the chosen Pokemon
#                  by 1, sets its EXP to the next-level threshold, heals the
#                  HP gain, and unlocks any newly learnable move (stored on
#                  the data layer; the next battle spawn reads it automatically).
#
# NODE PATHS (must match overworld_bag.tscn):
#   $Panel/VBox/TitleLabel
#   $Panel/VBox/ItemList       (VBoxContainer for item buttons)
#   $Panel/VBox/PartyList      (VBoxContainer for party picker, hidden by default)
#   $Panel/VBox/MessageLabel
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Screen-state enum -- tracks whether we are showing items or the candy target
# picker
# ---------------------------------------------------------------------------
enum BagState { CLOSED, ITEMS, CANDY_PICK }

@onready var _item_vbox:    VBoxContainer = $Panel/VBox/ItemList
@onready var _party_vbox:   VBoxContainer = $Panel/VBox/PartyList
@onready var _msg_label:    Label         = $Panel/VBox/MessageLabel

var _state:           BagState      = BagState.CLOSED
var _cursor:          int           = 0
var _item_buttons:    Array[Button] = []
var _party_buttons:   Array[Button] = []

# Seconds to show the message label before auto-hiding
const MSG_DURATION: float = 2.5
var _msg_timer: float = 0.0


# ---------------------------------------------------------------------------
# _ready
# ---------------------------------------------------------------------------
func _ready() -> void:
	add_to_group("overworld_bag")
	visible = false
	if _party_vbox != null:
		_party_vbox.visible = false
	if _msg_label != null:
		_msg_label.visible = false


# ---------------------------------------------------------------------------
# Per-frame: message timer + open_bag toggle
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	if _msg_timer > 0.0:
		_msg_timer -= delta
		if _msg_timer <= 0.0 and _msg_label != null:
			_msg_label.visible = false


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	# B or Esc closes if the bag is open.
	if _state != BagState.CLOSED:
		if event.is_action_pressed("open_bag") or event.is_action_pressed("ui_cancel"):
			_close()
			get_viewport().set_input_as_handled()
			return

	# B opens the bag (only in the overworld).
	if event.is_action_pressed("open_bag"):
		if BattleManager.get_state() == BattleManager.State.INACTIVE:
			_open()
			get_viewport().set_input_as_handled()
		return

	if _state == BagState.ITEMS:
		_handle_items_keyboard(event)
	elif _state == BagState.CANDY_PICK:
		_handle_candy_keyboard(event)


func _handle_items_keyboard(event: InputEvent) -> void:
	var count: int = _item_buttons.size()
	if count == 0:
		return
	var back_idx: int = count - 1

	if event.is_action_pressed("ui_down"):
		_cursor = (_cursor + 1) % count
		_refresh_item_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up"):
		_cursor = (_cursor - 1 + count) % count
		_refresh_item_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("battle_interact"):
		if _cursor == back_idx:
			_close()
		elif _cursor < _item_buttons.size() and not _item_buttons[_cursor].disabled:
			_item_buttons[_cursor].emit_signal("pressed")
		get_viewport().set_input_as_handled()


func _handle_candy_keyboard(event: InputEvent) -> void:
	var count: int = _party_buttons.size()
	if count == 0:
		return
	var back_idx: int = count - 1

	if event.is_action_pressed("ui_cancel"):
		# Back to item list without closing the whole bag
		_show_item_list()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("ui_down"):
		_cursor = (_cursor + 1) % count
		_refresh_party_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up"):
		_cursor = (_cursor - 1 + count) % count
		_refresh_party_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("battle_interact"):
		if _cursor == back_idx:
			_show_item_list()
		elif _cursor < _party_buttons.size() and not _party_buttons[_cursor].disabled:
			_party_buttons[_cursor].emit_signal("pressed")
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Open / close
# ---------------------------------------------------------------------------
func _open() -> void:
	_state = BagState.ITEMS
	visible = true
	_freeze_player(true)
	_build_item_buttons()


func _close() -> void:
	_state = BagState.CLOSED
	visible = false
	_freeze_player(false)


func _freeze_player(frozen: bool) -> void:
	var players: Array = get_tree().get_nodes_in_group("player")
	for p: Node in players:
		p.set_physics_process(not frozen)


# ---------------------------------------------------------------------------
# Item list
# ---------------------------------------------------------------------------
func _show_item_list() -> void:
	_state = BagState.ITEMS
	_cursor = 0
	if _item_vbox != null:
		_item_vbox.visible = true
	if _party_vbox != null:
		_party_vbox.visible = false
	_build_item_buttons()


func _build_item_buttons() -> void:
	for b: Button in _item_buttons:
		if is_instance_valid(b):
			b.queue_free()
	_item_buttons.clear()

	if _item_vbox == null:
		return

	# Poke Ball -- listed but not usable overworld
	var ball_count: int  = BattleManager.bag.get("poke_ball", 0)
	var ball_btn: Button = Button.new()
	ball_btn.text        = "Poke Ball  x%d" % ball_count
	ball_btn.disabled    = true   # Always disabled in overworld
	ball_btn.modulate    = Color(0.55, 0.55, 0.55, 1.0)
	_item_vbox.add_child(ball_btn)
	_item_buttons.append(ball_btn)
	ball_btn.pressed.connect(func() -> void:
		_show_msg("Use Poke Balls in battle!")
	)

	# Rare Candy
	var candy_count: int  = BattleManager.bag.get("rare_candy", 0)
	var candy_btn: Button = Button.new()
	candy_btn.text        = "Rare Candy  x%d" % candy_count
	if candy_count <= 0:
		candy_btn.disabled = true
		candy_btn.modulate = Color(0.55, 0.55, 0.55, 1.0)
	_item_vbox.add_child(candy_btn)
	_item_buttons.append(candy_btn)
	candy_btn.pressed.connect(_open_candy_picker)

	# Back
	var back_btn: Button = Button.new()
	back_btn.text = "Close"
	_item_vbox.add_child(back_btn)
	_item_buttons.append(back_btn)
	back_btn.pressed.connect(_close)

	if _item_vbox != null:
		_item_vbox.visible = true
	if _party_vbox != null:
		_party_vbox.visible = false

	_refresh_item_highlight()


func _refresh_item_highlight() -> void:
	var back_idx: int = _item_buttons.size() - 1
	for i: int in range(_item_buttons.size()):
		var b: Button = _item_buttons[i]
		if not is_instance_valid(b):
			continue
		if b.disabled:
			b.modulate = Color(0.55, 0.55, 0.55, 1.0)
		elif i == _cursor:
			b.modulate = Color(1.5, 1.5, 0.4, 1.0)
		else:
			b.modulate = Color(1.0, 1.0, 1.0, 1.0)


# ---------------------------------------------------------------------------
# Candy party picker
# ---------------------------------------------------------------------------
func _open_candy_picker() -> void:
	_state  = BagState.CANDY_PICK
	_cursor = 0
	if _item_vbox != null:
		_item_vbox.visible = false
	_build_party_buttons()
	if _party_vbox != null:
		_party_vbox.visible = true


func _build_party_buttons() -> void:
	for b: Button in _party_buttons:
		if is_instance_valid(b):
			b.queue_free()
	_party_buttons.clear()

	if _party_vbox == null:
		return

	for i: int in range(BattleManager.player_party.size()):
		var inst: CreatureInstance = BattleManager.player_party[i]
		if inst == null or inst.species == null:
			continue
		var max_hp: float = float(inst.calc_max_hp())
		var cur_hp: float = inst.current_hp
		var btn: Button   = Button.new()

		if inst.level >= 100:
			btn.text     = "%s  Lv%d  (MAX)" % [inst.species.species_name, inst.level]
			btn.disabled = true
			btn.modulate = Color(0.55, 0.55, 0.55, 1.0)
		else:
			btn.text = "%s  Lv%d  HP:%d/%d" % [
				inst.species.species_name, inst.level,
				int(cur_hp), int(max_hp)
			]

		_party_vbox.add_child(btn)
		_party_buttons.append(btn)

		var captured_i: int = i
		btn.pressed.connect(func() -> void:
			_use_rare_candy_on(captured_i)
		)

	# Back button
	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	_party_vbox.add_child(back_btn)
	_party_buttons.append(back_btn)
	back_btn.pressed.connect(_show_item_list)

	_refresh_party_highlight()


func _refresh_party_highlight() -> void:
	for i: int in range(_party_buttons.size()):
		var b: Button = _party_buttons[i]
		if not is_instance_valid(b):
			continue
		if b.disabled:
			b.modulate = Color(0.55, 0.55, 0.55, 1.0)
		elif i == _cursor:
			b.modulate = Color(1.5, 1.5, 0.4, 1.0)
		else:
			b.modulate = Color(1.0, 1.0, 1.0, 1.0)


# ---------------------------------------------------------------------------
# Rare Candy application (overworld -- no live BattleCreature)
# ---------------------------------------------------------------------------
func _use_rare_candy_on(party_index: int) -> void:
	var candies: int = BattleManager.bag.get("rare_candy", 0)
	if candies <= 0:
		_show_msg("No Rare Candies left!")
		return

	var inst: CreatureInstance = BattleManager.player_party[party_index]
	if inst == null or inst.species == null:
		return
	if inst.level >= 100:
		_show_msg("Already at max level!")
		return

	# Consume the candy
	BattleManager.bag["rare_candy"] = candies - 1

	# Push EXP to exact next-level threshold
	inst.exp = inst.species.exp_at_level(inst.level + 1)

	# Perform the level-up (heals HP gain in-place on the CreatureInstance)
	var result: Dictionary = inst.do_level_up()
	var new_level: int     = inst.level
	var creature_name: String = inst.species.species_name

	# Find newly unlocked moves at the new level
	var learned_names: Array[String] = []
	for slot: int in range(4):
		if inst.species.learn_level_for_slot(slot) == new_level:
			var move: MoveData = inst.species.get_move(slot)
			if move != null:
				learned_names.append(move.move_name)

	# Build message
	var msg: String = "%s grew to Lv %d!" % [creature_name, new_level]
	if not learned_names.is_empty():
		msg += "\n" + creature_name + " learned " + ", ".join(learned_names) + "!"

	# Overworld evolution happens immediately (no battle sequence to defer to).
	if inst.can_evolve():
		var names: Dictionary = inst.evolve()
		msg += "\n%s evolved into %s!" % [names["old_name"], names["new_name"]]
	_show_msg(msg)

	# Refresh the party picker so the updated level/species shows
	_build_party_buttons()


# ---------------------------------------------------------------------------
# Message helper
# ---------------------------------------------------------------------------
func _show_msg(text: String) -> void:
	if _msg_label == null:
		return
	_msg_label.text    = text
	_msg_label.visible = true
	_msg_timer         = MSG_DURATION
