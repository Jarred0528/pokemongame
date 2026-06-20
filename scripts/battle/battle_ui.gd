class_name BattleUI
extends CanvasLayer

# ---------------------------------------------------------------------------
# BattleUI -- in-battle HUD with classic Pokémon-style command menu.
#
# MENU STRUCTURE
# ==============
#   Root menu (bottom-right, 2x2 grid):
#     [BATTLE]  [BAG ]
#     [PKMN  ]  [RUN ]
#
#   BATTLE submenu (replaces root):
#     Lists 4 moves.  Greyed out + cooldown count when on cooldown.
#     Keys 1-4 quick-select. Arrow/WASD navigate. Enter/E confirm. Esc back.
#
#   PKMN submenu:
#     Lists party members with name + HP. Active and fainted are not
#     selectable. Arrow up/down navigate. Enter/E confirm. Esc back.
#
#   BAG submenu:
#     "No items." label. Only Esc / Back available.
#
# NAVIGATION RULES
# ================
#   Arrow keys  = navigate (ui_up / ui_down / ui_left / ui_right, Godot built-in).
#   Enter       = confirm  (ui_accept, Godot built-in).
#   E           = confirm  (battle_interact action).
#   Esc         = back     (ui_cancel, Godot built-in).
#   Mouse click = direct selection on any visible button.
#   1-4         = quick-select move in BATTLE submenu.
#   C           = Poke Ball throw shortcut in wild battles (unchanged).
#
# The menu is only interactive during PLAYER_CHOICE state.
# All enemy-turn defense UI (TelegraphBar, DefensePrompt, DefenseResultLabel)
# is untouched during the enemy turn.
#
# NODE PATHS (must match battle_ui.tscn)
# =======================================
#   HP panels:     $PlayerHPPanel/VBox/{NameLabel,HPBar}
#                  $EnemyHPPanel/VBox/{NameLabel,HPBar}
#   Turn/defense:  $TurnLabel  $TelegraphBar  $DefensePrompt  $DefenseResultLabel
#   Party strip:   $PartyPanel/HBox
#   Message:       $StateLabel
#   Root menu:     $CommandMenu        (PanelContainer, 2x2 GridContainer inside)
#     buttons:     $CommandMenu/Grid/{BtnBattle,BtnBag,BtnPkmn,BtnRun}
#   Submenus:      $BattleSubmenu      (PanelContainer, VBox inside)
#                  $PkmnSubmenu        (PanelContainer, VBox inside)
#                  $BagSubmenu         (PanelContainer, VBox inside)
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Internal menu state enum
# ---------------------------------------------------------------------------
enum MenuState { HIDDEN, ROOT, BATTLE, PKMN, BAG }

# ---------------------------------------------------------------------------
# Timing constants (unchanged)
# ---------------------------------------------------------------------------
const MESSAGE_DURATION: float = 2.5
const RESULT_DURATION: float  = 1.0

# ---------------------------------------------------------------------------
# Static layout constants
# ---------------------------------------------------------------------------
# Root menu root-option count (always 4)
const ROOT_OPTION_COUNT: int = 4
# Root option indices
const ROOT_BATTLE: int = 0
const ROOT_BAG:    int = 1
const ROOT_PKMN:   int = 2
const ROOT_RUN:    int = 3

# ---------------------------------------------------------------------------
# @onready references -- HP/defense panels
# ---------------------------------------------------------------------------
@onready var _player_name:   Label       = $PlayerHPPanel/VBox/NameLabel
@onready var _player_lv:     Label       = $PlayerHPPanel/VBox/LvLabel
@onready var _player_bar:    ProgressBar = $PlayerHPPanel/VBox/HPBar
@onready var _player_exp:    ProgressBar = $PlayerHPPanel/VBox/ExpBar
@onready var _enemy_name:    Label       = $EnemyHPPanel/VBox/NameLabel
@onready var _enemy_lv:      Label       = $EnemyHPPanel/VBox/LvLabel
@onready var _enemy_bar:     ProgressBar = $EnemyHPPanel/VBox/HPBar
@onready var _state_label:   Label       = $StateLabel
@onready var _party_hbox:    Node        = $PartyPanel/HBox

# Turn indicator and defense UI
@onready var _turn_label:     Label       = $TurnLabel
@onready var _defense_prompt: Label       = $DefensePrompt
@onready var _defense_result: Label       = $DefenseResultLabel
@onready var _telegraph_bar:  ProgressBar = $TelegraphBar

# ---------------------------------------------------------------------------
# @onready references -- Command menus
# ---------------------------------------------------------------------------
@onready var _command_menu:    Control = $CommandMenu
@onready var _battle_submenu:  Control = $BattleSubmenu
@onready var _pkmn_submenu:    Control = $PkmnSubmenu
@onready var _bag_submenu:     Control = $BagSubmenu

# Root grid buttons
@onready var _btn_battle: Button = $CommandMenu/Grid/BtnBattle
@onready var _btn_bag:    Button = $CommandMenu/Grid/BtnBag
@onready var _btn_pkmn:   Button = $CommandMenu/Grid/BtnPkmn
@onready var _btn_run:    Button = $CommandMenu/Grid/BtnRun

# Battle submenu inner VBox (populated at runtime)
@onready var _battle_vbox: VBoxContainer = $BattleSubmenu/VBox
# PKMN submenu inner VBox (populated at runtime)
@onready var _pkmn_vbox:   VBoxContainer = $PkmnSubmenu/VBox
# Bag submenu label
@onready var _bag_vbox:    VBoxContainer = $BagSubmenu/VBox

# ---------------------------------------------------------------------------
# Runtime state
# ---------------------------------------------------------------------------
var _menu_state: MenuState = MenuState.HIDDEN
var _cursor:     int       = 0         # Active selection index in current menu
var _move_buttons:  Array[Button]  = []   # Built in _open_battle_submenu
var _party_buttons: Array[Button]  = []   # Built in _open_pkmn_submenu

var _player_move_set: MoveSet              = null
var _cached_party:    Array[CreatureInstance] = []
var _cached_party_hp: Array[float]          = []   # Ratios [0..1] per slot, updated by BattleManager
var _exp_tween: Tween = null

var _message_timer: float = 0.0
var _result_timer:  float = 0.0

# Timing markers drawn over the telegraph bar so the player can see exactly when
# the dodge (wide) and parry (narrow) windows open. Created lazily, repositioned
# per attack from the move's cast_time. See _position_telegraph_markers.
var _dodge_marker: ColorRect = null
var _parry_marker: ColorRect = null

# BAG submenu runtime state
var _bag_buttons:       Array[Button] = []   # Item row buttons + Back
# When true the BAG submenu is showing the party picker for Rare Candy.
var _bag_candy_picking: bool          = false
var _bag_candy_buttons: Array[Button] = []   # Party buttons while candy-picking

# Party indicator strip (unchanged)
var _party_slots: Array[ColorRect] = []

# CTB turn-queue timeline (built at runtime in _ready; top-center).
# Chip 0 = the turn that just popped (acting now), rest = forecast.
var _turn_queue_panel: PanelContainer = null
var _turn_queue_hbox:  HBoxContainer  = null


# ---------------------------------------------------------------------------
# _ready
# ---------------------------------------------------------------------------
func _ready() -> void:
	add_to_group("battle_ui")
	visible = false

	# Connect root buttons
	if _btn_battle != null:
		_btn_battle.pressed.connect(_on_root_pressed.bind(ROOT_BATTLE))
	if _btn_bag != null:
		_btn_bag.pressed.connect(_on_root_pressed.bind(ROOT_BAG))
	if _btn_pkmn != null:
		_btn_pkmn.pressed.connect(_on_root_pressed.bind(ROOT_PKMN))
	if _btn_run != null:
		_btn_run.pressed.connect(_on_root_pressed.bind(ROOT_RUN))

	_hide_all_menus()
	_build_turn_queue_panel()

	if BattleManager != null:
		BattleManager.battle_state_changed.connect(_on_state_changed)


# ---------------------------------------------------------------------------
# CTB turn-queue timeline
# ---------------------------------------------------------------------------
func _build_turn_queue_panel() -> void:
	_turn_queue_panel = PanelContainer.new()
	_turn_queue_panel.name = "TurnQueue"
	# Anchor top-center; grows symmetrically as chips are added.
	_turn_queue_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_turn_queue_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_turn_queue_panel.position = Vector2(0, 8)
	_turn_queue_panel.visible = false
	add_child(_turn_queue_panel)

	_turn_queue_hbox = HBoxContainer.new()
	_turn_queue_hbox.add_theme_constant_override("separation", 6)
	_turn_queue_panel.add_child(_turn_queue_hbox)


# Called by BattleManager._push_turn_forecast after every timeline pop.
# entries: Array of {side: "player"|"enemy", name: String, color: Color}
func update_turn_queue(entries: Array) -> void:
	if _turn_queue_hbox == null:
		return
	for child: Node in _turn_queue_hbox.get_children():
		child.queue_free()

	for i: int in range(entries.size()):
		var entry: Dictionary = entries[i]
		var is_player: bool = entry.get("side", "") == "player"

		var chip: PanelContainer = PanelContainer.new()
		var style: StyleBoxFlat = StyleBoxFlat.new()
		style.bg_color = (entry.get("color", Color(0.5, 0.5, 0.5)) as Color).darkened(0.15)
		style.set_corner_radius_all(4)
		# Player chips get a bright outline so sides read instantly.
		style.set_border_width_all(2)
		style.border_color = Color(1.0, 1.0, 0.85, 1.0) if is_player \
		                   else Color(0.15, 0.15, 0.15, 1.0)
		chip.add_theme_stylebox_override("panel", style)

		var lbl: Label = Label.new()
		var display: String = str(entry.get("name", "?"))
		lbl.text = display.substr(0, 1)
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
		lbl.custom_minimum_size  = Vector2(26, 26)
		lbl.tooltip_text = display
		chip.add_child(lbl)

		# The first chip is the acting turn -- larger and full opacity; the
		# forecast fades slightly toward the future.
		if i == 0:
			chip.custom_minimum_size = Vector2(34, 34)
		else:
			chip.modulate = Color(1, 1, 1, clampf(1.0 - float(i) * 0.09, 0.45, 1.0))

		_turn_queue_hbox.add_child(chip)

	_turn_queue_panel.visible = entries.size() > 0


func _hide_turn_queue() -> void:
	if _turn_queue_panel != null:
		_turn_queue_panel.visible = false


# ---------------------------------------------------------------------------
# Battle setup (called by BattleManager._do_spawn_battle)
# ---------------------------------------------------------------------------
func setup_battle(player_creature: Node3D, enemy_creature: Node3D) -> void:
	_player_move_set = null

	var ph: HealthComponent = \
		player_creature.get_node_or_null("HealthComponent") as HealthComponent
	if ph != null:
		if not ph.health_changed.is_connected(_on_player_health_changed):
			ph.health_changed.connect(_on_player_health_changed)
		_player_bar.max_value = ph.max_hp
		_player_bar.value     = ph.current_hp
		_player_bar.modulate  = _hp_color(ph.get_hp_ratio())

	# Player name + level
	if player_creature.has_method("get_species"):
		var sp: SpeciesData = player_creature.call("get_species") as SpeciesData
		if sp != null:
			_player_name.text = sp.species_name

	# Show level from the active CreatureInstance
	var active_inst: CreatureInstance = BattleManager._get_active_player_instance()
	if _player_lv != null:
		if active_inst != null:
			_player_lv.text    = "Lv %d" % active_inst.level
			_player_lv.visible = true
		else:
			_player_lv.visible = false

	# Initialise EXP bar
	if _player_exp != null:
		_player_exp.min_value = 0.0
		_player_exp.max_value = 1.0
		if active_inst != null:
			_player_exp.value = active_inst.exp_progress_ratio()
		else:
			_player_exp.value = 0.0
		_player_exp.visible = true

	_player_move_set = player_creature.get_node_or_null("MoveSet") as MoveSet

	var eh: HealthComponent = \
		enemy_creature.get_node_or_null("HealthComponent") as HealthComponent
	if eh != null:
		if not eh.health_changed.is_connected(_on_enemy_health_changed):
			eh.health_changed.connect(_on_enemy_health_changed)
		_enemy_bar.max_value = eh.max_hp
		_enemy_bar.value     = eh.current_hp
		_enemy_bar.modulate  = _hp_color(eh.get_hp_ratio())

	# Enemy name + level
	if enemy_creature.has_method("get_species"):
		var sp: SpeciesData = enemy_creature.call("get_species") as SpeciesData
		if sp != null:
			_enemy_name.text = sp.species_name

	if _enemy_lv != null:
		if BattleManager._enemy_instance != null:
			_enemy_lv.text    = "Lv %d" % BattleManager._enemy_instance.level
			_enemy_lv.visible = true
		else:
			_enemy_lv.visible = false

	_state_label.text    = ""
	_state_label.visible = false
	_set_defense_ui_visible(false)
	_set_turn_label("")
	_hide_all_menus()
	_hide_turn_queue()


# ---------------------------------------------------------------------------
# Party strip (unchanged visual logic)
# ---------------------------------------------------------------------------
func setup_party(party: Array[CreatureInstance], active_index: int) -> void:
	for cr: ColorRect in _party_slots:
		if is_instance_valid(cr):
			cr.queue_free()
	_party_slots.clear()

	_cached_party = party.duplicate()

	if _party_hbox == null:
		return

	for i: int in range(party.size()):
		var inst: CreatureInstance = party[i]
		var slot: ColorRect = ColorRect.new()
		slot.name = "PartySlot%d" % i
		slot.custom_minimum_size = Vector2(28, 28)
		slot.color = inst.species.body_color \
			if inst != null and inst.species != null else Color(0.4, 0.4, 0.4, 1)
		_party_hbox.add_child(slot)
		_party_slots.append(slot)

	_highlight_active_slot(active_index, [])


func update_party_display(
		hp_ratios: Array[float],
		active_index: int,
		fainted_mask: Array[bool]
) -> void:
	_cached_party_hp = hp_ratios.duplicate()

	for i: int in range(_party_slots.size()):
		var slot: ColorRect = _party_slots[i]
		if not is_instance_valid(slot):
			continue
		var is_fainted: bool = i < fainted_mask.size() and fainted_mask[i]
		var ratio: float     = hp_ratios[i] if i < hp_ratios.size() else 1.0
		slot.color = Color(0.22, 0.22, 0.22, 1.0) if is_fainted else _hp_color(ratio)

	_highlight_active_slot(active_index, fainted_mask)

	# If the PKMN submenu is open, refresh its button states
	if _menu_state == MenuState.PKMN:
		_refresh_pkmn_buttons(active_index, fainted_mask)


func _highlight_active_slot(active_index: int, fainted_mask: Array[bool]) -> void:
	for i: int in range(_party_slots.size()):
		var slot: ColorRect = _party_slots[i]
		if not is_instance_valid(slot):
			continue
		slot.self_modulate = Color(1.4, 1.4, 1.4, 1.0) if i == active_index \
		                   else Color(0.7, 0.7, 0.7, 1.0)


# ---------------------------------------------------------------------------
# Enemy turn defense UI (unchanged)
# ---------------------------------------------------------------------------
func show_enemy_telegraph(move_name: String, cast_time: float = 0.8) -> void:
	_set_turn_label("Enemy uses " + move_name + "!")
	_defense_result.text    = ""
	_defense_result.visible = false
	# Name what each option does, not just the key: dodge avoids, parry counters.
	# The precise-timing nuance of parry is taught by its separate, later cue.
	_defense_prompt.text     = "[SPACE] Dodge      [F] Parry = counter!"
	_defense_prompt.modulate = Color(1, 1, 1, 1)
	_defense_prompt.visible  = true
	if _telegraph_bar != null:
		_telegraph_bar.value    = 1.0
		_telegraph_bar.modulate = Color(1.0, 0.95, 0.5, 1.0)   # Start warm-yellow
		_telegraph_bar.visible  = true
		_position_telegraph_markers(cast_time)


func update_telegraph_bar(ratio: float) -> void:
	if _telegraph_bar == null:
		return
	_telegraph_bar.value = ratio
	# Color shift: green-ish white at ratio=1.0, yellow around 0.35,
	# bright red below 0.35 to signal the imminent impact window.
	if ratio > 0.35:
		# Interpolate from white-yellow (far from impact) to orange-yellow (near)
		var t: float = 1.0 - ((ratio - 0.35) / 0.65)   # 0 at ratio=1, 1 at ratio=0.35
		_telegraph_bar.modulate = Color(1.0, 1.0 - t * 0.25, 0.3, 1.0)
	else:
		# Red zone: solid bright red so the player knows impact is imminent
		_telegraph_bar.modulate = Color(1.0, 0.15, 0.08, 1.0)


# Called by BattleManager the moment the (wide) dodge window opens.
func show_dodge_now() -> void:
	if _defense_prompt == null:
		return
	_defense_prompt.text    = "DODGE!  [SPACE]"
	_defense_prompt.visible = true
	# Flashing orange/white pulse so it reads instantly even in slow-mo.
	var tw: Tween = _defense_prompt.create_tween().set_loops(4)
	tw.tween_property(_defense_prompt, "modulate", Color(1.0, 0.55, 0.1, 1.0), 0.08)
	tw.tween_property(_defense_prompt, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.08)


# Called by BattleManager the moment the tighter parry window opens (nested just
# before impact). Cyan to match the parry flash, so the player learns this is the
# precise, higher-reward beat.
func show_parry_now() -> void:
	if _defense_prompt == null:
		return
	_defense_prompt.text    = "PARRY!  [F]"
	_defense_prompt.visible = true
	var tw: Tween = _defense_prompt.create_tween().set_loops(3)
	tw.tween_property(_defense_prompt, "modulate", Color(0.4, 1.0, 1.0, 1.0), 0.06)
	tw.tween_property(_defense_prompt, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.06)


func hide_telegraph() -> void:
	if _telegraph_bar != null:
		_telegraph_bar.visible = false
	if _defense_prompt != null:
		_defense_prompt.visible = false
		_defense_prompt.modulate = Color(1.0, 1.0, 1.0, 1.0)


# ---------------------------------------------------------------------------
# Telegraph-bar timing markers
#
# The bar drains from full (1.0) to empty (0.0 = impact). A defense window opens
# when the remaining time equals its "before" constant, i.e. at bar ratio
# window_before / cast_time. Placing a vertical marker there means: "act as the
# bar drains down to this line." The parry line sits closer to empty than the
# dodge line, showing the player that parry is the later, tighter window.
# ---------------------------------------------------------------------------
func _ensure_telegraph_markers() -> void:
	if _telegraph_bar == null:
		return
	if _dodge_marker == null or not is_instance_valid(_dodge_marker):
		_dodge_marker = ColorRect.new()
		_dodge_marker.color = Color(1.0, 0.6, 0.1, 0.95)        # orange = dodge line
		_dodge_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dodge_marker.z_index = 1
		_telegraph_bar.add_child(_dodge_marker)
	if _parry_marker == null or not is_instance_valid(_parry_marker):
		_parry_marker = ColorRect.new()
		_parry_marker.color = Color(0.4, 1.0, 1.0, 0.95)        # cyan = parry line
		_parry_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_parry_marker.z_index = 2
		_telegraph_bar.add_child(_parry_marker)


func _position_telegraph_markers(cast_time: float) -> void:
	_ensure_telegraph_markers()
	if _telegraph_bar == null or cast_time <= 0.0:
		return
	var bar_w: float = _telegraph_bar.size.x
	var bar_h: float = _telegraph_bar.size.y
	# Window-open ratios on the draining bar.
	var dodge_ratio: float = clampf(BattleManager.DODGE_WINDOW_BEFORE / cast_time, 0.0, 1.0)
	var parry_ratio: float = clampf(BattleManager.PARRY_WINDOW_BEFORE / cast_time, 0.0, 1.0)
	if _dodge_marker != null:
		_dodge_marker.size     = Vector2(3.0, bar_h)
		_dodge_marker.position = Vector2(dodge_ratio * bar_w - 1.5, 0.0)
	if _parry_marker != null:
		_parry_marker.size     = Vector2(3.0, bar_h)
		_parry_marker.position = Vector2(parry_ratio * bar_w - 1.5, 0.0)


# ---------------------------------------------------------------------------
# EXP bar update (called by BattleManager after awarding EXP)
# ---------------------------------------------------------------------------
func update_exp_bar(ratio: float) -> void:
	if _player_exp == null:
		return
	# Kill any previous tween so they don't stack.
	if _exp_tween != null and _exp_tween.is_running():
		_exp_tween.kill()
	# If the ratio wraps (level up: old value > new value), snap to 1 first,
	# then on the next call it will animate up from 0 to the new ratio.
	var current: float = _player_exp.value
	if ratio < current - 0.001:
		# Level-up wrap: snap bar to full, then on the NEXT call it tweens up.
		_player_exp.value = 1.0
	_exp_tween = create_tween()
	_exp_tween.tween_property(_player_exp, "value", clampf(ratio, 0.0, 1.0), 0.6) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

	# Also update the Lv label in case a level-up just happened.
	var inst: CreatureInstance = BattleManager._get_active_player_instance()
	if inst != null and _player_lv != null:
		_player_lv.text    = "Lv %d" % inst.level
		_player_lv.visible = true


func show_defense_result(text: String) -> void:
	if _defense_result == null:
		return
	_defense_result.text    = text
	_defense_result.visible = true
	_result_timer           = RESULT_DURATION


# ---------------------------------------------------------------------------
# Player choice phase -- called by BattleManager via _show_choice_prompt
# ---------------------------------------------------------------------------
func show_player_choice() -> void:
	_set_defense_ui_visible(false)
	_set_turn_label("")
	_open_root_menu()


# ---------------------------------------------------------------------------
# ROOT menu
# ---------------------------------------------------------------------------
func _open_root_menu() -> void:
	_menu_state = MenuState.ROOT
	_cursor     = 0
	_command_menu.visible   = true
	_battle_submenu.visible = false
	_pkmn_submenu.visible   = false
	_bag_submenu.visible    = false
	_refresh_root_highlight()


func _refresh_root_highlight() -> void:
	# Map cursor index to button order: 0=BATTLE,1=BAG,2=PKMN,3=RUN
	var btns: Array[Button] = [_btn_battle, _btn_bag, _btn_pkmn, _btn_run]
	for i: int in range(btns.size()):
		var b: Button = btns[i]
		if b == null:
			continue
		b.button_pressed = false   # not a toggle; just color feedback
		# Use modulate to tint the selected button
		b.modulate = Color(1.5, 1.5, 0.4, 1.0) if i == _cursor else Color(1, 1, 1, 1)


func _on_root_pressed(option: int) -> void:
	if _menu_state != MenuState.ROOT:
		return
	if BattleManager.get_state() != BattleManager.State.PLAYER_CHOICE:
		return
	_confirm_root(option)


func _confirm_root(option: int) -> void:
	match option:
		ROOT_BATTLE:
			_open_battle_submenu()
		ROOT_BAG:
			_open_bag_submenu()
		ROOT_PKMN:
			_open_pkmn_submenu()
		ROOT_RUN:
			_hide_all_menus()
			BattleManager.player_attempt_run()


# ---------------------------------------------------------------------------
# BATTLE submenu
# ---------------------------------------------------------------------------
func _open_battle_submenu() -> void:
	_menu_state = MenuState.BATTLE
	_cursor     = 0
	_command_menu.visible   = false
	_battle_submenu.visible = true
	_pkmn_submenu.visible   = false
	_bag_submenu.visible    = false

	# Clear old buttons
	for b: Button in _move_buttons:
		if is_instance_valid(b):
			b.queue_free()
	_move_buttons.clear()

	if _battle_vbox == null:
		return

	# Build one Button per move slot
	for i: int in range(4):
		var btn: Button = Button.new()
		_battle_vbox.add_child(btn)
		_move_buttons.append(btn)

		var move_name: String = "---"
		var available: bool   = false
		var cd_turns:  int    = 0
		var move_info: String = ""
		var type_col: Color   = Color(1, 1, 1, 1)

		if _player_move_set != null and i < _player_move_set.moves.size():
			var move: MoveData = _player_move_set.moves[i]
			if move != null:
				move_name = move.move_name
				cd_turns  = _player_move_set.get_turn_cooldown(i)
				available = _player_move_set.is_available(i)
				type_col  = TypeChart.type_color(move.move_type)
				var cat_tag: String
				match move.category:
					MoveData.Category.PHYSICAL: cat_tag = "Ph"
					MoveData.Category.SPECIAL:  cat_tag = "Sp"
					_:                          cat_tag = "St"
				if move.base_power > 0:
					move_info = "  [%s/%s %d]" % [
						TypeChart.type_abbrev(move.move_type), cat_tag, move.base_power]
				else:
					move_info = "  [%s/%s]" % [TypeChart.type_abbrev(move.move_type), cat_tag]

		var label_text: String = "(%d) %s%s" % [i + 1, move_name, move_info]
		if cd_turns > 0:
			label_text += "  [%d]" % cd_turns
		btn.text     = label_text
		btn.disabled = not available
		# Blend the type color into the button text so move types read at a glance.
		btn.add_theme_color_override("font_color", type_col.lightened(0.35))
		btn.modulate = Color(1, 1, 1, 1) if available else Color(0.5, 0.5, 0.5, 1)

		var captured_slot: int = i
		btn.pressed.connect(func() -> void:
			_on_move_pressed(captured_slot)
		)

	# Back button -- always the last entry; never disabled; never a move slot.
	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	_battle_vbox.add_child(back_btn)
	_move_buttons.append(back_btn)
	back_btn.pressed.connect(_open_root_menu)

	_refresh_battle_highlight()


func _refresh_battle_highlight() -> void:
	# _move_buttons contains 4 move slots + 1 Back button at the end.
	var back_idx: int = _move_buttons.size() - 1
	for i: int in range(_move_buttons.size()):
		var b: Button = _move_buttons[i]
		if not is_instance_valid(b):
			continue
		var is_selected: bool = i == _cursor
		if i == back_idx:
			# Back button: always enabled; highlight yellow when selected, white otherwise.
			b.modulate = Color(1.5, 1.5, 0.4, 1.0) if is_selected else Color(1, 1, 1, 1)
		elif b.disabled:
			b.modulate = Color(0.5, 0.5, 0.5, 1.0)
		else:
			b.modulate = Color(1.5, 1.5, 0.4, 1.0) if is_selected else Color(1, 1, 1, 1)


func _on_move_pressed(slot: int) -> void:
	if _menu_state != MenuState.BATTLE:
		return
	if BattleManager.get_state() != BattleManager.State.PLAYER_CHOICE:
		return
	if _player_move_set != null and not _player_move_set.is_available(slot):
		show_message(_get_move_display_name(slot) + " is not ready!")
		return
	_hide_all_menus()
	BattleManager.player_use_move(slot)


func _get_move_display_name(slot: int) -> String:
	if _player_move_set == null or slot < 0 or slot >= _player_move_set.moves.size():
		return "Move %d" % (slot + 1)
	var m: MoveData = _player_move_set.moves[slot]
	return m.move_name if m != null else ("Move %d" % (slot + 1))


# ---------------------------------------------------------------------------
# PKMN submenu
# ---------------------------------------------------------------------------
func _open_pkmn_submenu() -> void:
	_menu_state = MenuState.PKMN
	_cursor     = 0
	_command_menu.visible   = false
	_battle_submenu.visible = false
	_pkmn_submenu.visible   = true
	_bag_submenu.visible    = false

	_build_pkmn_buttons()


func _build_pkmn_buttons() -> void:
	for b: Button in _party_buttons:
		if is_instance_valid(b):
			b.queue_free()
	_party_buttons.clear()

	if _pkmn_vbox == null:
		return

	var active_idx: int              = BattleManager.player_active_index
	var party: Array[CreatureInstance] = BattleManager.player_party

	for i: int in range(party.size()):
		var inst: CreatureInstance = party[i]
		if inst == null or inst.species == null:
			continue

		var btn: Button     = Button.new()
		var max_hp: float   = float(inst.calc_max_hp())
		var cur_hp: float   = inst.current_hp
		var hp_ratio: float = cur_hp / maxf(max_hp, 1.0)
		var fainted: bool   = cur_hp <= 0.0
		var is_active: bool = i == active_idx

		var label: String
		if fainted:
			label = "%s  Lv%d  [FAINTED]" % [inst.species.species_name, inst.level]
		elif is_active:
			label = "%s  Lv%d  HP: %d/%d  (active)" % [
				inst.species.species_name, inst.level, int(cur_hp), int(max_hp)]
		else:
			label = "%s  Lv%d  HP: %d/%d" % [
				inst.species.species_name, inst.level, int(cur_hp), int(max_hp)]

		btn.text     = label
		btn.disabled = fainted or is_active

		btn.modulate = Color(0.45, 0.45, 0.45, 1.0) if fainted \
		            else (Color(0.7, 0.7, 0.7, 1.0) if is_active else Color(1, 1, 1, 1))

		_pkmn_vbox.add_child(btn)
		_party_buttons.append(btn)

		var captured_i: int = i
		btn.pressed.connect(func() -> void:
			_on_pkmn_pressed(captured_i)
		)

	# Back button -- always the last entry; never disabled.
	var pkmn_back: Button = Button.new()
	pkmn_back.text = "Back"
	_pkmn_vbox.add_child(pkmn_back)
	_party_buttons.append(pkmn_back)
	pkmn_back.pressed.connect(_open_root_menu)

	_refresh_pkmn_highlight()


func _refresh_pkmn_buttons(active_index: int, fainted_mask: Array[bool]) -> void:
	var party: Array[CreatureInstance] = BattleManager.player_party
	for i: int in range(_party_buttons.size()):
		if i >= party.size():
			break
		var inst: CreatureInstance = party[i]
		if inst == null or inst.species == null:
			continue
		var max_hp: float   = float(inst.calc_max_hp())
		var cur_hp: float   = inst.current_hp
		var fainted: bool   = i < fainted_mask.size() and fainted_mask[i]
		var is_active: bool = i == active_index

		var b: Button = _party_buttons[i]
		if not is_instance_valid(b):
			continue
		b.disabled = fainted or is_active
		if fainted:
			b.text     = "%s  Lv%d  [FAINTED]" % [inst.species.species_name, inst.level]
			b.modulate = Color(0.45, 0.45, 0.45, 1.0)
		elif is_active:
			b.text     = "%s  Lv%d  HP: %d/%d  (active)" % [
				inst.species.species_name, inst.level, int(cur_hp), int(max_hp)]
			b.modulate = Color(0.7, 0.7, 0.7, 1.0)
		else:
			b.text     = "%s  Lv%d  HP: %d/%d" % [
				inst.species.species_name, inst.level, int(cur_hp), int(max_hp)]
			b.modulate = Color(1, 1, 1, 1)
	_refresh_pkmn_highlight()


func _refresh_pkmn_highlight() -> void:
	# Back button is always the last entry.
	var back_idx: int = _party_buttons.size() - 1
	for i: int in range(_party_buttons.size()):
		var b: Button = _party_buttons[i]
		if not is_instance_valid(b):
			continue
		var is_selected: bool = i == _cursor
		if i == back_idx:
			# Back button: always enabled; highlight when selected.
			b.modulate = Color(1.5, 1.5, 0.4, 1.0) if is_selected else Color(1, 1, 1, 1)
		elif is_selected and not b.disabled:
			b.modulate = Color(1.5, 1.5, 0.4, 1.0)
		elif b.disabled:
			var fainted: bool = i < _cached_party_hp.size() and _cached_party_hp[i] <= 0.0
			b.modulate = Color(0.45, 0.45, 0.45, 1.0) if fainted else Color(0.7, 0.7, 0.7, 1.0)
		else:
			b.modulate = Color(1, 1, 1, 1)


func _on_pkmn_pressed(party_index: int) -> void:
	if _menu_state != MenuState.PKMN:
		return
	if BattleManager.get_state() != BattleManager.State.PLAYER_CHOICE:
		return
	_hide_all_menus()
	BattleManager.request_switch_to(party_index)


# ---------------------------------------------------------------------------
# BAG submenu -- dynamic item list
# ---------------------------------------------------------------------------
func _open_bag_submenu() -> void:
	_menu_state         = MenuState.BAG
	_cursor             = 0
	_bag_candy_picking  = false
	_command_menu.visible   = false
	_battle_submenu.visible = false
	_pkmn_submenu.visible   = false
	_bag_submenu.visible    = true
	_build_bag_buttons()


func _build_bag_buttons() -> void:
	# Clear previous buttons
	for b: Button in _bag_buttons:
		if is_instance_valid(b):
			b.queue_free()
	_bag_buttons.clear()
	for b: Button in _bag_candy_buttons:
		if is_instance_valid(b):
			b.queue_free()
	_bag_candy_buttons.clear()

	if _bag_vbox == null:
		return

	var is_wild: bool = not BattleManager.is_trainer_battle()

	# --- Poke Ball row ---
	var ball_count: int = BattleManager.bag.get("poke_ball", 0)
	var ball_btn: Button = Button.new()
	ball_btn.text = "Poke Ball  x%d" % ball_count
	if not is_wild:
		ball_btn.disabled = true
		ball_btn.modulate = Color(0.5, 0.5, 0.5, 1.0)
	elif ball_count <= 0:
		ball_btn.disabled = true
		ball_btn.modulate = Color(0.5, 0.5, 0.5, 1.0)
	_bag_vbox.add_child(ball_btn)
	_bag_buttons.append(ball_btn)
	ball_btn.pressed.connect(_on_bag_pokeball_pressed)

	# --- Rare Candy row ---
	var candy_count: int = BattleManager.bag.get("rare_candy", 0)
	var candy_btn: Button = Button.new()
	candy_btn.text = "Rare Candy  x%d" % candy_count
	if candy_count <= 0:
		candy_btn.disabled = true
		candy_btn.modulate = Color(0.5, 0.5, 0.5, 1.0)
	_bag_vbox.add_child(candy_btn)
	_bag_buttons.append(candy_btn)
	candy_btn.pressed.connect(_on_bag_candy_pressed)

	# --- Back button ---
	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	_bag_vbox.add_child(back_btn)
	_bag_buttons.append(back_btn)
	back_btn.pressed.connect(_open_root_menu)

	_refresh_bag_highlight()


func _refresh_bag_highlight() -> void:
	var back_idx: int = _bag_buttons.size() - 1
	for i: int in range(_bag_buttons.size()):
		var b: Button = _bag_buttons[i]
		if not is_instance_valid(b):
			continue
		var selected: bool = i == _cursor
		if b.disabled:
			b.modulate = Color(0.5, 0.5, 0.5, 1.0)
		elif selected:
			b.modulate = Color(1.5, 1.5, 0.4, 1.0)
		else:
			b.modulate = Color(1.0, 1.0, 1.0, 1.0)


func _on_bag_pokeball_pressed() -> void:
	if _menu_state != MenuState.BAG or _bag_candy_picking:
		return
	if BattleManager.get_state() != BattleManager.State.PLAYER_CHOICE:
		return
	_hide_all_menus()
	BattleManager.player_throw_ball()


func _on_bag_candy_pressed() -> void:
	if _menu_state != MenuState.BAG or _bag_candy_picking:
		return
	if BattleManager.get_state() != BattleManager.State.PLAYER_CHOICE:
		return
	# Rare Candy in battle always targets the active Pokemon only --
	# there is no need for a party picker mid-battle.
	_hide_all_menus()
	BattleManager.player_use_rare_candy_in_battle()


# ---------------------------------------------------------------------------
# Hide all menus
# ---------------------------------------------------------------------------
func _hide_all_menus() -> void:
	_menu_state = MenuState.HIDDEN
	if _command_menu    != null: _command_menu.visible    = false
	if _battle_submenu  != null: _battle_submenu.visible  = false
	if _pkmn_submenu    != null: _pkmn_submenu.visible    = false
	if _bag_submenu     != null: _bag_submenu.visible     = false


# ---------------------------------------------------------------------------
# Keyboard navigation (_unhandled_input so buttons still get normal focus)
# ---------------------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if BattleManager.get_state() != BattleManager.State.PLAYER_CHOICE:
		return
	if _menu_state == MenuState.HIDDEN:
		return

	# Catch shortcut during PLAYER_CHOICE: route through the inventory-aware
	# player_throw_ball() which now also returns false if no balls remain.
	if event.is_action_pressed("battle_catch"):
		if not BattleManager.is_trainer_battle():
			var balls: int = BattleManager.bag.get("poke_ball", 0)
			if balls <= 0:
				show_message("Out of Poke Balls!")
			else:
				_hide_all_menus()
				BattleManager.player_throw_ball()
			get_viewport().set_input_as_handled()
			return

	match _menu_state:
		MenuState.ROOT:
			_handle_root_keyboard(event)
		MenuState.BATTLE:
			_handle_battle_keyboard(event)
		MenuState.PKMN:
			_handle_pkmn_keyboard(event)
		MenuState.BAG:
			_handle_bag_keyboard(event)


func _handle_root_keyboard(event: InputEvent) -> void:
	# 2x2 grid: 0=BATTLE(top-left), 1=BAG(top-right), 2=PKMN(bot-left), 3=RUN(bot-right)
	if event.is_action_pressed("ui_right"):
		_cursor = (_cursor + 1) % 2 + (_cursor / 2) * 2
		_refresh_root_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_left"):
		_cursor = (_cursor - 1 + 2) % 2 + (_cursor / 2) * 2
		_refresh_root_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_down"):
		_cursor = (_cursor + 2) % ROOT_OPTION_COUNT
		_refresh_root_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up"):
		_cursor = (_cursor - 2 + ROOT_OPTION_COUNT) % ROOT_OPTION_COUNT
		_refresh_root_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("battle_interact"):
		_confirm_root(_cursor)
		get_viewport().set_input_as_handled()


func _handle_battle_keyboard(event: InputEvent) -> void:
	var count: int = _move_buttons.size()
	if count == 0:
		return
	# Back button is always the last entry (index count - 1).
	var back_idx: int = count - 1

	# Esc always goes back regardless of cursor position.
	if event.is_action_pressed("ui_cancel"):
		_open_root_menu()
		get_viewport().set_input_as_handled()
		return

	# 1-4 quick-select -- only fires for move slots, not the Back button.
	if event is InputEventKey and event.pressed:
		var keycode: int = (event as InputEventKey).physical_keycode
		if keycode >= 49 and keycode <= 52:          # keys 1..4
			var slot: int = keycode - 49
			# back_idx is always 4 (5 entries total), so slot 0-3 is safe.
			if slot < back_idx:
				_cursor = slot
				_refresh_battle_highlight()
				_on_move_pressed(slot)
				get_viewport().set_input_as_handled()
				return

	# Arrow navigation (vertical list, wraps around including Back).
	if event.is_action_pressed("ui_down"):
		_cursor = (_cursor + 1) % count
		_refresh_battle_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up"):
		_cursor = (_cursor - 1 + count) % count
		_refresh_battle_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("battle_interact"):
		if _cursor == back_idx:
			_open_root_menu()
		else:
			_on_move_pressed(_cursor)
		get_viewport().set_input_as_handled()


func _handle_pkmn_keyboard(event: InputEvent) -> void:
	var count: int = _party_buttons.size()
	if count == 0:
		return
	# Back button is always the last entry (index count - 1).
	var back_idx: int = count - 1

	if event.is_action_pressed("ui_cancel"):
		_open_root_menu()
		get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed("ui_down"):
		_advance_pkmn_cursor(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up"):
		_advance_pkmn_cursor(-1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("battle_interact"):
		if _cursor == back_idx:
			_open_root_menu()
		elif _cursor < count and not _party_buttons[_cursor].disabled:
			_on_pkmn_pressed(_cursor)
		get_viewport().set_input_as_handled()


func _advance_pkmn_cursor(direction: int) -> void:
	var count: int = _party_buttons.size()
	if count == 0:
		return
	var start: int = _cursor
	var next: int  = (_cursor + direction + count) % count
	# Skip disabled (fainted/active) slots
	var iterations: int = 0
	while iterations < count:
		if not _party_buttons[next].disabled:
			break
		next = (next + direction + count) % count
		iterations += 1
	# Only update if we found a non-disabled slot
	if not _party_buttons[next].disabled:
		_cursor = next
		_refresh_pkmn_highlight()


func _handle_bag_keyboard(event: InputEvent) -> void:
	# Esc always returns to root (or collapses candy-picking layer)
	if event.is_action_pressed("ui_cancel"):
		_open_root_menu()
		get_viewport().set_input_as_handled()
		return

	var count: int = _bag_buttons.size()
	if count == 0:
		return
	var back_idx: int = count - 1

	if event.is_action_pressed("ui_down"):
		_cursor = (_cursor + 1) % count
		_refresh_bag_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_up"):
		_cursor = (_cursor - 1 + count) % count
		_refresh_bag_highlight()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("battle_interact"):
		if _cursor == back_idx:
			_open_root_menu()
		elif _cursor < _bag_buttons.size() and not _bag_buttons[_cursor].disabled:
			_bag_buttons[_cursor].emit_signal("pressed")
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Per-frame update
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	if not visible:
		return

	if _message_timer > 0.0:
		_message_timer -= delta
		if _message_timer <= 0.0:
			_state_label.visible = false

	if _result_timer > 0.0:
		_result_timer -= delta
		if _result_timer <= 0.0 and _defense_result != null:
			_defense_result.visible = false


# ---------------------------------------------------------------------------
# State change callback from BattleManager
# ---------------------------------------------------------------------------
func _on_state_changed(new_state: int) -> void:
	match new_state:
		BattleManager.State.PLAYER_CHOICE:
			show_player_choice()
		BattleManager.State.PLAYER_ATTACK_ANIM, \
		BattleManager.State.ENEMY_TELEGRAPH, \
		BattleManager.State.ENEMY_IMPACT:
			_hide_all_menus()
		BattleManager.State.RESOLVING:
			_hide_all_menus()
			_set_defense_ui_visible(false)
			_set_turn_label("")
			_hide_turn_queue()


# ---------------------------------------------------------------------------
# Messaging
# ---------------------------------------------------------------------------
func show_message(text: String) -> void:
	if _state_label == null:
		return
	_state_label.text    = text
	_state_label.visible = true
	_message_timer       = MESSAGE_DURATION


# ---------------------------------------------------------------------------
# HP signal callbacks (unchanged)
# ---------------------------------------------------------------------------
func _on_player_health_changed(current: float, max_hp: float) -> void:
	if _player_bar == null:
		return
	_player_bar.max_value = max_hp
	_player_bar.value     = current
	_player_bar.modulate  = _hp_color(current / maxf(max_hp, 1.0))


func _on_enemy_health_changed(current: float, max_hp: float) -> void:
	if _enemy_bar == null:
		return
	_enemy_bar.max_value = max_hp
	_enemy_bar.value     = current
	_enemy_bar.modulate  = _hp_color(current / maxf(max_hp, 1.0))


func _hp_color(ratio: float) -> Color:
	if ratio > 0.5:
		return Color(0.18, 0.82, 0.18, 1.0)
	elif ratio > 0.25:
		return Color(0.95, 0.80, 0.10, 1.0)
	else:
		return Color(0.92, 0.18, 0.12, 1.0)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
func _set_defense_ui_visible(vis: bool) -> void:
	if _defense_prompt != null: _defense_prompt.visible = vis
	if _defense_result != null: _defense_result.visible = vis
	if _telegraph_bar  != null: _telegraph_bar.visible  = vis


func _set_turn_label(text: String) -> void:
	if _turn_label == null:
		return
	_turn_label.text    = text
	_turn_label.visible = text != ""
