class_name MoveData
extends Resource

# ---------------------------------------------------------------------------
# MoveData -- pure data definition for one move.
# Add a move by creating a new .tres file; no code changes required.
#
# Archetypes:
#   RANGED_POKE   -- fast projectile crossing the arena
#   HEAVY_HIT     -- slow startup, high damage, punishable
#   UTILITY       -- low damage, applies stun/slow or is a dash
#   MELEE_BURST   -- point-blank high damage
# ---------------------------------------------------------------------------

enum Archetype { RANGED_POKE, HEAVY_HIT, UTILITY, MELEE_BURST }
enum TargetShape { PROJECTILE, AOE_CIRCLE, MELEE_BOX, DASH_SELF }
# Modern physical/special split (Gen 4+): category is per-move, not per-type.
enum Category { PHYSICAL, SPECIAL, STATUS }

@export var move_name: String = "Unnamed Move"
@export var archetype: Archetype = Archetype.RANGED_POKE
@export var target_shape: TargetShape = TargetShape.PROJECTILE
@export var move_type: TypeChart.Type = TypeChart.Type.NORMAL
@export var category: Category = Category.PHYSICAL

# Combat numbers
# base_power: Gen1-style integer base power used by the level-scaled damage
# formula in BattleCreature.receive_hit.  When > 0 this overrides `damage`.
# Set to 0 to use the legacy flat `damage` value instead (training dummy etc.).
@export var base_power: int = 0
@export var damage: float = 10.0
@export var range_units: float = 8.0       # Max travel distance for projectiles; AoE radius
@export var cast_time: float = 0.80        # Telegraph duration (seconds before damage fires).
                                            # Enemy attacks must be >= 0.8s so defense is readable.
@export var cooldown: float = 1.0          # Kept for visual-only compatibility; not used for gating.
@export var turn_cooldown: int = 0         # Turns before the move can be used again (0 = every turn).
@export var projectile_speed: float = 12.0 # For PROJECTILE shapes only

# AoE-specific
@export var aoe_radius: float = 1.5        # For AOE_CIRCLE only
@export var aoe_delay: float = 0.5         # Seconds between cast and AoE expanding (HEAVY_HIT)

# Utility state
@export var stun_duration: float = 0.0     # Seconds the target is stunned (0 = no stun)
@export var slow_duration: float = 0.0     # Seconds the target is slowed
@export var slow_factor: float = 0.5       # Multiplier applied to target speed while slowed
@export var is_dash: bool = false          # If true, caster dashes toward target on cast
@export var dash_distance: float = 3.0

# Utility turn effect: extra seconds added to enemy's next telegraph duration.
# Used by moves like Smokescreen that obscure vision.
# The enemy's cast_time is padded by this value for the following turn only.
@export var telegraph_bonus: float = 0.0

# Visual hint for placeholder art
@export var color: Color = Color(1, 0.5, 0, 1)  # Orange default
