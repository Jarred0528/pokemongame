extends Node

# ---------------------------------------------------------------------------
# GameState -- Autoload singleton (registered as "GameState").
# Session-level progression flags that are not battle state:
#   - which starter the player picked at Birch's bag
#   - derived helpers for wild encounters and the rival trainer
#
# The party itself lives on BattleManager.player_party; this only tracks
# the choice so encounter gating and spawn tables can react to it.
# ---------------------------------------------------------------------------

const STARTERS: Dictionary = {
	"treecko": "res://resources/species/treecko.tres",
	"torchic": "res://resources/species/torchic.tres",
	"mudkip":  "res://resources/species/mudkip.tres",
}

# The rival picks the type-advantage counter to the player's starter.
const RIVAL_COUNTER: Dictionary = {
	"treecko": "torchic",
	"torchic": "mudkip",
	"mudkip":  "treecko",
}

var starter_id: String = ""


func has_starter() -> bool:
	return starter_id != ""


# The two starter lines the player did NOT pick -- these wander the grass
# patch so catching can complete the collection.
func get_wild_species() -> Array[SpeciesData]:
	var result: Array[SpeciesData] = []
	for id: String in STARTERS:
		if id == starter_id:
			continue
		var sp: SpeciesData = load(STARTERS[id]) as SpeciesData
		if sp != null:
			result.append(sp)
	return result


func get_rival_species() -> SpeciesData:
	var counter_id: String = RIVAL_COUNTER.get(starter_id, "torchic")
	return load(STARTERS[counter_id]) as SpeciesData
