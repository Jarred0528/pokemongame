class_name TrainingDummyEncounter
extends Node3D

# ---------------------------------------------------------------------------
# TrainingDummyEncounter -- overworld NPC that starts a training-dummy battle.
#
# Differences from WildEncounter / NpcTrainer:
#   - Uses BattleManager.start_dummy_battle() so the opponent is stationary
#     and never attacks (AIController.is_dummy = true).
#   - Catching is blocked by BattleManager because _is_trainer_battle = true.
#   - ALWAYS respawns after the battle ends regardless of result, so the
#     player can repeat the fight as many times as needed.
#
# Expected scene hierarchy:
#   TrainingDummyEncounter  (Node3D)
#   |- Body                 (MeshInstance3D -- brown/grey capsule)
#   |- TriggerZone          (Area3D, layer=256, mask=2)
#        |- TriggerShape    (CollisionShape3D)
# ---------------------------------------------------------------------------

@export var species_resource: SpeciesData = null
## Level of the training dummy.
@export var dummy_level: int = 5

@onready var _body: MeshInstance3D = $Body
@onready var _trigger: Area3D = $TriggerZone

var _battle_started: bool = false


func _ready() -> void:
	if _trigger == null:
		push_error("TrainingDummyEncounter: missing TriggerZone child Area3D.")
		return
	_trigger.body_entered.connect(_on_body_entered)

	# Apply dummy body color from species resource if assigned
	if species_resource != null and _body != null:
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = species_resource.body_color
		_body.material_override = mat

	BattleManager.battle_ended.connect(_on_battle_ended)


func _on_body_entered(body: Node3D) -> void:
	if _battle_started:
		return
	if BattleManager.get_state() != BattleManager.State.INACTIVE:
		return
	if not body.is_in_group("player"):
		return
	if species_resource == null:
		push_error("TrainingDummyEncounter: no species_resource assigned!")
		return

	_battle_started = true
	set_visible(false)

	var world: Node3D = get_tree().current_scene as Node3D
	# Use the midpoint between the dummy and the player as the arena centre,
	# matching the pattern NpcTrainer uses.
	var players: Array = get_tree().get_nodes_in_group("player")
	var encounter_pos: Vector3 = global_position
	if not players.is_empty():
		var player_pos: Vector3 = (players[0] as Node3D).global_position
		encounter_pos = (global_position + player_pos) * 0.5

	BattleManager.start_dummy_battle(world, encounter_pos, species_resource, dummy_level)


func _on_battle_ended(_result: String) -> void:
	# Ignore events from other battles that started before this one connected.
	if not _battle_started:
		return
	# Always reset so the dummy can be fought again immediately.
	_battle_started = false
	set_visible(true)
