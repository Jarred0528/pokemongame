class_name TypeChart
extends RefCounted

# ---------------------------------------------------------------------------
# TypeChart -- static modern 18-type effectiveness chart (Gen 6+).
#
# CHART stores only non-neutral matchups, keyed by attacking type:
#   CHART[attacker][defender] = multiplier (2.0, 0.5, or 0.0)
# Any missing entry is neutral (1.0).
#
# Type.NONE is the empty second-type slot on mono-typed species; it is
# always neutral as a defender and never valid as an attacking type.
# ---------------------------------------------------------------------------

enum Type {
	NONE,
	NORMAL, FIRE, WATER, GRASS, ELECTRIC, ICE,
	FIGHTING, POISON, GROUND, FLYING, PSYCHIC, BUG,
	ROCK, GHOST, DRAGON, DARK, STEEL, FAIRY
}

const CHART: Dictionary = {
	Type.NORMAL: {
		Type.ROCK: 0.5, Type.GHOST: 0.0, Type.STEEL: 0.5,
	},
	Type.FIRE: {
		Type.FIRE: 0.5, Type.WATER: 0.5, Type.GRASS: 2.0, Type.ICE: 2.0,
		Type.BUG: 2.0, Type.ROCK: 0.5, Type.DRAGON: 0.5, Type.STEEL: 2.0,
	},
	Type.WATER: {
		Type.FIRE: 2.0, Type.WATER: 0.5, Type.GRASS: 0.5, Type.GROUND: 2.0,
		Type.ROCK: 2.0, Type.DRAGON: 0.5,
	},
	Type.GRASS: {
		Type.FIRE: 0.5, Type.WATER: 2.0, Type.GRASS: 0.5, Type.POISON: 0.5,
		Type.GROUND: 2.0, Type.FLYING: 0.5, Type.BUG: 0.5, Type.ROCK: 2.0,
		Type.DRAGON: 0.5, Type.STEEL: 0.5,
	},
	Type.ELECTRIC: {
		Type.WATER: 2.0, Type.GRASS: 0.5, Type.ELECTRIC: 0.5,
		Type.GROUND: 0.0, Type.FLYING: 2.0, Type.DRAGON: 0.5,
	},
	Type.ICE: {
		Type.FIRE: 0.5, Type.WATER: 0.5, Type.GRASS: 2.0, Type.ICE: 0.5,
		Type.GROUND: 2.0, Type.FLYING: 2.0, Type.DRAGON: 2.0, Type.STEEL: 0.5,
	},
	Type.FIGHTING: {
		Type.NORMAL: 2.0, Type.ICE: 2.0, Type.POISON: 0.5, Type.FLYING: 0.5,
		Type.PSYCHIC: 0.5, Type.BUG: 0.5, Type.ROCK: 2.0, Type.GHOST: 0.0,
		Type.DARK: 2.0, Type.STEEL: 2.0, Type.FAIRY: 0.5,
	},
	Type.POISON: {
		Type.GRASS: 2.0, Type.POISON: 0.5, Type.GROUND: 0.5, Type.ROCK: 0.5,
		Type.GHOST: 0.5, Type.STEEL: 0.0, Type.FAIRY: 2.0,
	},
	Type.GROUND: {
		Type.FIRE: 2.0, Type.GRASS: 0.5, Type.ELECTRIC: 2.0, Type.POISON: 2.0,
		Type.FLYING: 0.0, Type.BUG: 0.5, Type.ROCK: 2.0, Type.STEEL: 2.0,
	},
	Type.FLYING: {
		Type.GRASS: 2.0, Type.ELECTRIC: 0.5, Type.FIGHTING: 2.0, Type.BUG: 2.0,
		Type.ROCK: 0.5, Type.STEEL: 0.5,
	},
	Type.PSYCHIC: {
		Type.FIGHTING: 2.0, Type.POISON: 2.0, Type.PSYCHIC: 0.5,
		Type.DARK: 0.0, Type.STEEL: 0.5,
	},
	Type.BUG: {
		Type.FIRE: 0.5, Type.GRASS: 2.0, Type.FIGHTING: 0.5, Type.POISON: 0.5,
		Type.FLYING: 0.5, Type.PSYCHIC: 2.0, Type.GHOST: 0.5, Type.DARK: 2.0,
		Type.STEEL: 0.5, Type.FAIRY: 0.5,
	},
	Type.ROCK: {
		Type.FIRE: 2.0, Type.ICE: 2.0, Type.FIGHTING: 0.5, Type.GROUND: 0.5,
		Type.FLYING: 2.0, Type.BUG: 2.0, Type.STEEL: 0.5,
	},
	Type.GHOST: {
		Type.NORMAL: 0.0, Type.PSYCHIC: 2.0, Type.GHOST: 2.0, Type.DARK: 0.5,
	},
	Type.DRAGON: {
		Type.DRAGON: 2.0, Type.STEEL: 0.5, Type.FAIRY: 0.0,
	},
	Type.DARK: {
		Type.FIGHTING: 0.5, Type.PSYCHIC: 2.0, Type.GHOST: 2.0, Type.DARK: 0.5,
		Type.FAIRY: 0.5,
	},
	Type.STEEL: {
		Type.FIRE: 0.5, Type.WATER: 0.5, Type.ELECTRIC: 0.5, Type.ICE: 2.0,
		Type.ROCK: 2.0, Type.STEEL: 0.5, Type.FAIRY: 2.0,
	},
	Type.FAIRY: {
		Type.FIRE: 0.5, Type.POISON: 0.5, Type.FIGHTING: 2.0, Type.DRAGON: 2.0,
		Type.DARK: 2.0, Type.STEEL: 0.5,
	},
}

const NAMES: Dictionary = {
	Type.NONE: "---",
	Type.NORMAL: "Normal", Type.FIRE: "Fire", Type.WATER: "Water",
	Type.GRASS: "Grass", Type.ELECTRIC: "Electric", Type.ICE: "Ice",
	Type.FIGHTING: "Fighting", Type.POISON: "Poison", Type.GROUND: "Ground",
	Type.FLYING: "Flying", Type.PSYCHIC: "Psychic", Type.BUG: "Bug",
	Type.ROCK: "Rock", Type.GHOST: "Ghost", Type.DRAGON: "Dragon",
	Type.DARK: "Dark", Type.STEEL: "Steel", Type.FAIRY: "Fairy",
}

# UI chip colors, loosely matching the classic type-badge palette.
const COLORS: Dictionary = {
	Type.NONE: Color(0.5, 0.5, 0.5),
	Type.NORMAL: Color(0.66, 0.66, 0.47),
	Type.FIRE: Color(0.93, 0.50, 0.19),
	Type.WATER: Color(0.39, 0.56, 0.94),
	Type.GRASS: Color(0.48, 0.78, 0.30),
	Type.ELECTRIC: Color(0.97, 0.82, 0.17),
	Type.ICE: Color(0.59, 0.85, 0.84),
	Type.FIGHTING: Color(0.76, 0.18, 0.16),
	Type.POISON: Color(0.64, 0.24, 0.63),
	Type.GROUND: Color(0.89, 0.75, 0.40),
	Type.FLYING: Color(0.66, 0.56, 0.95),
	Type.PSYCHIC: Color(0.98, 0.33, 0.53),
	Type.BUG: Color(0.65, 0.73, 0.10),
	Type.ROCK: Color(0.72, 0.63, 0.21),
	Type.GHOST: Color(0.45, 0.34, 0.59),
	Type.DRAGON: Color(0.44, 0.21, 0.99),
	Type.DARK: Color(0.44, 0.34, 0.27),
	Type.STEEL: Color(0.72, 0.72, 0.81),
	Type.FAIRY: Color(0.93, 0.60, 0.67),
}


# Combined effectiveness of an attacking type against a (possibly dual-typed)
# defender. NONE slots contribute 1.0.
static func effectiveness(att: Type, def1: Type, def2: Type) -> float:
	if att == Type.NONE:
		return 1.0
	var mult: float = 1.0
	var row: Dictionary = CHART.get(att, {})
	if def1 != Type.NONE:
		mult *= row.get(def1, 1.0) as float
	if def2 != Type.NONE:
		mult *= row.get(def2, 1.0) as float
	return mult


static func type_name(t: Type) -> String:
	return NAMES.get(t, "???") as String


# Three-letter abbreviation for compact UI (move buttons, queue chips).
static func type_abbrev(t: Type) -> String:
	if t == Type.NONE:
		return "---"
	return (NAMES.get(t, "???") as String).substr(0, 3).to_upper()


static func type_color(t: Type) -> Color:
	return COLORS.get(t, Color(0.5, 0.5, 0.5)) as Color
