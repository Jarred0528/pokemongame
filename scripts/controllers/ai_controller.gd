class_name AIController
extends Node

# ---------------------------------------------------------------------------
# AIController -- turn-brain for the enemy creature.
#
# In the turn-based system this is NOT a per-frame driver.
# BattleManager calls pick_move(player_creature) once per enemy turn and
# receives the slot index (0-3) the AI wants to use.
#
# Strategy (simple):
#   1. Prefer moves that are available (turn_cooldown == 0).
#   2. Among available moves, pick the one with highest damage.
#   3. Break ties toward lower slot index.
#
# When is_dummy is true the AI always returns -1 (do nothing), which
# BattleManager interprets as the enemy skipping its turn.
# ---------------------------------------------------------------------------

# When true the creature stands completely still and never attacks.
# Used for training dummy battles so the player can test moves freely.
@export var is_dummy: bool = false

var _creature: Node3D = null
var _move_set: MoveSet = null


func setup(creature: Node3D, _target: Node3D) -> void:
	_creature = creature
	_move_set = creature.get_node_or_null("MoveSet") as MoveSet


# ---------------------------------------------------------------------------
# Called by BattleManager during the enemy's turn.
# Returns the slot index (0-3) of the chosen move, or -1 to skip.
# ---------------------------------------------------------------------------

func pick_move(player_creature: Node3D) -> int:
	if is_dummy:
		return -1
	if _move_set == null:
		return -1

	# Fetch unlocked slots from the BattleCreature so the AI only uses moves
	# that are available at the creature's current level.
	var unlocked: Array[bool] = [true, true, true, true]
	if _creature != null and is_instance_valid(_creature) \
			and _creature.has_method("get_unlocked_slots"):
		unlocked = _creature.call("get_unlocked_slots") as Array[bool]

	var best_slot: int = -1
	var best_score: int = -1

	for i: int in range(4):
		if i >= unlocked.size() or not unlocked[i]:
			continue
		if not _move_set.is_available(i):
			continue
		var move: MoveData = _move_set.moves[i] if i < _move_set.moves.size() else null
		if move == null:
			continue
		# Score by base_power when available; fall back to legacy damage field.
		var score: int = move.base_power if move.base_power > 0 else int(move.damage)
		if score > best_score:
			best_score = score
			best_slot  = i

	return best_slot


# ---------------------------------------------------------------------------
# Direction from enemy toward player (used by BattleManager when firing)
# ---------------------------------------------------------------------------

func get_attack_direction(player_creature: Node3D) -> Vector3:
	if _creature == null or player_creature == null:
		return Vector3.FORWARD
	if not is_instance_valid(_creature) or not is_instance_valid(player_creature):
		return Vector3.FORWARD
	var dir: Vector3 = player_creature.global_position - _creature.global_position
	dir.y = 0.0
	if dir.length_squared() < 0.001:
		return Vector3.FORWARD
	return dir.normalized()
