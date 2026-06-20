extends Node

# ---------------------------------------------------------------------------
# BattleManager -- Autoload singleton (registered as "BattleManager").
# No class_name to avoid collision with the autoload node name.
#
# Turn-based state machine (E33-style):
#
#   INACTIVE          -- overworld running, no battle
#   SUMMONING         -- arena + creatures spawning / summon anims playing
#   PLAYER_CHOICE     -- waiting for player to pick an action (1-4 move, C catch, Tab switch)
#   PLAYER_ATTACK_ANIM-- player's move is animating; enemy waits
#   ENEMY_TELEGRAPH   -- enemy's move windup plays; player may dodge (Space) or parry (F)
#                        Defense is gated: only the FIRST press in the window counts.
#   ENEMY_IMPACT      -- brief window just before/after the hit where parry still works
#   RESOLVING         -- one side fainted / caught; showing result text
#
# Turn order (CTB timeline, E33/FFX style):
#   Each side has a clock value in _next_act; the side with the lower value
#   acts next (ties go to player). Acting charges that side's clock by
#   TICK_BASE / speed, so a creature with double the speed acts roughly twice
#   as often -- and can take consecutive turns. Speed is read live from the
#   CreatureInstances, so switches and level-ups change pacing immediately.
#   get_turn_forecast() simulates the queue ahead for the UI timeline.
#
# Defense windows (relative to cast_time counted down from ENEMY_TELEGRAPH entry):
#   Dodge (Space): impact_time - DODGE_WINDOW_BEFORE .. impact_time + DODGE_WINDOW_AFTER
#   Parry (F):     impact_time - PARRY_WINDOW_BEFORE .. impact_time + PARRY_WINDOW_AFTER
#   First key-press consumed; anti-mash (E33-style).
#
# Catching:
#   Player selects "Throw Ball" (C key) during PLAYER_CHOICE.
#   Turn is consumed; BattleManager fires the catch sequence immediately.
#
# Mid-battle switching (PKMN menu during PLAYER_CHOICE):
#   Consumes the player's turn; enemy then acts normally.
#
# Utility move effects (Smokescreen):
#   move.telegraph_bonus > 0 adds extra seconds to the enemy's next telegraph.
#   Stored in _enemy_telegraph_bonus; consumed once at ENEMY_TELEGRAPH entry.
#
# Collision layer scheme (bit positions, 1-indexed as Godot shows them):
#   Layer  1  (value     1) : World geometry
#   Layer  2  (value     2) : Overworld player CharacterBody3D
#   Layer  3  (value     4) : Player battle creature body
#   Layer  4  (value     8) : Enemy battle creature body
#   Layer  5  (value    16) : Player attack projectiles / hitboxes
#   Layer  6  (value    32) : Enemy attack projectiles / hitboxes
#   Layer  8  (value   128) : Wild/trainer NPC trigger areas
# ---------------------------------------------------------------------------

signal battle_state_changed(new_state: int)
signal battle_ended(result: String)   # "victory" | "defeat" | "caught" | "fled"

enum State {
	INACTIVE,
	SUMMONING,
	PLAYER_CHOICE,
	PLAYER_ATTACK_ANIM,
	ENEMY_TELEGRAPH,
	ENEMY_IMPACT,
	RESOLVING
}

# Defense timing constants
const DODGE_WINDOW_BEFORE: float = 0.25
const DODGE_WINDOW_AFTER:  float = 0.25
const PARRY_WINDOW_BEFORE: float = 0.10
const PARRY_WINDOW_AFTER:  float = 0.10
# How long ENEMY_IMPACT state lasts after the parry window expires
const IMPACT_LINGER: float = 0.18
# Base power of the typeless physical counter-hit dealt on a successful parry.
# Resolved through the normal modern damage formula (no STAB, neutral type).
const COUNTER_HIT_POWER: int = 50

# Debug: seed a Lv5 Treecko at startup, bypassing Birch's bag. Leave false --
# the starter is chosen via the StarterSelect UI in Littleroot.
const DEBUG_STARTER: bool = false

# ---- Packed scenes loaded once at startup ---------------------------------
var _arena_scene: PackedScene          = null
var _creature_scene: PackedScene       = null
var _trainer_battle_scene: PackedScene = null
var _ball_scene: PackedScene           = null

# ---- Active battle references (all nulled out on cleanup) -----------------
var _world_node: Node3D    = null
var _arena_node: Node3D    = null
var _player_creature: Node3D = null
var _enemy_creature: Node3D  = null
var _trainer_node: Node3D    = null
var _input_controller: Node  = null
var _ai_controller: Node     = null

# ---- State ----------------------------------------------------------------
var _state: State = State.INACTIVE
var _arena_center: Vector3 = Vector3.ZERO
var _arena_radius: float   = 5.0
var _is_trainer_battle: bool = false

# ---- Party ----------------------------------------------------------------
# Persistent across the session; each slot is a CreatureInstance.
var player_party: Array[CreatureInstance] = []
var player_active_index: int = 0
var caught_species: Array[String] = []

# ---- Bag / inventory -------------------------------------------------------
# Simple item store keyed by item_id string -> quantity.
# Persists for the full play session (no save/load yet).
var bag: Dictionary = {
	"poke_ball":   10,
	"rare_candy":  99,
}

# Static item display metadata: id -> {name, description}
const ITEM_META: Dictionary = {
	"poke_ball":  {"name": "Poke Ball",   "desc": "Catches wild Pokemon."},
	"rare_candy": {"name": "Rare Candy",  "desc": "Raises level by 1."},
}

# ---- EXP / participant tracking -------------------------------------------
# Indices of party members that were sent out during this battle.
# Reset at battle start; updated on summon and switch-in.
var _battle_participants: Array[int] = []

# Party indices queued to evolve once the battle resolves (level-ups during
# the battle that crossed an evolve_level). Processed in the victory message
# chain; cleared on cleanup. A missed evolution re-queues at the next level-up,
# matching the classic games.
var _pending_evolutions: Array[int] = []

# The enemy creature instance for this battle (provides level, exp_yield).
var _enemy_instance: CreatureInstance = null

# ---- Camera-relative spawning ---------------------------------------------
# Computed once at battle start from the camera rig.
# Points from arena center TOWARD the camera (camera-near = player side).
var _cam_forward: Vector3 = Vector3.FORWARD

# ---- Time-scale ownership -------------------------------------------------
# BattleManager is the owner of the "telegraph slow-mo" time scale target.
# battle_creature._do_hitstop must restore to this value, not hardcoded 1.0.
var _telegraph_time_scale: float = 1.0

# ---- CTB timeline -----------------------------------------------------------
# _next_act[side] is the absolute clock value at which that side acts next.
# _advance_timeline pops the lower side and charges it TICK_BASE / speed.
const TICK_BASE: float = 1000.0
# Fraction of one tick cost added to a side's clock when hit by a slowing move
# (Mud Shot, Fire Spin) -- the CTB version of a speed drop.
const SLOW_HIT_DELAY_FRAC: float = 0.25
var _next_act: Dictionary = {"player": 0.0, "enemy": 0.0}
# Incremented on every turn pop and on faints; deferred continuations capture
# it and no-op when stale so two paths can never double-advance the timeline.
var _turn_seq: int = 0

# ---- Turn tracking --------------------------------------------------------
var _pending_enemy_slot: int   = -1       # Which move slot the enemy chose
var _enemy_attack_origin: Vector3 = Vector3.ZERO
var _enemy_telegraph_timer: float = 0.0   # Counts down cast_time during telegraph
var _enemy_cast_time: float       = 0.0   # Total telegraph duration for this attack
var _enemy_telegraph_bonus: float = 0.0   # Extra telegraph time from Smokescreen etc.

# Defense state -- reset each enemy attack
var _defense_consumed: bool   = false     # Anti-mash: first press wins
var _player_dodged: bool      = false
var _player_parried: bool     = false
var _in_dodge_window: bool    = false
var _in_parry_window: bool    = false
var _incoming_flash_fired: bool = false   # Guard so dodge cue fires only once per attack
var _parry_cue_fired: bool      = false   # Guard so the parry cue fires only once per attack
var _attack_seq: int = 0   # Incremented per player attack; stale safety timers compare it


func _ready() -> void:
	_arena_scene          = load("res://scenes/battle/arena.tscn")              as PackedScene
	_creature_scene       = load("res://scenes/creatures/battle_creature.tscn") as PackedScene
	_trainer_battle_scene = load("res://scenes/trainer/trainer_battle.tscn")    as PackedScene
	_ball_scene           = load("res://scenes/battle/poke_ball.tscn")          as PackedScene

	# The party starts EMPTY -- the starter is chosen at Birch's bag in
	# Littleroot. DEBUG_STARTER seeds a Treecko for direct battle testing.
	if DEBUG_STARTER:
		var debug_species: SpeciesData = \
			load("res://resources/species/treecko.tres") as SpeciesData
		if debug_species != null:
			player_party.append(CreatureInstance.make(debug_species, 5))


func _process(delta: float) -> void:
	if _state == State.ENEMY_TELEGRAPH:
		_tick_enemy_telegraph(delta)


# ---------------------------------------------------------------------------
# Public accessors
# ---------------------------------------------------------------------------

func get_state() -> State:
	return _state


func get_arena_center() -> Vector3:
	return _arena_center


func get_arena_radius() -> float:
	return _arena_radius


func is_trainer_battle() -> bool:
	return _is_trainer_battle


func get_world_node() -> Node3D:
	return _world_node


# Returns the creature on the opposite side from `creature`, or null.
# Used by BattleCreature to find the lunge target for melee/dash moves.
func get_opponent_of(creature: Node3D) -> Node3D:
	if creature == _player_creature:
		return _enemy_creature
	if creature == _enemy_creature:
		return _player_creature
	return null


# Returns the current telegraph slow-mo target scale.
# battle_creature._do_hitstop calls this to know what scale to restore to
# after hitstop finishes, instead of always restoring to a hardcoded 1.0.
func get_telegraph_time_scale() -> float:
	return _telegraph_time_scale


# ---------------------------------------------------------------------------
# Public entry points
# ---------------------------------------------------------------------------

func start_wild_battle(
		world: Node3D,
		encounter_pos: Vector3,
		wild_species: SpeciesData,
		wild_npc: Node3D,
		wild_level: int = 4,
		enemy_predamage: float = 0.0
) -> void:
	if _state != State.INACTIVE:
		return
	_world_node        = world
	_arena_center      = encounter_pos
	_is_trainer_battle = false
	_enemy_instance    = CreatureInstance.make(wild_species, wild_level)
	# Pre-damage from an overworld move hit: the wild creature enters the battle
	# already hurt, but never KO'd outright (clamped to >= 1 HP so a fight happens).
	if enemy_predamage > 0.0:
		_enemy_instance.current_hp = clampf(
			_enemy_instance.current_hp - enemy_predamage,
			1.0, float(_enemy_instance.calc_max_hp()))
	_battle_participants.clear()
	_do_spawn_battle(wild_species, wild_npc)


func start_trainer_battle(
		world: Node3D,
		encounter_pos: Vector3,
		trainer_species: SpeciesData,
		trainer_level: int = 6
) -> void:
	if _state != State.INACTIVE:
		return
	_world_node        = world
	_arena_center      = encounter_pos
	_is_trainer_battle = true
	_enemy_instance    = CreatureInstance.make(trainer_species, trainer_level)
	_battle_participants.clear()
	_do_spawn_battle(trainer_species, null)


func start_dummy_battle(
		world: Node3D,
		encounter_pos: Vector3,
		dummy_species: SpeciesData,
		dummy_level: int = 5
) -> void:
	if _state != State.INACTIVE:
		return
	_world_node        = world
	_arena_center      = encounter_pos
	_is_trainer_battle = true
	_enemy_instance    = CreatureInstance.make(dummy_species, dummy_level)
	_battle_participants.clear()
	_do_spawn_battle(dummy_species, null)
	if _ai_controller != null:
		_ai_controller.set("is_dummy", true)


# ---------------------------------------------------------------------------
# Player actions (called by PlayerControllerBattle)
# ---------------------------------------------------------------------------

# Player selects a move (slot 0-3). Valid only during PLAYER_CHOICE.
func player_use_move(slot: int) -> void:
	if _state != State.PLAYER_CHOICE:
		return
	if _player_creature == null or not is_instance_valid(_player_creature):
		return

	var ms: MoveSet = _player_creature.get_node_or_null("MoveSet") as MoveSet
	if ms == null:
		return
	if not ms.is_available(slot):
		_show_message(_get_move_name(ms, slot) + " is not ready!")
		return

	# Consume the move's turn cooldown and fire the animation
	ms.use_move(slot)

	# Apply utility telegraph bonus if this move has one (Smokescreen)
	var move: MoveData = ms.moves[slot] if slot < ms.moves.size() else null
	if move != null and move.telegraph_bonus > 0.0:
		_enemy_telegraph_bonus += move.telegraph_bonus

	# Determine direction toward enemy
	var origin: Vector3 = _player_creature.global_position + Vector3(0.0, 0.5, 0.0)
	var dir: Vector3    = Vector3.FORWARD
	if _enemy_creature != null and is_instance_valid(_enemy_creature):
		dir = (_enemy_creature.global_position - _player_creature.global_position)
		dir.y = 0.0
		if dir.length_squared() > 0.001:
			dir = dir.normalized()

	_set_state(State.PLAYER_ATTACK_ANIM)
	ms.fire_move_at(slot, dir, origin)

	# Wait for the player's hitbox/projectile to fully exit the scene tree
	# before advancing to the enemy turn, so attacks cannot overlap visually.
	#
	# Flow:
	#   1. MoveSet.fire_move_at waits cast_time, then emits move_fired.
	#   2. BattleCreature._on_move_fired spawns the hitbox and connects
	#      tree_exited -> attack_resolved (one-shot).
	#   3. We listen here for attack_resolved (one-shot), then add a short
	#      feedback beat (0.45 s) so the hit flash is readable, then advance.
	#
	# Safety timeout: if the hitbox somehow never frees itself (bug, edge case),
	# the 6 s timer forces the turn to advance so the battle cannot soft-lock.
	# The safety lambda disconnects the signal connection if it is still live.

	var creature_ref: Node3D = _player_creature   # capture before any state changes

	# Safety timeout fires after 6 s real time. The sequence number ties it to
	# THIS attack: without it, a stale timer from a fast previous round could
	# fire during the next attack's PLAYER_ATTACK_ANIM and double-advance.
	_attack_seq += 1
	var seq: int = _attack_seq
	var safety: SceneTreeTimer = get_tree().create_timer(6.0)
	safety.timeout.connect(func() -> void:
		if seq != _attack_seq:
			return
		if _state != State.PLAYER_ATTACK_ANIM:
			return
		# Disconnect the one-shot if the signal hasn't fired yet.
		if is_instance_valid(creature_ref) \
				and creature_ref.is_connected("attack_resolved", _on_player_attack_resolved):
			creature_ref.disconnect("attack_resolved", _on_player_attack_resolved)
		_advance_timeline()
	)

	# Primary path: wait for the hitbox to be freed.
	if is_instance_valid(creature_ref):
		creature_ref.connect(
			"attack_resolved",
			_on_player_attack_resolved,
			CONNECT_ONE_SHOT
		)


# Player tries to catch the enemy (C key or Bag menu). Valid only during PLAYER_CHOICE.
# Returns false (without consuming a turn) when the player has no Poke Balls.
func player_throw_ball() -> bool:
	if _state != State.PLAYER_CHOICE:
		return false
	if _is_trainer_battle:
		_show_message("Can't catch a trainer's Pokemon!")
		return false
	var balls: int = bag.get("poke_ball", 0)
	if balls <= 0:
		_show_message("Out of Poke Balls!")
		return false
	# Consume one ball before the throw animation begins.
	bag["poke_ball"] = balls - 1
	_set_state(State.PLAYER_ATTACK_ANIM)
	_do_catch_throw()
	return true


# Player uses a Rare Candy on the active Pokemon during battle.
# Consumes one candy, sets EXP to the next-level threshold, then runs the
# existing level-up message chain (stat recalc + move learning) before
# returning to PLAYER_CHOICE (costs the turn if successful).
# Returns false without consuming a turn if no candy is available or the
# creature is already at level 100.
func player_use_rare_candy_in_battle() -> bool:
	if _state != State.PLAYER_CHOICE:
		return false
	var candies: int = bag.get("rare_candy", 0)
	if candies <= 0:
		_show_message("No Rare Candies left!")
		return false
	var inst: CreatureInstance = _get_active_player_instance()
	if inst == null or inst.species == null:
		return false
	if inst.level >= 100:
		_show_message("Already at max level!")
		return false

	# Consume the candy and push EXP to the exact threshold for next level,
	# then let the existing level-up loop in _award_exp_then handle everything.
	bag["rare_candy"] = candies - 1
	inst.exp = inst.species.exp_at_level(inst.level + 1)

	# Reuse _chain_level_messages machinery by constructing a minimal event.
	var creature_name: String = inst.species.species_name
	var old_level: int        = inst.level
	inst.do_level_up()
	var learned: Array[int] = []
	for slot: int in range(4):
		if inst.species.learn_level_for_slot(slot) == inst.level:
			learned.append(slot)
	# Crossing the evolve level queues an evolution for battle end.
	if inst.can_evolve() and not _pending_evolutions.has(player_active_index):
		_pending_evolutions.append(player_active_index)

	var lv_event: Dictionary = {"new_level": inst.level, "learned": learned}
	_show_message(creature_name + " used Rare Candy!")

	# Advance turn AFTER the message chain finishes.
	_set_state(State.PLAYER_ATTACK_ANIM)
	var t: SceneTreeTimer = get_tree().create_timer(1.2)
	t.timeout.connect(func() -> void:
		_refresh_player_creature_stats()
		_refresh_exp_ui()
		_chain_level_messages(creature_name, [lv_event], 0, player_active_index,
			func() -> void:
				if _state != State.RESOLVING:
					_advance_timeline()
		)
	)
	return true


# Player requests a switch (Tab hotkey fallback). Valid only during PLAYER_CHOICE.
func request_switch() -> void:
	if _state != State.PLAYER_CHOICE:
		return
	var next_index: int = _find_next_healthy_party_index(player_active_index)
	if next_index < 0:
		_show_message("No other Pokemon to switch to!")
		return
	_set_state(State.PLAYER_ATTACK_ANIM)
	_do_switch_creature(next_index, func() -> void:
		_advance_timeline()
	)


# Player selects a specific party member from the PKMN menu. Valid only during PLAYER_CHOICE.
func request_switch_to(party_index: int) -> void:
	if _state != State.PLAYER_CHOICE:
		return
	if party_index < 0 or party_index >= player_party.size():
		return
	if party_index == player_active_index:
		_show_message("That Pokemon is already out!")
		return
	if player_party[party_index].current_hp <= 0.0:
		var fainted_name: String = player_party[party_index].species.species_name \
			if player_party[party_index].species != null else "???"
		_show_message(fainted_name + " has fainted!")
		return
	_set_state(State.PLAYER_ATTACK_ANIM)
	_do_switch_creature(party_index, func() -> void:
		_advance_timeline()
	)


# Player selects RUN from the command menu. Valid only during PLAYER_CHOICE.
# Works for wild, trainer, and dummy battles -- all use the same cleanup path.
func player_attempt_run() -> void:
	if _state != State.PLAYER_CHOICE:
		return
	_set_state(State.RESOLVING)
	_show_message("Got away safely!")

	# Recall the player creature visually, then clean up.
	var old_creature: Node3D = _player_creature
	_player_creature = null
	if old_creature != null and is_instance_valid(old_creature) \
			and old_creature.has_method("play_recall_anim"):
		old_creature.call("play_recall_anim", func() -> void:
			if is_instance_valid(old_creature):
				old_creature.queue_free()
		)
	elif old_creature != null and is_instance_valid(old_creature):
		old_creature.queue_free()

	_schedule_end_battle("fled", 1.8)


# Player pressed dodge (Space) during enemy telegraph / impact.
func player_attempt_dodge() -> void:
	if _defense_consumed:
		return
	if _state != State.ENEMY_TELEGRAPH and _state != State.ENEMY_IMPACT:
		return
	if not _in_dodge_window:
		return
	_defense_consumed = true
	_player_dodged    = true
	var ui: Node = _get_battle_ui()
	if ui != null and ui.has_method("show_defense_result"):
		ui.call("show_defense_result", "Dodged!")


# Player pressed parry (F) during enemy telegraph / impact.
func player_attempt_parry() -> void:
	if _defense_consumed:
		return
	if _state != State.ENEMY_TELEGRAPH and _state != State.ENEMY_IMPACT:
		return
	if not _in_parry_window:
		return
	_defense_consumed = true
	_player_parried   = true
	# Flash the player creature immediately for feedback
	if _player_creature != null and is_instance_valid(_player_creature) \
			and _player_creature.has_method("trigger_parry_flash"):
		_player_creature.call("trigger_parry_flash")
	var ui: Node = _get_battle_ui()
	if ui != null and ui.has_method("show_defense_result"):
		ui.call("show_defense_result", "PARRY!")


# ---------------------------------------------------------------------------
# Turn sequencing
# ---------------------------------------------------------------------------

# Live tick cost for one side: TICK_BASE / speed. Reads speed from the
# CreatureInstances so switches and level-ups change pacing automatically.
func _tick_cost(side: String) -> float:
	var speed: int = 1
	if side == "player":
		var inst: CreatureInstance = _get_active_player_instance()
		if inst != null:
			speed = inst.calc_speed()
	else:
		if _enemy_instance != null:
			speed = _enemy_instance.calc_speed()
	return TICK_BASE / float(maxi(speed, 1))


# Seeds both clocks at battle start (after the summon window).
func _seed_timeline() -> void:
	_next_act["player"] = _tick_cost("player")
	_next_act["enemy"]  = _tick_cost("enemy")


# The single turn dispatcher. Pops the side with the lower clock, charges its
# tick cost, and hands control to that side. Every completed action funnels
# back here. Replaces the old alternating _start_new_round/_advance_to_enemy_turn.
func _advance_timeline() -> void:
	if _state == State.RESOLVING or _state == State.INACTIVE:
		return

	_turn_seq += 1

	var side: String = "player" if _next_act["player"] <= _next_act["enemy"] else "enemy"
	# Charge the cost when the turn pops. Menu rejections (no balls, invalid
	# switch) keep PLAYER_CHOICE open, so no turn is ever lost to them.
	_next_act[side] += _tick_cost(side)

	_push_turn_forecast()
	_update_ui_party()

	if side == "player":
		if _player_creature != null and is_instance_valid(_player_creature):
			var ms: MoveSet = _player_creature.get_node_or_null("MoveSet") as MoveSet
			if ms != null:
				ms.tick_turn_cooldowns()
		_set_state(State.PLAYER_CHOICE)
		_show_choice_prompt()
	else:
		if _enemy_creature != null and is_instance_valid(_enemy_creature):
			var ms: MoveSet = _enemy_creature.get_node_or_null("MoveSet") as MoveSet
			if ms != null:
				ms.tick_turn_cooldowns()
		_begin_enemy_turn(func() -> void:
			_advance_timeline()
		)


# Pure simulation of the next `count` turns for the UI timeline. Does not
# mutate state; recomputed after every pop and stat change.
func get_turn_forecast(count: int = 7) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var sim: Dictionary = {
		"player": _next_act["player"] as float,
		"enemy":  _next_act["enemy"] as float,
	}
	var player_inst: CreatureInstance = _get_active_player_instance()
	for i: int in range(count):
		var side: String = "player" if sim["player"] <= sim["enemy"] else "enemy"
		var inst: CreatureInstance = player_inst if side == "player" else _enemy_instance
		var display_name: String = "???"
		var color: Color = Color(0.5, 0.5, 0.5)
		if inst != null and inst.species != null:
			display_name = inst.species.species_name
			color = inst.species.body_color
		entries.append({"side": side, "name": display_name, "color": color})
		sim[side] += _tick_cost(side)
	return entries


func _push_turn_forecast() -> void:
	var ui: Node = _get_battle_ui()
	if ui != null and ui.has_method("update_turn_queue"):
		ui.call("update_turn_queue", get_turn_forecast())


# Called by BattleCreature.receive_attack when a slowing move lands: pushes
# the victim's next turn back by a fraction of one tick (CTB speed drop).
func apply_ctb_delay(target_is_player: bool) -> void:
	if _state == State.INACTIVE:
		return
	var side: String = "player" if target_is_player else "enemy"
	_next_act[side] += _tick_cost(side) * SLOW_HIT_DELAY_FRAC
	_push_turn_forecast()


func _show_choice_prompt() -> void:
	var ui: Node = _get_battle_ui()
	if ui != null and ui.has_method("show_player_choice"):
		ui.call("show_player_choice")


func _begin_enemy_turn(on_enemy_done: Callable) -> void:
	# Stale-turn guard: if a faint (or another pop) bumps _turn_seq while this
	# enemy turn's deferred continuations are pending, they no-op instead of
	# double-advancing the timeline alongside the faint-switch path.
	var seq: int = _turn_seq
	var guarded_done: Callable = func() -> void:
		if seq != _turn_seq:
			return
		on_enemy_done.call()

	if _enemy_creature == null or not is_instance_valid(_enemy_creature):
		guarded_done.call()
		return

	if _ai_controller == null:
		guarded_done.call()
		return

	var slot: int = _ai_controller.call("pick_move", _player_creature)

	if slot < 0:
		# Dummy or no valid move -- skip with message
		var is_dummy: bool = _ai_controller.get("is_dummy") as bool
		if is_dummy:
			_show_message("Training Dummy does nothing...")
		else:
			_show_message("Enemy has no available moves!")
		var delay: SceneTreeTimer = get_tree().create_timer(1.2)
		delay.timeout.connect(func() -> void:
			guarded_done.call()
		)
		return

	# Store the chosen slot; telegraph phase will fire it at impact time
	_pending_enemy_slot = slot
	var ms: MoveSet = _enemy_creature.get_node_or_null("MoveSet") as MoveSet
	if ms != null:
		ms.use_move(slot)

	var move: MoveData = null
	if ms != null and slot < ms.moves.size():
		move = ms.moves[slot]

	# Build the cast_time including any accumulated telegraph bonus
	_enemy_cast_time = 0.8
	if move != null:
		_enemy_cast_time = maxf(move.cast_time, 0.8)
	_enemy_cast_time    += _enemy_telegraph_bonus
	_enemy_telegraph_bonus = 0.0  # Consume the bonus

	_enemy_attack_origin = _enemy_creature.global_position + Vector3(0.0, 0.5, 0.0)
	_enemy_telegraph_timer = _enemy_cast_time

	# Reset defense state
	_defense_consumed      = false
	_player_dodged         = false
	_player_parried        = false
	_in_dodge_window       = false
	_in_parry_window       = false
	_incoming_flash_fired  = false
	_parry_cue_fired       = false

	var move_name: String = "???" if move == null else move.move_name
	_show_message("Enemy uses " + move_name + "!")

	# Show defense prompt in UI. Pass cast_time so the UI can place the
	# dodge/parry timing markers on the telegraph bar for this attack.
	var ui: Node = _get_battle_ui()
	if ui != null and ui.has_method("show_enemy_telegraph"):
		ui.call("show_enemy_telegraph", move_name, _enemy_cast_time)

	# Ramp time scale down for the telegraph window so the player has more
	# real-time perception to react.  The SceneTreeTimer for the impact is
	# created AFTER this, so it uses scaled time -- meaning the timer fires
	# after _enemy_cast_time of game-time, which is 2x longer in real time.
	# _tick_enemy_telegraph also sees scaled delta, so defense windows stretch
	# automatically without needing to change the window constants.
	_set_telegraph_time_scale(0.50)

	_set_state(State.ENEMY_TELEGRAPH)

	# Trigger windup visual on the enemy creature
	if ms != null:
		ms.fire_move_at(slot,
			_ai_controller.call("get_attack_direction", _player_creature) as Vector3,
			_enemy_attack_origin
		)

	# After the full telegraph duration, resolve the impact
	var captured_on_done: Callable = guarded_done
	var t: SceneTreeTimer = get_tree().create_timer(_enemy_cast_time)
	t.timeout.connect(func() -> void:
		_resolve_enemy_impact(captured_on_done)
	)


func _tick_enemy_telegraph(delta: float) -> void:
	if _enemy_telegraph_timer <= 0.0:
		return

	_enemy_telegraph_timer -= delta
	var elapsed: float = _enemy_cast_time - _enemy_telegraph_timer
	var impact: float  = _enemy_cast_time

	# Compute defense windows relative to impact moment
	var dodge_open: bool  = elapsed >= (impact - DODGE_WINDOW_BEFORE) \
						  and elapsed <= (impact + DODGE_WINDOW_AFTER)
	var parry_open: bool  = elapsed >= (impact - PARRY_WINDOW_BEFORE) \
						  and elapsed <= (impact + PARRY_WINDOW_AFTER)

	_in_dodge_window = dodge_open
	_in_parry_window = parry_open

	# Fire the "incoming!" visual cue once the first time the dodge window opens.
	if dodge_open and not _incoming_flash_fired:
		_incoming_flash_fired = true
		if _enemy_creature != null and is_instance_valid(_enemy_creature) \
				and _enemy_creature.has_method("trigger_incoming_flash"):
			_enemy_creature.call("trigger_incoming_flash")
		var cue_ui: Node = _get_battle_ui()
		if cue_ui != null and cue_ui.has_method("show_dodge_now"):
			cue_ui.call("show_dodge_now")

	# Fire the tighter "PARRY!" cue once when the parry window opens. This is a
	# later, narrower window nested inside the dodge window, so swapping the cue
	# teaches the player that parry is the precise, higher-reward option.
	if parry_open and not _parry_cue_fired:
		_parry_cue_fired = true
		var parry_ui: Node = _get_battle_ui()
		if parry_ui != null and parry_ui.has_method("show_parry_now"):
			parry_ui.call("show_parry_now")

	# Transition to ENEMY_IMPACT state as the last window opens
	if _state == State.ENEMY_TELEGRAPH and parry_open:
		_set_state(State.ENEMY_IMPACT)

	# Update UI telegraph bar
	var ui: Node = _get_battle_ui()
	if ui != null and ui.has_method("update_telegraph_bar"):
		var ratio: float = clampf(_enemy_telegraph_timer / _enemy_cast_time, 0.0, 1.0)
		ui.call("update_telegraph_bar", ratio)


func _resolve_enemy_impact(on_done: Callable) -> void:
	_in_dodge_window  = false
	_in_parry_window  = false

	# Telegraph phase over -- restore normal time scale before resolving outcome.
	# This must happen first so that subsequent SceneTreeTimers (dodge delay,
	# parry pause, hit delay) all run at normal speed.
	_restore_normal_time_scale()

	if _player_dodged:
		_show_message("Dodge! No damage taken.")
		var ui: Node = _get_battle_ui()
		if ui != null and ui.has_method("hide_telegraph"):
			ui.call("hide_telegraph")
		# Wait for the enemy's projectile to travel out of frame, then call on_done.
		# The 0.8 s delay already covers most cases; we additionally gate on the
		# enemy hitbox being freed if it is still live after that delay.
		var delay: SceneTreeTimer = get_tree().create_timer(0.8)
		delay.timeout.connect(func() -> void:
			# Do NOT set PLAYER_CHOICE here -- on_done -> _advance_timeline does
			# that. Setting it early would open the menu while the dodged
			# projectile is still traveling.
			if _state != State.RESOLVING:
				_wait_for_enemy_hitbox_then(on_done)
		)
		return

	if _player_parried:
		# Counter-hit: player takes 0 damage and deals back counter damage
		_show_message("Perfect Parry! Counter hit!")
		_do_counter_hit()
		var ui: Node = _get_battle_ui()
		if ui != null and ui.has_method("hide_telegraph"):
			ui.call("hide_telegraph")
		# Brief pause for the counter animation, then gate on enemy hitbox.
		var delay: SceneTreeTimer = get_tree().create_timer(BattleCreature.PARRY_STAGGER_DUR + 0.2)
		delay.timeout.connect(func() -> void:
			if _state != State.RESOLVING:
				_wait_for_enemy_hitbox_then(on_done)
		)
		return

	# Normal hit -- apply damage to player creature
	_apply_enemy_attack_damage()
	var ui: Node = _get_battle_ui()
	if ui != null and ui.has_method("hide_telegraph"):
		ui.call("hide_telegraph")
	var delay: SceneTreeTimer = get_tree().create_timer(0.6)
	delay.timeout.connect(func() -> void:
		if _state != State.RESOLVING:
			_wait_for_enemy_hitbox_then(on_done)
	)


func _apply_enemy_attack_damage() -> void:
	if _player_creature == null or not is_instance_valid(_player_creature):
		return
	if _enemy_creature == null or not is_instance_valid(_enemy_creature):
		return

	var ms: MoveSet = _enemy_creature.get_node_or_null("MoveSet") as MoveSet
	if ms == null or _pending_enemy_slot < 0 or _pending_enemy_slot >= ms.moves.size():
		return
	var move: MoveData = ms.moves[_pending_enemy_slot]
	if move == null:
		return

	var ph: HealthComponent = _player_creature.get_node_or_null("HealthComponent") as HealthComponent
	if ph == null:
		return

	# Modern path: full attacker context from the enemy instance.
	if _enemy_instance != null and move.base_power > 0:
		var packet: DamagePacket = DamagePacket.make(
			move,
			_enemy_instance.level,
			_enemy_instance.calc_attack(),
			_enemy_instance.calc_sp_attack(),
			_enemy_instance.species.type_1 if _enemy_instance.species != null else TypeChart.Type.NONE,
			_enemy_instance.species.type_2 if _enemy_instance.species != null else TypeChart.Type.NONE
		)
		ph.take_attack(packet, _enemy_attack_origin)
	else:
		# Legacy flat damage (dummy moves without base_power).
		ph.take_damage_from_source(move.damage, _enemy_attack_origin)


func _do_counter_hit() -> void:
	if _enemy_creature == null or not is_instance_valid(_enemy_creature):
		return
	var ph: HealthComponent = _enemy_creature.get_node_or_null("HealthComponent") as HealthComponent
	if ph == null:
		return

	# Typeless physical counter resolved with the player's attack stat through
	# the normal formula (no STAB, neutral effectiveness).
	var counter_move: MoveData = MoveData.new()
	counter_move.move_name  = "Counter"
	counter_move.move_type  = TypeChart.Type.NONE
	counter_move.category   = MoveData.Category.PHYSICAL
	counter_move.base_power = COUNTER_HIT_POWER

	var inst: CreatureInstance = _get_active_player_instance()
	var packet: DamagePacket
	if inst != null and inst.species != null:
		packet = DamagePacket.make(
			counter_move, inst.level, inst.calc_attack(), inst.calc_sp_attack(),
			TypeChart.Type.NONE, TypeChart.Type.NONE
		)
	else:
		packet = DamagePacket.make(
			counter_move, 5, 10, 10, TypeChart.Type.NONE, TypeChart.Type.NONE
		)

	var hit_origin: Vector3 = Vector3.ZERO
	if _player_creature != null and is_instance_valid(_player_creature):
		hit_origin = _player_creature.global_position
	ph.take_attack(packet, hit_origin)


# ---------------------------------------------------------------------------
# Switch mechanic
# ---------------------------------------------------------------------------

func _find_next_healthy_party_index(current: int) -> int:
	if player_party.size() <= 1:
		return -1
	for i: int in range(1, player_party.size()):
		var idx: int = (current + i) % player_party.size()
		if player_party[idx].current_hp > 0.0:
			return idx
	return -1


func _do_switch_creature(new_index: int, on_done: Callable) -> void:
	# Save current creature's live HP back into its CreatureInstance.
	if _player_creature != null and is_instance_valid(_player_creature):
		player_party[player_active_index].current_hp = \
			_player_creature.call("get_current_hp") as float

	player_active_index = new_index

	# Record this creature as a battle participant for EXP splitting.
	if not _battle_participants.has(new_index):
		_battle_participants.append(new_index)

	# Update input controller to lose reference to old creature
	if _input_controller != null and is_instance_valid(_input_controller):
		_input_controller.call("clear_creature")

	# Play recall on current creature, then spawn the new one
	var old_creature: Node3D = _player_creature
	_player_creature = null

	if old_creature != null and is_instance_valid(old_creature) \
			and old_creature.has_method("play_recall_anim"):
		old_creature.call("play_recall_anim", func() -> void:
			if is_instance_valid(old_creature):
				old_creature.queue_free()
			_spawn_switch_creature(on_done)
		)
	else:
		if old_creature != null and is_instance_valid(old_creature):
			old_creature.queue_free()
		_spawn_switch_creature(on_done)


func _spawn_switch_creature(on_done: Callable) -> void:
	if _creature_scene == null or _world_node == null:
		return

	var inst: CreatureInstance = player_party[player_active_index]
	# Use the same camera-relative axis computed at battle start.
	var spawn_pos: Vector3 = _arena_center + _cam_forward * (_arena_radius * 0.5)

	_player_creature = _creature_scene.instantiate() as Node3D
	_world_node.add_child(_player_creature)
	_player_creature.global_position = spawn_pos
	_player_creature.call("initialize_creature", inst, true)

	# Face the switched-in creature toward the enemy.
	if _enemy_creature != null and is_instance_valid(_enemy_creature):
		_face_toward(_player_creature, _enemy_creature.global_position)

	# Re-wire faint signal
	var ph: HealthComponent = _player_creature.get_node_or_null("HealthComponent") as HealthComponent
	if ph != null:
		if not ph.fainted.is_connected(_on_player_creature_fainted):
			ph.fainted.connect(_on_player_creature_fainted)

	# Update input controller
	if _input_controller != null and is_instance_valid(_input_controller):
		_input_controller.call("setup", _player_creature, _trainer_node)

	# Update UI for the new creature
	var ui: Node = _get_battle_ui()
	if ui != null:
		ui.call("setup_battle", _player_creature, _enemy_creature)
		ui.call("setup_party", player_party, player_active_index)

	# Wait out summon window, then call on_done
	var invul: float = inst.species.summon_invul_time if inst.species != null else 1.2
	var timer: SceneTreeTimer = get_tree().create_timer(invul)
	timer.timeout.connect(func() -> void:
		if on_done.is_valid():
			on_done.call()
	)


# ---------------------------------------------------------------------------
# Catch mechanic (called when player selects "Throw Ball" during PLAYER_CHOICE)
# ---------------------------------------------------------------------------

func _do_catch_throw() -> void:
	if _enemy_creature == null or not is_instance_valid(_enemy_creature):
		_set_state(State.PLAYER_CHOICE)
		_show_choice_prompt()
		return
	if _ball_scene == null:
		_resolve_throw_result()
		return

	var throw_from: Vector3 = _arena_center + Vector3(_arena_radius + 0.8, 0.5, 0.0)
	if _trainer_node != null and is_instance_valid(_trainer_node):
		throw_from = _trainer_node.global_position + Vector3(0.0, 0.6, 0.0)

	var land_pos: Vector3 = _enemy_creature.global_position

	var ball: PokeBall = _ball_scene.instantiate() as PokeBall
	_world_node.add_child(ball)
	ball.setup(throw_from, land_pos, func() -> void:
		_resolve_throw_result()
	)


func _resolve_throw_result() -> void:
	if _enemy_creature == null or not is_instance_valid(_enemy_creature):
		return
	var enemy_health: HealthComponent = \
		_enemy_creature.get_node_or_null("HealthComponent") as HealthComponent
	if enemy_health == null:
		return

	var hp_ratio: float    = enemy_health.get_hp_ratio()
	var catch_chance: float = clampf(1.0 - (hp_ratio * 0.85), 0.15, 1.0)

	if randf() < catch_chance:
		_resolve_catch_success()
	else:
		_resolve_catch_failure()


func _resolve_catch_success() -> void:
	var enemy_species: SpeciesData = null
	if _enemy_creature != null and is_instance_valid(_enemy_creature) \
			and _enemy_creature.has_method("get_species"):
		enemy_species = _enemy_creature.call("get_species") as SpeciesData

	if enemy_species != null and _enemy_instance != null:
		caught_species.append(enemy_species.species_name)
		var already_owned: bool = false
		for inst: CreatureInstance in player_party:
			if inst.species != null and inst.species.species_name == enemy_species.species_name:
				already_owned = true
				break
		if not already_owned:
			# Caught creature joins at its wild level with its current HP.
			var caught_inst: CreatureInstance = _enemy_instance.duplicate() as CreatureInstance
			caught_inst.current_hp = _enemy_instance.current_hp
			player_party.append(caught_inst)

	if _enemy_creature != null and is_instance_valid(_enemy_creature) \
			and _enemy_creature.has_method("play_recall_anim"):
		var captured: Node3D = _enemy_creature
		_enemy_creature = null
		captured.call("play_recall_anim", func() -> void:
			if is_instance_valid(captured):
				captured.queue_free()
		)

	_set_state(State.RESOLVING)
	_show_message("Caught!")
	_schedule_end_battle("caught", 2.5)


func _resolve_catch_failure() -> void:
	_show_message("It broke free!")
	var delay: SceneTreeTimer = get_tree().create_timer(1.0)
	delay.timeout.connect(func() -> void:
		if _state != State.RESOLVING:
			_advance_timeline()
	)


# ---------------------------------------------------------------------------
# Overworld capture (called from WildEncounter when a thrown ball lands on a
# wild creature outside of battle). Catch odds are GREATLY higher than the
# in-battle full-HP chance (~0.15) because there is no chip-damage step here.
# ---------------------------------------------------------------------------

# Base chance for a fresh, full-HP overworld throw; tapers slightly with level.
const OVERWORLD_CATCH_BASE: float = 0.80

func overworld_catch_chance(level: int) -> float:
	return clampf(OVERWORLD_CATCH_BASE - float(level) * 0.012, 0.45, 0.95)


# Adds a successfully-caught overworld creature to the party (full HP, fresh
# instance at its wild level). Duplicates are recorded in caught_species but not
# added to the party, matching the in-battle catch behaviour.
func add_overworld_capture(species: SpeciesData, level: int) -> void:
	if species == null:
		return
	caught_species.append(species.species_name)
	for inst: CreatureInstance in player_party:
		if inst.species != null and inst.species.species_name == species.species_name:
			return
	player_party.append(CreatureInstance.make(species, clampi(level, 1, 100)))


# ---------------------------------------------------------------------------
# Time-scale management
# ---------------------------------------------------------------------------

func _set_telegraph_time_scale(target: float) -> void:
	_telegraph_time_scale  = target
	Engine.time_scale      = target


func _restore_normal_time_scale() -> void:
	_telegraph_time_scale  = 1.0
	Engine.time_scale      = 1.0


# ---------------------------------------------------------------------------
# Camera-forward helper
# ---------------------------------------------------------------------------

# Computes _cam_forward: a unit vector on the XZ plane pointing FROM the
# arena center TOWARD the camera (i.e. toward the near side of the screen).
#
# Strategy: ask the Camera3D for its -Z axis (view direction into the scene),
# project it flat onto the XZ plane, then flip it so it points BACK toward
# the camera rather than away from it.
#
# Fallback: if no camera rig or camera is found, keep the default (Vector3.FORWARD).
func _compute_cam_forward() -> void:
	var rigs: Array = get_tree().get_nodes_in_group("camera_rig")
	if rigs.is_empty():
		_cam_forward = Vector3.FORWARD
		return

	var rig: Node3D = rigs[0] as Node3D
	if rig == null:
		_cam_forward = Vector3.FORWARD
		return

	var cam: Camera3D = rig.get_node_or_null("Camera3D") as Camera3D
	if cam == null:
		_cam_forward = Vector3.FORWARD
		return

	# cam.global_transform.basis.z = camera's local +Z (points BEHIND the camera in world space).
	# Negate it to get the direction the camera is looking (INTO the scene).
	# Then negate again to get TOWARD the camera (i.e. the player side / camera-near side).
	# Net result: _cam_forward = cam.global_transform.basis.z projected onto XZ, normalized.
	var cam_basis_z: Vector3 = cam.global_transform.basis.z
	cam_basis_z.y = 0.0
	if cam_basis_z.length_squared() < 0.001:
		# Camera is pointing straight down (or near it) -- fall back to world +Z
		_cam_forward = Vector3(0.0, 0.0, 1.0)
		return

	# basis.z points behind the camera = toward the viewer = camera-near = player side.
	_cam_forward = cam_basis_z.normalized()


# ---------------------------------------------------------------------------
# Spawn clearance -- keep both creatures (and the arena ring) off walls.
#
# The arena center defaults to the encounter position, which can sit close to
# world geometry. Each creature spawns _arena_radius * 0.5 to either side along
# the camera axis, so a center near a wall can drop a creature *inside* it --
# the wall then renders through the billboarded sprite. _resolve_clear_arena_center
# samples outward rings around the preferred center and returns the nearest one
# where BOTH creature spawn points are clear of world geometry (layer 1).
# ---------------------------------------------------------------------------

# Sphere radius tested at each creature spawn point. Roughly the creature's
# on-ground footprint plus a little breathing room.
const SPAWN_CLEARANCE_RADIUS: float = 0.7
# Ring sampling for relocation: step distance and how many rings out to try.
const ARENA_SEARCH_STEP: float    = 0.5
const ARENA_SEARCH_RINGS: int     = 6
const ARENA_SEARCH_SAMPLES: int   = 8   # candidate angles per ring


func _resolve_clear_arena_center(preferred: Vector3) -> Vector3:
	# Fast path: the encounter spot already has clearance on both sides.
	if _spawn_points_clear(preferred):
		return preferred
	# Spiral outward; return the first center whose spawn points are both clear.
	for ring: int in range(1, ARENA_SEARCH_RINGS + 1):
		var r: float = float(ring) * ARENA_SEARCH_STEP
		for i: int in range(ARENA_SEARCH_SAMPLES):
			var a: float = TAU * float(i) / float(ARENA_SEARCH_SAMPLES)
			var cand: Vector3 = preferred + Vector3(cos(a) * r, 0.0, sin(a) * r)
			if _spawn_points_clear(cand):
				return cand
	# No clear spot found -- fall back to the preferred center.
	return preferred


# True when neither creature's spawn point overlaps world geometry.
func _spawn_points_clear(center: Vector3) -> bool:
	var player_pos: Vector3 = center + _cam_forward * (_arena_radius * 0.5)
	var enemy_pos: Vector3  = center - _cam_forward * (_arena_radius * 0.5)
	return _point_clear(player_pos) and _point_clear(enemy_pos)


# True when a clearance sphere at `pos` hits no world geometry (collision layer 1).
func _point_clear(pos: Vector3) -> bool:
	if _world_node == null:
		return true
	var space: PhysicsDirectSpaceState3D = _world_node.get_world_3d().direct_space_state
	if space == null:
		return true
	var shape: SphereShape3D = SphereShape3D.new()
	shape.radius = SPAWN_CLEARANCE_RADIUS
	var params: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	params.shape = shape
	# Lift the sphere so its bottom clears the ground (top at y=0) -- otherwise the
	# floor StaticBody (also layer 1) would flag every point as blocked -- while
	# still overlapping wall/hedge height (which rises from y=0 to ~2).
	params.transform = Transform3D(Basis(), pos + Vector3(0.0, 0.8, 0.0))
	params.collision_mask     = 1     # world geometry only
	params.collide_with_areas = false
	params.collide_with_bodies = true
	return space.intersect_shape(params, 1).is_empty()


# Frames the camera on a fixed world point (or reverts to following the player
# when `world_pos` is null). Used to center the camera on the arena during a
# battle and release it back to the overworld player on cleanup.
func _set_camera_focus(world_pos: Variant) -> void:
	var rigs: Array = get_tree().get_nodes_in_group("camera_rig")
	for rig: Node in rigs:
		if world_pos == null:
			if rig.has_method("clear_focus"):
				rig.call("clear_focus")
		elif rig.has_method("focus_on"):
			rig.call("focus_on", world_pos as Vector3)


# ---------------------------------------------------------------------------
# Internal spawn sequence
# ---------------------------------------------------------------------------

func _do_spawn_battle(enemy_species: SpeciesData, wild_npc: Node3D) -> void:
	_set_state(State.SUMMONING)
	_set_overworld_player_active(false)
	# Hide every wild creature so none linger in the battle backdrop.
	_set_wild_encounters_hidden(true)

	# Compute camera-relative axis once for this entire battle.
	_compute_cam_forward()

	# Relocate the arena to a nearby clear spot so neither creature spawns inside
	# a wall (the encounter point can sit right up against world geometry).
	_arena_center = _resolve_clear_arena_center(_arena_center)

	# Center the camera on the (possibly relocated) arena for the battle.
	_set_camera_focus(_arena_center)

	if wild_npc != null and is_instance_valid(wild_npc):
		wild_npc.set_visible(false)

	if _arena_scene != null:
		_arena_node = _arena_scene.instantiate() as Node3D
		_world_node.add_child(_arena_node)
		_arena_node.global_position = _arena_center
		if _arena_node.has_method("setup"):
			_arena_node.call("setup", _arena_radius)

	var player_inst: CreatureInstance = _get_active_player_instance()
	if player_inst == null or player_inst.species == null:
		push_error("BattleManager: player party is empty -- cannot start battle.")
		_cleanup_battle()
		return

	# Record the starting creature as a battle participant.
	if not _battle_participants.has(player_active_index):
		_battle_participants.append(player_active_index)

	# Player side: camera-near (toward the viewer, bottom of screen).
	# Enemy side: camera-far (away from viewer, top of screen).
	var player_start: Vector3 = _arena_center + _cam_forward * (_arena_radius * 0.5)
	var enemy_start: Vector3  = _arena_center - _cam_forward * (_arena_radius * 0.5)

	_player_creature = _creature_scene.instantiate() as Node3D
	_world_node.add_child(_player_creature)
	_player_creature.global_position = player_start
	_player_creature.call("initialize_creature", player_inst, true)

	_enemy_creature = _creature_scene.instantiate() as Node3D
	_world_node.add_child(_enemy_creature)
	_enemy_creature.global_position = enemy_start
	if _enemy_instance != null:
		_enemy_creature.call("initialize_creature", _enemy_instance, false)
	else:
		_enemy_creature.call("initialize_species", enemy_species, false)

	# Make the creatures face each other on the ground plane.
	_face_toward(_player_creature, enemy_start)
	_face_toward(_enemy_creature, player_start)

	if _trainer_battle_scene != null:
		_trainer_node = _trainer_battle_scene.instantiate() as Node3D
		_world_node.add_child(_trainer_node)
		if _trainer_node.has_method("setup"):
			_trainer_node.call("setup", _arena_center, _arena_radius)
			_place_trainer_camera_near()

	_input_controller = PlayerControllerBattle.new()
	_world_node.add_child(_input_controller)
	_input_controller.call("setup", _player_creature, _trainer_node)

	var ai: AIController = AIController.new()
	_enemy_creature.add_child(ai)
	ai.call("setup", _enemy_creature, _player_creature)
	_ai_controller = ai

	var ph: HealthComponent = _player_creature.get_node_or_null("HealthComponent") as HealthComponent
	if ph != null:
		ph.fainted.connect(_on_player_creature_fainted)

	var eh: HealthComponent = _enemy_creature.get_node_or_null("HealthComponent") as HealthComponent
	if eh != null:
		eh.fainted.connect(_on_enemy_creature_fainted)

	var ui: Node = _get_battle_ui()
	if ui != null:
		ui.call("setup_battle", _player_creature, _enemy_creature)
		ui.call("setup_party", player_party, player_active_index)
		ui.set_visible(true)

	# After summon window, seed the CTB clocks and pop the first turn.
	var invul: float = player_inst.species.summon_invul_time
	var timer: SceneTreeTimer = get_tree().create_timer(invul)
	timer.timeout.connect(func() -> void:
		if _state == State.SUMMONING:
			_seed_timeline()
			_advance_timeline()
	)


# ---------------------------------------------------------------------------
# Faint / resolution callbacks
# ---------------------------------------------------------------------------

func _on_player_creature_fainted() -> void:
	if _state == State.RESOLVING:
		return

	# Invalidate any pending enemy-turn continuation: the faint path owns the
	# next timeline advance now (forced switch or defeat).
	_turn_seq += 1

	player_party[player_active_index].current_hp = 0.0

	var old_creature: Node3D = _player_creature
	_player_creature = null

	if old_creature != null and is_instance_valid(old_creature) \
			and old_creature.has_method("play_faint_anim"):
		old_creature.call("play_faint_anim", func() -> void:
			if is_instance_valid(old_creature):
				old_creature.queue_free()
			_after_player_faint()
		)
	else:
		if old_creature != null and is_instance_valid(old_creature):
			old_creature.queue_free()
		_after_player_faint()


func _after_player_faint() -> void:
	var next_index: int = _find_next_healthy_party_index(player_active_index)
	if next_index >= 0:
		var next_name: String = player_party[next_index].species.species_name \
			if player_party[next_index].species != null else "???"
		_show_message("Switching to " + next_name + "!")
		var delay: SceneTreeTimer = get_tree().create_timer(1.2)
		delay.timeout.connect(func() -> void:
			_do_switch_creature(next_index, func() -> void:
				_advance_timeline()
			)
		)
	else:
		_set_state(State.RESOLVING)
		_show_message("Defeated!")
		_schedule_end_battle("defeat", 2.5)


func _on_enemy_creature_fainted() -> void:
	if _state == State.RESOLVING:
		return

	# Invalidate any pending turn continuation (e.g. a parry counter killed the
	# enemy mid-enemy-turn) -- the victory path owns the flow from here.
	_turn_seq += 1

	# Save the live HP to the enemy instance so catch math is accurate.
	if _enemy_instance != null and _enemy_creature != null \
			and is_instance_valid(_enemy_creature):
		_enemy_instance.current_hp = _enemy_creature.call("get_current_hp") as float

	if _enemy_creature != null and is_instance_valid(_enemy_creature) \
			and _enemy_creature.has_method("play_faint_anim"):
		var old_enemy: Node3D = _enemy_creature
		_set_state(State.RESOLVING)
		old_enemy.call("play_faint_anim", func() -> void:
			if is_instance_valid(old_enemy):
				old_enemy.queue_free()
			_enemy_creature = null
			_award_exp_then(_finish_victory)
		)
	else:
		_set_state(State.RESOLVING)
		_award_exp_then(_finish_victory)


# Runs queued evolutions (with messages), then shows Victory and ends.
func _finish_victory() -> void:
	_chain_evolution_messages(0, func() -> void:
		_show_message("Victory!")
		_schedule_end_battle("victory", 2.5)
	)


# Sequentially evolves every queued party member with the classic two-beat
# message flow. Modeled on _chain_level_messages.
func _chain_evolution_messages(i: int, on_done: Callable) -> void:
	if i >= _pending_evolutions.size():
		_pending_evolutions.clear()
		on_done.call()
		return

	var idx: int = _pending_evolutions[i]
	if idx < 0 or idx >= player_party.size():
		_chain_evolution_messages(i + 1, on_done)
		return
	var inst: CreatureInstance = player_party[idx]
	if inst == null or not inst.can_evolve():
		_chain_evolution_messages(i + 1, on_done)
		return

	_show_message("What? " + inst.species.species_name + " is evolving!")
	var t: SceneTreeTimer = get_tree().create_timer(1.8)
	t.timeout.connect(func() -> void:
		var names: Dictionary = inst.evolve()
		_show_message(str(names["old_name"]) + " evolved into " + str(names["new_name"]) + "!")
		_update_ui_party()
		var t2: SceneTreeTimer = get_tree().create_timer(1.8)
		t2.timeout.connect(func() -> void:
			_chain_evolution_messages(i + 1, on_done)
		)
	)


func _schedule_end_battle(result: String, delay: float) -> void:
	var timer: SceneTreeTimer = get_tree().create_timer(delay)
	timer.timeout.connect(func() -> void:
		battle_ended.emit(result)
		_cleanup_battle()
	)


# ---------------------------------------------------------------------------
# Overworld KO reward (no battle)
#
# A wild creature fainted to an overworld move. Awards EXP to the lead party
# creature (player_party[0] -- the one the follower represents and that cast the
# move) and returns human-readable log lines: EXP gained, each level-up with the
# new level + any moves learned, and evolution. Stat/UI sync isn't needed since
# there's no live battle creature; the follower refreshes its species on its own
# and is_slot_unlocked() (level-derived) re-exposes new moves on the wheel.
# ---------------------------------------------------------------------------
func award_overworld_ko(defeated_species: SpeciesData, defeated_level: int) -> Array[String]:
	var lines: Array[String] = []
	if player_party.is_empty() or defeated_species == null:
		return lines
	var inst: CreatureInstance = player_party[0]
	if inst == null or inst.species == null:
		return lines

	# Same yield formula as battle (wild, so no trainer 1.5x).
	var total_exp: int = int(floorf(
		float(defeated_species.exp_yield) * float(defeated_level) / 7.0))
	total_exp = maxi(total_exp, 1)
	inst.exp += total_exp
	var nm: String = inst.species.species_name
	lines.append("%s gained %d EXP!" % [nm, total_exp])

	# A big EXP gain can chain several level-ups.
	while inst.can_level_up():
		inst.do_level_up()
		lines.append("%s grew to Lv %d!" % [nm, inst.level])
		if inst.species != null:
			for slot: int in range(4):
				if inst.species.learn_level_for_slot(slot) == inst.level:
					var mv: MoveData = inst.species.get_move(slot)
					var mvn: String = mv.move_name if mv != null else "a new move"
					lines.append("%s learned %s!" % [nm, mvn])
		# Cross the evolve level -> evolve right away (overworld has no battle-end
		# hook to defer to). Name updates for any further level messages.
		if inst.can_evolve():
			var ev: Dictionary = inst.evolve()
			nm = inst.species.species_name
			lines.append("%s evolved into %s!" % [ev["old_name"], ev["new_name"]])

	return lines


# ---------------------------------------------------------------------------
# EXP award system
# ---------------------------------------------------------------------------

# Awards EXP to all participants, then chains level-up messages, then calls
# on_done when all messaging is complete.
func _award_exp_then(on_done: Callable) -> void:
	if _enemy_instance == null or _enemy_instance.species == null \
			or _enemy_instance.species.exp_yield == 0:
		on_done.call()
		return

	# Collect valid (non-fainted... participants keep EXP even if fainted in
	# older games, but here we only award to survivors for simplicity).
	var recipients: Array[int] = []
	for idx: int in _battle_participants:
		if idx < player_party.size() and player_party[idx].current_hp > 0.0:
			recipients.append(idx)

	if recipients.is_empty():
		on_done.call()
		return

	# Authentic yield formula: floor(base_yield * defeated_level / 7)
	# Trainer battles grant 1.5x (classic behavior).
	var base_yield: int   = _enemy_instance.species.exp_yield
	var def_level: int    = _enemy_instance.level
	var total_exp: int    = int(floorf(float(base_yield) * float(def_level) / 7.0))
	if _is_trainer_battle:
		total_exp = int(floorf(float(total_exp) * 1.5))

	# Split evenly among recipients (integer division, remainder discarded).
	var share: int = max(1, total_exp / max(recipients.size(), 1))

	# Apply EXP and collect level-up events to chain as sequential messages.
	# Each element: {name, gained, leveled_up: bool, new_level, learned_slots}
	var events: Array[Dictionary] = []
	for idx: int in recipients:
		var inst: CreatureInstance = player_party[idx]
		var name: String = inst.species.species_name if inst.species != null else "???"
		inst.exp += share
		var ev: Dictionary = {
			"name": name,
			"gained": share,
			"levels": [],  # Array of {new_level, learned_slots: Array[int]}
			"inst_idx": idx
		}
		# Chain level-ups: a large EXP gain can level up multiple times.
		while inst.can_level_up():
			var old_level: int = inst.level
			inst.do_level_up()
			# Find newly unlocked move slots at this new level.
			var learned: Array[int] = []
			if inst.species != null:
				for slot: int in range(4):
					var learn_lv: int = inst.species.learn_level_for_slot(slot)
					if learn_lv == inst.level:
						learned.append(slot)
			ev["levels"].append({"new_level": inst.level, "learned": learned})
			# Crossing the evolve level queues an evolution for battle end.
			if inst.can_evolve() and not _pending_evolutions.has(idx):
				_pending_evolutions.append(idx)
		events.append(ev)

	# Update UI EXP bar for the active creature right away.
	_refresh_exp_ui()

	# Chain all messages sequentially with 1.5 s between each.
	_chain_exp_messages(events, 0, on_done)


func _chain_exp_messages(events: Array[Dictionary], idx: int, on_done: Callable) -> void:
	if idx >= events.size():
		on_done.call()
		return

	var ev: Dictionary  = events[idx]
	var name: String    = ev["name"]
	var gained: int     = ev["gained"]
	var levels: Array   = ev["levels"]
	var inst_idx: int   = ev["inst_idx"]

	_show_message(name + " gained " + str(gained) + " EXP!")

	var delay: float = 1.5
	if levels.is_empty():
		var t: SceneTreeTimer = get_tree().create_timer(delay)
		t.timeout.connect(func() -> void:
			_chain_exp_messages(events, idx + 1, on_done)
		)
	else:
		# Chain level messages with a beat between each.
		_chain_level_messages(name, levels, 0, inst_idx, func() -> void:
			_chain_exp_messages(events, idx + 1, on_done)
		)


func _chain_level_messages(
		creature_name: String,
		levels: Array,
		lv_idx: int,
		inst_idx: int,
		on_done: Callable
) -> void:
	if lv_idx >= levels.size():
		on_done.call()
		return

	var lv_ev: Dictionary  = levels[lv_idx]
	var new_lv: int        = lv_ev["new_level"]
	var learned: Array     = lv_ev["learned"]

	_show_message(creature_name + " grew to Lv " + str(new_lv) + "!")

	# Update UI stats + EXP bar for the active creature.
	if inst_idx == player_active_index:
		_refresh_player_creature_stats()
	_refresh_exp_ui()

	var t: SceneTreeTimer = get_tree().create_timer(1.5)
	t.timeout.connect(func() -> void:
		_chain_learn_messages(creature_name, learned, 0, func() -> void:
			_chain_level_messages(creature_name, levels, lv_idx + 1, inst_idx, on_done)
		)
	)


func _chain_learn_messages(
		creature_name: String,
		learned: Array,
		slot_idx: int,
		on_done: Callable
) -> void:
	if slot_idx >= learned.size():
		on_done.call()
		return

	var slot: int = learned[slot_idx]
	# Get the move name from the active player creature's MoveSet so we always
	# show the correct display name, even if it differs from species move_data.
	var move_name: String = "Move %d" % (slot + 1)
	if _player_creature != null and is_instance_valid(_player_creature):
		var ms: MoveSet = _player_creature.get_node_or_null("MoveSet") as MoveSet
		if ms != null and slot < ms.moves.size() and ms.moves[slot] != null:
			move_name = ms.moves[slot].move_name

	_show_message(creature_name + " learned " + move_name + "!")

	# Unlock the move on the live BattleCreature so it becomes usable immediately.
	if _player_creature != null and is_instance_valid(_player_creature) \
			and _player_creature.has_method("unlock_move_slot"):
		_player_creature.call("unlock_move_slot", slot)

	var t: SceneTreeTimer = get_tree().create_timer(1.8)
	t.timeout.connect(func() -> void:
		_chain_learn_messages(creature_name, learned, slot_idx + 1, on_done)
	)


# Pushes updated HP/EXP ratio to the UI for the currently active player creature.
func _refresh_exp_ui() -> void:
	var ui: Node = _get_battle_ui()
	if ui == null:
		return
	var inst: CreatureInstance = _get_active_player_instance()
	if inst == null:
		return
	var ratio: float = inst.exp_progress_ratio()
	if ui.has_method("update_exp_bar"):
		ui.call("update_exp_bar", ratio)


# Re-applies level-scaled stats to the live BattleCreature node after level-up.
func _refresh_player_creature_stats() -> void:
	if _player_creature == null or not is_instance_valid(_player_creature):
		return
	var inst: CreatureInstance = _get_active_player_instance()
	if inst == null:
		return
	if _player_creature.has_method("apply_instance_stats"):
		_player_creature.call("apply_instance_stats", inst)
	# Sync HP bar
	var ph: HealthComponent = _player_creature.get_node_or_null("HealthComponent") as HealthComponent
	if ph != null:
		ph.initialize(float(inst.calc_max_hp()))
		ph.current_hp = inst.current_hp
		ph.health_changed.emit(ph.current_hp, ph.max_hp)
	# Speed may have changed -- refresh the CTB forecast.
	_push_turn_forecast()


# ---------------------------------------------------------------------------
# Cleanup
# ---------------------------------------------------------------------------

func _cleanup_battle() -> void:
	# Always guarantee time_scale returns to 1.0 regardless of which code path
	# ended the battle (faint, flee, caught, or battle interrupted mid-telegraph).
	_restore_normal_time_scale()

	if is_instance_valid(_input_controller):
		_input_controller.queue_free()
	_input_controller = null
	_ai_controller    = null

	# Sync live HP back to party instances before clearing creatures.
	if _player_creature != null and is_instance_valid(_player_creature):
		player_party[player_active_index].current_hp = \
			_player_creature.call("get_current_hp") as float

	if is_instance_valid(_player_creature):
		_player_creature.queue_free()
	_player_creature = null

	if is_instance_valid(_enemy_creature):
		_enemy_creature.queue_free()
	_enemy_creature = null

	if is_instance_valid(_trainer_node):
		_trainer_node.queue_free()
	_trainer_node = null

	if is_instance_valid(_arena_node):
		_arena_node.queue_free()
	_arena_node = null

	var ui: Node = _get_battle_ui()
	if ui != null:
		ui.set_visible(false)

	# Reset party HP to full (EXP/level are persistent, HP resets between sessions).
	for inst: CreatureInstance in player_party:
		if inst != null:
			inst.current_hp = float(inst.calc_max_hp())

	_pending_enemy_slot    = -1
	_enemy_telegraph_bonus = 0.0
	_defense_consumed      = false
	_player_dodged         = false
	_player_parried        = false
	_incoming_flash_fired  = false
	_parry_cue_fired       = false
	_cam_forward           = Vector3.FORWARD
	_enemy_instance        = null
	_battle_participants.clear()
	_next_act["player"] = 0.0
	_next_act["enemy"]  = 0.0
	_turn_seq += 1
	_pending_evolutions.clear()

	# Release the camera back to following the overworld player.
	_set_camera_focus(null)

	_set_state(State.INACTIVE)
	_set_overworld_player_active(true)
	_world_node = null


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _set_state(new_state: State) -> void:
	_state = new_state
	battle_state_changed.emit(new_state as int)


func _set_overworld_player_active(active: bool) -> void:
	var players: Array = get_tree().get_nodes_in_group("player")
	for p: Node in players:
		p.set_physics_process(active)
		if p is Node3D:
			(p as Node3D).set_visible(active)


# Hides (or restores) every wild creature on the map for the duration of a
# battle. The triggering NPC already hides itself, but other wild Pokemon would
# otherwise linger in the battle backdrop now that the camera frames the arena.
func _set_wild_encounters_hidden(hidden: bool) -> void:
	var nodes: Array = get_tree().get_nodes_in_group("wild_encounter")
	for n: Node in nodes:
		if is_instance_valid(n) and n is Node3D:
			(n as Node3D).set_visible(not hidden)


func _get_active_player_instance() -> CreatureInstance:
	if player_party.is_empty():
		return null
	player_active_index = clampi(player_active_index, 0, player_party.size() - 1)
	return player_party[player_active_index]


# Legacy shim kept for any remaining internal call sites.
func _get_active_player_species() -> SpeciesData:
	var inst: CreatureInstance = _get_active_player_instance()
	return inst.species if inst != null else null


func _get_battle_ui() -> Node:
	var nodes: Array = get_tree().get_nodes_in_group("battle_ui")
	if nodes.is_empty():
		return null
	return nodes[0]


func _show_message(text: String) -> void:
	var ui: Node = _get_battle_ui()
	if ui != null and ui.has_method("show_message"):
		ui.call("show_message", text)


# Called by BattleCreature.receive_attack when type effectiveness is not
# neutral, so the classic battle messages appear.
func report_effectiveness(mult: float, target_species: SpeciesData = null) -> void:
	if _state == State.INACTIVE:
		return
	if mult > 1.0:
		_show_message("It's super effective!")
	elif mult > 0.0 and mult < 1.0:
		_show_message("It's not very effective...")
	elif mult == 0.0:
		var target_name: String = "the target"
		if target_species != null:
			target_name = target_species.species_name
		_show_message("It doesn't affect " + target_name + "...")


func _update_ui_party() -> void:
	var ui: Node = _get_battle_ui()
	if ui == null or not ui.has_method("update_party_display"):
		return
	var hp_ratios: Array[float] = []
	var fainted: Array[bool]    = []
	for i: int in range(player_party.size()):
		var inst: CreatureInstance = player_party[i]
		var max_hp: float = float(inst.calc_max_hp())
		var cur_hp: float = inst.current_hp
		hp_ratios.append(cur_hp / maxf(max_hp, 1.0))
		fainted.append(cur_hp <= 0.0)
	ui.call("update_party_display", hp_ratios, player_active_index, fainted)


func _get_move_name(ms: MoveSet, slot: int) -> String:
	if ms == null or slot < 0 or slot >= ms.moves.size() or ms.moves[slot] == null:
		return "Move %d" % (slot + 1)
	return ms.moves[slot].move_name


# If the enemy creature still has a hitbox/projectile in flight, wait for
# its attack_resolved signal (one-shot, up to 3 s safety cap) before calling
# the callback.  If no hitbox is live, the callback fires immediately.
#
# This prevents the player from regaining control while an enemy projectile
# is still visually traveling across the screen.
func _wait_for_enemy_hitbox_then(callback: Callable) -> void:
	if _enemy_creature == null or not is_instance_valid(_enemy_creature):
		callback.call()
		return
	if not _enemy_creature.has_method("has_pending_hitbox"):
		callback.call()
		return
	if not _enemy_creature.call("has_pending_hitbox") as bool:
		callback.call()
		return

	# Hitbox still live -- wait for it to free itself.
	# Safety cap: if it never frees within 3 s, force the callback anyway.
	# `fired` is shared by both paths so the callback runs exactly once.
	var enemy_ref: Node3D = _enemy_creature
	var fired: Array[bool] = [false]

	var handler: Callable = func() -> void:
		if fired[0]:
			return
		fired[0] = true
		if callback.is_valid():
			callback.call()

	enemy_ref.connect("attack_resolved", handler, CONNECT_ONE_SHOT)

	var safety: SceneTreeTimer = get_tree().create_timer(3.0)
	safety.timeout.connect(func() -> void:
		if fired[0]:
			return
		fired[0] = true
		if is_instance_valid(enemy_ref) \
				and enemy_ref.is_connected("attack_resolved", handler):
			enemy_ref.disconnect("attack_resolved", handler)
		if callback.is_valid():
			callback.call()
	)


# Called (one-shot) when the player's hitbox/projectile exits the scene tree.
# Adds a short feedback beat so the hit flash has time to read, then advances.
func _on_player_attack_resolved() -> void:
	if _state != State.PLAYER_ATTACK_ANIM:
		return
	# 0.45 s beat: gives the red-flash squash animation time to complete.
	var beat: SceneTreeTimer = get_tree().create_timer(0.45)
	beat.timeout.connect(func() -> void:
		if _state == State.PLAYER_ATTACK_ANIM:
			_advance_timeline()
	)


# Rotates a Node3D to face a target position, ignoring Y (ground plane only).
func _face_toward(node: Node3D, target_pos: Vector3) -> void:
	if node == null or not is_instance_valid(node):
		return
	var from: Vector3 = Vector3(node.global_position.x, 0.0, node.global_position.z)
	var to: Vector3   = Vector3(target_pos.x, 0.0, target_pos.z)
	var dir: Vector3  = to - from
	if dir.length_squared() < 0.001:
		return
	var look_target: Vector3 = Vector3(target_pos.x, node.global_position.y, target_pos.z)
	node.look_at(look_target, Vector3.UP)


# Repositions the trainer node to the camera-near side of the arena.
# Converts _cam_forward to a circle angle and sets the trainer's _angle.
# Called once after _trainer_node.call("setup", ...) so it overrides the
# hardcoded PI angle that TrainerBattle.setup() uses.
func _place_trainer_camera_near() -> void:
	if _trainer_node == null or not is_instance_valid(_trainer_node):
		return
	# _cam_forward points from center toward camera (player side).
	# Convert to circle angle: angle = atan2(forward.x, forward.z)
	var angle: float = atan2(_cam_forward.x, _cam_forward.z)
	_trainer_node.set("_angle", angle)
	var orbit_radius: float = _trainer_node.get("_orbit_radius") as float
	_trainer_node.global_position = Vector3(
		_arena_center.x + cos(angle) * orbit_radius,
		0.0,
		_arena_center.z + sin(angle) * orbit_radius
	)
