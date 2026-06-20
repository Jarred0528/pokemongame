class_name DamagePacket
extends RefCounted

# ---------------------------------------------------------------------------
# DamagePacket -- carries the attacker's offensive context with a hitbox so
# the defender can resolve modern damage (category split, STAB, type chart)
# against its own defensive stats at the moment of impact.
#
# Built by BattleCreature.build_packet() for player-side attacks and by
# BattleManager for enemy turn resolution / parry counters.
#
# deals_damage = false marks a hitbox as visual-only: enemy-side hitboxes
# are spectacle, because BattleManager applies enemy damage itself after the
# dodge/parry windows resolve. This prevents double-hits and dodge leaks.
# ---------------------------------------------------------------------------

var move: MoveData = null
var attacker_level: int = 5
var attacker_atk: int = 10
var attacker_spatk: int = 10
var attacker_type_1: TypeChart.Type = TypeChart.Type.NONE
var attacker_type_2: TypeChart.Type = TypeChart.Type.NONE
var deals_damage: bool = true


static func make(
		p_move: MoveData,
		level: int,
		atk: int,
		spatk: int,
		type_1: TypeChart.Type,
		type_2: TypeChart.Type
) -> DamagePacket:
	var p: DamagePacket = DamagePacket.new()
	p.move            = p_move
	p.attacker_level  = level
	p.attacker_atk    = atk
	p.attacker_spatk  = spatk
	p.attacker_type_1 = type_1
	p.attacker_type_2 = type_2
	return p
