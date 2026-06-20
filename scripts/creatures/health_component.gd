class_name HealthComponent
extends Node

# ---------------------------------------------------------------------------
# HealthComponent -- tracks HP and emits signals for the battle system.
# Attach as a child of any creature node.
#
# Damage routing:
#   External damage sources (Projectile, AoeHitbox, MeleeHitbox) call
#   take_damage_from_source(amount, source_pos) which forwards to the parent
#   BattleCreature's receive_hit() so block/parry logic can intercept it
#   before HP is actually deducted.
#
#   Direct take_damage(amount) is kept for internal use (e.g. DoT) where
#   block should not apply.
# ---------------------------------------------------------------------------

signal health_changed(current_hp: float, max_hp: float)
signal fainted()
# Emitted after actual deduction so BattleCreature can play hit reaction.
signal hit_received(amount_dealt: float, source_pos: Vector3)

@export var max_hp: float = 100.0

var current_hp: float = max_hp
var _is_fainted: bool = false
var _is_invulnerable: bool = false


func _ready() -> void:
	current_hp = max_hp


func initialize(p_max_hp: float) -> void:
	max_hp     = p_max_hp
	current_hp = max_hp
	_is_fainted       = false
	_is_invulnerable  = false
	health_changed.emit(current_hp, max_hp)


func set_invulnerable(value: bool) -> void:
	_is_invulnerable = value


# ---------------------------------------------------------------------------
# Modern path: hitboxes deliver a DamagePacket; the parent BattleCreature
# resolves it against its own defenses (category split, STAB, type chart).
# ---------------------------------------------------------------------------
func take_attack(packet: DamagePacket, source_pos: Vector3) -> void:
	if _is_fainted or _is_invulnerable:
		return
	var parent: Node = get_parent()
	if parent != null and parent.has_method("receive_attack"):
		parent.receive_attack(packet, source_pos)
	elif packet.move != null:
		# Fallback: no resolving parent -- apply raw base power.
		_apply_damage(float(packet.move.base_power), source_pos)


# ---------------------------------------------------------------------------
# Called by external hitboxes so the BattleCreature can intercept for block/parry.
# ---------------------------------------------------------------------------
func take_damage_from_source(amount: float, source_pos: Vector3) -> void:
	if _is_fainted or _is_invulnerable:
		return
	# Route through parent creature if it has receive_hit (block/parry logic).
	var parent: Node = get_parent()
	if parent != null and parent.has_method("receive_hit"):
		parent.receive_hit(amount, source_pos)
	else:
		# Fallback: direct deduction (no block).
		_apply_damage(amount, source_pos)


# ---------------------------------------------------------------------------
# Direct deduction -- bypasses block (used by DoT, faint resolution etc.)
# ---------------------------------------------------------------------------
func take_damage(amount: float) -> void:
	if _is_fainted or _is_invulnerable:
		return
	_apply_damage(amount, Vector3.ZERO)


# Called by BattleCreature.receive_hit() after block math is resolved.
func apply_resolved_damage(amount: float, source_pos: Vector3) -> void:
	if _is_fainted or _is_invulnerable:
		return
	_apply_damage(amount, source_pos)


func heal(amount: float) -> void:
	current_hp = minf(max_hp, current_hp + amount)
	health_changed.emit(current_hp, max_hp)


func get_hp_ratio() -> float:
	if max_hp <= 0.0:
		return 0.0
	return current_hp / max_hp


func is_fainted() -> bool:
	return _is_fainted


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------
func _apply_damage(amount: float, source_pos: Vector3) -> void:
	current_hp = maxf(0.0, current_hp - amount)
	health_changed.emit(current_hp, max_hp)
	hit_received.emit(amount, source_pos)
	if current_hp <= 0.0:
		_is_fainted = true
		fainted.emit()
