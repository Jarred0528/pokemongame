class_name WildEncounter
extends Node3D

# ---------------------------------------------------------------------------
# WildEncounter -- overworld wild creature NPC.
# Idles on the map. When the overworld player walks into the trigger zone,
# starts a wild battle via BattleManager.
#
# Expected scene hierarchy:
#   WildEncounter   (Node3D)
#   |- Body         (MeshInstance3D)
#   |- TriggerZone  (Area3D, layer 256, mask 2)
#        |- TriggerShape (CollisionShape3D)
# ---------------------------------------------------------------------------

# Directional sprite sheet (<Name>_dir.png): hframes=2 anim frames, vframes=4
# directions. The sprite billboards to the camera; we swap the ROW to match the
# creature's movement direction (camera-relative: +X = screen-right, +Z = toward
# camera). Rows are front/back/left/right.
const DIR_COLS: int   = 2
const DIR_ROWS: int   = 4
const ROW_FRONT: int  = 0  # moving toward camera (+Z)
const ROW_BACK: int   = 1  # moving away (-Z)
const ROW_LEFT: int   = 2  # moving -X
const ROW_RIGHT: int  = 3  # moving +X
const WALK_FPS: float = 6.0
# Idle still cycles the 2 frames of the current facing row (a gentle breathing
# bob), just slower than walking. Matches the battle sprite's idle cadence.
const IDLE_FPS: float = 4.0
# Normalize each sheet to this on-screen height (m); the scene's static
# pixel_size was tuned for the old 256px SVGs.
const SPRITE_TARGET_HEIGHT: float = 0.9

@export var species_resource: SpeciesData = null
## Level range for the wild encounter.  A random level in [min_level, max_level]
## is chosen each time.  Set both to the same value for a fixed level.
@export var min_level: int = 3
@export var max_level: int = 5
## Radius around the spawn point inside which this creature wanders.
## 0 disables wandering.
@export var wander_radius: float = 2.0
@export var wander_speed: float = 1.2

@onready var _body: MeshInstance3D = $Body
@onready var _trigger: Area3D = $TriggerZone

# Tint flashed onto the sprite as the creature is sucked into the ball.
const CAPTURE_FLASH_COLOR: Color = Color(1.6, 0.4, 0.4, 1.0)

# --- Legends-Arceus-style overworld catching -------------------------------
# A ball thrown at a creature's back catches more easily. A creature that is
# facing the player -- or that has noticed the player and become alerted --
# slaps the ball away and a battle begins instead of a capture.
const ALERT_RADIUS: float   = 2.2   # player within this range can be noticed
const ALERT_FOV_DOT: float  = 0.55  # frontal cone width for noticing the player
const FRONT_DOT: float      = 0.25  # facing the player -> knocks the ball off
const BACK_DOT: float       = 0.25  # facing away -> catch bonus
const BACK_CATCH_BONUS: float = 0.20 # added to catch chance on a back throw
# Tint on the sprite while alerted (agitated, watching the player).
const ALERT_TINT: Color = Color(1.35, 1.1, 0.7, 1.0)

var _battle_started: bool = false
# True while an overworld Poke-Ball capture sequence is playing on this NPC.
var _capturing: bool = false
# True once this creature has noticed the player. Alerted creatures face the
# player, stop wandering, and knock away any ball thrown at them.
var _alerted: bool = false
# Set per-capture: true when the ball was thrown at the creature's back, which
# grants a catch-rate bonus in _resolve_capture.
var _is_back_catch: bool = false
# Level rolled once when capture begins; reused by the fallback battle so a
# failed catch fights the very same creature.
var _captured_level: int = 0
var _home_pos: Vector3 = Vector3.ZERO
var _wander_target: Vector3 = Vector3.ZERO
var _wander_wait: float = 0.0

# Directional sprite state (only when a multi-frame sprite sheet is active).
var _sprite: Sprite3D = null
var _anim_timer: float = 0.0
var _facing_row: int = ROW_FRONT


func _ready() -> void:
	add_to_group("wild_encounter")
	if _trigger == null:
		push_error("WildEncounter: missing TriggerZone child Area3D.")
		return
	_trigger.body_entered.connect(_on_body_entered)

	# Visual: HD sprite when the species ships one, tinted capsule otherwise.
	var sprite: Sprite3D = get_node_or_null("SpriteVisual") as Sprite3D
	if species_resource != null and sprite != null \
			and species_resource.sprite_texture != null:
		sprite.texture = species_resource.sprite_texture
		# Directional sheet: 2 anim frames x 4 directions. Start facing the camera.
		sprite.hframes = DIR_COLS
		sprite.vframes = DIR_ROWS
		sprite.frame = ROW_FRONT * DIR_COLS
		var frame_h: int = int(sprite.texture.get_height() / float(DIR_ROWS))
		if frame_h > 0:
			sprite.pixel_size = SPRITE_TARGET_HEIGHT / float(frame_h)
		sprite.visible = true
		_sprite = sprite
		if _body != null:
			_body.visible = false
	elif species_resource != null and _body != null:
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = species_resource.body_color
		_body.material_override = mat

	_home_pos = global_position
	_wander_target = _home_pos
	_wander_wait = randf_range(1.0, 3.0)

	# Listen for battle end to re-enable
	BattleManager.battle_ended.connect(_on_battle_ended)


# Light wandering: idle for a beat, pick a point near home, drift there.
# Paused during battles so the hidden NPC doesn't drift under the arena.
func _process(delta: float) -> void:
	var move_dir: Vector3 = Vector3.ZERO

	# Notice the player (turn-and-watch) before deciding whether to wander.
	if not _battle_started and not _capturing \
			and BattleManager.get_state() == BattleManager.State.INACTIVE:
		_update_alert()

	var can_wander: bool = wander_radius > 0.0 and not _battle_started \
			and not _capturing and not _alerted \
			and BattleManager.get_state() == BattleManager.State.INACTIVE
	if can_wander:
		if _wander_wait > 0.0:
			_wander_wait -= delta
			if _wander_wait <= 0.0:
				var angle: float = randf() * TAU
				var dist: float  = randf() * wander_radius
				_wander_target = _home_pos + Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
		else:
			var to_target: Vector3 = _wander_target - global_position
			to_target.y = 0.0
			if to_target.length() < 0.1:
				_wander_wait = randf_range(2.0, 4.0)
			else:
				move_dir = to_target.normalized()
				global_position += move_dir * wander_speed * delta

	# An alerted creature stands its ground and stares the player down.
	if _alerted:
		var p: Node3D = _player_node()
		if p != null:
			var look: Vector3 = p.global_position - global_position
			look.y = 0.0
			if look.length() > 0.01:
				_set_facing_row_from_dir(look)
		move_dir = Vector3.ZERO

	_update_facing(move_dir, delta)


# Picks the directional sheet row from the movement vector (camera-relative) and
# advances the 2-frame walk cycle while moving; holds frame 0 when idle.
func _update_facing(move_dir: Vector3, delta: float) -> void:
	var moving: bool = move_dir.length() > 0.01
	if moving:
		_set_facing_row_from_dir(move_dir)
	# Advance the 2-frame cycle (walk cadence while moving, slow breathing idle).
	_anim_timer += delta * (WALK_FPS if moving else IDLE_FPS)
	if _sprite != null:
		_sprite.frame = _facing_row * DIR_COLS + (int(_anim_timer) % DIR_COLS)


# Sets _facing_row (camera-relative) from a horizontal direction vector.
func _set_facing_row_from_dir(dir: Vector3) -> void:
	if absf(dir.x) >= absf(dir.z):
		_facing_row = ROW_RIGHT if dir.x > 0.0 else ROW_LEFT
	else:
		_facing_row = ROW_FRONT if dir.z > 0.0 else ROW_BACK


# World-space horizontal direction this creature is currently facing, derived
# from the active sprite row (camera-relative: +X right, +Z toward camera).
func _facing_vector() -> Vector3:
	match _facing_row:
		ROW_BACK:  return Vector3(0.0, 0.0, -1.0)
		ROW_LEFT:  return Vector3(-1.0, 0.0, 0.0)
		ROW_RIGHT: return Vector3(1.0, 0.0, 0.0)
		_:         return Vector3(0.0, 0.0, 1.0)  # ROW_FRONT


func _player_node() -> Node3D:
	var ps: Array = get_tree().get_nodes_in_group("player")
	return ps[0] as Node3D if not ps.is_empty() else null


# Becomes alerted when the player wanders into view (within ALERT_RADIUS and
# inside the creature's frontal cone). Once alerted it stays alerted until a
# battle resolves and the NPC is restored.
func _update_alert() -> void:
	if _alerted:
		return
	var p: Node3D = _player_node()
	if p == null:
		return
	var to_p: Vector3 = p.global_position - global_position
	to_p.y = 0.0
	var dist: float = to_p.length()
	if dist > ALERT_RADIUS or dist < 0.01:
		return
	if _facing_vector().dot(to_p / dist) >= ALERT_FOV_DOT:
		_become_alerted()


func _become_alerted() -> void:
	if _alerted:
		return
	_alerted = true
	if _sprite != null:
		_sprite.modulate = ALERT_TINT


# How this creature is oriented relative to the player right now, for capture
# purposes: "behind" (player at its back -> bonus), "side", or "front" (facing
# the player -> will knock the ball away). Alerted creatures always read "front".
func get_capture_relation() -> String:
	if _alerted:
		return "front"
	var p: Node3D = _player_node()
	if p == null:
		return "front"
	var to_p: Vector3 = p.global_position - global_position
	to_p.y = 0.0
	if to_p.length() < 0.01:
		return "front"
	var d: float = _facing_vector().dot(to_p.normalized())
	if d >= FRONT_DOT:
		return "front"
	if d <= -BACK_DOT:
		return "behind"
	return "side"


func is_alerted() -> bool:
	return _alerted


func _on_body_entered(body: Node3D) -> void:
	if _battle_started:
		return
	if BattleManager.get_state() != BattleManager.State.INACTIVE:
		return
	# No battles before the starter is chosen at Birch's bag.
	if not GameState.has_starter():
		return
	if not body.is_in_group("player"):
		return
	if species_resource == null:
		push_error("WildEncounter: no species_resource assigned!")
		return

	_battle_started = true
	set_visible(false)

	# Pass the scene root (TestMap) as the world node so BattleManager can
	# parent battle nodes to the correct scene.
	var world: Node3D = get_tree().current_scene as Node3D
	var wild_level: int = randi_range(
		clampi(min_level, 1, 100),
		clampi(max_level, 1, 100)
	)
	BattleManager.start_wild_battle(world, global_position, species_resource, self, wild_level)


# ---------------------------------------------------------------------------
# Overworld capture
#
# The player can throw a Poke Ball at this NPC in the overworld (BallThrower).
# When the ball lands, BallThrower calls attempt_overworld_capture():
#   1. the creature flashes red and shrinks into the ball,
#   2. the ball shakes up to three times,
#   3. on success a "caught!" toast shows and the NPC is freed,
#      on failure the creature pops back out and a wild battle begins.
# ---------------------------------------------------------------------------

# Can a thrown ball start a capture on this NPC right now?
func is_capturable() -> bool:
	return not _battle_started and not _capturing \
		and species_resource != null \
		and GameState.has_starter() \
		and BattleManager.get_state() == BattleManager.State.INACTIVE


# Resting point for the landed ball (just above the ground at this creature).
func get_capture_point() -> Vector3:
	return Vector3(global_position.x, 0.22, global_position.z)


func attempt_overworld_capture(ball: PokeBall) -> void:
	if not is_capturable():
		if ball != null and is_instance_valid(ball):
			ball.fade_out()
		return

	# Facing the player (or already alerted) -> the creature slaps the ball away
	# and a battle begins. Otherwise it's a clean catch attempt, with a bonus if
	# the ball came in from behind.
	var relation: String = get_capture_relation()
	if relation == "front":
		_knock_off_ball(ball)
		return
	_is_back_catch = relation == "behind"

	_capturing = true
	_captured_level = _roll_level()

	# Sequence: ball opens -> creature flashes red & shrinks in -> ball closes
	# -> ball shakes -> resolve. With no ball (test path) just absorb + resolve.
	if ball != null and is_instance_valid(ball):
		ball.play_open(func() -> void:
			_play_absorb(func() -> void:
				if is_instance_valid(ball):
					ball.play_close(func() -> void: _resolve_capture(ball))
				else:
					_resolve_capture(null)
			)
		)
	else:
		_play_absorb(func() -> void: _resolve_capture(null))


func _roll_level() -> int:
	return randi_range(clampi(min_level, 1, 100), clampi(max_level, 1, 100))


# ---------------------------------------------------------------------------
# Overworld move hit
#
# The player can strike this NPC with one of the lead Pokemon's moves out in the
# field (OverworldMove). On contact we roll this creature's level, compute the
# move's damage against it, then start a wild battle with the enemy already hurt.
# ---------------------------------------------------------------------------

# Can an overworld move start a (pre-damaged) battle on this NPC right now?
func can_be_move_hit() -> bool:
	return not _battle_started and not _capturing \
		and species_resource != null \
		and GameState.has_starter() \
		and BattleManager.get_state() == BattleManager.State.INACTIVE


func hit_by_overworld_move(packet: DamagePacket) -> void:
	if not can_be_move_hit():
		return

	var level: int = _roll_level()
	var temp: CreatureInstance = CreatureInstance.make(species_resource, level)
	var full_hp: int = temp.calc_max_hp()
	var dmg: float = 0.0
	if packet != null and packet.move != null:
		var result: Dictionary = DamageCalc.compute(
			packet, temp.calc_defense(), temp.calc_sp_defense(),
			species_resource.type_1, species_resource.type_2)
		dmg = result["damage"]

	var nm: String = species_resource.species_name
	var move_name: String = "The move"
	if packet != null and packet.move != null:
		move_name = packet.move.move_name

	# A hit that would KO actually faints the wild creature outright -- no battle,
	# just an EXP log in the corner.
	if dmg >= float(full_hp):
		_capturing = true   # lock out any further hit/trigger during teardown
		var lines: Array[String] = ["Wild %s fainted!" % nm]
		lines.append_array(BattleManager.award_overworld_ko(species_resource, level))
		_show_battle_log(lines)
		queue_free()
		return

	# Otherwise it survives -- start a battle with the creature already hurt.
	_become_alerted()
	_toast(move_name + " hit " + nm + "!")
	_battle_started = true
	set_visible(false)
	var world: Node3D = get_tree().current_scene as Node3D
	BattleManager.start_wild_battle(world, global_position, species_resource, self, level, dmg)


func _show_battle_log(lines: Array[String]) -> void:
	var nodes: Array = get_tree().get_nodes_in_group("overworld_battle_log")
	if not nodes.is_empty() and nodes[0].has_method("show_log"):
		nodes[0].call("show_log", lines)


# The creature was facing the player: it knocks the ball away and a wild battle
# begins. No capture roll happens.
func _knock_off_ball(ball: PokeBall) -> void:
	_become_alerted()
	_capturing = true   # lock out further throws until the battle starts
	_captured_level = _roll_level()
	var nm: String = species_resource.species_name if species_resource != null else "The Pokemon"
	_toast(nm + " knocked the ball away!")
	if ball != null and is_instance_valid(ball):
		# Hop the ball back toward the player who threw it.
		var away: Vector3 = Vector3.FORWARD
		var p: Node3D = _player_node()
		if p != null:
			away = p.global_position - global_position
			away.y = 0.0
			if away.length() < 0.01:
				away = Vector3.FORWARD
		ball.knock_away(away)
	# Brief beat so the knock-away reads, then drop into a battle.
	var t: SceneTreeTimer = get_tree().create_timer(0.6)
	t.timeout.connect(_start_capture_battle)


# Rolls success, plays the shakes, then routes to the caught / broke-free
# outcome. Successful catches always wobble the full three times for the classic
# three-click payoff; failures break free after a random 1-3 shakes.
func _resolve_capture(ball: PokeBall) -> void:
	var chance: float = BattleManager.overworld_catch_chance(_captured_level)
	if _is_back_catch:
		chance = clampf(chance + BACK_CATCH_BONUS, 0.0, 0.99)
	var success: bool = randf() < chance
	var shakes: int = 3 if success else randi_range(1, 3)
	if ball != null and is_instance_valid(ball):
		ball.play_capture_shakes(shakes, func() -> void:
			if success:
				_on_capture_success(ball)
			else:
				_on_capture_failure(ball)
		)
	else:
		if success:
			_on_capture_success(null)
		else:
			_on_capture_failure(null)


# Red-flash the sprite, then shrink it down into the ball.
func _play_absorb(on_done: Callable) -> void:
	var vis: Node3D = _sprite if _sprite != null else _body
	if vis == null:
		on_done.call()
		return
	if _sprite != null:
		_sprite.modulate = CAPTURE_FLASH_COLOR

	var tw: Tween = create_tween()
	tw.tween_interval(0.18)
	tw.tween_property(vis, "scale", Vector3.ONE * 0.02, 0.28) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		vis.visible = false
		if on_done.is_valid():
			on_done.call()
	)


# Pops the creature back out of the ball (used when a catch fails).
func _restore_visual() -> void:
	var vis: Node3D = _sprite if _sprite != null else _body
	if vis != null:
		vis.scale = Vector3.ONE
		vis.visible = true
	if _sprite != null:
		_sprite.modulate = Color.WHITE


func _on_capture_success(ball: PokeBall) -> void:
	if ball != null and is_instance_valid(ball):
		ball.fade_out()
	BattleManager.add_overworld_capture(species_resource, _captured_level)
	var nm: String = species_resource.species_name if species_resource != null else "The Pokemon"
	_toast(nm + " was caught!")
	queue_free()


func _on_capture_failure(ball: PokeBall) -> void:
	if ball != null and is_instance_valid(ball):
		ball.fade_out()
	_restore_visual()
	var nm: String = species_resource.species_name if species_resource != null else "The Pokemon"
	_toast(nm + " broke free!")
	# Brief beat so the break-free reads, then drop into a battle with it.
	var t: SceneTreeTimer = get_tree().create_timer(0.9)
	t.timeout.connect(func() -> void:
		_capturing = false
		_start_capture_battle()
	)


func _start_capture_battle() -> void:
	if _battle_started:
		return
	if BattleManager.get_state() != BattleManager.State.INACTIVE:
		return
	if not GameState.has_starter():
		return
	_battle_started = true
	set_visible(false)
	var world: Node3D = get_tree().current_scene as Node3D
	BattleManager.start_wild_battle(
		world, global_position, species_resource, self, _captured_level
	)


func _toast(text: String) -> void:
	var nodes: Array = get_tree().get_nodes_in_group("overworld_toast")
	if not nodes.is_empty() and nodes[0].has_method("show_toast"):
		nodes[0].call("show_toast", text)


func _on_battle_ended(result: String) -> void:
	if not _battle_started:
		# A bystander wild creature that BattleManager hid for the battle
		# backdrop. It took no part in the fight, so just make it visible again.
		set_visible(true)
		return
	if result == "caught" or result == "victory":
		queue_free()
	else:
		# Player was defeated or fled -- restore NPC and let it calm down.
		_battle_started = false
		_capturing = false
		_alerted = false
		_is_back_catch = false
		if _sprite != null:
			_sprite.modulate = Color.WHITE
		set_visible(true)
