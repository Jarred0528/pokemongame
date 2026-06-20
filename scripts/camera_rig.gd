class_name CameraRig
extends Node3D

# ---------------------------------------------------------------------------
# CameraRig — smoothly follows the player on the X/Z plane.
#
# Keeps a fixed Y-offset and angle (set in the editor on the Camera3D child)
# so the 2.5D perspective is always consistent.
#
# Assign the player node in the inspector or let this script find it
# automatically by looking for a node in the "Player" group.
# ---------------------------------------------------------------------------

@export var target: NodePath = NodePath("")
@export var follow_speed: float = 8.0   # Higher = snappier tracking.

var _target_node: Node3D = null

# Focus override -- when set (e.g. during a battle) the rig frames this fixed
# world point instead of following the target. Cleared with clear_focus().
var _has_focus: bool = false
var _focus_point: Vector3 = Vector3.ZERO

# Shake state -- driven by shake(); applied as Camera3D h/v offsets so the
# rig's follow transform is never disturbed.
var _shake_time_left: float = 0.0
var _shake_duration: float = 0.0
var _shake_magnitude: float = 0.0

@onready var _camera: Camera3D = get_node_or_null("Camera3D") as Camera3D


func _ready() -> void:
	# Battle systems find the rig through this group to request shakes.
	add_to_group("camera_rig")

	if target != NodePath(""):
		_target_node = get_node_or_null(target)

	# Fallback: search the scene tree for a node in the "Player" group.
	if _target_node == null:
		var players: Array = get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			_target_node = players[0] as Node3D

	if _target_node == null:
		push_warning("CameraRig: no target found. Assign 'target' in the inspector or add the player to the 'player' group.")


func _process(delta: float) -> void:
	# Resolve the point to frame: a fixed focus (battle) wins over the target.
	var focus: Vector3
	if _has_focus:
		focus = _focus_point
	elif _target_node != null:
		focus = _target_node.global_position
	else:
		_process_shake(delta)
		return

	# Follow only on X and Z; Y is fixed so the camera height never changes.
	var desired: Vector3 = Vector3(focus.x, global_position.y, focus.z)

	global_position = global_position.lerp(desired, clampf(follow_speed * delta, 0.0, 1.0))

	_process_shake(delta)


# ---------------------------------------------------------------------------
# Focus override (used by BattleManager to center the camera on the arena)
# ---------------------------------------------------------------------------

# Frames a fixed world point instead of following the target. Y is ignored --
# the rig keeps its fixed camera height.
func focus_on(world_pos: Vector3) -> void:
	_has_focus = true
	_focus_point = world_pos


# Reverts to following the assigned target node.
func clear_focus() -> void:
	_has_focus = false


# ---------------------------------------------------------------------------
# Screen shake
# ---------------------------------------------------------------------------

# Called by battle systems (via the "camera_rig" group) on heavy hits.
func shake(duration: float, magnitude: float) -> void:
	# A stronger incoming shake overrides a weaker one in progress.
	if magnitude < _shake_magnitude and _shake_time_left > 0.0:
		return
	_shake_duration   = maxf(duration, 0.01)
	_shake_time_left  = _shake_duration
	_shake_magnitude  = magnitude


func _process_shake(delta: float) -> void:
	if _camera == null:
		return

	if _shake_time_left <= 0.0:
		if _camera.h_offset != 0.0 or _camera.v_offset != 0.0:
			_camera.h_offset = 0.0
			_camera.v_offset = 0.0
		return

	_shake_time_left -= delta

	# Linear falloff so the shake settles instead of cutting off.
	var strength: float = _shake_magnitude * (_shake_time_left / _shake_duration)
	_camera.h_offset = randf_range(-strength, strength)
	_camera.v_offset = randf_range(-strength, strength)
