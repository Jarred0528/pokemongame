class_name GrassSpawner
extends Node3D

# ---------------------------------------------------------------------------
# GrassSpawner -- keeps the tall-grass patch populated with wandering wild
# encounters drawn from GameState.get_wild_species() (the two starter lines
# the player did not pick).
#
# Spawns up to `max_encounters` WildEncounter instances at random points in
# the patch. When one despawns (caught or defeated frees the node), a
# replacement spawns after `respawn_delay` seconds.
#
# Spawning waits until a starter is chosen, since the spawn table depends on
# the player's pick.
# ---------------------------------------------------------------------------

@export var patch_extents: Vector2 = Vector2(4.0, 2.2)  # half-extents on X/Z
@export var max_encounters: int = 3
@export var min_level: int = 2
@export var max_level: int = 4
@export var respawn_delay: float = 8.0

var _wild_scene: PackedScene = null
var _live_count: int = 0


func _ready() -> void:
	_wild_scene = load("res://scenes/creatures/wild_starter.tscn") as PackedScene
	# Poll for starter selection; cheap and avoids coupling to the picker UI.
	var timer: Timer = Timer.new()
	timer.wait_time = 0.5
	timer.timeout.connect(_check_initial_spawn.bind(timer))
	add_child(timer)
	timer.start()


func _check_initial_spawn(timer: Timer) -> void:
	if not GameState.has_starter():
		return
	timer.stop()
	timer.queue_free()
	for i: int in range(max_encounters):
		_spawn_one()


func _spawn_one() -> void:
	if _wild_scene == null or not is_inside_tree():
		return
	var pool: Array[SpeciesData] = GameState.get_wild_species()
	if pool.is_empty():
		return

	var wild: WildEncounter = _wild_scene.instantiate() as WildEncounter
	wild.species_resource = pool[randi() % pool.size()]
	wild.min_level = min_level
	wild.max_level = max_level
	add_child(wild)
	wild.position = Vector3(
		randf_range(-patch_extents.x, patch_extents.x),
		0.0,
		randf_range(-patch_extents.y, patch_extents.y)
	)
	# If a battle happens to be running when this respawn fires, keep the new
	# creature hidden until it ends -- WildEncounter._on_battle_ended restores it.
	if BattleManager.get_state() != BattleManager.State.INACTIVE:
		wild.visible = false
	_live_count += 1
	wild.tree_exited.connect(_on_wild_freed)


func _on_wild_freed() -> void:
	_live_count -= 1
	# Scene teardown also fires tree_exited -- only respawn while we are live.
	if not is_inside_tree():
		return
	var t: SceneTreeTimer = get_tree().create_timer(respawn_delay)
	t.timeout.connect(func() -> void:
		if is_inside_tree() and _live_count < max_encounters:
			_spawn_one()
	)
