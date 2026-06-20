class_name PlayerController
extends CharacterBody3D

# ---------------------------------------------------------------------------
# Grid-based movement with smooth interpolation.
# One tile = TILE_SIZE world units on the X/Z plane.
# The player snaps to grid positions and slides between them over MOVE_DURATION
# seconds, matching the classic Pokémon overworld feel.
# ---------------------------------------------------------------------------

const TILE_SIZE: float = 1.0        # World units per tile
const MOVE_DURATION: float = 0.18   # Seconds to cross one tile (Gen 4/5 pace)
const RUN_DURATION: float = 0.10    # Faster step while holding the run key (Space)

# Sprite-sheet layout (PlayerCharacterSpriteMap, 3 cols x 6 rows):
#   COLUMNS are directions -- col0=down/front, col1=up/back, col2=side.
#   The side column faces LEFT, so "right" mirrors it (flip_h) -- see
#   _update_sprite_frame.
#   ROWS are two 3-frame blocks: top (0-2) = WALK, bottom (3-5) = RUN.
#   Within a block the gait is stride / neutral / stride (middle row neutral).
const DIR_FRAME_COL: Dictionary = {
	"down":  0,
	"up":    1,
	"right": 2,
	"left":  2,
}
const HFRAMES: int = 3
# Overworld movement uses the WALK block. Standing shows the top row (row 0,
# the first walk frame); the two stride frames cycle while moving.
const IDLE_ROW: int = 0
const WALK_ROWS: Array[int] = [1, 2]
# Run frames live in the bottom block (rows 3-5). Active while the "run" action
# (Space) is held during movement; the middle row (4) is the neutral run pose.
const RUN_IDLE_ROW: int = 4
const RUN_ROWS: Array[int] = [3, 5]

@export var move_duration: float = MOVE_DURATION
@export var run_duration: float = RUN_DURATION

# Preloaded (not referenced by class_name) so spawning the follower never depends
# on the global class cache being refreshed.
const _FollowerScene := preload("res://scripts/overworld/follower_pokemon.gd")

# Node references — resolved in _ready so the scene tree is stable.
@onready var sprite: Sprite3D = $Sprite3D

# Movement state
var _grid_pos: Vector2i = Vector2i.ZERO     # Current tile coordinate (X, Z mapped to x, y)
var _is_moving: bool = false
var _move_timer: float = 0.0
var _move_from: Vector3 = Vector3.ZERO
var _move_to: Vector3 = Vector3.ZERO
var _facing: String = "down"
var _step_duration: float = MOVE_DURATION   # Current step's duration (longer on diagonals).
var _is_running: bool = false               # Run key held while moving -> faster + run sprites.

# Walk-cycle animation. Each tile step shows a stride frame for its first
# half and the neutral frame for its second half. The stride alternates
# between the two walk columns every step (left foot / right foot), giving
# the classic 4-phase gait: A, neutral, B, neutral, ...
var _step_parity: bool = false


func _ready() -> void:
	# Register in the "player" group so CameraRig and future systems can find
	# this node without a hard-coded NodePath.
	add_to_group("player")

	# Snap to nearest grid position at start.
	_grid_pos = _world_to_grid(global_position)
	_move_from = _grid_to_world(_grid_pos)
	_move_to = _move_from
	global_position = _move_from

	_update_sprite_frame(false)

	# Spawn the lead-Pokémon follower as a sibling once the tree is settled.
	# Deferred so this runs after our own grid position is set above.
	call_deferred("_spawn_follower")


# Creates the walking follower for the lead party creature. It lives as a
# sibling (not a child) so it doesn't inherit the player's transform, and is
# purely cosmetic. See scripts/overworld/follower_pokemon.gd.
func _spawn_follower() -> void:
	if not is_inside_tree():
		return
	var parent: Node = get_parent()
	if parent == null:
		return
	if parent.has_node("PokemonFollower"):
		return
	var follower: Node3D = _FollowerScene.new()
	follower.name = "PokemonFollower"
	follower.setup(self)
	parent.add_child(follower)


func _physics_process(delta: float) -> void:
	if _is_moving:
		_process_movement(delta)
	else:
		_read_input()


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _read_input() -> void:
	# Combine pressed directions into a grid step on the X/Z plane.
	# Opposing keys cancel; two perpendicular keys give a diagonal.
	var step_x: int = 0
	var step_z: int = 0
	if Input.is_action_pressed("move_right"):
		step_x += 1
	if Input.is_action_pressed("move_left"):
		step_x -= 1
	if Input.is_action_pressed("move_down"):
		step_z += 1
	if Input.is_action_pressed("move_up"):
		step_z -= 1

	if step_x == 0 and step_z == 0:
		_is_running = false
		return

	# Running: holding the run key (Space) speeds up the step and swaps to the
	# bottom-block run sprite frames.
	_is_running = Input.is_action_pressed("run")

	# Cardinal (4-way) movement only: if both axes are held, keep a single
	# direction. A freshly-pressed perpendicular key turns you; otherwise keep
	# the axis you are already facing so you continue in a straight line.
	if step_x != 0 and step_z != 0:
		var horiz_new: bool = Input.is_action_just_pressed("move_left") \
			or Input.is_action_just_pressed("move_right")
		var vert_new: bool = Input.is_action_just_pressed("move_up") \
			or Input.is_action_just_pressed("move_down")
		if horiz_new and not vert_new:
			step_z = 0
		elif vert_new and not horiz_new:
			step_x = 0
		elif _facing == "left" or _facing == "right":
			step_z = 0
		else:
			step_x = 0

	_update_facing(step_x, step_z)
	_update_sprite_frame(false)

	var step: Vector3 = Vector3(step_x, 0.0, step_z) * TILE_SIZE
	var target_world: Vector3 = _grid_to_world(_grid_pos) + step
	var target_grid: Vector2i = _world_to_grid(target_world)

	# Blocked by world geometry -- turn to face the wall but don't move.
	if not _can_step(step_x, step_z, target_world):
		return

	_grid_pos = target_grid
	_move_from = global_position
	_move_to = target_world
	_is_moving = true
	_move_timer = 0.0
	_step_duration = run_duration if _is_running else move_duration
	_step_parity = not _step_parity
	_update_sprite_frame(true)   # Stride frame from the very first frame.


func _update_facing(step_x: int, step_z: int) -> void:
	# With only 4 sprite rows, diagonals reuse a cardinal facing.
	# Keep the current facing if it is a component of the new direction
	# (prevents flicker while walking diagonally); otherwise prefer the
	# horizontal component, whose profile view reads best on diagonals.
	var components: Array[String] = []
	if step_x > 0:
		components.append("right")
	if step_x < 0:
		components.append("left")
	if step_z > 0:
		components.append("down")
	if step_z < 0:
		components.append("up")

	if not components.has(_facing):
		_facing = components[0]


func _can_step(step_x: int, step_z: int, target_world: Vector3) -> bool:
	if not _can_move_to(target_world):
		return false

	# Diagonal steps additionally require both adjacent cardinal tiles to be
	# free, so the player can't clip through the corner gap between two
	# diagonally-touching obstacles.
	if step_x != 0 and step_z != 0:
		var origin: Vector3 = _grid_to_world(_grid_pos)
		if not _can_move_to(origin + Vector3(step_x, 0.0, 0.0) * TILE_SIZE):
			return false
		if not _can_move_to(origin + Vector3(0.0, 0.0, step_z) * TILE_SIZE):
			return false

	return true


# ---------------------------------------------------------------------------
# Movement interpolation
# ---------------------------------------------------------------------------

func _process_movement(delta: float) -> void:
	_move_timer += delta
	var t: float = clampf(_move_timer / _step_duration, 0.0, 1.0)

	# Linear interpolation: constant speed across the tile. Easing per tile
	# makes continuous walking pulse at every tile boundary.
	global_position = _move_from.lerp(_move_to, t)

	# Stride frame for the first half of the step, neutral for the second.
	_update_sprite_frame(t < 0.5)

	if _move_timer >= _step_duration:
		global_position = _move_to
		_is_moving = false

		# Chain into the next step immediately, carrying over any leftover
		# frame time so held-direction walking has no per-tile hitch.
		var leftover: float = _move_timer - _step_duration
		_read_input()
		if _is_moving:
			_move_timer = leftover
			global_position = _move_from.lerp(
				_move_to, clampf(leftover / _step_duration, 0.0, 1.0))
		else:
			_update_sprite_frame(false)   # Return to idle (centre) frame.


# ---------------------------------------------------------------------------
# Collision query
# ---------------------------------------------------------------------------

func _can_move_to(world_pos: Vector3) -> bool:
	# Ray-cast horizontally at waist height (Y = 0.5) from the player centre
	# to the target tile centre.  The ray uses collision_mask = 1 (world layer)
	# but we exclude the floor by raising the ray well above Y = 0.
	# A flat floor plane only has geometry at Y = 0, so a ray at Y = 0.5 will
	# only hit vertical obstacles (walls, rocks) whose BoxShape3D extends
	# upward from Y = 0 to Y = 1.5.
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state

	var from: Vector3 = Vector3(global_position.x, 0.5, global_position.z)
	var to:   Vector3 = Vector3(world_pos.x,        0.5, world_pos.z)

	var params := PhysicsRayQueryParameters3D.create(from, to)
	params.exclude = [self.get_rid()]
	params.collision_mask = collision_mask   # Mask = 1: world geometry layer.

	var result: Dictionary = space.intersect_ray(params)
	if not result.is_empty():
		return false   # Obstacle in the way.

	return true


# ---------------------------------------------------------------------------
# Sprite helpers
# ---------------------------------------------------------------------------

func _update_sprite_frame(is_walk_frame: bool) -> void:
	if sprite == null:
		return

	# Direction picks the column; the side column faces LEFT by default, so
	# "right" is the mirrored one.
	var col: int = DIR_FRAME_COL.get(_facing, 0)
	sprite.flip_h = (_facing == "right")

	# Idle shows the neutral row; moving alternates the two stride rows. Running
	# uses the bottom-block run frames instead of the walk frames.
	var idle_row: int = RUN_IDLE_ROW if _is_running else IDLE_ROW
	var stride_rows: Array[int] = RUN_ROWS if _is_running else WALK_ROWS

	var row: int = idle_row
	if is_walk_frame:
		row = stride_rows[0] if _step_parity else stride_rows[1]

	sprite.frame = row * HFRAMES + col


# ---------------------------------------------------------------------------
# Grid / world coordinate helpers
# ---------------------------------------------------------------------------

func _grid_to_world(grid: Vector2i) -> Vector3:
	return Vector3(grid.x * TILE_SIZE, 0.0, grid.y * TILE_SIZE)


func _world_to_grid(world: Vector3) -> Vector2i:
	return Vector2i(
		roundi(world.x / TILE_SIZE),
		roundi(world.z / TILE_SIZE)
	)


# ---------------------------------------------------------------------------
# Public API used by other systems (battle trigger, NPC interaction, etc.)
# ---------------------------------------------------------------------------

func get_grid_pos() -> Vector2i:
	return _grid_pos


func get_facing() -> String:
	return _facing


func is_moving() -> bool:
	return _is_moving
