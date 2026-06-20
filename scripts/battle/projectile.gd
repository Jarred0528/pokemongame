class_name Projectile
extends Area3D

# ---------------------------------------------------------------------------
# Projectile -- ranged poke attack.
# Spawned by BattleCreature when a PROJECTILE-shape move fires.
# Travels in a fixed direction, damages the first creature it hits.
#
# Collision layer assignment:
#   Player projectiles: layer 5, mask 4 (hits enemy creature only)
#   Enemy  projectiles: layer 6, mask 3 (hits player creature only)
# ---------------------------------------------------------------------------

var _packet: DamagePacket = null
var _speed: float = 14.0
var _max_range: float = 9.0
var _direction: Vector3 = Vector3.FORWARD
var _traveled: float = 0.0
var _stun_duration: float = 0.0
var _slow_duration: float = 0.0
var _slow_factor: float = 1.0
var _hit: bool = false


func setup(
		packet: DamagePacket,
		speed: float,
		max_range: float,
		direction: Vector3,
		stun_dur: float,
		slow_dur: float,
		slow_fac: float,
		layer: int,
		mask: int
) -> void:
	_packet = packet
	_speed = speed
	_max_range = max_range
	_direction = direction.normalized()
	_stun_duration = stun_dur
	_slow_duration = slow_dur
	_slow_factor = slow_fac
	collision_layer = layer
	collision_mask = mask


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	area_entered.connect(_on_area_entered)


func _physics_process(delta: float) -> void:
	if _hit:
		return
	var move_amount: float = _speed * delta
	global_position += _direction * move_amount
	_traveled += move_amount
	if _traveled >= _max_range:
		queue_free()


func _on_body_entered(body: Node3D) -> void:
	_apply_hit(body)


func _on_area_entered(area: Node3D) -> void:
	_apply_hit(area)


func _apply_hit(node: Node3D) -> void:
	if _hit:
		return
	var health: HealthComponent = node.get_node_or_null("HealthComponent") as HealthComponent
	if health == null:
		# Check parent (in case of nested Area3D)
		if node.get_parent():
			health = node.get_parent().get_node_or_null("HealthComponent") as HealthComponent
	if health == null:
		return
	_hit = true
	# Visual-only hitboxes (enemy turns) despawn on contact without damage --
	# BattleManager resolves enemy damage after dodge/parry.
	if _packet != null and _packet.deals_damage:
		health.take_attack(_packet, global_position)

	queue_free()
