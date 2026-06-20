class_name FollowerPokemon
extends Node3D

# ---------------------------------------------------------------------------
# FollowerPokemon -- the lead party creature walking one tile behind the player.
#
# Classic "walking partner" follower: each time the player commits to a new
# tile, this steps into the tile the player just vacated. Because it only ever
# occupies tiles the player has already stood on, its path is always walkable --
# so it needs no collision and never triggers encounters or NPC zones.
#
# Spawned automatically by PlayerController (map-agnostic, no scene file needed).
# The displayed creature is BattleManager.player_party[0]; the sprite refreshes
# if the lead changes and hides during battles / before a starter is chosen.
#
# Directional sheet (<Name>_dir.png): hframes=2 anim frames, vframes=4 rows.
# Row mapping is camera-relative (+X = screen-right, +Z = toward camera),
# matching wild_encounter.gd.
# ---------------------------------------------------------------------------

const TILE_SIZE: float = 1.0

const DIR_COLS: int  = 2
const DIR_ROWS: int  = 4
const ROW_FRONT: int = 0   # moving toward camera (+Z) / facing "down"
const ROW_BACK: int  = 1   # moving away (-Z)        / facing "up"
const ROW_LEFT: int  = 2   # moving -X               / facing "left"
const ROW_RIGHT: int = 3   # moving +X               / facing "right"
const WALK_FPS: float = 6.0
# Idle still cycles the 2 frames of the facing row (gentle bob), just slower.
const IDLE_FPS: float = 4.0
# Normalize on-screen height (m); the directional sheets vary in native size.
const SPRITE_TARGET_HEIGHT: float = 0.9

var _player: PlayerController = null
var _sprite: Sprite3D = null

# Currently-displayed species (so we only rebuild the sprite when the lead changes).
var _species: SpeciesData = null

# Last grid tile the player occupied; a change means "trail into the old tile".
var _last_player_grid: Vector2i = Vector2i.ZERO

# Tile-step interpolation (mirrors PlayerController's lerp so we stay in lockstep).
var _is_moving: bool = false
var _move_from: Vector3 = Vector3.ZERO
var _move_to: Vector3 = Vector3.ZERO
var _move_timer: float = 0.0
var _step_duration: float = 0.18

# Directional animation.
var _facing_row: int = ROW_FRONT
var _anim_timer: float = 0.0

# True while an overworld-move tween (lunge / cast recoil) owns this node's
# position. The trailing/idle logic in _physics_process is skipped so the two
# motion systems don't fight (mirrors BattleCreature._is_lunging).
var _is_acting: bool = false

# Melee-lunge timings (mirror BattleCreature's so the overworld strike reads the
# same as a battle melee).
const LUNGE_STANDOFF: float  = 0.4   # how close to the target tile center to stop
const LUNGE_IN_TIME: float   = 0.13
const LUNGE_HOLD_TIME: float = 0.10
const LUNGE_OUT_TIME: float  = 0.18


# Called by PlayerController right after instantiation.
func setup(player: PlayerController) -> void:
	_player = player
	if player != null:
		_step_duration = player.move_duration


func _ready() -> void:
	_sprite = Sprite3D.new()
	_sprite.billboard       = BaseMaterial3D.BILLBOARD_ENABLED
	_sprite.texture_filter  = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sprite.alpha_cut       = SpriteBase3D.ALPHA_CUT_DISCARD
	_sprite.hframes         = DIR_COLS
	_sprite.vframes         = DIR_ROWS
	_sprite.position        = Vector3(0.0, 0.5, 0.0)
	_sprite.visible         = false
	add_child(_sprite)


func _physics_process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or _sprite == null:
		return

	# An overworld-move tween owns our position right now -- don't trail/idle.
	if _is_acting:
		return

	_refresh_species()

	# Visible only when there is a lead creature and no battle is running.
	var should_show: bool = _species != null \
		and _species.sprite_texture != null \
		and BattleManager.get_state() == BattleManager.State.INACTIVE
	if should_show != _sprite.visible:
		_sprite.visible = should_show
		if should_show:
			# (Re)appearing -- snap directly behind the player and resync so we
			# don't dash across the map from a stale position (e.g. after a
			# battle, or when the starter is first chosen).
			_snap_behind_player()
			_last_player_grid = _player.get_grid_pos()
			_is_moving = false
	if not should_show:
		return

	# Trail: when the player commits to a new tile, step into the one it left.
	var pg: Vector2i = _player.get_grid_pos()
	if pg != _last_player_grid:
		_start_step_to(_last_player_grid)
		_last_player_grid = pg

	_advance_movement(delta)


# ---------------------------------------------------------------------------
# Movement
# ---------------------------------------------------------------------------

func _start_step_to(grid: Vector2i) -> void:
	var target: Vector3 = _grid_to_world(grid)
	if global_position.distance_to(target) < 0.001:
		return
	_move_from  = global_position
	_move_to    = target
	_move_timer = 0.0
	_is_moving  = true


func _advance_movement(delta: float) -> void:
	var move_dir: Vector3 = Vector3.ZERO
	if _is_moving:
		_move_timer += delta
		var t: float = clampf(_move_timer / _step_duration, 0.0, 1.0)
		global_position = _move_from.lerp(_move_to, t)
		move_dir = _move_to - _move_from
		if _move_timer >= _step_duration:
			global_position = _move_to
			_is_moving = false
	_update_facing(move_dir, delta)


# Picks the directional row from the movement vector and cycles the 2-frame walk
# while moving; holds frame 0 of the current facing when idle.
func _update_facing(move_dir: Vector3, delta: float) -> void:
	if _sprite == null or _sprite.texture == null:
		return
	if move_dir.length() > 0.01:
		if absf(move_dir.x) >= absf(move_dir.z):
			_facing_row = ROW_RIGHT if move_dir.x > 0.0 else ROW_LEFT
		else:
			_facing_row = ROW_FRONT if move_dir.z > 0.0 else ROW_BACK
		_anim_timer += delta * WALK_FPS
		_sprite.frame = _facing_row * DIR_COLS + (int(_anim_timer) % DIR_COLS)
	else:
		# Idle: keep cycling the two frames of whichever way we're facing.
		_anim_timer += delta * IDLE_FPS
		_sprite.frame = _facing_row * DIR_COLS + (int(_anim_timer) % DIR_COLS)


# ---------------------------------------------------------------------------
# Lead-creature sprite
# ---------------------------------------------------------------------------

func _refresh_species() -> void:
	var lead: SpeciesData = null
	if not BattleManager.player_party.is_empty():
		var inst: CreatureInstance = BattleManager.player_party[0]
		if inst != null:
			lead = inst.species
	if lead == _species:
		return

	_species = lead
	if _species != null and _species.sprite_texture != null:
		_sprite.texture = _species.sprite_texture
		var frame_h: int = int(_sprite.texture.get_height() / float(DIR_ROWS))
		if frame_h > 0:
			_sprite.pixel_size = SPRITE_TARGET_HEIGHT / float(frame_h)
		_sprite.frame = _facing_row * DIR_COLS
	else:
		_sprite.texture = null


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# Places the follower one tile behind the player, facing the same way.
func _snap_behind_player() -> void:
	var pg: Vector2i = _player.get_grid_pos()
	var facing: String = _player.get_facing()
	global_position = _grid_to_world(pg - _facing_to_step(facing))
	_facing_row = _facing_to_row(facing)
	if _sprite != null:
		_sprite.frame = _facing_row * DIR_COLS


func _facing_to_step(facing: String) -> Vector2i:
	match facing:
		"up":    return Vector2i(0, -1)
		"down":  return Vector2i(0, 1)
		"left":  return Vector2i(-1, 0)
		"right": return Vector2i(1, 0)
	return Vector2i(0, 1)


func _facing_to_row(facing: String) -> int:
	match facing:
		"up":    return ROW_BACK
		"down":  return ROW_FRONT
		"left":  return ROW_LEFT
		"right": return ROW_RIGHT
	return ROW_FRONT


func _grid_to_world(grid: Vector2i) -> Vector3:
	return Vector3(grid.x * TILE_SIZE, 0.0, grid.y * TILE_SIZE)


# ---------------------------------------------------------------------------
# Overworld-move acting API (driven by OverworldMove on the player)
#
# These let the lead creature visibly perform a move out in the field: face an
# aim direction, recoil for a ranged cast, or lunge into the tile ahead for a
# melee strike. While a lunge/cast tween runs, _is_acting suspends the trailing
# logic so the tween solely owns global_position.
# ---------------------------------------------------------------------------

# True only when there's a visible lead creature that can act right now.
func can_act() -> bool:
	return _sprite != null and _sprite.visible and _species != null


# Chest-height world point that projectiles spawn from / the cast originates at.
func get_act_origin() -> Vector3:
	return global_position + Vector3(0.0, 0.6, 0.0)


# Orient the sprite toward a horizontal world direction (camera-relative rows).
func face_world_dir(dir: Vector3) -> void:
	var flat: Vector3 = Vector3(dir.x, 0.0, dir.z)
	if flat.length() < 0.001:
		return
	_set_facing_row_from_dir(flat)
	if _sprite != null:
		_sprite.frame = _facing_row * DIR_COLS


# Quick windup recoil for a ranged cast: face the shot, then a small scale punch.
func play_ranged_cast(dir: Vector3) -> void:
	face_world_dir(dir)
	if _sprite == null:
		return
	var tw: Tween = create_tween()
	tw.tween_property(_sprite, "scale", Vector3.ONE * 1.18, 0.07) \
		.set_trans(Tween.TRANS_BACK)
	tw.tween_property(_sprite, "scale", Vector3.ONE, 0.14) \
		.set_trans(Tween.TRANS_BACK)


# Dash toward `target_world` (the tile ahead of the player), hold at the apex,
# then recoil home -- the battle-style melee lunge. `on_apex` fires at the strike
# point (spawn the melee flash there); `on_done` fires once we're back home.
func perform_lunge(target_world: Vector3, on_apex: Callable, on_done: Callable) -> void:
	var home: Vector3 = global_position
	var flat: Vector3 = Vector3(target_world.x - home.x, 0.0, target_world.z - home.z)
	if flat.length() < 0.01:
		flat = _facing_vector()
	var dir: Vector3 = flat.normalized()
	face_world_dir(dir)

	var dest: Vector3 = target_world - dir * LUNGE_STANDOFF
	dest.y = home.y

	_is_acting = true
	var tw: Tween = create_tween()
	tw.tween_property(self, "global_position", dest, LUNGE_IN_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		if on_apex.is_valid():
			on_apex.call(get_act_origin())
	)
	tw.tween_interval(LUNGE_HOLD_TIME)
	tw.tween_property(self, "global_position", home, LUNGE_OUT_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		if not is_instance_valid(self):
			return
		global_position = home
		_is_acting = false
		if on_done.is_valid():
			on_done.call()
	)


# Sets _facing_row (camera-relative) from a horizontal direction vector.
func _set_facing_row_from_dir(dir: Vector3) -> void:
	if absf(dir.x) >= absf(dir.z):
		_facing_row = ROW_RIGHT if dir.x > 0.0 else ROW_LEFT
	else:
		_facing_row = ROW_FRONT if dir.z > 0.0 else ROW_BACK


# World-space horizontal direction this follower currently faces (from its row).
func _facing_vector() -> Vector3:
	match _facing_row:
		ROW_BACK:  return Vector3(0.0, 0.0, -1.0)
		ROW_LEFT:  return Vector3(-1.0, 0.0, 0.0)
		ROW_RIGHT: return Vector3(1.0, 0.0, 0.0)
		_:         return Vector3(0.0, 0.0, 1.0)  # ROW_FRONT
