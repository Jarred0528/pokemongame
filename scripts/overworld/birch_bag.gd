class_name BirchBag
extends Node3D

# ---------------------------------------------------------------------------
# BirchBag -- Birch's bag prop outside the lab. Walk up and press E to open
# the starter selection UI (once). After a starter is chosen the hint label
# disappears and the prop becomes inert.
#
# Expected scene hierarchy:
#   BirchBag       (Node3D, this script)
#   |- Body        (MeshInstance3D -- brown bag placeholder)
#   |- HintLabel   (Label3D -- "Pick a Pokemon! (E)")
# ---------------------------------------------------------------------------

const INTERACT_RANGE: float = 1.8

@onready var _hint: Label3D = $HintLabel


func _ready() -> void:
	if GameState.has_starter():
		_set_claimed()


func _input(event: InputEvent) -> void:
	if GameState.has_starter():
		return
	if not event.is_action_pressed("battle_interact"):
		return
	if BattleManager.get_state() != BattleManager.State.INACTIVE:
		return
	var players: Array = get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	var player: Node3D = players[0] as Node3D
	if global_position.distance_to(player.global_position) > INTERACT_RANGE:
		return

	# Consume this press so the SAME event doesn't fall through to
	# StarterSelect._unhandled_input, which would instantly confirm the
	# default choice in the frame the picker opens.
	get_viewport().set_input_as_handled()
	_open_picker()


func _open_picker() -> void:
	var pickers: Array = get_tree().get_nodes_in_group("starter_select")
	if pickers.is_empty():
		push_error("BirchBag: no StarterSelect UI in scene (group 'starter_select').")
		return
	_freeze_player(true)
	var picker: Node = pickers[0]
	picker.call("open", func() -> void:
		_freeze_player(false)
		if GameState.has_starter():
			_set_claimed()
	)


func _set_claimed() -> void:
	if _hint != null:
		_hint.visible = false


func _freeze_player(frozen: bool) -> void:
	var players: Array = get_tree().get_nodes_in_group("player")
	for p: Node in players:
		p.set_physics_process(not frozen)
