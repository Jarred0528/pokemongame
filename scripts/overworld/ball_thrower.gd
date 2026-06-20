class_name BallThrower
extends Node3D

# ---------------------------------------------------------------------------
# BallThrower -- overworld Poke Ball throwing, child of the Player.
#
# Flow:
#   * Hold T (throw_ball) to enter aiming mode. Player movement freezes and the
#     throw-pose sprite (PlayerThrow_grid.png) replaces the walk sprite, holding
#     the ball.
#   * While T is held, the mouse aims: the cursor is projected onto the ground
#     plane, clamped to throw range, and a trajectory arc + ground reticle are
#     drawn from the player to the target. If the line of throw hits a wall, the
#     reticle snaps to the wall.
#   * Left-click throws: the wind-up animation plays, a Poke Ball is spawned and
#     arcs to the impact point, bounces once, then fades away. One ball is
#     consumed from BattleManager.bag.
#   * Releasing T without clicking cancels aiming.
#
# Catching: if the throw lands on (or very near) a wild WildEncounter NPC, the
# ball arcs onto it and hands off to WildEncounter.attempt_overworld_capture,
# which runs the absorb -> shake -> caught/break-free sequence. A miss just
# spawns the cosmetic bounce-and-fade ball.
# ---------------------------------------------------------------------------

const MAX_RANGE: float = 8.0          # furthest the ball can be aimed (world units)
const MIN_RANGE: float = 1.0
# Horizontal slack between the impact point and a wild NPC for a "hit".
const CAPTURE_RADIUS: float = 1.3
const ARC_DOTS: int    = 14
const HAND_HEIGHT: float = 0.95       # spawn height of the ball above the player
const RAY_HEIGHT: float = 0.6         # height of the wall-detection ray

# Throw-sheet frames: 0-1 hold ball, 2-3 wind up, 4 release.
const FRAME_HOLD: int    = 0
const FRAME_WIND_A: int  = 2
const FRAME_WIND_B: int  = 3
const FRAME_RELEASE: int = 4

const _BallScene: PackedScene = preload("res://scenes/battle/poke_ball.tscn")

var _player: PlayerController = null
var _walk_sprite: Sprite3D    = null
var _throw_sprite: Sprite3D   = null
var _camera: Camera3D         = null

var _aiming: bool   = false
var _throwing: bool = false

# Aim preview visuals (built once, reused).
var _reticle: MeshInstance3D = null
var _reticle_mat: StandardMaterial3D = null
var _dots: Array[MeshInstance3D] = []

# Reticle colors signalling the catch outcome of the current aim.
const RETICLE_NEUTRAL: Color = Color(0.4, 1.0, 0.5, 0.85)  # open ground / side
const RETICLE_GOOD: Color    = Color(0.3, 1.0, 0.4, 0.95)  # behind -> catch bonus
const RETICLE_BAD: Color     = Color(1.0, 0.35, 0.3, 0.95) # facing -> knocks off

# Resolved each aim frame and reused by the throw so preview matches result.
var _impact: Vector3    = Vector3.ZERO
var _bounce_dir: Vector3 = Vector3.FORWARD


func _ready() -> void:
	_player      = get_parent() as PlayerController
	if _player != null:
		_walk_sprite  = _player.get_node_or_null("Sprite3D") as Sprite3D
		_throw_sprite = _player.get_node_or_null("ThrowSprite") as Sprite3D
	_build_aim_visuals()


func _process(_delta: float) -> void:
	# Aiming is only available in the free overworld.
	if BattleManager.get_state() != BattleManager.State.INACTIVE:
		if _aiming:
			_cancel_aim()
		return

	var t_held: bool = Input.is_action_pressed("throw_ball")
	if t_held and not _aiming and not _throwing:
		_begin_aim()
	elif not t_held and _aiming and not _throwing:
		_cancel_aim()

	if _aiming and not _throwing:
		_update_aim()


func _unhandled_input(event: InputEvent) -> void:
	if not _aiming or _throwing:
		return
	var mb: InputEventMouseButton = event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
		_do_throw()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Aiming
# ---------------------------------------------------------------------------

func _begin_aim() -> void:
	if BattleManager.bag.get("poke_ball", 0) <= 0:
		return   # nothing to throw; ignore so the player can't get stuck aiming
	_camera = _find_camera()
	if _camera == null:
		return

	_aiming = true
	if _player != null:
		_player.set_physics_process(false)
	if _walk_sprite != null:
		_walk_sprite.visible = false
	if _throw_sprite != null:
		_throw_sprite.visible = true
		_throw_sprite.frame = FRAME_HOLD
	_set_visuals_visible(true)
	_update_aim()


func _cancel_aim() -> void:
	_aiming = false
	_restore_overworld()


func _restore_overworld() -> void:
	_set_visuals_visible(false)
	if _throw_sprite != null:
		_throw_sprite.visible = false
	if _walk_sprite != null:
		_walk_sprite.visible = true
	if _player != null:
		_player.set_physics_process(true)


func _update_aim() -> void:
	_resolve_aim()

	# Face the throw toward the target (sheet faces right by default).
	if _throw_sprite != null and _player != null:
		_throw_sprite.flip_h = _impact.x < _player.global_position.x

	# Reticle on the ground (or wall base) at the impact point. Recolor it to
	# signal the catch outcome: green for a back throw (bonus), neutral for a
	# side throw, red when the creature would knock the ball away.
	if _reticle != null:
		_reticle.global_position = _impact + Vector3(0.0, 0.02, 0.0)
		if _reticle_mat != null:
			var tgt: WildEncounter = _find_capture_target(_impact)
			var col: Color = RETICLE_NEUTRAL
			if tgt != null:
				match tgt.get_capture_relation():
					"behind": col = RETICLE_GOOD
					"front":  col = RETICLE_BAD
			_reticle_mat.albedo_color = col

	# Lay the trajectory dots along the parabola from hand to impact.
	var hand: Vector3 = _hand_pos()
	var flat: float = Vector2(_impact.x - hand.x, _impact.z - hand.z).length()
	var arc_h: float = clampf(flat * 0.35, 0.6, 2.0)
	for i: int in range(_dots.size()):
		var t: float = float(i + 1) / float(_dots.size() + 1)
		var p: Vector3 = hand.lerp(_impact, t)
		p.y = lerpf(hand.y, _impact.y, t) + arc_h * 4.0 * t * (1.0 - t)
		_dots[i].global_position = p


# Computes _impact (where the ball lands) and _bounce_dir (post-land hop dir)
# from the current mouse position. Ground target is clamped to throw range; if a
# wall is in the line of throw, the impact snaps to it and the bounce reflects.
func _resolve_aim() -> void:
	var ground: Vector3 = _mouse_to_ground()
	var ppos: Vector3 = _player.global_position
	ppos.y = 0.0
	var flat: Vector3 = Vector3(ground.x - ppos.x, 0.0, ground.z - ppos.z)
	var d: float = flat.length()
	if d > MAX_RANGE:
		ground = ppos + flat.normalized() * MAX_RANGE
	elif d > 0.001 and d < MIN_RANGE:
		ground = ppos + flat.normalized() * MIN_RANGE
	ground.y = 0.0

	var hand: Vector3 = _hand_pos()
	var travel: Vector3 = Vector3(ground.x - hand.x, 0.0, ground.z - hand.z)
	if travel.length_squared() < 0.0001:
		travel = Vector3(0.0, 0.0, 1.0)

	# Wall check: ray at mid height from the player toward the target.
	var space: PhysicsDirectSpaceState3D = _player.get_world_3d().direct_space_state
	var from: Vector3 = Vector3(hand.x, RAY_HEIGHT, hand.z)
	var to: Vector3   = Vector3(ground.x, RAY_HEIGHT, ground.z)
	var params := PhysicsRayQueryParameters3D.create(from, to)
	params.collision_mask = 1   # world geometry
	params.exclude = [_player.get_rid()]
	var hit: Dictionary = space.intersect_ray(params)

	if not hit.is_empty():
		var hp: Vector3 = hit["position"]
		_impact = Vector3(hp.x, 0.0, hp.z)
		_bounce_dir = -travel.normalized()   # reflect back off the wall
	else:
		_impact = ground
		_bounce_dir = travel.normalized()    # keep rolling forward on the ground


# ---------------------------------------------------------------------------
# Throwing
# ---------------------------------------------------------------------------

func _do_throw() -> void:
	if BattleManager.bag.get("poke_ball", 0) <= 0:
		_cancel_aim()
		return

	_throwing = true
	_resolve_aim()
	_set_visuals_visible(false)

	# If a wild creature is under the impact, aim the arc onto it for a capture.
	var target: WildEncounter = _find_capture_target(_impact)

	var hand: Vector3   = _hand_pos()
	var impact: Vector3 = _impact
	var bounce: Vector3 = _bounce_dir
	if target != null:
		impact = target.get_capture_point()

	# Wind-up -> release animation, spawning the ball at the release frame.
	var tw: Tween = create_tween()
	if _throw_sprite != null:
		tw.tween_callback(func() -> void: _throw_sprite.frame = FRAME_WIND_A)
		tw.tween_interval(0.07)
		tw.tween_callback(func() -> void: _throw_sprite.frame = FRAME_WIND_B)
		tw.tween_interval(0.07)
	tw.tween_callback(func() -> void:
		if _throw_sprite != null:
			_throw_sprite.frame = FRAME_RELEASE
		if target != null and is_instance_valid(target):
			_spawn_capture_ball(hand, target)
		else:
			_spawn_ball(hand, impact, bounce)
	)
	tw.tween_interval(0.22)
	tw.tween_callback(_end_throw)


# Returns the closest capturable wild NPC within CAPTURE_RADIUS of `point`
# (horizontal distance), or null if the throw landed on open ground.
func _find_capture_target(point: Vector3) -> WildEncounter:
	var best: WildEncounter = null
	var best_d: float = CAPTURE_RADIUS
	for n: Node in get_tree().get_nodes_in_group("wild_encounter"):
		var enc: WildEncounter = n as WildEncounter
		if enc == null or not is_instance_valid(enc):
			continue
		if not enc.is_capturable():
			continue
		var ep: Vector3 = enc.global_position
		var d: float = Vector2(ep.x - point.x, ep.z - point.z).length()
		if d <= best_d:
			best_d = d
			best = enc
	return best


# Spawns a ball that arcs onto a wild NPC and triggers its capture sequence.
func _spawn_capture_ball(hand: Vector3, target: WildEncounter) -> void:
	var balls: int = BattleManager.bag.get("poke_ball", 0)
	if balls <= 0:
		return
	BattleManager.bag["poke_ball"] = balls - 1

	var ball: PokeBall = _BallScene.instantiate() as PokeBall
	var world: Node = get_tree().current_scene
	if world == null:
		world = _player.get_parent()
	world.add_child(ball)
	var land: Vector3 = target.get_capture_point()
	ball.throw_capture(hand, land, func() -> void:
		if is_instance_valid(target):
			target.attempt_overworld_capture(ball)
		elif is_instance_valid(ball):
			ball.fade_out()
	)


func _spawn_ball(hand: Vector3, impact: Vector3, bounce: Vector3) -> void:
	var balls: int = BattleManager.bag.get("poke_ball", 0)
	if balls <= 0:
		return
	BattleManager.bag["poke_ball"] = balls - 1

	var ball: PokeBall = _BallScene.instantiate() as PokeBall
	var world: Node = get_tree().current_scene
	if world == null:
		world = _player.get_parent()
	world.add_child(ball)
	ball.throw_overworld(hand, impact, bounce)


func _end_throw() -> void:
	_throwing = false
	# If T is still held, drop straight back into aiming; otherwise restore.
	if Input.is_action_pressed("throw_ball") \
			and BattleManager.get_state() == BattleManager.State.INACTIVE \
			and BattleManager.bag.get("poke_ball", 0) > 0:
		if _throw_sprite != null:
			_throw_sprite.frame = FRAME_HOLD
		_set_visuals_visible(true)
		_update_aim()
	else:
		_aiming = false
		_restore_overworld()


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _hand_pos() -> Vector3:
	return _player.global_position + Vector3(0.0, HAND_HEIGHT, 0.0)


func _mouse_to_ground() -> Vector3:
	var mp: Vector2 = get_viewport().get_mouse_position()
	var origin: Vector3 = _camera.project_ray_origin(mp)
	var dir: Vector3    = _camera.project_ray_normal(mp)
	if absf(dir.y) < 0.0001:
		return _player.global_position
	var t: float = -origin.y / dir.y   # intersect ground plane y = 0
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
# Aim preview visuals
# ---------------------------------------------------------------------------

func _build_aim_visuals() -> void:
	# Ground reticle: a flat ring.
	var torus := TorusMesh.new()
	torus.inner_radius = 0.26
	torus.outer_radius = 0.36
	torus.rings = 24
	_reticle = MeshInstance3D.new()
	_reticle.mesh = torus
	_reticle.rotation.x = -PI / 2.0   # lay flat on the ground
	_reticle_mat = _aim_material(RETICLE_NEUTRAL)
	_reticle.material_override = _reticle_mat
	_reticle.visible = false
	add_child(_reticle)

	# Trajectory dots.
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.05
	dot_mesh.height = 0.10
	dot_mesh.radial_segments = 6
	dot_mesh.rings = 4
	var dot_mat: StandardMaterial3D = _aim_material(Color(1.0, 0.95, 0.4, 0.9))
	for i: int in range(ARC_DOTS):
		var dot := MeshInstance3D.new()
		dot.mesh = dot_mesh
		dot.material_override = dot_mat
		dot.visible = false
		add_child(dot)
		_dots.append(dot)


func _aim_material(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.no_depth_test = true            # always visible over the ground
	m.render_priority = 2
	return m


func _set_visuals_visible(v: bool) -> void:
	if _reticle != null:
		_reticle.visible = v
	for dot: MeshInstance3D in _dots:
		dot.visible = v
