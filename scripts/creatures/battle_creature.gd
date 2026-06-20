class_name BattleCreature
extends CharacterBody3D

# ---------------------------------------------------------------------------
# BattleCreature -- shared combat unit for both player and enemy.
#
# Turn-based model:
#   Creatures stand still at their spawn positions.
#   Movement code removed. No click-to-move, no AI kiting.
#   BattleManager drives all action sequencing.
#
# Damage routing:
#   Player hitboxes deliver a DamagePacket via health.take_attack(), which
#   forwards to receive_attack() here -- modern formula resolved against this
#   creature's defenses and types. Enemy hitboxes are visual-only; the enemy
#   damage path runs through BattleManager after dodge/parry resolution.
#   receive_hit() remains as the flat legacy path (counters, dummy moves).
#
# Parry visual (called by BattleManager on a successful parry):
#   trigger_parry_flash()
#
# Animation system (procedural via Tweens -- all kept from polish pass):
#   play_summon_anim()            -- scale-up with TRANS_BACK overshoot + ring
#   play_recall_anim(callback)    -- shrink + fade 0.2s, then callback
#   play_faint_anim(callback)     -- tip + fade 0.6s, then callback
#   _play_windup(slot)            -- colour pulse during telegraph
#   _stop_windup()                -- restore material after cast
#   _trigger_hit_feedback(src, heavy) -- flash + squash + knockback
#
# PARRY_STAGGER_DUR: used by BattleManager to stun-lock the enemy briefly
#   after a successful player parry before dealing counter damage.
# ---------------------------------------------------------------------------

const PARRY_STAGGER_DUR: float  = 0.60
const HEAVY_HIT_THRESHOLD: float = 20.0

# Melee/dash lunge: for MELEE_BOX and DASH_SELF moves the creature dashes to the
# opponent, strikes adjacent to it, then recoils home. Without this the hitbox
# spawns next to the caster and never reaches the opponent ~5 units away.
const LUNGE_STANDOFF: float = 1.0    # Distance from the opponent's center the lunge stops at
const LUNGE_IN_TIME:  float = 0.13   # Time to close the gap
const LUNGE_HOLD_TIME: float = 0.10  # Beat held at the apex so the hit reads
const LUNGE_OUT_TIME: float = 0.18   # Time to recoil home
const LUNGE_FALLBACK_DISTANCE: float = 3.0  # Used when no opponent reference is found

# Directional sprite sheet (<Name>_dir.png): hframes=2 anim frames, vframes=4
# directions (front, back, left, right). The sprite billboards to the camera, so
# facing is chosen by which ROW we show: the enemy faces the camera (FRONT) and
# the player's own creature shows its BACK (classic over-the-shoulder view).
const DIR_COLS: int   = 2   # anim frames per direction
const DIR_ROWS: int   = 4   # front, back, left, right
const ROW_FRONT: int  = 0
const ROW_BACK: int   = 1
const IDLE_FPS: float = 4.0
# Normalize each sheet to this on-screen height (m) so every creature reads at a
# consistent scale (sheets vary in native frame size). Matches the overworld
# follower/wild sprite height so battle creatures don't suddenly enlarge.
const SPRITE_TARGET_HEIGHT: float = 0.9

# Emitted when the hitbox/projectile spawned by this creature's last attack
# exits the scene tree (hit, expired, or queue_freed after AoE delay).
# BattleManager listens to this (one-shot) to know when to advance turns.
signal attack_resolved

var _species: SpeciesData = null
var _is_player_side: bool = true
# Level-derived integer stats from CreatureInstance.
# Used by the modern damage formula.  Default to reasonable Lv5 values.
var _level: int            = 5
var _attack_stat: int      = 10
var _defense_stat: int     = 9
var _sp_attack_stat: int   = 10
var _sp_defense_stat: int  = 9
var _type_1: TypeChart.Type = TypeChart.Type.NORMAL
var _type_2: TypeChart.Type = TypeChart.Type.NONE

# Unlocked move slots -- set from the CreatureInstance learnset.
# Only unlocked slots show as selectable in the Battle submenu and are used by AI.
var _unlocked_slots: Array[bool] = [true, true, true, true]

# Tracks the most recently spawned hitbox/projectile so BattleManager can
# query whether one is still in flight.  Cleared when the node exits the tree.
var _pending_hitbox: Node3D = null

# Invulnerability visual pulse
var _is_invulnerable: bool = false
var _pulse_timer: float = 0.0

# True while a melee/dash lunge tween owns this creature's position, so
# _physics_process skips move_and_slide and doesn't fight the tween.
var _is_lunging: bool = false

# Idle-bob frame cycle accumulator (sprite mode only).
var _idle_timer: float = 0.0
# Which direction row of the sheet this creature shows (front for enemy, back
# for the player's own creature). Set in _setup_visual.
var _sprite_row: int = ROW_FRONT

# Attack layer/mask
var _attack_layer: int = 16
var _attack_mask: int  = 8

# Component references
@onready var _health:      HealthComponent = $HealthComponent
@onready var _move_set:    MoveSet         = $MoveSet
@onready var _mesh:        MeshInstance3D  = $Body
@onready var _move_origin: Marker3D        = $MoveOrigin
# Optional billboarded HD sprite. When the species provides sprite_texture,
# the sprite replaces the capsule and all visual feedback (flashes, pulses)
# runs through modulate instead of material overrides.
@onready var _sprite: Sprite3D = get_node_or_null("SpriteVisual")

var _use_sprite: bool = false

# Materials (built after species color is known)
var _base_mat:  StandardMaterial3D = null
var _parry_mat: StandardMaterial3D = null

# Attack scenes
var _projectile_scene: PackedScene = null
var _aoe_scene: PackedScene        = null
var _melee_scene: PackedScene      = null

# Live tweens
var _windup_tween: Tween = null
var _hit_tween: Tween    = null
var _lunge_tween: Tween  = null


func _ready() -> void:
	_projectile_scene = load("res://scenes/battle/projectile.tscn")   as PackedScene
	_aoe_scene        = load("res://scenes/battle/aoe_hitbox.tscn")   as PackedScene
	_melee_scene      = load("res://scenes/battle/melee_hitbox.tscn") as PackedScene

	if _move_set != null:
		_move_set.move_fired.connect(_on_move_fired)
		_move_set.cast_started.connect(_play_windup)


# ---------------------------------------------------------------------------
# Initialization -- primary path (CreatureInstance)
# ---------------------------------------------------------------------------

# Primary initializer: called by BattleManager for all normal battles.
# Reads level-scaled stats directly from the CreatureInstance.
func initialize_creature(inst: CreatureInstance, is_player_side: bool) -> void:
	if inst == null or inst.species == null:
		push_error("BattleCreature.initialize_creature: inst or species is null")
		return

	_species         = inst.species
	_is_player_side  = is_player_side
	_level           = inst.level
	_attack_stat     = inst.calc_attack()
	_defense_stat    = inst.calc_defense()
	_sp_attack_stat  = inst.calc_sp_attack()
	_sp_defense_stat = inst.calc_sp_defense()
	_type_1          = inst.species.type_1
	_type_2          = inst.species.type_2

	# Build unlocked slots from the instance learnset at the current level.
	_unlocked_slots = []
	for i: int in range(4):
		_unlocked_slots.append(inst.is_slot_unlocked(i))

	_apply_collision_layers(is_player_side)

	if _health != null:
		_health.initialize(float(inst.calc_max_hp()))
		_health.current_hp = inst.current_hp
		_health.health_changed.emit(_health.current_hp, _health.max_hp)
		_health.set_invulnerable(true)
		_is_invulnerable = true
		var invul_time: float = inst.species.summon_invul_time
		get_tree().create_timer(invul_time).timeout.connect(
			func() -> void:
				if is_instance_valid(self):
					if _health != null:
						_health.set_invulnerable(false)
					_is_invulnerable = false
		)

	# Build MoveSet with only unlocked slots populated; locked slots are null.
	if _move_set != null:
		var moves: Array[MoveData] = []
		for i: int in range(4):
			if _unlocked_slots[i]:
				moves.append(inst.species.get_move(i))
			else:
				moves.append(null)
		_move_set.setup(moves, inst.species.cooldown_rate)

	_build_materials(inst.species.body_color)
	_setup_visual(inst.species)
	var vis: Node3D = _visual_node()
	if vis != null:
		vis.scale = Vector3.ZERO
	play_summon_anim()


# Selects the sprite or the mesh as this creature's visual. Sprite mode kicks
# in when the species ships a sprite_texture; the dummy and any species
# without art keep the colored capsule.
func _setup_visual(species: SpeciesData) -> void:
	_use_sprite = _sprite != null and species != null and species.sprite_texture != null
	if _use_sprite:
		_sprite.texture = species.sprite_texture
		# Directional sheet: 2 anim frames x 4 directions. Enemy faces the camera
		# (front row); the player's creature shows its back (classic view).
		_sprite.hframes = DIR_COLS
		_sprite.vframes = DIR_ROWS
		_sprite_row = ROW_FRONT if not _is_player_side else ROW_BACK
		_sprite.frame = _sprite_row * DIR_COLS
		# Normalize on-screen height: each frame is texture_height / vframes tall.
		var frame_h: int = int(_sprite.texture.get_height() / float(DIR_ROWS))
		if frame_h > 0:
			_sprite.pixel_size = SPRITE_TARGET_HEIGHT / float(frame_h)
		_sprite.visible = true
		if _mesh != null:
			_mesh.visible = false


# The node that scale/flash feedback animates: sprite when available, mesh otherwise.
func _visual_node() -> Node3D:
	if _use_sprite and _sprite != null:
		return _sprite
	return _mesh


# Re-applies level-scaled stats to a live BattleCreature after a level-up.
# Called by BattleManager._refresh_player_creature_stats().
# Does NOT reinitialize HP (BattleManager handles that separately).
func apply_instance_stats(inst: CreatureInstance) -> void:
	if inst == null:
		return
	_level           = inst.level
	_attack_stat     = inst.calc_attack()
	_defense_stat    = inst.calc_defense()
	_sp_attack_stat  = inst.calc_sp_attack()
	_sp_defense_stat = inst.calc_sp_defense()
	if inst.species != null:
		_type_1 = inst.species.type_1
		_type_2 = inst.species.type_2


# Enables a previously locked move slot (called when a move is learned mid-battle).
func unlock_move_slot(slot: int) -> void:
	if slot < 0 or slot >= _unlocked_slots.size():
		return
	_unlocked_slots[slot] = true
	# Replace the null placeholder in the MoveSet with the actual move data.
	if _move_set != null and _species != null:
		var move: MoveData = _species.get_move(slot)
		if move != null and slot < _move_set.moves.size():
			_move_set.moves[slot] = move


# Returns a copy of the unlocked-slots array so the AI can filter by it.
func get_unlocked_slots() -> Array[bool]:
	return _unlocked_slots.duplicate()


# ---------------------------------------------------------------------------
# Initialization -- legacy path (SpeciesData only, no level scaling)
# Used as a fallback when no CreatureInstance is available (e.g. training dummy
# fallback branch in BattleManager when _enemy_instance is null).
# ---------------------------------------------------------------------------

func initialize_species(species: SpeciesData, is_player_side: bool) -> void:
	_species        = species
	_is_player_side = is_player_side
	# Legacy stats from flat SpeciesData fields (no level scaling).
	_attack_stat     = int(species.attack_stat)
	_defense_stat    = int(species.defense_stat)
	_sp_attack_stat  = int(species.attack_stat)
	_sp_defense_stat = int(species.defense_stat)
	_type_1          = species.type_1
	_type_2          = species.type_2
	# All slots unlocked in the legacy path.
	_unlocked_slots = [true, true, true, true]

	_apply_collision_layers(is_player_side)

	if _health != null:
		_health.initialize(species.max_hp)
		_health.set_invulnerable(true)
		_is_invulnerable = true
		get_tree().create_timer(species.summon_invul_time).timeout.connect(
			func() -> void:
				if is_instance_valid(self):
					if _health != null:
						_health.set_invulnerable(false)
					_is_invulnerable = false
		)

	if _move_set != null:
		var moves: Array[MoveData] = []
		for i: int in range(4):
			moves.append(species.get_move(i))
		_move_set.setup(moves, species.cooldown_rate)

	_build_materials(species.body_color)
	_setup_visual(species)
	var vis: Node3D = _visual_node()
	if vis != null:
		vis.scale = Vector3.ZERO
	play_summon_anim()


# ---------------------------------------------------------------------------
# Private helpers shared by both init paths
# ---------------------------------------------------------------------------

func _apply_collision_layers(is_player: bool) -> void:
	if is_player:
		collision_layer = 4
		collision_mask  = 1
		_attack_layer   = 16
		_attack_mask    = 8
	else:
		collision_layer = 8
		collision_mask  = 1
		_attack_layer   = 32
		_attack_mask    = 4


func _build_materials(body_color: Color) -> void:
	# Base material with TRANSPARENCY_ALPHA so invulnerability pulse works.
	_base_mat = StandardMaterial3D.new()
	_base_mat.albedo_color = body_color
	_base_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# Parry flash: bright cyan glow
	_parry_mat = StandardMaterial3D.new()
	_parry_mat.albedo_color = Color(0.75, 1.0, 1.0, 1.0)
	_parry_mat.emission_enabled = true
	_parry_mat.emission = Color(0.4, 0.9, 1.0)
	_parry_mat.emission_energy_multiplier = 2.5
	_parry_mat.flags_unshaded = true

	if _mesh != null:
		_mesh.material_override = _base_mat


func get_species() -> SpeciesData:
	return _species


# Returns true if a hitbox/projectile spawned by this creature is still alive.
# Used by BattleManager to decide whether to wait for attack_resolved.
func has_pending_hitbox() -> bool:
	return _pending_hitbox != null and is_instance_valid(_pending_hitbox)


# ---------------------------------------------------------------------------
# Per-battle HP refresh (called by BattleManager on switch-in)
# ---------------------------------------------------------------------------

func set_current_hp(hp: float) -> void:
	if _health != null:
		_health.current_hp = maxf(0.0, hp)
		_health.health_changed.emit(_health.current_hp, _health.max_hp)


func get_current_hp() -> float:
	if _health != null:
		return _health.current_hp
	return 0.0


# ---------------------------------------------------------------------------
# Damage routing
# receive_attack resolves a DamagePacket against this creature's defensive
# stats and types (modern formula). It is called only for HIT outcomes --
# BattleManager filters out DODGE and PARRY before damage gets here.
# receive_hit remains as the flat legacy path (parry counters, dummy moves
# without base_power).
# ---------------------------------------------------------------------------

# Builds the offensive context packet for one of this creature's moves.
func build_packet(move: MoveData) -> DamagePacket:
	return DamagePacket.make(
		move, _level, _attack_stat, _sp_attack_stat, _type_1, _type_2
	)


func receive_attack(packet: DamagePacket, source_pos: Vector3) -> void:
	var result: Dictionary = DamageCalc.compute(
		packet, _defense_stat, _sp_defense_stat, _type_1, _type_2
	)
	var final_amount: float = result["damage"]
	var type_mult: float = result["type_mult"]

	if type_mult != 1.0:
		BattleManager.report_effectiveness(type_mult, _species)
	if final_amount <= 0.0:
		return
	if _health != null:
		_health.apply_resolved_damage(final_amount, source_pos)
	# Slowing moves (Mud Shot, Fire Spin) push this creature's next CTB turn
	# back -- the timeline version of a speed drop.
	if packet.move != null and packet.move.slow_duration > 0.0:
		BattleManager.apply_ctb_delay(_is_player_side)
	_trigger_hit_feedback(source_pos, final_amount >= HEAVY_HIT_THRESHOLD)


func receive_hit(raw_amount: float, source_pos: Vector3) -> void:
	# Legacy flat damage: used by parry counter-hits and any move without
	# base_power. No formula -- the caller has already resolved the amount.
	if _health != null:
		_health.apply_resolved_damage(raw_amount, source_pos)
	_trigger_hit_feedback(source_pos, raw_amount >= HEAVY_HIT_THRESHOLD)


# ---------------------------------------------------------------------------
# Parry flash (called by BattleManager on a successful parry input)
# ---------------------------------------------------------------------------

func trigger_parry_flash() -> void:
	if _use_sprite and _sprite != null:
		_sprite.modulate = Color(0.7, 1.8, 2.0, 1.0)   # cyan parry flash
	elif _mesh != null:
		_mesh.material_override = _parry_mat

	var flash: Tween = create_tween()
	flash.tween_callback(func() -> void:
		if not is_instance_valid(self):
			return
		if _use_sprite and _sprite != null:
			_sprite.modulate = Color.WHITE
		elif _mesh != null:
			_mesh.material_override = _base_mat
	).set_delay(0.18)

	# Scale punch on the parrying creature (visual only, not the physics body)
	var vis: Node3D = _visual_node()
	if vis != null:
		var punch: Tween = create_tween().set_parallel(true)
		punch.tween_property(vis, "scale", Vector3.ONE * 1.28, 0.06) \
			.set_trans(Tween.TRANS_BACK)
		punch.tween_property(vis, "scale", Vector3.ONE, 0.12) \
			.from(Vector3.ONE * 1.28).set_trans(Tween.TRANS_BACK).set_delay(0.06)

	_do_hitstop(0.08)


func _do_hitstop(duration: float) -> void:
	Engine.time_scale = 0.15
	# Use process_always=true (third arg) so the timer runs in real time
	# regardless of the current Engine.time_scale during the hitstop freeze.
	var t: SceneTreeTimer = get_tree().create_timer(duration, false, true)
	t.timeout.connect(func() -> void:
		# Restore to the telegraph slow-mo target, not a hardcoded 1.0.
		# If no battle is active (e.g. in the overworld), BattleManager still
		# returns 1.0 from get_telegraph_time_scale() which is correct.
		Engine.time_scale = BattleManager.get_telegraph_time_scale()
	)


# ---------------------------------------------------------------------------
# Hit feedback
# ---------------------------------------------------------------------------

func _trigger_hit_feedback(source_pos: Vector3, is_heavy: bool) -> void:
	if not is_instance_valid(self):
		return

	if _hit_tween != null and _hit_tween.is_running():
		_hit_tween.kill()

	# Red flash: modulate in sprite mode, material override in mesh mode.
	if _use_sprite and _sprite != null:
		_sprite.modulate = Color(2.0, 0.45, 0.45, 1.0)
	elif _mesh != null:
		var flash_mat: StandardMaterial3D = StandardMaterial3D.new()
		flash_mat.albedo_color = Color(1.0, 0.25, 0.25, 1.0)
		flash_mat.emission_enabled = true
		flash_mat.emission = Color(1.0, 0.1, 0.1)
		flash_mat.emission_energy_multiplier = 1.6
		_mesh.material_override = flash_mat

	# Squash + spring-back (visual only, not the physics body)
	var vis: Node3D = _visual_node()
	_hit_tween = create_tween().set_parallel(true)
	if vis != null:
		_hit_tween.tween_property(vis, "scale", Vector3(1.30, 0.68, 1.30), 0.07) \
			.set_trans(Tween.TRANS_BACK)
		_hit_tween.tween_property(vis, "scale", Vector3.ONE, 0.18) \
			.from(Vector3(1.30, 0.68, 1.30)) \
			.set_trans(Tween.TRANS_ELASTIC).set_delay(0.07)
	# Restore look after flash
	_hit_tween.tween_callback(func() -> void:
		if not is_instance_valid(self):
			return
		if _use_sprite and _sprite != null:
			_sprite.modulate = Color.WHITE
		elif _mesh != null:
			_mesh.material_override = _base_mat
	).set_delay(0.11)

	# Knockback impulse (still adds velocity; move_and_slide decays it naturally)
	var kb_dir: Vector3 = global_position - source_pos
	kb_dir.y = 0.0
	if kb_dir.length_squared() > 0.001:
		kb_dir = kb_dir.normalized()
		velocity += kb_dir * (5.0 if is_heavy else 2.5)

	if is_heavy:
		_emit_camera_shake(0.25, 0.18)


func _emit_camera_shake(duration: float, magnitude: float) -> void:
	var rigs: Array = get_tree().get_nodes_in_group("camera_rig")
	for r: Node in rigs:
		if r.has_method("shake"):
			r.call("shake", duration, magnitude)


# ---------------------------------------------------------------------------
# Summon / recall / faint animations
# ---------------------------------------------------------------------------

func play_summon_anim() -> void:
	var vis: Node3D = _visual_node()
	if vis != null:
		vis.scale = Vector3.ZERO
		var tw: Tween = create_tween()
		tw.tween_property(vis, "scale", Vector3.ONE * 1.22, 0.20) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(vis, "scale", Vector3.ONE, 0.13) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	_spawn_summon_ring()


func _spawn_summon_ring() -> void:
	var ring: MeshInstance3D = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.3
	torus.outer_radius = 0.55
	torus.rings = 24
	torus.ring_segments = 12
	ring.mesh = torus
	ring.rotation_degrees = Vector3(90, 0, 0)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1, 1, 1, 0.9)
	mat.emission_enabled = true
	mat.emission = Color(0.9, 0.95, 1.0)
	mat.emission_energy_multiplier = 1.8
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.flags_unshaded = true
	ring.material_override = mat
	ring.position = Vector3(0, 0.02, 0)
	add_child(ring)
	var tw: Tween = ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(3.8, 3.8, 3.8), 0.52)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.52)
	tw.chain().tween_callback(ring.queue_free)


func play_recall_anim(on_done: Callable) -> void:
	# Discard any pending hitbox reference so its tree_exited doesn't fire
	# attack_resolved after the creature is recalled mid-flight.
	_pending_hitbox = null
	if _windup_tween != null:
		_windup_tween.kill()
		_windup_tween = null
	if _lunge_tween != null:
		_lunge_tween.kill()
		_lunge_tween = null
	_is_lunging = false
	var vis: Node3D = _visual_node()
	var tw: Tween = create_tween().set_parallel(true)
	if vis != null:
		tw.tween_property(vis, "scale", Vector3.ZERO, 0.20) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	if _use_sprite and _sprite != null:
		tw.tween_property(_sprite, "modulate:a", 0.0, 0.18)
	elif _mesh != null and _base_mat != null:
		var fade_mat: StandardMaterial3D = _base_mat.duplicate() as StandardMaterial3D
		fade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mesh.material_override = fade_mat
		tw.tween_property(fade_mat, "albedo_color:a", 0.0, 0.18)
	tw.chain().tween_callback(func() -> void:
		if on_done.is_valid():
			on_done.call()
	)


func play_faint_anim(on_done: Callable) -> void:
	set_physics_process(false)
	# Discard any pending hitbox reference so its tree_exited doesn't fire
	# attack_resolved after the creature has fainted.
	_pending_hitbox = null
	if _windup_tween != null:
		_windup_tween.kill()
		_windup_tween = null
	if _hit_tween != null:
		_hit_tween.kill()
		_hit_tween = null
	if _lunge_tween != null:
		_lunge_tween.kill()
		_lunge_tween = null
	_is_lunging = false

	var tw: Tween = create_tween().set_parallel(true)
	tw.tween_property(self, "rotation_degrees:z", 82.0, 0.38) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "position:y", -0.65, 0.58) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	if _use_sprite and _sprite != null:
		# Billboarded sprites ignore parent rotation, so grey out and fade
		# (plus the sink from position:y above) to read the KO.
		_sprite.modulate = Color(0.55, 0.55, 0.55, 1.0)
		tw.tween_property(_sprite, "modulate:a", 0.0, 0.58)
	elif _mesh != null:
		var fade_mat: StandardMaterial3D = StandardMaterial3D.new()
		fade_mat.albedo_color = Color(0.55, 0.55, 0.55, 1.0)
		fade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mesh.material_override = fade_mat
		tw.tween_property(fade_mat, "albedo_color:a", 0.0, 0.58)
	tw.chain().tween_callback(func() -> void:
		if on_done.is_valid():
			on_done.call()
	)


# ---------------------------------------------------------------------------
# Cast telegraph (windup) -- driven by MoveSet.cast_started signal
# ---------------------------------------------------------------------------

func _play_windup(slot: int) -> void:
	if not is_instance_valid(self):
		return
	if _windup_tween != null and _windup_tween.is_running():
		_windup_tween.kill()

	var slot_colors: Array[Color] = [
		Color(1.0, 0.6, 0.1, 1),
		Color(0.3, 0.6, 1.0, 1),
		Color(0.4, 1.0, 0.3, 1),
		Color(1.0, 0.3, 0.8, 1),
	]
	var col: Color = slot_colors[clampi(slot, 0, 3)]

	# Enemy telegraph is much more visually aggressive so it reads clearly
	# even under slow-mo.  Player windup stays subtle.
	var pulse_scale: float = 1.14 if _is_player_side else 1.38

	if _use_sprite and _sprite != null:
		# Modulate above 1.0 over-brightens the sprite toward the slot color.
		var boost: float = 1.4 if _is_player_side else 2.2
		_sprite.modulate = Color(
			1.0 + col.r * boost, 1.0 + col.g * boost, 1.0 + col.b * boost, 1.0)
	elif _mesh != null:
		var wm: StandardMaterial3D = StandardMaterial3D.new()
		wm.albedo_color = col
		wm.emission_enabled = true
		wm.emission = col
		if _is_player_side:
			wm.emission_energy_multiplier = 1.2
		else:
			wm.emission_energy_multiplier = 3.8
			wm.flags_unshaded = true   # Unshaded so emission pops regardless of lighting
		_mesh.material_override = wm

	var cast_time: float = 0.80
	if _move_set != null and slot < _move_set.moves.size() and _move_set.moves[slot] != null:
		cast_time = maxf(_move_set.moves[slot].cast_time, 0.80)

	var vis: Node3D = _visual_node()
	if vis != null:
		_windup_tween = create_tween().set_loops(0)
		_windup_tween.tween_property(vis, "scale", Vector3.ONE * pulse_scale, cast_time * 0.45) \
			.set_trans(Tween.TRANS_SINE)
		_windup_tween.tween_property(vis, "scale", Vector3.ONE, cast_time * 0.45) \
			.set_trans(Tween.TRANS_SINE)


func _stop_windup() -> void:
	if _windup_tween != null:
		_windup_tween.kill()
		_windup_tween = null
	var vis: Node3D = _visual_node()
	if vis != null:
		vis.scale = Vector3.ONE
	if _use_sprite and _sprite != null:
		_sprite.modulate = Color.WHITE
	elif _mesh != null:
		_mesh.material_override = _base_mat


# ---------------------------------------------------------------------------
# Incoming cue -- called by BattleManager when the dodge window opens.
# Spawns a bright warning ring above the creature that expands and fades.
# Purely visual; no game state changes.
# ---------------------------------------------------------------------------
func trigger_incoming_flash() -> void:
	if not is_instance_valid(self):
		return

	# Bright white + red ring expanding above the creature head.
	var ring: MeshInstance3D = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = 0.18
	torus.outer_radius = 0.38
	torus.rings        = 20
	torus.ring_segments = 10
	ring.mesh = torus
	ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	ring.position = Vector3(0.0, 1.5, 0.0)

	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color             = Color(1.0, 0.25, 0.1, 1.0)
	mat.emission_enabled         = true
	mat.emission                 = Color(1.0, 0.2, 0.0)
	mat.emission_energy_multiplier = 5.0
	mat.transparency             = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.flags_unshaded           = true
	ring.material_override       = mat
	add_child(ring)

	# Expand outward and fade.
	var tw: Tween = ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale",            Vector3(4.0, 4.0, 4.0), 0.38)
	tw.tween_property(mat,  "albedo_color:a",   0.0,                    0.38)
	tw.chain().tween_callback(ring.queue_free)


# ---------------------------------------------------------------------------
# Physics update -- creatures stand still; only pulse and velocity decay run.
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	# Idle-bob frame cycle within this creature's direction row.
	if _use_sprite and _sprite != null:
		_idle_timer += delta * IDLE_FPS
		_sprite.frame = _sprite_row * DIR_COLS + (int(_idle_timer) % DIR_COLS)

	# Invulnerability pulse
	if _use_sprite and _sprite != null:
		if _is_invulnerable:
			_pulse_timer += delta * 9.0
			_sprite.modulate.a = 0.42 + 0.42 * sin(_pulse_timer)
		elif _sprite.modulate.a < 0.98:
			_sprite.modulate.a = 1.0
	else:
		var pulse_mat: StandardMaterial3D = null
		if _mesh != null:
			pulse_mat = _mesh.material_override as StandardMaterial3D
		if pulse_mat != null:
			if _is_invulnerable:
				_pulse_timer += delta * 9.0
				pulse_mat.albedo_color.a = 0.42 + 0.42 * sin(_pulse_timer)
			elif pulse_mat.albedo_color.a < 0.98:
				pulse_mat.albedo_color.a = 1.0

	# During a scripted lunge the tween drives global_position directly; skip
	# move_and_slide so the two motion systems don't fight each other.
	if _is_lunging:
		return

	# Decay knockback velocity naturally (no intentional movement otherwise)
	velocity = velocity.move_toward(Vector3.ZERO, delta * 18.0)
	move_and_slide()


# ---------------------------------------------------------------------------
# Move firing (spawns hitbox/projectile after MoveSet emits move_fired)
# ---------------------------------------------------------------------------

func _on_move_fired(move_data: MoveData, direction: Vector3, origin: Vector3) -> void:
	if move_data == null:
		attack_resolved.emit()
		return
	_stop_windup()

	# Clear any previous pending hitbox before registering the new one.
	_pending_hitbox = null
	var spawned: Node3D = null

	match move_data.target_shape:
		MoveData.TargetShape.PROJECTILE:
			spawned = _spawn_projectile(move_data, direction, origin)
		MoveData.TargetShape.AOE_CIRCLE:
			var aoe_pos: Vector3 = origin + direction * minf(move_data.range_units, 5.0)
			spawned = _spawn_aoe(move_data, aoe_pos)
		MoveData.TargetShape.MELEE_BOX:
			# Lunge to the opponent and strike adjacent; the lunge spawns the
			# hitbox at its apex and drives attack_resolved itself.
			_perform_melee_lunge(move_data, direction)
			return
		MoveData.TargetShape.DASH_SELF:
			# DASH_SELF is a contact dash (Quick Attack, Take Down): lunge in,
			# strike, recoil. Moves with no damage fall through to resolve immediately.
			if move_data.base_power > 0 or move_data.damage > 0.0:
				_perform_melee_lunge(move_data, direction)
				return

	if spawned != null and is_instance_valid(spawned):
		_pending_hitbox = spawned
		# When the hitbox exits the tree (hit or expired), signal that this
		# creature's attack has fully resolved so BattleManager can advance turns.
		spawned.tree_exited.connect(_on_hitbox_exited, CONNECT_ONE_SHOT)
	else:
		# No hitbox was spawned (e.g. DASH_SELF with zero damage, or unknown shape).
		# Resolve immediately so BattleManager is never left waiting.
		attack_resolved.emit()


func _on_hitbox_exited() -> void:
	_pending_hitbox = null
	attack_resolved.emit()


func _get_world_parent() -> Node3D:
	var world: Node3D = BattleManager.get_world_node()
	if world != null:
		return world
	return get_tree().current_scene as Node3D


func _spawn_projectile(move_data: MoveData, direction: Vector3, origin: Vector3) -> Node3D:
	if _projectile_scene == null:
		return null
	var proj: Projectile = _projectile_scene.instantiate() as Projectile
	_get_world_parent().add_child(proj)
	proj.global_position = origin
	proj.setup(
		_make_hitbox_packet(move_data),
		move_data.projectile_speed, move_data.range_units,
		direction, move_data.stun_duration,
		move_data.slow_duration, move_data.slow_factor,
		_attack_layer, _attack_mask
	)
	return proj


func _spawn_aoe(move_data: MoveData, world_pos: Vector3) -> Node3D:
	if _aoe_scene == null:
		return null
	var aoe: AoeHitbox = _aoe_scene.instantiate() as AoeHitbox
	_get_world_parent().add_child(aoe)
	aoe.global_position = Vector3(world_pos.x, 0.05, world_pos.z)
	aoe.setup(
		_make_hitbox_packet(move_data),
		move_data.aoe_radius, move_data.aoe_delay,
		move_data.stun_duration,
		move_data.slow_duration, move_data.slow_factor,
		_attack_layer, _attack_mask
	)
	return aoe


func _spawn_melee(move_data: MoveData, origin: Vector3, direction: Vector3) -> Node3D:
	if _melee_scene == null:
		return null
	var mel: MeleeHitbox = _melee_scene.instantiate() as MeleeHitbox
	_get_world_parent().add_child(mel)
	var spawn_pos: Vector3 = origin + direction * 0.7
	mel.global_position = spawn_pos
	if direction.length_squared() > 0.001:
		var look_target: Vector3 = spawn_pos + direction
		if not spawn_pos.is_equal_approx(look_target):
			mel.look_at(look_target, Vector3.UP)
	mel.setup(
		_make_hitbox_packet(move_data), 0.12,
		move_data.stun_duration, _attack_layer, _attack_mask
	)
	return mel


# ---------------------------------------------------------------------------
# Melee / dash lunge
#
# Dashes this creature to a standoff distance from the opponent, spawns the
# melee hitbox at the apex (so it actually overlaps the opponent), then recoils
# home. The hitbox's tree_exited still drives attack_resolved, so BattleManager's
# turn sequencing is unchanged. Enemy-side hitboxes remain visual-only
# (deals_damage = false); enemy damage is resolved by BattleManager after
# dodge/parry, so the enemy lunge is purely presentational.
# ---------------------------------------------------------------------------
func _perform_melee_lunge(move_data: MoveData, direction: Vector3) -> void:
	var home: Vector3 = global_position

	# Flatten the firing direction onto the ground plane.
	var flat_dir: Vector3 = Vector3(direction.x, 0.0, direction.z)

	# Prefer aiming at the live opponent so the strike lands even if the cached
	# direction is stale; fall back to a fixed forward lunge if none is found.
	var dest: Vector3 = home
	var opponent: Node3D = BattleManager.get_opponent_of(self)
	if opponent != null and is_instance_valid(opponent):
		var to_opp: Vector3 = opponent.global_position - home
		to_opp.y = 0.0
		if to_opp.length_squared() > 0.0001:
			flat_dir = to_opp.normalized()
		dest = opponent.global_position - flat_dir * LUNGE_STANDOFF
	else:
		if flat_dir.length_squared() < 0.0001:
			flat_dir = Vector3.FORWARD
		else:
			flat_dir = flat_dir.normalized()
		dest = home + flat_dir * LUNGE_FALLBACK_DISTANCE
	dest.y = home.y

	# Suspend physics-driven motion for the duration of the scripted lunge.
	velocity = Vector3.ZERO
	_is_lunging = true

	if _lunge_tween != null and _lunge_tween.is_running():
		_lunge_tween.kill()
	var tw: Tween = create_tween()
	_lunge_tween = tw
	tw.tween_property(self, "global_position", dest, LUNGE_IN_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	# At the apex, spawn the strike adjacent to the opponent.
	tw.tween_callback(func() -> void:
		_spawn_melee_at_apex(move_data, flat_dir)
	)
	tw.tween_interval(LUNGE_HOLD_TIME)
	tw.tween_property(self, "global_position", home, LUNGE_OUT_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		if is_instance_valid(self):
			_is_lunging = false
			global_position = home
	)


# Spawns the melee hitbox at the lunge apex (this creature's current position)
# and wires it into the attack_resolved flow, mirroring _on_move_fired.
func _spawn_melee_at_apex(move_data: MoveData, flat_dir: Vector3) -> void:
	if not is_instance_valid(self):
		return
	var hit_origin: Vector3 = global_position + Vector3(0.0, 0.5, 0.0)
	var spawned: Node3D = _spawn_melee(move_data, hit_origin, flat_dir)
	if spawned != null and is_instance_valid(spawned):
		_pending_hitbox = spawned
		spawned.tree_exited.connect(_on_hitbox_exited, CONNECT_ONE_SHOT)
	else:
		# No hitbox spawned -- resolve immediately so the turn never stalls.
		attack_resolved.emit()


# Packet for a spawned hitbox. Enemy-side hitboxes are visual-only
# (deals_damage = false): BattleManager resolves enemy damage itself after
# the dodge/parry windows, so a live enemy hitbox must never double-hit.
func _make_hitbox_packet(move_data: MoveData) -> DamagePacket:
	var packet: DamagePacket = build_packet(move_data)
	packet.deals_damage = _is_player_side
	return packet
