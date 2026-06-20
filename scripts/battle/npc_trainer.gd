class_name NpcTrainer
extends Node3D

# ---------------------------------------------------------------------------
# NpcTrainer -- overworld rival/trainer NPC. Stationary.
#
# Battle starts ONLY when the player presses battle_interact (E) while standing
# adjacent. There is no sight-cone auto-battle. The trainer (and their lead
# Pokémon standing beside them) have collision, so the player cannot walk
# through them.
#
# Visuals:
#   TrainerSprite   -- the rival character (Rival_grid.png), front-facing idle.
#   CompanionSprite -- the rival's lead battle creature, using its directional
#                      sheet, front-facing. Resolved from the same species the
#                      battle will use (rival counter-pick when use_rival_species).
#
# After being defeated the trainer dims and can't be re-battled.
# ---------------------------------------------------------------------------

# Rival_grid.png: 3 cols (walk frames) x 4 rows (directions). Row 0 = front.
const TRAINER_SHEET: Texture2D = preload("res://assets/sprites/sheets/Rival_grid.png")
const TRAINER_COLS: int       = 3
const TRAINER_ROWS: int       = 4
const TRAINER_FRONT_ROW: int  = 0
const TRAINER_IDLE_COL: int   = 1     # middle frame = neutral standing pose
const TRAINER_TARGET_HEIGHT: float = 1.4

# Creature directional sheet (<Name>_dir.png): 2 cols x 4 rows, row 0 = front.
const CRE_COLS: int        = 2
const CRE_ROWS: int        = 4
const CRE_FRONT_ROW: int   = 0
const CRE_TARGET_HEIGHT: float = 0.9
const CRE_IDLE_FPS: float  = 4.0   # idle bob: cycle the 2 front frames

const INTERACT_RANGE: float = 1.8

@export var species_resource: SpeciesData = null
## Level of the trainer's creature.
@export var trainer_level: int = 6
## When true, the trainer fights (and shows) the type-advantage counter to the
## player's starter (GameState.get_rival_species()). Used by the Littleroot rival.
@export var use_rival_species: bool = false

@onready var _trainer_sprite: Sprite3D = $TrainerSprite
@onready var _companion_sprite: Sprite3D = $CompanionSprite
@onready var _companion_shape: CollisionShape3D = $CompanionBody/CollisionShape3D

var _defeated: bool = false
var _battle_started: bool = false
var _companion_species: SpeciesData = null
var _last_starter_id: String = "?"   # sentinel so the first resolve always runs
var _cre_anim_timer: float = 0.0     # drives the companion's idle frame cycle


func _ready() -> void:
	_setup_trainer_sprite()
	_refresh_companion()
	BattleManager.battle_ended.connect(_on_battle_ended)


func _process(delta: float) -> void:
	# The rival's counter-pick depends on the chosen starter, which may be picked
	# after this NPC spawns -- re-resolve the companion when the starter changes.
	if use_rival_species and GameState.starter_id != _last_starter_id:
		_refresh_companion()

	# Idle bob: cycle the companion's two front-facing frames.
	if _companion_sprite != null and _companion_sprite.visible:
		_cre_anim_timer += delta * CRE_IDLE_FPS
		_companion_sprite.frame = CRE_FRONT_ROW * CRE_COLS + (int(_cre_anim_timer) % CRE_COLS)


# ---------------------------------------------------------------------------
# Interaction -- E to battle when adjacent
# ---------------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if _defeated or _battle_started:
		return
	if not GameState.has_starter():
		return
	if not event.is_action_pressed("battle_interact"):
		return
	var players: Array = get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	var player: Node3D = players[0] as Node3D
	if global_position.distance_to(player.global_position) > INTERACT_RANGE:
		return
	_start_battle()


func _start_battle() -> void:
	if BattleManager.get_state() != BattleManager.State.INACTIVE:
		return
	var battle_species: SpeciesData = _resolve_battle_species()
	if battle_species == null:
		push_error("NpcTrainer: no species to battle with!")
		return
	var players: Array = get_tree().get_nodes_in_group("player")
	if players.is_empty():
		return
	_battle_started = true
	# Hide the overworld trainer so it doesn't stand in the middle of the arena
	# (the battle spawns midway between the trainer and the player). Re-shown in
	# _on_battle_ended. Wild battles get this for free via wild_npc hiding, but
	# trainer battles pass no NPC to BattleManager, so we handle it here.
	visible = false
	var player_pos: Vector3 = (players[0] as Node3D).global_position
	var encounter_pos: Vector3 = (global_position + player_pos) * 0.5
	var world: Node3D = get_tree().current_scene as Node3D
	BattleManager.start_trainer_battle(world, encounter_pos, battle_species, trainer_level)


func _on_battle_ended(result: String) -> void:
	if not _battle_started:
		return
	_battle_started = false
	# Re-show the overworld trainer, hidden while the battle was running.
	visible = true
	if result == "victory":
		_defeated = true
		# Dim the trainer and recall (hide) their Pokémon to show they're beaten.
		if _trainer_sprite != null:
			_trainer_sprite.modulate = Color(0.5, 0.5, 0.5, 1.0)
		if _companion_sprite != null:
			_companion_sprite.visible = false
		_set_companion_collision(false)


# ---------------------------------------------------------------------------
# Sprite setup
# ---------------------------------------------------------------------------
func _setup_trainer_sprite() -> void:
	if _trainer_sprite == null:
		return
	_trainer_sprite.texture = TRAINER_SHEET
	_trainer_sprite.hframes = TRAINER_COLS
	_trainer_sprite.vframes = TRAINER_ROWS
	_trainer_sprite.frame   = TRAINER_FRONT_ROW * TRAINER_COLS + TRAINER_IDLE_COL
	var frame_h: int = int(TRAINER_SHEET.get_height() / float(TRAINER_ROWS))
	if frame_h > 0:
		_trainer_sprite.pixel_size = TRAINER_TARGET_HEIGHT / float(frame_h)


# Resolves and displays the rival's lead Pokémon standing beside the trainer.
func _refresh_companion() -> void:
	_last_starter_id = GameState.starter_id
	var sp: SpeciesData = _resolve_battle_species()
	# Don't reveal a placeholder before the rival's counter-pick is known.
	if use_rival_species and not GameState.has_starter():
		sp = null
	_companion_species = sp

	var show: bool = sp != null and sp.sprite_texture != null and not _defeated
	if _companion_sprite != null:
		if show:
			_companion_sprite.texture = sp.sprite_texture
			_companion_sprite.hframes = CRE_COLS
			_companion_sprite.vframes = CRE_ROWS
			_companion_sprite.frame   = CRE_FRONT_ROW * CRE_COLS
			var fh: int = int(sp.sprite_texture.get_height() / float(CRE_ROWS))
			if fh > 0:
				_companion_sprite.pixel_size = CRE_TARGET_HEIGHT / float(fh)
		_companion_sprite.visible = show
	_set_companion_collision(show)


func _set_companion_collision(enabled: bool) -> void:
	if _companion_shape != null:
		_companion_shape.disabled = not enabled


func _resolve_battle_species() -> SpeciesData:
	if use_rival_species:
		return GameState.get_rival_species()
	return species_resource
