extends SceneTree

# Throwaway smoke test for the data layer + damage math.
# Run: godot --headless --script res://tests/smoke_data_test.gd

func _init() -> void:
	var failures: int = 0

	var treecko: SpeciesData  = load("res://resources/species/treecko.tres")
	var torchic: SpeciesData  = load("res://resources/species/torchic.tres")
	var swampert: SpeciesData = load("res://resources/species/swampert.tres")
	var sceptile: SpeciesData = load("res://resources/species/sceptile.tres")

	# --- Stats at L5 (modern formula, IV=EV=0) -------------------------------
	var t5: CreatureInstance = CreatureInstance.make(treecko, 5)
	print("Treecko L5  HP=%d Atk=%d Def=%d SpA=%d SpD=%d Spe=%d" % [
		t5.calc_max_hp(), t5.calc_attack(), t5.calc_defense(),
		t5.calc_sp_attack(), t5.calc_sp_defense(), t5.calc_speed()])
	# HP = floor(2*40*5/100) + 5 + 10 = 4 + 15 = 19
	if t5.calc_max_hp() != 19: print("FAIL: treecko L5 HP"); failures += 1
	# Spe = floor(2*70*5/100) + 5 = 7 + 5 = 12
	if t5.calc_speed() != 12: print("FAIL: treecko L5 Spe"); failures += 1

	# --- Type chart ----------------------------------------------------------
	var grass_vs_swampert: float = TypeChart.effectiveness(
		TypeChart.Type.GRASS, swampert.type_1, swampert.type_2)
	print("Grass vs Water/Ground = %f" % grass_vs_swampert)
	if grass_vs_swampert != 4.0: print("FAIL: grass vs swampert should be 4x"); failures += 1
	var ground_vs_torchic: float = TypeChart.effectiveness(
		TypeChart.Type.GROUND, torchic.type_1, torchic.type_2)
	if ground_vs_torchic != 2.0: print("FAIL: ground vs fire should be 2x"); failures += 1

	# --- Damage formula: Treecko L5 Absorb (Grass Sp 20) vs Torchic L5 -------
	var absorb: MoveData = load("res://resources/moves/absorb.tres")
	var packet: DamagePacket = DamagePacket.make(
		absorb, 5, t5.calc_attack(), t5.calc_sp_attack(), treecko.type_1, treecko.type_2)
	var tor5: CreatureInstance = CreatureInstance.make(torchic, 5)
	var result: Dictionary = DamageCalc.compute(
		packet, tor5.calc_defense(), tor5.calc_sp_defense(), torchic.type_1, torchic.type_2)
	# base: floor(2*5/5+2)=4; floor(4*20*11/10)=88; floor(88/50)+2 = 3
	# STAB: floor(3*1.5)=4; fire resists grass 0.5: floor(4*0.5)=2
	print("Absorb dmg vs Torchic = %s (mult %s)" % [result["damage"], result["type_mult"]])
	if result["type_mult"] != 0.5: print("FAIL: absorb vs fire mult"); failures += 1
	if result["damage"] != 2.0: print("FAIL: absorb dmg expected 2"); failures += 1

	# --- Evolution -----------------------------------------------------------
	var ev: CreatureInstance = CreatureInstance.make(treecko, 16)
	ev.current_hp = float(ev.calc_max_hp()) * 0.5
	if not ev.can_evolve(): print("FAIL: treecko L16 should evolve"); failures += 1
	var names: Dictionary = ev.evolve()
	print("Evolved: %s -> %s, HP %d/%d" % [
		names["old_name"], names["new_name"], int(ev.current_hp), ev.calc_max_hp()])
	if ev.species.species_name != "Grovyle": print("FAIL: evolve target"); failures += 1
	var ratio: float = ev.current_hp / float(ev.calc_max_hp())
	if absf(ratio - 0.5) > 0.03: print("FAIL: HP ratio not preserved"); failures += 1
	# Chain: Grovyle should evolve at 36 into Sceptile
	if ev.species.evolves_into != sceptile: print("FAIL: grovyle -> sceptile chain"); failures += 1

	# --- Medium Slow EXP curve -----------------------------------------------
	# L5: 1.2*125 - 15*25 + 500 - 140 = 150 - 375 + 360 = 135
	if treecko.exp_at_level(5) != 135: print("FAIL: medium slow L5 exp = %d" % treecko.exp_at_level(5)); failures += 1
	if treecko.exp_at_level(1) != 0: print("FAIL: medium slow L1 should clamp to 0"); failures += 1

	# --- Learnset gates --------------------------------------------------------
	if treecko.is_slot_unlocked(3, 12): print("FAIL: mega drain locked until 13"); failures += 1
	if not treecko.is_slot_unlocked(3, 13): print("FAIL: mega drain unlocks at 13"); failures += 1

	if failures == 0:
		print("ALL SMOKE TESTS PASSED")
	else:
		print("%d SMOKE TEST FAILURES" % failures)
	quit(1 if failures > 0 else 0)
