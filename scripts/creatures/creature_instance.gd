class_name CreatureInstance
extends Resource

# ---------------------------------------------------------------------------
# CreatureInstance -- per-creature runtime state.
#
# One instance per creature slot in the party (or per enemy).
# Wraps SpeciesData with level, EXP, and current HP so these persist across
# battle scenes for the duration of the play session.
#
# Stats are derived on demand from species base stats + level.
# No IVs or EVs -- authentic Gen1-style simplified formula.
#
# Unlocked move slots:
#   Derived from the species learnset + current level.
#   is_slot_unlocked(i) returns true when level >= learn_level_for_slot(i).
# ---------------------------------------------------------------------------

@export var species: SpeciesData = null
@export var level:   int   = 5
@export var exp:     int   = 0       # Total accumulated EXP (not EXP within this level)
@export var current_hp: float = 0.0  # Persists between battles


# ---------------------------------------------------------------------------
# Factory: create a fresh instance at a given level with full HP.
# ---------------------------------------------------------------------------
static func make(p_species: SpeciesData, p_level: int) -> CreatureInstance:
	var inst: CreatureInstance = CreatureInstance.new()
	inst.species    = p_species
	inst.level      = clampi(p_level, 1, 100)
	inst.exp        = p_species.exp_at_level(inst.level) if p_species != null else 0
	inst.current_hp = float(inst.calc_max_hp())
	return inst


# ---------------------------------------------------------------------------
# Computed stats (call after any level change)
# ---------------------------------------------------------------------------

func calc_max_hp() -> int:
	if species == null:
		return int(100.0)
	return species.calc_max_hp(level)


func calc_attack() -> int:
	if species == null:
		return 5
	return species.calc_attack(level)


func calc_defense() -> int:
	if species == null:
		return 5
	return species.calc_defense(level)


func calc_sp_attack() -> int:
	if species == null:
		return 5
	return species.calc_sp_attack(level)


func calc_sp_defense() -> int:
	if species == null:
		return 5
	return species.calc_sp_defense(level)


func calc_speed() -> int:
	if species == null:
		return 5
	return species.calc_speed(level)


# ---------------------------------------------------------------------------
# Learnset query
# ---------------------------------------------------------------------------

func is_slot_unlocked(slot: int) -> bool:
	if species == null:
		return false
	return species.is_slot_unlocked(slot, level)


# ---------------------------------------------------------------------------
# EXP / levelling
# ---------------------------------------------------------------------------

func exp_to_next() -> int:
	if species == null or level >= 100:
		return 0
	return species.exp_to_next_level(level)


func exp_progress_ratio() -> float:
	if species == null or level >= 100:
		return 1.0
	var at_cur: int  = species.exp_at_level(level)
	var at_next: int = species.exp_at_level(level + 1)
	var span: int    = at_next - at_cur
	if span <= 0:
		return 1.0
	return clampf(float(exp - at_cur) / float(span), 0.0, 1.0)


# Returns true if the creature should level up (exp >= threshold for next level).
func can_level_up() -> bool:
	if species == null or level >= 100:
		return false
	return exp >= species.exp_at_level(level + 1)


# ---------------------------------------------------------------------------
# Evolution
# ---------------------------------------------------------------------------

func can_evolve() -> bool:
	if species == null or species.evolves_into == null:
		return false
	return species.evolve_level > 0 and level >= species.evolve_level


# Swaps species to the evolved form, preserving level/EXP and HP ratio.
# EXP curves are identical within an evolution line, so no EXP discontinuity.
# Does NOT check validity -- call can_evolve() first.
func evolve() -> Dictionary:
	var old_name: String = species.species_name
	var hp_ratio: float = clampf(current_hp / maxf(float(calc_max_hp()), 1.0), 0.0, 1.0)
	species = species.evolves_into
	current_hp = roundf(hp_ratio * float(calc_max_hp()))
	return {"old_name": old_name, "new_name": species.species_name}


# Performs one level-up: increments level, heals HP by the max-HP gain (classic
# behavior), and returns the old and new max-HP so the caller can apply the delta.
# Does NOT check whether level-up is valid -- call can_level_up() first.
func do_level_up() -> Dictionary:
	var old_max: int = calc_max_hp()
	level += 1
	var new_max: int = calc_max_hp()
	var hp_gain: float = float(new_max - old_max)
	current_hp = minf(current_hp + hp_gain, float(new_max))
	return {"old_max": old_max, "new_max": new_max, "hp_gain": hp_gain}
