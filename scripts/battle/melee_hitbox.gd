class_name MeleeHitbox
extends Area3D

# ---------------------------------------------------------------------------
# MeleeHitbox -- short-lived point-blank hitbox for melee burst moves.
# Spawned at MoveOrigin, active for one physics frame + a brief lifetime.
# ---------------------------------------------------------------------------

var _packet: DamagePacket = null
var _lifetime: float = 0.12
var _stun_duration: float = 0.0
var _elapsed: float = 0.0
var _hit_bodies: Array = []


func setup(
		packet: DamagePacket,
		lifetime: float,
		stun_dur: float,
		layer: int,
		mask: int
) -> void:
	_packet = packet
	_lifetime = lifetime
	_stun_duration = stun_dur
	collision_layer = layer
	collision_mask = mask

	# Box collision: 1.2 units wide, 1 unit tall, 0.5 deep
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(1.2, 1.0, 0.5)
	var coll: CollisionShape3D = CollisionShape3D.new()
	coll.shape = shape
	add_child(coll)

	# Visual flash
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(1.2, 1.0, 0.5)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 0.3, 0.6)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	box.surface_set_material(0, mat)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = box
	add_child(mi)

	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= _lifetime:
		queue_free()


func _on_body_entered(body: Node3D) -> void:
	if _hit_bodies.has(body):
		return
	_hit_bodies.append(body)
	if _packet == null or not _packet.deals_damage:
		return
	var health: HealthComponent = body.get_node_or_null("HealthComponent") as HealthComponent
	if health:
		health.take_attack(_packet, global_position)
