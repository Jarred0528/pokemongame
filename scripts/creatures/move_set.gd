class_name MoveSet
extends Node

# ---------------------------------------------------------------------------
# MoveSet -- owns 4 MoveData slots and tracks per-move TURN-BASED cooldowns.
#
# Turn-based cooldown model:
#   _turn_cooldowns[i] = turns remaining before slot i is available.
#   After the creature uses a move, BattleManager calls use_move(slot).
#   At the start of each new round, BattleManager calls tick_turn_cooldowns().
#   is_available(slot) returns true when _turn_cooldowns[slot] == 0.
#
# The real-time cast_time on MoveData is still used as the enemy telegraph
# animation duration (= window for the player to dodge/parry).
#
# Signals:
#   cast_started(slot) -- emitted immediately when a move is triggered,
#                         so BattleCreature can play the windup visual.
#   move_fired(...)    -- emitted after cast_time elapses, so BattleCreature
#                         spawns the actual hitbox/projectile.
# ---------------------------------------------------------------------------

signal move_fired(move_data: MoveData, direction: Vector3, origin: Vector3)
# Emitted at the START of a cast (before cast_time elapses) so the caster
# can play a windup / telegraph animation.
signal cast_started(slot: int)

# Populated by BattleCreature.initialize_species()
var moves: Array[MoveData] = []

# Turn-based cooldown counters (turns remaining per slot; 0 = ready)
var _turn_cooldowns: Array[int] = [0, 0, 0, 0]

# Whether the creature is currently mid-cast (animation running)
var _is_casting: bool = false


func setup(p_moves: Array[MoveData], _p_cooldown_rate: float) -> void:
	moves = p_moves
	_turn_cooldowns = [0, 0, 0, 0]
	_is_casting = false


# ---------------------------------------------------------------------------
# Turn-based cooldown API
# ---------------------------------------------------------------------------

func is_available(slot: int) -> bool:
	if slot < 0 or slot >= moves.size():
		return false
	if moves[slot] == null:
		return false
	return _turn_cooldowns[slot] == 0


func use_move(slot: int) -> void:
	if slot < 0 or slot >= moves.size():
		return
	var move: MoveData = moves[slot]
	if move == null:
		return
	_turn_cooldowns[slot] = move.turn_cooldown


func tick_turn_cooldowns() -> void:
	for i: int in range(4):
		if _turn_cooldowns[i] > 0:
			_turn_cooldowns[i] -= 1


func get_turn_cooldown(slot: int) -> int:
	if slot < 0 or slot >= 4:
		return 0
	return _turn_cooldowns[slot]


# ---------------------------------------------------------------------------
# Move firing (called by BattleManager to trigger visual + hitbox sequence)
# ---------------------------------------------------------------------------

func fire_move_at(slot: int, direction: Vector3, origin: Vector3) -> void:
	if slot < 0 or slot >= moves.size():
		return
	var move: MoveData = moves[slot]
	if move == null:
		return

	_is_casting = true
	cast_started.emit(slot)

	# After cast_time, emit the actual hit
	var telegraph: float = maxf(move.cast_time, 0.8)
	var timer: SceneTreeTimer = get_tree().create_timer(telegraph)
	var captured_move: MoveData = move
	var captured_dir: Vector3 = direction
	var captured_origin: Vector3 = origin
	timer.timeout.connect(func() -> void:
		_is_casting = false
		move_fired.emit(captured_move, captured_dir, captured_origin)
	)


func is_casting() -> bool:
	return _is_casting


# ---------------------------------------------------------------------------
# Compatibility shim -- BattleCreature still calls this for the windup visual
# when the AI fires a move. Returns false if slot unavailable.
# ---------------------------------------------------------------------------

func try_fire(slot: int, direction: Vector3, origin: Vector3) -> bool:
	if not is_available(slot):
		return false
	use_move(slot)
	fire_move_at(slot, direction, origin)
	return true


# ---------------------------------------------------------------------------
# Cooldown ratio for UI display (0.0 = ready, 1.0 = just used)
# Returns a float fraction so BattleUI can show integer turns remaining.
# ---------------------------------------------------------------------------

func get_turn_cooldown_ratio(slot: int) -> float:
	if slot < 0 or slot >= moves.size() or moves[slot] == null:
		return 0.0
	var max_cd: int = moves[slot].turn_cooldown
	if max_cd <= 0:
		return 0.0
	var cur: int = _turn_cooldowns[slot]
	return clampf(float(cur) / float(max_cd), 0.0, 1.0)
