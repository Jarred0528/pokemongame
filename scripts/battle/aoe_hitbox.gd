class_name AoeHitbox
extends Area3D

# ---------------------------------------------------------------------------
# AoeHitbox -- delayed AoE / circle hitbox for heavy-hit moves.
# Spawned at the cursor position. Expands to full radius over aoe_delay
# seconds, then deals damage and despawns.
# ---------------------------------------------------------------------------

var _packet: DamagePacket = null
var _radius: float = 2.5
var _delay: float = 0.5
var _stun_duration: float = 0.0
var _slow_duration: float = 0.0
var _slow_factor: float = 1.0
var _elapsed: float = 0.0
var _triggered: bool = false
var _hit_bodies: Array = []

# Visual indicator mesh
var _mesh_instance: MeshInstance3D = null


func setup(
		packet: DamagePacket,
		radius: float,
		delay: float,
		stun_dur: float,
		slow_dur: float,
		slow_fac: float,
		layer: int,
		mask: int
) -> void:
	_packet = packet
	_radius = radius
	_delay = delay
	_stun_duration = stun_dur
	_slow_duration = slow_dur
	_slow_factor = slow_fac
	collision_layer = layer
	collision_mask = mask

	# Build sphere collision shape
	var shape: SphereShape3D = SphereShape3D.new()
	shape.radius = _radius
	var coll: CollisionShape3D = CollisionShape3D.new()
	coll.shape = shape
	add_child(coll)

	# Visual: flat cylinder as ground ring
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = _radius
	cyl.bottom_radius = _radius
	cyl.height = 0.05
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 0.8, 0, 0.5)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cyl.surface_set_material(0, mat)
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = cyl
	_mesh_instance.scale = Vector3.ZERO   # Start invisible, scale up
	add_child(_mesh_instance)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	var frac: float = clampf(_elapsed / maxf(_delay, 0.001), 0.0, 1.0)

	# Scale the visual ring up
	if _mesh_instance:
		_mesh_instance.scale = Vector3(frac, 1.0, frac)

	if not _triggered and _elapsed >= _delay:
		_triggered = true
		_deal_damage()
		# Brief flash then despawn
		await get_tree().create_timer(0.15).timeout
		queue_free()


func _deal_damage() -> void:
	if _packet == null or not _packet.deals_damage:
		return
	var overlapping: Array[Node3D] = get_overlapping_bodies()
	for body in overlapping:
		if _hit_bodies.has(body):
			continue
		_hit_bodies.append(body)
		var health: HealthComponent = body.get_node_or_null("HealthComponent") as HealthComponent
		if health:
			health.take_attack(_packet, global_position)
