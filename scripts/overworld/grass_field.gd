class_name GrassField
extends Node3D

# ---------------------------------------------------------------------------
# GrassField -- scatters swaying GrassTuft billboards across a rectangular
# patch so the tall-grass area looks alive. Decorative only; the GrassSpawner
# (a sibling) still drives the wild encounters.
#
# Each tuft is rooted at ground level (origin lifted to half its world height),
# given a random horizontal position, a small random scale, and a coin-flip
# horizontal mirror for variety.
# ---------------------------------------------------------------------------

@export var tuft_scene: PackedScene
@export var extents: Vector2 = Vector2(3.5, 2.0)  # half-extents on X/Z
@export var count: int = 48
@export var scale_jitter: float = 0.25            # +/- fraction of base scale


func _ready() -> void:
	var scene: PackedScene = tuft_scene
	if scene == null:
		scene = load("res://scenes/overworld/grass_tuft.tscn") as PackedScene
	if scene == null:
		push_error("GrassField: no tuft scene")
		return
	for i: int in range(count):
		var tuft: Sprite3D = scene.instantiate() as Sprite3D
		add_child(tuft)
		var s: float = 1.0 + randf_range(-scale_jitter, scale_jitter)
		tuft.scale = Vector3(s, s, s)
		tuft.flip_h = randf() < 0.5
		# Lift so the base of the tuft sits on the ground plane.
		var half_h: float = 0.5
		if tuft.texture != null:
			half_h = tuft.texture.get_height() * tuft.pixel_size * s * 0.5
		tuft.position = Vector3(
			randf_range(-extents.x, extents.x),
			half_h,
			randf_range(-extents.y, extents.y)
		)
