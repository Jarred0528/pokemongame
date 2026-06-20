class_name Arena
extends Node3D

# ---------------------------------------------------------------------------
# Arena -- visual ring for the battle boundary.
# BattleManager clamps creature positions in code; this is purely visual.
# setup() scales the torus to match the requested radius.
# ---------------------------------------------------------------------------

@onready var _ring: MeshInstance3D = $RingMesh

var _radius: float = 5.0


func setup(radius: float) -> void:
	_radius = radius
	if _ring == null:
		return
	# Scale the ring mesh to match radius (default mesh has outer_radius = 5.0)
	var scale_factor: float = radius / 5.0
	_ring.scale = Vector3(scale_factor, 1.0, scale_factor)
