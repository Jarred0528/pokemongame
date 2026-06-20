class_name SpeciesData
extends Resource

# ---------------------------------------------------------------------------
# SpeciesData -- stat template for a species.
# One .tres per species; instances (live creatures in battle) use
# CreatureInstance which holds level/EXP and derives stats from here.
#
# Base stats follow the authentic Pokémon formula:
#   HP  stat = floor(2 * base_hp     * level / 100) + level + 10
#   Atk stat = floor(2 * base_attack * level / 100) + 5
#   Def stat = floor(2 * base_defense* level / 100) + 5
#   Spe stat = floor(2 * base_speed  * level / 100) + 5
#
# The old flat attack_stat / defense_stat / max_hp / speed_stat fields are
# retained so existing .tres files load without errors, but they are ignored
# when a CreatureInstance is present.  Only the dummy species still relies on
# them as a fallback (it has no level-based scaling by design).
#
# Learnset: Array of {level: int, slot: int} dicts.
#   slot 0-3 maps to move_0 … move_3 on this species.
#   On reaching `level`, slot `slot` becomes unlocked.
#   Slots not in the learnset are locked until the required level is reached.
#   Level-1 entries mean the move is available from the start.
# ---------------------------------------------------------------------------

enum GrowthRate { MEDIUM_FAST, MEDIUM_SLOW, FAST, SLOW, ERRATIC, FLUCTUATING }

@export var species_name: String = "Unknown"
@export var species_id: int = 0

# ---------------------------------------------------------------------------
# Authentic base stats (integers, like the real games)
# Modern 6-stat spread: HP / Atk / Def / SpAtk / SpDef / Speed.
# ---------------------------------------------------------------------------
@export var base_hp:         int = 45
@export var base_attack:     int = 49
@export var base_defense:    int = 49
@export var base_sp_attack:  int = 50
@export var base_sp_defense: int = 50
@export var base_speed:      int = 45

# ---------------------------------------------------------------------------
# Typing (modern 18-type chart; type_2 = NONE for mono-typed species)
# ---------------------------------------------------------------------------
@export var type_1: TypeChart.Type = TypeChart.Type.NORMAL
@export var type_2: TypeChart.Type = TypeChart.Type.NONE

# ---------------------------------------------------------------------------
# Evolution (level-based only; evolve_level 0 = never evolves)
# Chains are linear (base -> stage1 -> stage2) so no resource cycles.
# ---------------------------------------------------------------------------
@export var evolves_into: SpeciesData = null
@export var evolve_level: int = 0

# HD sprite shown on the battle/overworld Sprite3D billboard.
# Null falls back to the colored placeholder mesh.
@export var sprite_texture: Texture2D = null

# ---------------------------------------------------------------------------
# EXP / progression
# ---------------------------------------------------------------------------
@export var exp_yield:   int = 64         # Base EXP given when this species is defeated
@export var growth_rate: GrowthRate = GrowthRate.MEDIUM_FAST

# ---------------------------------------------------------------------------
# Learnset: Array of Dictionaries, each {"level": int, "slot": int}
# slot = which move_X slot (0-3) becomes unlocked at that level.
# Store in ascending level order (not required, but easier to read).
# ---------------------------------------------------------------------------
@export var learnset: Array[Dictionary] = []

# ---------------------------------------------------------------------------
# Legacy flat stats -- used ONLY when no level-based stat is available
# (e.g. training dummy fallback).  Kept so old .tres files don't break.
# ---------------------------------------------------------------------------
@export var max_hp: float = 100.0
@export var speed_stat: float = 5.0
@export var attack_stat: float = 1.0
@export var defense_stat: float = 1.0
@export var cooldown_rate: float = 1.0

# Invulnerability window after summoning (seconds)
@export var summon_invul_time: float = 1.2

# Placeholder mesh color
@export var body_color: Color = Color(1, 0.5, 0, 1)

# Move slots (4 moves, all optional -- null slots are greyed out)
@export var move_0: MoveData = null
@export var move_1: MoveData = null
@export var move_2: MoveData = null
@export var move_3: MoveData = null


func get_move(index: int) -> MoveData:
	match index:
		0: return move_0
		1: return move_1
		2: return move_2
		3: return move_3
	return null


# ---------------------------------------------------------------------------
# Stat computation helpers
# ---------------------------------------------------------------------------

func calc_max_hp(level: int) -> int:
	return int(floorf(2.0 * base_hp * level / 100.0)) + level + 10


func calc_attack(level: int) -> int:
	return int(floorf(2.0 * base_attack * level / 100.0)) + 5


func calc_defense(level: int) -> int:
	return int(floorf(2.0 * base_defense * level / 100.0)) + 5


func calc_sp_attack(level: int) -> int:
	return int(floorf(2.0 * base_sp_attack * level / 100.0)) + 5


func calc_sp_defense(level: int) -> int:
	return int(floorf(2.0 * base_sp_defense * level / 100.0)) + 5


func calc_speed(level: int) -> int:
	return int(floorf(2.0 * base_speed * level / 100.0)) + 5


# ---------------------------------------------------------------------------
# EXP helpers
#   Medium Fast: L^3
#   Medium Slow: 1.2*L^3 - 15*L^2 + 100*L - 140  (clamped to >= 0; the raw
#                formula is negative below L4)
# ---------------------------------------------------------------------------

func exp_at_level(level: int) -> int:
	match growth_rate:
		GrowthRate.MEDIUM_FAST:
			return level * level * level
		GrowthRate.MEDIUM_SLOW:
			var l: float = float(level)
			return maxi(0, int(floorf(1.2 * l * l * l - 15.0 * l * l + 100.0 * l - 140.0)))
		_:
			# Fallback to Medium Fast for any unimplemented growth rate.
			return level * level * level


func exp_to_next_level(current_level: int) -> int:
	if current_level >= 100:
		return 0
	return exp_at_level(current_level + 1) - exp_at_level(current_level)


# ---------------------------------------------------------------------------
# Learnset helpers
# ---------------------------------------------------------------------------

# Returns true if move slot `slot` is unlocked at `level`.
func is_slot_unlocked(slot: int, level: int) -> bool:
	# If no learnset entry exists for a slot it defaults to locked.
	for entry: Dictionary in learnset:
		if entry.get("slot", -1) == slot:
			return level >= entry.get("level", 1)
	return false


# Returns the level at which `slot` is first learned, or -1 if never.
func learn_level_for_slot(slot: int) -> int:
	for entry: Dictionary in learnset:
		if entry.get("slot", -1) == slot:
			return entry.get("level", 1)
	return -1
