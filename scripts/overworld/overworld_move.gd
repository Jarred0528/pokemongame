class_name OverworldMove
extends Node3D

# ---------------------------------------------------------------------------
# OverworldMove -- use the lead Pokemon's moves out in the overworld.
# Child of the Player, sibling of BallThrower (same overworld-aim pattern).
#
# Flow:
#   * Hold R (overworld_move): a radial move wheel pops up. The mouse angle
#     selects one of the lead creature's unlocked moves. Player movement freezes.
#   * Release R: the highlighted move is "armed" and movement resumes. STATUS
#     moves can't be armed (they have no overworld effect yet). Press R again to
#     reopen the wheel and swap.
#   * Hold right-mouse: aim. Ranged moves (PROJECTILE / AOE_CIRCLE) project the
#     cursor onto the ground with a reticle + trajectory, clamped to range and to
#     walls. Melee moves (MELEE_BOX / DASH_SELF) highlight the tile ahead of the
#     player's facing.
#   * Release RMB: fire. The follower Pokemon performs the move -- a projectile
#     flies from it for ranged, or it lunges into the tile ahead for melee (the
#     same battle-style lunge). A short cooldown gates re-fires.
#
# Overworld projectiles/strikes are cosmetic for now: no overworld target has a
# HealthComponent, so hitboxes are spawned visual-only (null packet, mask 0).
# ---------------------------------------------------------------------------

const MIN_RANGE: float = 1.0
const ARC_DOTS: int    = 12
const RAY_HEIGHT: float = 0.6
const COOLDOWN: float  = 0.6
# Collision layer of a WildEncounter's TriggerZone (bit 8). Overworld projectiles
# detect it so a hit can start a pre-damaged battle.
const WILD_LAYER: int  = 256
# Horizontal slack for a melee / AoE move to count as a hit on a wild NPC.
const MELEE_HIT_RADIUS: float = 1.0

const _ProjectileScene: PackedScene = preload("res://scenes/battle/projectile.tscn")
const _MeleeScene: PackedScene      = preload("res://scenes/battle/melee_hitbox.tscn")
const _AoeScene: PackedScene        = preload("res://scenes/battle/aoe_hitbox.tscn")
const _MoveWheelScript: GDScript    = preload("res://scripts/ui/move_wheel.gd")

enum St { IDLE, WHEEL, ARMED, AIMING }

var _player: PlayerController = null
var _camera: Camera3D = null
var _state: St = St.IDLE
var _cooldown: float = 0.0

# Wheel UI (built in code on a CanvasLayer, like OverworldToast).
var _wheel_layer: CanvasLayer = null
# Untyped so we don't depend on MoveWheel's class_name being in the global cache
# (the script is preloaded below); methods are called dynamically.
var _wheel = null
var _wheel_moves: Array[MoveData] = []   # parallel to the wheel's entries

var _armed: MoveData = null

# Aim visuals.
var _reticle: MeshInstance3D = null
var _reticle_mat: StandardMaterial3D = null
var _tile_marker: MeshInstance3D = null
var _dots: Array[MeshInstance3D] = []

# Resolved each aim frame, reused by the shot so preview matches result.
var _impact: Vector3   = Vector3.ZERO
var _aim_dir: Vector3  = Vector3.FORWARD
var _travel_range: float = 8.0

var _rmb_was_down: bool = false

const RETICLE_COLOR: Color = Color(0.5, 0.85, 1.0, 0.9)
const TILE_COLOR: Color    = Color(1.0, 0.85, 0.3, 0.7)


func _ready() -> void:
	_player = get_parent() as PlayerController
	_build_wheel()
	_build_aim_visuals()


func _process(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown -= delta

	# Only usable in the free overworld and never while the ball thrower owns the
	# player (it freezes physics when aiming a ball).
	if BattleManager.get_state() != BattleManager.State.INACTIVE:
		if _state != St.IDLE:
			_hard_cancel()
		return

	var rmb: bool = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

	match _state:
		St.IDLE:
			if Input.is_action_just_pressed("overworld_move") and _can_open():
				_open_wheel()
		St.WHEEL:
			if Input.is_action_pressed("overworld_move"):
				_update_wheel_center()
				_wheel.update_selection(get_viewport().get_mouse_position())
			else:
				_close_wheel_and_arm()
		St.ARMED:
			if Input.is_action_just_pressed("overworld_move"):
				_open_wheel()
			elif rmb and not _rmb_was_down and _cooldown <= 0.0:
				_begin_aim()
		St.AIMING:
			if Input.is_action_just_pressed("overworld_move"):
				_end_aim(false)
				_open_wheel()
			elif rmb:
				_update_aim()
			else:
				_end_aim(true)

	_rmb_was_down = rmb


# We may open the wheel only when nothing else has frozen the player (e.g. the
# ball thrower mid-aim) and a lead creature with moves exists.
func _can_open() -> bool:
	if _player == null or not _player.is_physics_processing():
		return false
	return not _build_move_entries().is_empty()


# ---------------------------------------------------------------------------
# Wheel
# ---------------------------------------------------------------------------

func _open_wheel() -> void:
	var entries: Array[Dictionary] = _build_move_entries()
	if entries.is_empty():
		return
	_camera = _find_camera()
	_wheel.set_moves(entries)
	_wheel_layer.visible = true
	_update_wheel_center()
	_wheel.update_selection(get_viewport().get_mouse_position())
	_set_aim_visuals_visible(false)
	if _player != null:
		_player.set_physics_process(false)
	_state = St.WHEEL


# Builds the wheel entries from the lead creature's unlocked, non-null moves and
# refreshes the parallel _wheel_moves list. STATUS moves are listed but flagged
# not usable. Returns [] when there's no lead creature or no moves.
func _build_move_entries() -> Array[Dictionary]:
	_wheel_moves = []
	var entries: Array[Dictionary] = []
	if BattleManager.player_party.is_empty():
		return entries
	var inst: CreatureInstance = BattleManager.player_party[0]
	if inst == null or inst.species == null:
		return entries
	for slot: int in range(4):
		if not inst.is_slot_unlocked(slot):
			continue
		var move: MoveData = inst.species.get_move(slot)
		if move == null:
			continue
		_wheel_moves.append(move)
		entries.append({
			"name": move.move_name,
			"color": move.color,
			"usable": move.category != MoveData.Category.STATUS,
		})
	return entries


# Pins the wheel to the player's on-screen position so it surrounds the character.
func _update_wheel_center() -> void:
	if _wheel == null or _player == null:
		return
	if _camera == null:
		_camera = _find_camera()
	if _camera == null:
		return
	var head: Vector3 = _player.global_position + Vector3(0.0, 0.8, 0.0)
	if _camera.is_position_behind(head):
		return
	_wheel.set_center(_camera.unproject_position(head))


func _close_wheel_and_arm() -> void:
	_wheel_layer.visible = false
	var sel: int = _wheel.get_selected()
	if sel >= 0 and sel < _wheel_moves.size():
		var move: MoveData = _wheel_moves[sel]
		if move.category == MoveData.Category.STATUS:
			_toast(move.move_name + " has no overworld effect.")
		else:
			_armed = move
			_toast("Ready: " + move.move_name + "  (hold right-click to aim)")
	# Resume movement; stay ARMED if we have a move, else back to IDLE.
	if _player != null:
		_player.set_physics_process(true)
	_state = St.ARMED if _armed != null else St.IDLE


# ---------------------------------------------------------------------------
# Aiming
# ---------------------------------------------------------------------------

func _begin_aim() -> void:
	if _armed == null:
		_state = St.IDLE
		return
	_camera = _find_camera()
	if _player != null:
		_player.set_physics_process(false)
	_state = St.AIMING
	_update_aim()


func _update_aim() -> void:
	if _is_ranged(_armed):
		_resolve_ranged_aim()
		_reticle.visible = true
		for d: MeshInstance3D in _dots:
			d.visible = true
		_tile_marker.visible = false
		_reticle.global_position = _impact + Vector3(0.0, 0.02, 0.0)
		var origin: Vector3 = _caster_origin()
		for i: int in range(_dots.size()):
			var t: float = float(i + 1) / float(_dots.size() + 1)
			_dots[i].global_position = origin.lerp(_impact + Vector3(0.0, origin.y, 0.0), t)
	else:
		_resolve_melee_aim()
		_reticle.visible = false
		for d: MeshInstance3D in _dots:
			d.visible = false
		_tile_marker.visible = true
		_tile_marker.global_position = _impact + Vector3(0.0, 0.03, 0.0)


# Cursor -> ground, clamped to the move's range and to any wall in the way.
# Fills _impact, _aim_dir and _travel_range from the caster origin.
func _resolve_ranged_aim() -> void:
	var origin: Vector3 = _caster_origin()
	var cap: float = maxf(_armed.range_units, MIN_RANGE)
	var ground: Vector3 = _mouse_to_ground()
	var flat: Vector3 = Vector3(ground.x - origin.x, 0.0, ground.z - origin.z)
	var d: float = flat.length()
	if d > cap:
		ground = origin + flat.normalized() * cap
	elif d > 0.001 and d < MIN_RANGE:
		ground = origin + flat.normalized() * MIN_RANGE
	ground.y = 0.0

	var dir: Vector3 = Vector3(ground.x - origin.x, 0.0, ground.z - origin.z)
	if dir.length_squared() < 0.0001:
		dir = Vector3(0.0, 0.0, 1.0)
	dir = dir.normalized()

	# Wall check: ray at mid height from the caster toward the target.
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	var from: Vector3 = Vector3(origin.x, RAY_HEIGHT, origin.z)
	var to: Vector3   = Vector3(ground.x, RAY_HEIGHT, ground.z)
	var params := PhysicsRayQueryParameters3D.create(from, to)
	params.collision_mask = 1
	params.exclude = [_player.get_rid()]
	var hit: Dictionary = space.intersect_ray(params)
	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		ground = Vector3(hp.x, 0.0, hp.z)

	_impact = ground
	_aim_dir = dir
	_travel_range = Vector2(ground.x - origin.x, ground.z - origin.z).length() + 0.1


# Melee targets the tile directly ahead of the player's current facing.
func _resolve_melee_aim() -> void:
	var step: Vector2i = _facing_step(_player.get_facing())
	var grid: Vector2i = _player.get_grid_pos() + step
	_impact = Vector3(float(grid.x), 0.0, float(grid.y))
	_aim_dir = Vector3(float(step.x), 0.0, float(step.y))


func _end_aim(fire: bool) -> void:
	_set_aim_visuals_visible(false)
	if _player != null:
		_player.set_physics_process(true)
	_state = St.ARMED
	if fire:
		_fire()


# ---------------------------------------------------------------------------
# Firing
# ---------------------------------------------------------------------------

func _fire() -> void:
	if _armed == null or _cooldown > 0.0:
		return
	_cooldown = COOLDOWN

	var packet: DamagePacket = _build_move_packet(_armed)

	match _armed.target_shape:
		MoveData.TargetShape.PROJECTILE:
			var origin: Vector3 = _caster_origin()
			_cast_follower_ranged(_aim_dir)
			_spawn_projectile(origin, _aim_dir, _travel_range, _armed, packet)
		MoveData.TargetShape.AOE_CIRCLE:
			_cast_follower_ranged(_aim_dir)
			_spawn_aoe(_impact, _armed)
			_hit_wild_near(_impact, _armed.aoe_radius, packet)
		MoveData.TargetShape.MELEE_BOX, MoveData.TargetShape.DASH_SELF:
			_perform_melee(_impact, _aim_dir, _armed, packet)


# Offensive context for the lead creature using `move`, for resolving overworld
# damage against a wild NPC. Null if there's no lead creature.
func _build_move_packet(move: MoveData) -> DamagePacket:
	if move == null or BattleManager.player_party.is_empty():
		return null
	var inst: CreatureInstance = BattleManager.player_party[0]
	if inst == null or inst.species == null:
		return null
	return DamagePacket.make(
		move, inst.level, inst.calc_attack(), inst.calc_sp_attack(),
		inst.species.type_1, inst.species.type_2)


func _cast_follower_ranged(dir: Vector3) -> void:
	var f: FollowerPokemon = _follower()
	if f != null and f.can_act():
		f.play_ranged_cast(dir)


func _perform_melee(tile_world: Vector3, dir: Vector3, move: MoveData, packet: DamagePacket) -> void:
	var f: FollowerPokemon = _follower()
	if f != null and f.can_act():
		f.perform_lunge(tile_world, func(apex: Vector3) -> void:
			_spawn_melee(apex, dir, move)
			_hit_wild_near(tile_world, MELEE_HIT_RADIUS, packet)
		, Callable())
	else:
		# No follower visible -- strike from the player's facing tile directly.
		var origin: Vector3 = Vector3(tile_world.x, 0.6, tile_world.z)
		_spawn_melee(origin, dir, move)
		_hit_wild_near(tile_world, MELEE_HIT_RADIUS, packet)


func _spawn_projectile(origin: Vector3, dir: Vector3, max_range: float, move: MoveData,
		packet: DamagePacket) -> void:
	var proj: Projectile = _ProjectileScene.instantiate() as Projectile
	_world().add_child(proj)
	proj.global_position = origin
	# Visual node travels and despawns at range; mask = WILD_LAYER lets it overlap
	# wild-encounter trigger zones so a contact can start a pre-damaged battle.
	proj.setup(null, move.projectile_speed, max_range, dir, 0.0, 0.0, 1.0, 0, WILD_LAYER)
	_tint_node(proj.get_node_or_null("MeshInstance3D") as MeshInstance3D, move.color)
	if packet != null:
		proj.area_entered.connect(func(area: Area3D) -> void:
			_on_projectile_hit_wild(proj, area, packet)
		)


# ---------------------------------------------------------------------------
# Wild-encounter contact -> start a pre-damaged battle
# ---------------------------------------------------------------------------

func _on_projectile_hit_wild(proj: Node, area: Node, packet: DamagePacket) -> void:
	var enc: WildEncounter = _wild_from_node(area)
	if enc == null or not enc.can_be_move_hit():
		return
	enc.hit_by_overworld_move(packet)
	if is_instance_valid(proj):
		proj.queue_free()


# Hits the closest eligible wild NPC within `radius` of `point` (used by melee /
# AoE, whose contact point is known up front rather than via a moving body).
func _hit_wild_near(point: Vector3, radius: float, packet: DamagePacket) -> void:
	if packet == null:
		return
	var enc: WildEncounter = _find_wild_near(point, radius)
	if enc != null:
		enc.hit_by_overworld_move(packet)


func _find_wild_near(point: Vector3, radius: float) -> WildEncounter:
	var best: WildEncounter = null
	var best_d: float = radius
	for n: Node in get_tree().get_nodes_in_group("wild_encounter"):
		var enc: WildEncounter = n as WildEncounter
		if enc == null or not is_instance_valid(enc) or not enc.can_be_move_hit():
			continue
		var ep: Vector3 = enc.global_position
		var d: float = Vector2(ep.x - point.x, ep.z - point.z).length()
		if d <= best_d:
			best_d = d
			best = enc
	return best


# Walks up from a collided node to the WildEncounter that owns it, or null.
func _wild_from_node(node: Node) -> WildEncounter:
	var n: Node = node
	while n != null:
		if n.is_in_group("wild_encounter"):
			return n as WildEncounter
		n = n.get_parent()
	return null


func _spawn_aoe(world_pos: Vector3, move: MoveData) -> void:
	var aoe: AoeHitbox = _AoeScene.instantiate() as AoeHitbox
	_world().add_child(aoe)
	aoe.global_position = Vector3(world_pos.x, 0.05, world_pos.z)
	aoe.setup(null, move.aoe_radius, move.aoe_delay, 0.0, 0.0, 1.0, 0, 0)


func _spawn_melee(origin: Vector3, dir: Vector3, _move: MoveData) -> void:
	var mel: MeleeHitbox = _MeleeScene.instantiate() as MeleeHitbox
	_world().add_child(mel)
	var spawn_pos: Vector3 = origin + dir * 0.5
	mel.global_position = spawn_pos
	if dir.length_squared() > 0.001:
		var look_target: Vector3 = spawn_pos + dir
		if not spawn_pos.is_equal_approx(look_target):
			mel.look_at(look_target, Vector3.UP)
	# Visual-only flash: null packet, mask 0.
	mel.setup(null, 0.12, 0.0, 0, 0)


# ---------------------------------------------------------------------------
# Cancel / teardown
# ---------------------------------------------------------------------------

func _hard_cancel() -> void:
	if _wheel_layer != null:
		_wheel_layer.visible = false
	_set_aim_visuals_visible(false)
	if _player != null and not _player.is_physics_processing():
		_player.set_physics_process(true)
	_state = St.IDLE


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _is_ranged(move: MoveData) -> bool:
	return move != null and (
		move.target_shape == MoveData.TargetShape.PROJECTILE
		or move.target_shape == MoveData.TargetShape.AOE_CIRCLE)


func _caster_origin() -> Vector3:
	var f: FollowerPokemon = _follower()
	if f != null and f.can_act():
		return f.get_act_origin()
	if _player != null:
		return _player.global_position + Vector3(0.0, 0.6, 0.0)
	return global_position


func _follower() -> FollowerPokemon:
	if _player == null:
		return null
	var parent: Node = _player.get_parent()
	if parent == null:
		return null
	return parent.get_node_or_null("PokemonFollower") as FollowerPokemon


func _world() -> Node:
	var world: Node = BattleManager.get_world_node()
	if world != null:
		return world
	world = get_tree().current_scene
	if world == null and _player != null:
		world = _player.get_parent()
	return world


func _facing_step(facing: String) -> Vector2i:
	match facing:
		"up":    return Vector2i(0, -1)
		"down":  return Vector2i(0, 1)
		"left":  return Vector2i(-1, 0)
		"right": return Vector2i(1, 0)
	return Vector2i(0, 1)


func _tint_node(mesh: MeshInstance3D, col: Color) -> void:
	if mesh == null:
		return
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 2.0
	mesh.material_override = m


func _toast(text: String) -> void:
	var nodes: Array = get_tree().get_nodes_in_group("overworld_toast")
	if not nodes.is_empty() and nodes[0].has_method("show_toast"):
		nodes[0].call("show_toast", text)


func _mouse_to_ground() -> Vector3:
	if _camera == null:
		_camera = _find_camera()
	if _camera == null:
		return _player.global_position
	var mp: Vector2 = get_viewport().get_mouse_position()
	var origin: Vector3 = _camera.project_ray_origin(mp)
	var dir: Vector3    = _camera.project_ray_normal(mp)
	if absf(dir.y) < 0.0001:
		return _player.global_position
	var t: float = -origin.y / dir.y
	if t < 0.0:
		return _player.global_position
	return origin + dir * t


func _find_camera() -> Camera3D:
	var rigs: Array = get_tree().get_nodes_in_group("camera_rig")
	if rigs.is_empty():
		return get_viewport().get_camera_3d()
	var cam: Camera3D = (rigs[0] as Node).get_node_or_null("Camera3D") as Camera3D
	if cam == null:
		return get_viewport().get_camera_3d()
	return cam


# ---------------------------------------------------------------------------
# Visual construction
# ---------------------------------------------------------------------------

func _build_wheel() -> void:
	_wheel_layer = CanvasLayer.new()
	_wheel_layer.layer = 40
	_wheel_layer.visible = false
	add_child(_wheel_layer)
	_wheel = _MoveWheelScript.new()
	_wheel_layer.add_child(_wheel)


func _build_aim_visuals() -> void:
	# Ranged reticle: a flat ring on the ground.
	var torus := TorusMesh.new()
	torus.inner_radius = 0.26
	torus.outer_radius = 0.36
	torus.rings = 24
	_reticle = MeshInstance3D.new()
	_reticle.mesh = torus
	_reticle.rotation.x = -PI / 2.0
	_reticle_mat = _unshaded_mat(RETICLE_COLOR)
	_reticle.material_override = _reticle_mat
	_reticle.visible = false
	add_child(_reticle)

	# Trajectory dots.
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.05
	dot_mesh.height = 0.10
	dot_mesh.radial_segments = 6
	dot_mesh.rings = 4
	var dot_mat: StandardMaterial3D = _unshaded_mat(Color(0.7, 0.9, 1.0, 0.9))
	for i: int in range(ARC_DOTS):
		var dot := MeshInstance3D.new()
		dot.mesh = dot_mesh
		dot.material_override = dot_mat
		dot.visible = false
		add_child(dot)
		_dots.append(dot)

	# Melee tile marker: a flat box laid on the tile ahead.
	var box := BoxMesh.new()
	box.size = Vector3(0.9, 0.04, 0.9)
	_tile_marker = MeshInstance3D.new()
	_tile_marker.mesh = box
	_tile_marker.material_override = _unshaded_mat(TILE_COLOR)
	_tile_marker.visible = false
	add_child(_tile_marker)


func _unshaded_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true
	m.render_priority = 2
	return m


func _set_aim_visuals_visible(v: bool) -> void:
	if _reticle != null:
		_reticle.visible = v
	if _tile_marker != null:
		_tile_marker.visible = v
	for dot: MeshInstance3D in _dots:
		dot.visible = v
