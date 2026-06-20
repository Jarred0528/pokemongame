class_name DamageCalc
extends RefCounted

# ---------------------------------------------------------------------------
# DamageCalc -- modern (Gen 5+) damage formula, no RNG layers.
#
#   base = floor(floor(floor(2*L/5 + 2) * power * A / D) / 50) + 2
#   * 1.5 STAB when the move type matches an attacker type
#   * type-chart multiplier (product over the defender's one or two types)
#
# Deliberately omitted: random 85-100% roll, crits, weather, items, burn --
# every creature of a species at a level deals identical damage, which keeps
# the dodge/parry game readable and balance testable.
# ---------------------------------------------------------------------------

const STAB_MULT: float = 1.5


# Resolves a packet against the defender's stats and types.
# Returns {damage: float, type_mult: float}.
static func compute(
		packet: DamagePacket,
		def_phys: int,
		def_spec: int,
		def_type_1: TypeChart.Type,
		def_type_2: TypeChart.Type
) -> Dictionary:
	var move: MoveData = packet.move
	if move == null or move.category == MoveData.Category.STATUS or move.base_power <= 0:
		return {"damage": 0.0, "type_mult": 1.0}

	var attack: int
	var defense: int
	if move.category == MoveData.Category.PHYSICAL:
		attack  = packet.attacker_atk
		defense = def_phys
	else:
		attack  = packet.attacker_spatk
		defense = def_spec

	var level_term: float = floorf(2.0 * float(packet.attacker_level) / 5.0 + 2.0)
	var dmg: float = floorf(level_term * float(move.base_power) * float(attack) / float(maxi(defense, 1)))
	dmg = floorf(dmg / 50.0) + 2.0

	if move.move_type != TypeChart.Type.NONE \
			and (move.move_type == packet.attacker_type_1 or move.move_type == packet.attacker_type_2):
		dmg = floorf(dmg * STAB_MULT)

	var mult: float = TypeChart.effectiveness(move.move_type, def_type_1, def_type_2)
	dmg = floorf(dmg * mult)
	if mult > 0.0:
		dmg = maxf(dmg, 1.0)
	else:
		dmg = 0.0

	return {"damage": dmg, "type_mult": mult}
