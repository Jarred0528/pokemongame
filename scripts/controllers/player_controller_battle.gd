class_name PlayerControllerBattle
extends Node

# ---------------------------------------------------------------------------
# PlayerControllerBattle -- input handling for the player during battle.
#
# CHOICE PHASE (PLAYER_CHOICE):
#   All offensive/utility actions are now handled by the BattleUI command
#   menu (CommandMenu -> BATTLE/BAG/PKMN/RUN submenus).
#   This script no longer dispatches 1-4/Tab/C during choice -- the menu
#   handles those via _unhandled_input.
#   The C shortcut (battle_catch) is still intercepted by BattleUI._unhandled_input.
#
# DEFENSE PHASE (ENEMY_TELEGRAPH / ENEMY_IMPACT):
#   Space (dodge) and F (parry) are read here directly, unchanged.
#   These states never overlap with PLAYER_CHOICE so no key conflict exists.
#
# MOVEMENT (always active during any non-INACTIVE state):
#   WASD drives the trainer avatar.
# ---------------------------------------------------------------------------

var _creature: Node3D  = null
var _trainer:  Node3D  = null
var _move_set: MoveSet = null


func setup(creature: Node3D, trainer: Node3D) -> void:
	_creature = creature
	_trainer  = trainer
	if _creature != null:
		_move_set = _creature.get_node_or_null("MoveSet") as MoveSet


# Called by BattleManager when switching creatures mid-battle.
func clear_creature() -> void:
	_creature = null
	_move_set = null


func _process(_delta: float) -> void:
	var state: int = BattleManager.get_state()

	# Trainer WASD always active during battle
	if state != BattleManager.State.INACTIVE:
		_handle_trainer_move()

	match state:
		BattleManager.State.ENEMY_TELEGRAPH, BattleManager.State.ENEMY_IMPACT:
			_handle_defense_input()


# ---------------------------------------------------------------------------
# Defense phase input (Space = dodge, F = parry) -- unchanged
# ---------------------------------------------------------------------------
func _handle_defense_input() -> void:
	if Input.is_action_just_pressed("dodge"):
		BattleManager.player_attempt_dodge()

	if Input.is_action_just_pressed("parry"):
		BattleManager.player_attempt_parry()


# ---------------------------------------------------------------------------
# Trainer WASD movement -- unchanged
# ---------------------------------------------------------------------------
func _handle_trainer_move() -> void:
	if _trainer == null or not is_instance_valid(_trainer):
		return
	var dir: Vector2 = Vector2.ZERO
	if Input.is_action_pressed("move_right"): dir.x += 1.0
	if Input.is_action_pressed("move_left"):  dir.x -= 1.0
	if Input.is_action_pressed("move_down"):  dir.y += 1.0
	if Input.is_action_pressed("move_up"):    dir.y -= 1.0
	_trainer.call("set_input_direction", dir)
