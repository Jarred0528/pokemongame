class_name PokeBall
extends Node3D

# ---------------------------------------------------------------------------
# PokeBall -- the thrown catch ball.
#
# Travels in a parabolic arc from from_pos to to_pos over ARC_DURATION seconds.
# When the arc completes, calls the on_land callable then frees itself.
#
# Visual: a single billboarded Sprite3D using the hand-drawn 3-frame sheet
# Pokeball_grid.png (0 = closed, 1 = half-open, 2 = fully open). Because a true
# billboard would discard node rotation, the ball is oriented manually each
# frame to face the camera (which only ever pans on X/Z) while still honouring
# _roll -- the screen-space roll used by the flight spin and the capture shake.
#
# Usage:
#   var ball: PokeBall = preload("res://scenes/battle/poke_ball.tscn").instantiate()
#   world.add_child(ball)
#   ball.setup(from_pos, to_pos, func(): resolve_catch())
# ---------------------------------------------------------------------------

const ARC_DURATION: float = 0.40   # Seconds to travel the full arc
const ARC_HEIGHT: float   = 2.20   # Peak height above the midpoint

# Sprite-sheet frames (Pokeball_grid.png, hframes=3).
const FRAME_CLOSED: int = 0
const FRAME_HALF: int   = 1
const FRAME_OPEN: int   = 2

# On-screen height of the ball in world units; pixel_size derives from it.
const BALL_HEIGHT: float = 0.42

const _SheetTex: Texture2D = preload("res://assets/sprites/sheets/Pokeball_grid.png")

var _on_land: Callable = Callable()
var _from: Vector3 = Vector3.ZERO
var _to: Vector3   = Vector3.ZERO

var _sprite: Sprite3D = null
var _camera: Camera3D = null
var _roll: float = 0.0    # screen-space roll (radians), driven by tweens


func setup(from_pos: Vector3, to_pos: Vector3, on_land: Callable) -> void:
	_from    = from_pos
	_to      = to_pos
	_on_land = on_land
	global_position = from_pos
	_build_visuals()
	_launch()


func _build_visuals() -> void:
	if _sprite != null:
		return
	_sprite = Sprite3D.new()
	_sprite.texture        = _SheetTex
	_sprite.hframes        = 3
	_sprite.vframes        = 1
	_sprite.frame          = FRAME_CLOSED
	_sprite.shaded         = false
	_sprite.alpha_cut      = SpriteBase3D.ALPHA_CUT_DISCARD
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sprite.render_priority = 1
	var frame_h: int = int(_SheetTex.get_height())
	if frame_h > 0:
		_sprite.pixel_size = BALL_HEIGHT / float(frame_h)
	add_child(_sprite)
	_camera = _find_camera()


# Manual billboard that preserves roll: copy the camera orientation, then roll
# about the view axis by _roll. The camera never yaws (CameraRig only pans on
# X/Z), so this reads as a clean screen-space ball that can spin and wobble.
func _process(_delta: float) -> void:
	if _sprite == null:
		return
	if _camera == null or not is_instance_valid(_camera):
		_camera = _find_camera()
		if _camera == null:
			return
	var cb: Basis = _camera.global_transform.basis
	global_transform.basis = Basis(cb.z.normalized(), _roll) * cb


func _set_frame(f: int) -> void:
	if _sprite != null:
		_sprite.frame = f


func _find_camera() -> Camera3D:
	var rigs: Array = get_tree().get_nodes_in_group("camera_rig")
	if not rigs.is_empty():
		var cam: Camera3D = (rigs[0] as Node).get_node_or_null("Camera3D") as Camera3D
		if cam != null:
			return cam
	return get_viewport().get_camera_3d()


func _launch() -> void:
	# Decompose the arc into XZ translation + independent Y arc.
	# A Tween on the node drives XZ linearly; a second tween on Y does the
	# parabola via two sequential PropertyTweener entries.
	var mid: Vector3 = (_from + _to) * 0.5
	var peak_y: float = maxf(_from.y, _to.y) + ARC_HEIGHT

	var tw: Tween = create_tween().set_parallel(true)

	# XZ: linear interpolation over full duration
	tw.tween_property(self, "global_position:x", _to.x, ARC_DURATION).from(_from.x)
	tw.tween_property(self, "global_position:z", _to.z, ARC_DURATION).from(_from.z)

	# Y: rise to peak in first half, fall to destination in second half
	var half: float = ARC_DURATION * 0.5
	tw.tween_property(self, "global_position:y", peak_y, half) \
		.from(_from.y) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "global_position:y", _to.y, half) \
		.from(peak_y) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN) \
		.set_delay(half)

	# Spin the ball for a bit of polish
	tw.tween_property(self, "_roll", TAU, ARC_DURATION).from(0.0)

	# On complete: call on_land, then free
	tw.chain().tween_callback(_on_arc_complete)


func _on_arc_complete() -> void:
	if _on_land.is_valid():
		_on_land.call()
	queue_free()


# ---------------------------------------------------------------------------
# Overworld throw -- arc to an impact point, bounce once, then fade out.
#
# Unlike the battle catch flow (setup/_launch above), there is no on_land
# callback: the ball is purely cosmetic for now (the Pokemon interaction comes
# later). `bounce_dir` is the horizontal direction the ball should hop after it
# lands -- the travel direction for a ground hit, or the reflected direction for
# a wall hit (the caller decides).
# ---------------------------------------------------------------------------

const OW_MIN_DUR: float   = 0.30
const OW_MAX_DUR: float   = 0.70
const OW_BOUNCE_DIST: float = 0.55   # horizontal hop distance after first land
const OW_BOUNCE_HEIGHT: float = 0.45
const OW_FADE_DUR: float  = 0.45

func throw_overworld(from_pos: Vector3, impact_pos: Vector3, bounce_dir: Vector3) -> void:
	_from = from_pos
	_to   = impact_pos
	global_position = from_pos
	_build_visuals()
	_run_overworld_arc(bounce_dir)


func _run_overworld_arc(bounce_dir: Vector3) -> void:
	var travel: Vector3 = _to - _from
	var flat_dist: float = Vector2(travel.x, travel.z).length()
	var dur: float  = clampf(flat_dist * 0.12, OW_MIN_DUR, OW_MAX_DUR)
	var peak_y: float = maxf(_from.y, _to.y) + clampf(flat_dist * 0.35, 0.8, 2.2)

	var tw: Tween = create_tween().set_parallel(true)
	tw.tween_property(self, "global_position:x", _to.x, dur).from(_from.x)
	tw.tween_property(self, "global_position:z", _to.z, dur).from(_from.z)
	var half: float = dur * 0.5
	tw.tween_property(self, "global_position:y", peak_y, half) \
		.from(_from.y).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "global_position:y", _to.y, half) \
		.from(peak_y).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN).set_delay(half)
	tw.tween_property(self, "_roll", TAU * 2.0, dur).from(0.0)
	tw.chain().tween_callback(func() -> void: _do_bounce(bounce_dir))


func _do_bounce(bounce_dir: Vector3) -> void:
	var dir: Vector3 = bounce_dir
	dir.y = 0.0
	if dir.length_squared() < 0.0001:
		dir = Vector3.FORWARD
	else:
		dir = dir.normalized()

	var ground_y: float = global_position.y
	var rest: Vector3   = global_position + dir * OW_BOUNCE_DIST
	var up_y: float     = ground_y + OW_BOUNCE_HEIGHT
	var bdur: float     = 0.28
	var bhalf: float    = bdur * 0.5

	var tw: Tween = create_tween().set_parallel(true)
	tw.tween_property(self, "global_position:x", rest.x, bdur).from(global_position.x)
	tw.tween_property(self, "global_position:z", rest.z, bdur).from(global_position.z)
	tw.tween_property(self, "global_position:y", up_y, bhalf) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "global_position:y", ground_y, bhalf) \
		.from(up_y).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN).set_delay(bhalf)
	tw.tween_property(self, "_roll", _roll + TAU * 3.0, bdur).from(_roll)
	tw.chain().tween_callback(_fade_and_free)


# ---------------------------------------------------------------------------
# Overworld CAPTURE throw -- arc to a wild creature and rest there (no bounce,
# no auto-fade). On landing, calls on_land so the caller can run the absorb +
# shake sequence; the ball persists for play_capture_shakes / fade_out below.
# ---------------------------------------------------------------------------

const CAP_SHAKE_TILT: float  = 0.45   # radians the ball tilts on each shake
const CAP_SHAKE_PAUSE: float = 0.45   # rest between shakes

func throw_capture(from_pos: Vector3, target_pos: Vector3, on_land: Callable) -> void:
	_from    = from_pos
	_to      = Vector3(target_pos.x, maxf(target_pos.y, 0.15), target_pos.z)
	_on_land = on_land
	global_position = from_pos
	_build_visuals()
	_run_capture_arc()


func _run_capture_arc() -> void:
	var travel: Vector3 = _to - _from
	var flat_dist: float = Vector2(travel.x, travel.z).length()
	var dur: float    = clampf(flat_dist * 0.12, OW_MIN_DUR, OW_MAX_DUR)
	var peak_y: float = maxf(_from.y, _to.y) + clampf(flat_dist * 0.35, 0.8, 2.2)

	var tw: Tween = create_tween().set_parallel(true)
	tw.tween_property(self, "global_position:x", _to.x, dur).from(_from.x)
	tw.tween_property(self, "global_position:z", _to.z, dur).from(_from.z)
	var half: float = dur * 0.5
	tw.tween_property(self, "global_position:y", peak_y, half) \
		.from(_from.y).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "global_position:y", _to.y, half) \
		.from(peak_y).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN).set_delay(half)
	tw.tween_property(self, "rotation:z", TAU * 2.0, dur).from(0.0)
	tw.chain().tween_callback(func() -> void:
		_roll = 0.0
		if _on_land.is_valid():
			_on_land.call()
	)


# Wobbles the resting ball `count` times (each a left-right-settle tilt), then
# calls on_done. Classic Poke Ball "is it caught?" suspense beat.
func play_capture_shakes(count: int, on_done: Callable) -> void:
	var tw: Tween = create_tween()
	for _i: int in range(maxi(count, 0)):
		tw.tween_interval(CAP_SHAKE_PAUSE)
		tw.tween_property(self, "_roll", CAP_SHAKE_TILT, 0.09) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "_roll", -CAP_SHAKE_TILT, 0.16) \
			.set_trans(Tween.TRANS_SINE)
		tw.tween_property(self, "_roll", 0.0, 0.09) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_interval(0.25)
	tw.tween_callback(func() -> void:
		if on_done.is_valid():
			on_done.call()
	)


# Lid opens: closed -> half -> fully open, then calls on_done. Used right before
# the creature is absorbed in the overworld capture flow.
func play_open(on_done: Callable) -> void:
	var tw: Tween = create_tween()
	tw.tween_callback(func() -> void: _set_frame(FRAME_HALF))
	tw.tween_interval(0.08)
	tw.tween_callback(func() -> void: _set_frame(FRAME_OPEN))
	tw.tween_interval(0.12)
	tw.tween_callback(func() -> void:
		if on_done.is_valid():
			on_done.call()
	)


# Lid closes: fully open -> half -> closed, then calls on_done. Used after the
# creature has been pulled in, just before the shakes.
func play_close(on_done: Callable) -> void:
	var tw: Tween = create_tween()
	tw.tween_callback(func() -> void: _set_frame(FRAME_HALF))
	tw.tween_interval(0.08)
	tw.tween_callback(func() -> void: _set_frame(FRAME_CLOSED))
	tw.tween_interval(0.10)
	tw.tween_callback(func() -> void:
		if on_done.is_valid():
			on_done.call()
	)


# Public fade-and-free used by the overworld capture path on resolve.
func fade_out() -> void:
	_fade_and_free()


# A creature refused the ball: knock it away with a quick bounce, then fade.
# `dir` is the horizontal direction the ball should hop (away from the creature).
func knock_away(dir: Vector3) -> void:
	_do_bounce(dir)


func _fade_and_free() -> void:
	# Fade the sprite's alpha to 0, then free.
	if _sprite == null:
		queue_free()
		return
	var tw: Tween = create_tween()
	tw.tween_property(_sprite, "modulate:a", 0.0, OW_FADE_DUR).from(_sprite.modulate.a)
	tw.tween_callback(queue_free)
