class_name TrainerBattle
extends CharacterBody3D

# ---------------------------------------------------------------------------
# TrainerBattle -- the player's trainer avatar during battle.
# Moves around the OUTSIDE of the arena ring via WASD (driven by
# PlayerControllerBattle).
# In TRAINER_THROW mode the trainer aims and throws a ball toward the cursor.
#
# Constrained to orbit at (arena_radius + RING_OFFSET) distance from center.
# Cannot enter the arena; Y always = 0.
# ---------------------------------------------------------------------------

const RING_OFFSET: float = 0.8    # How far outside the arena radius to orbit
const ORBIT_SPEED: float = 3.0    # Radians/second around arena center

var _input_dir: Vector2 = Vector2.ZERO
var _angle: float = 0.0           # Current angle around arena center (radians)
var _orbit_radius: float = 6.0    # Set by setup()


func setup(arena_center: Vector3, arena_radius: float) -> void:
	_orbit_radius = arena_radius + RING_OFFSET
	# Place trainer at left side of arena (facing inward)
	_angle = PI          # 180 degrees = left side
	global_position = Vector3(
		arena_center.x + cos(_angle) * _orbit_radius,
		0.0,
		arena_center.z + sin(_angle) * _orbit_radius
	)


func set_input_direction(dir: Vector2) -> void:
	_input_dir = dir


func _physics_process(delta: float) -> void:
	if BattleManager.get_state() == BattleManager.State.INACTIVE:
		return

	# Tangential movement: left/right input rotates angle around arena
	# The camera is fixed-angle so left/right in world space maps to:
	# move_right(D) => clockwise, move_left(A) => counterclockwise
	var tangential: float = _input_dir.x   # +1 right, -1 left
	_angle += tangential * ORBIT_SPEED * delta

	var center: Vector3 = BattleManager.get_arena_center()
	global_position = Vector3(
		center.x + cos(_angle) * _orbit_radius,
		0.0,
		center.z + sin(_angle) * _orbit_radius
	)

	# Face the arena center
	var look_target: Vector3 = Vector3(center.x, 0.0, center.z)
	var dir_to_center: Vector3 = (look_target - global_position).normalized()
	if dir_to_center.length_squared() > 0.001:
		look_at(look_target, Vector3.UP)

	velocity = Vector3.ZERO
	move_and_slide()
