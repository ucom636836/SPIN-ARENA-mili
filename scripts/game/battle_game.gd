class_name BattleGame
extends Node3D

# M2.0 playable prototype: one battle between the player's top and a CPU
# top, on the physics validated in M1. Only the launch is chosen; during
# the battle nothing but the physics acts on the tops. The world settings
# come from a test case (A5-02) through PhysicsStateReset, as in the tests.
#
# Controls (aim phase):
#   Left / Right (A / D)   launch direction
#   Up / Down (W / S)      spin (RPM)
#   Q / E                  cycle player / CPU top before charging
#   hold Space             charge the launch speed, release to launch
# Any phase: R new battle (next CPU seed), Esc opens the match menu.
#
# Command line (after "--"):
#   player_top=standard|low|high|stamina    cpu_top=standard|low|high|stamina
#   seed=<n>       CPU seed of the first battle (default 1)
#   level=0|1|2    CPU level (入門, 標準, 挑戰; default 1)
#   brawl          real-time brawl rules (brawl.gd); with autoplay both sides
#                  are steered by the CPU
#   autoplay       the player's launch is chosen like the CPU's; battles
#                  run without input and each result is printed
#   battles=<n>    with autoplay: battles to run, then quit (default 1)
#   aim=<s>        with autoplay: hold the aim this long before launching, as
#                  a player would (default 0, or 1 with shots)
#   shots=<dir>    with autoplay, in a window: hold the aim for 1 s, save
#                  screenshots (aim, 0.3 s, 1 s, 3 s, result) and print frame
#                  times of the battle
#   player=<deg>,<m/s>,<rpm>   with autoplay: the player's launch (M2.1 sweep)
#   cpu=<deg>,<m/s>,<rpm>      the CPU's launch instead of its seed's
#   cpu_range=<m/s min>,<m/s max>,<rpm min>,<rpm max>
#                  the ranges the seed draws from instead of the CPU_* ones
#                  (M2.4 tuning; the player's own controls are unchanged)
#
# Each battle prints a `check` line (M2.1): the deepest overlap the
# contacts started from (arena, other top), the fastest top, how far a top
# got from the centre, and whether every state stayed finite.

const BASE_CASE := "res://resources/test_cases/a5_02_fall_flat.tres"

# Launch ranges: inside what M1 validated (arena impacts to 5 m/s, tops
# meeting at 2 m/s each, spin 300 to 3000 RPM).
const SPEED_MIN := 0.3
const SPEED_MAX := 2.0
const RPM_MIN := 600.0
const RPM_MAX := 3000.0
const RPM_STEP := 100.0
const AIM_STEP_DEG := 90.0     # per second while held
const CHARGE_PERIOD_S := 1.6   # the power bar goes up and down in this time
const START_RADIUS := 0.07     # launch positions, opposite sides
const LAUNCH_TILT_DEG := 3.0

# M2.2: the CPU's launch (and the player's in autoplay), drawn from the
# seed: aimed within this angle of the opponent's start, speed and spin
# inside the player's ranges. Faster launches slide more, and the tip's
# friction tilts the top (about 70 deg/s at 1900 RPM), so a fast launch
# that meets the wall can knock its own top over (M2_PLAN.md, M2.2).
#
# M2.4 tuning (seeds 1 to 120 in autoplay, M2_PLAN.md): with 0.6-1.6 m/s
# and 1000-2600 RPM 45 % of battles ended within 3 s; spin to 3000 RPM made
# most of them draws at 30 s. 0.5-1.2 m/s and 1400-2200 RPM: median 8.6 s,
# 19 % within 3 s, 23 % draws. The tilt a sliding launch picks up is about
# h * v / (R^2 / 2 * omega), so the speed and the lowest spin go together.
const CPU_AIM_SPREAD_DEG := 35.0
const CPU_SPEED_MIN := 0.5
const CPU_SPEED_MAX := 1.2
const CPU_RPM_MIN := 1400.0
const CPU_RPM_MAX := 2200.0
const CpuTactics := preload("res://scripts/game/cpu_tactics.gd")
var tactics := true            # M7.0: CPU launch and skill timing by top type
var _autoplay_skills := false  # autoplay casts skills (tactics evaluation)

# Both weighted variants use the existing 50 g parts model. The weight disc
# clears the body (14..22 mm) and the tip (0..5 mm) in both positions.
const Workshop := preload("res://scripts/game/workshop.gd")
var workshops := {}
var burst := preload("res://scripts/game/burst.gd").new()
var debris: Array[Node3D] = []
const Studio := preload("res://scripts/game/studio.gd")
var studio: Studio
const ArenaMenu := preload("res://scripts/game/arena_menu.gd")
var menu: ArenaMenu
var camera_preferences := preload("res://scripts/game/camera_preferences.gd").new()
var game_settings := preload("res://scripts/game/game_settings.gd").new()   # M6.9
var _no_fx := false
const Venue := preload("res://scripts/game/venue.gd")
const Skills := preload("res://scripts/game/skills.gd")
var skills := Skills.new()
const Brawl := preload("res://scripts/game/brawl.gd")
const BrawlFX := preload("res://scripts/game/brawl_fx.gd")
const BrawlHUD := preload("res://scripts/game/brawl_hud.gd")
const ChargeGauge := preload("res://scripts/game/charge_gauge.gd")
const TouchControls := preload("res://scripts/game/touch_controls.gd")
var brawling := false          # M9.0: the match uses the real-time rules
var brawl: Brawl               # this battle's state, from launch to the next round
var brawl_art: BrawlFX
var brawl_hud: BrawlHUD
var charge_gauge: ChargeGauge
var touch: TouchControls   # with the menu; null in automated runs
var skill_screen: Array[Control] = []
var skill_art: Array[Node3D] = []
const Showcase := preload("res://scripts/game/showcase.gd")
# M6.2: this round's VS card, entrances and celebration (visual only).
var showcase: Array[Node] = []
const Jukebox := preload("res://scripts/game/jukebox.gd")
var jukebox: Node
const Director := preload("res://scripts/game/director.gd")
var director: Node             # M6.4 camera shake and slow motion; null without fx
const PerfOverlay := preload("res://scripts/game/perf_overlay.gd")
var perf: Label               # M6.5 F3 readout; null in autoplay and benchmarks
var field := 0
var venue: Venue
const Tournament := preload("res://scripts/game/tournament.gd")
var career := false
var career_log := {}            # M7.2: what the player did this match, for the challenge
var credited := false
var cup: Tournament
var saved_cpu_type := 0
var saved_cpu_parts := Vector3i.ZERO
var saved_custom := false
var difficulty := 1
# M8.4: the challenge CPU starts each battle with full skill energy and may
# cast from the launch (see skill_auto). -- no_skill_edge turns it off, for
# comparisons in autoplay.
var challenge_skill := true
var local_duel := false
var p2_arrow: MeshInstance3D
var p2_charging := false
var p2_time := 0.0
var p2_charge := 0.0
var locked := [false, false]
var first_name := "你"
var second_name := "CPU"
var paused_frame := 0
var battle_ui: CanvasLayer
var studio_layer: CanvasLayer
const TOP_IDS := ["standard", "low", "high", "stamina"]
const TOP_NAMES := ["平衡型", "防禦型", "攻擊型", "耐久型"]
const TRAITS := ["標準盤", "低配重", "高配重", "低風阻"]
# M7.5: weight heights moved to where the parts model fares best (M7_5.md).
const WEIGHT_CENTRES := [0.0, 0.014, 0.022]
# M7.5: the parts-model presets carry about 18% less spin inertia than the
# uniform ones, so their launcher spins them faster (a launcher rule, not a
# change to the physics). Custom workshop builds get no bonus.
const LAUNCH_RPM_BONUS := [0.0, 0.15, 0.15, 0.0]
var player_type := 0
var cpu_type := 0


func _busy(top: DiagnosticTop) -> bool:
    if (cup or career) and top == cpu:
        return true
    if local_duel and top == cpu:
        return p2_charging or locked[1]
    return charging or locked[0]


func _choose_part(item: int, slot: int, top: DiagnosticTop) -> void:
    var w: Workshop = workshops[top]
    if phase != Phase.AIM or _busy(top) or autoplay:
        w.selectors[slot].select(w.parts[slot])
        return
    var selection := w.parts
    selection[slot] = item
    if career and top == player and not menu.profile.allowed(selection):
        w.selectors[slot].select(w.parts[slot])
        return
    _assemble(top, selection)
    _update_gauges()


func _assemble(top: DiagnosticTop, selection: Vector3i) -> void:
    var role: int = Workshop.ROLES[selection.x]
    if top == player:
        player_type = role
    else:
        cpu_type = role
    top.air_drag_coefficient = test.air_drag_coefficient
    workshops[top].apply(top, selection)
    top.arena_floor_friction *= Venue.GRIP[field]


func _select_type(top: DiagnosticTop, index: int) -> void:
    if phase != Phase.AIM or _busy(top) or autoplay:
        return
    if top == player:
        player_type = index
    else:
        cpu_type = index
    _apply_type(top, index)
    _update_gauges()


func _apply_type(top: DiagnosticTop, index: int) -> void:
    workshops[top].preset(index)
    top.arena_floor_friction = PhysicsStateReset.effective_friction(test) * Venue.GRIP[field]
    top.get_node("Patterns").hide()   # M7.4: the preset's assembly is the model
    top.air_drag_coefficient = test.air_drag_coefficient * (0.75 if index == 3 else 1.0)
    if index == 0 or index == 3:
        top.configure_mass(test.mass_model, test.com_height_m)
    else:
        top.configure_mass("parts", DiagnosticTop.parts_com_y(WEIGHT_CENTRES[index]))
    top._weight_visual.hide()


enum Phase { AIM, BATTLE, RESULT }

var phase: int = Phase.AIM
var base_case: PhysicsTestCase
var test: PhysicsTestCase
var arena: ArenaProfile

var player: DiagnosticTop
var cpu: DiagnosticTop
var floor_body: StaticBody3D
var floor_shape: CollisionShape3D
var wall_body: StaticBody3D
var wall_shape: CollisionShape3D
var edge_body: StaticBody3D
const Replay := preload("res://scripts/game/replay.gd")
var highlight_archive := preload("res://scripts/game/highlight_archive.gd").new()
var highlight_saved := false
var tape: Array[Transform3D] = []
var peak_dv := -1.0
var peak_time := -1.0

var camera: Camera3D
var aim_arrow: MeshInstance3D
var hud: Label
var result_label: Label

var aim_deg: float = 180.0      # player's launch direction (0 = +x)
var spin_rpm: float = 1500.0
var charge: float = 0.0
var charging: bool = false
var charge_t: float = 0.0

var seed_value: int = 1
var rng := RandomNumberGenerator.new()
var cpu_aim_deg: float = 0.0
var cpu_speed: float = 1.0
var cpu_rpm: float = 1500.0
var cpu_range := PackedFloat64Array([CPU_SPEED_MIN, CPU_SPEED_MAX, CPU_RPM_MIN, CPU_RPM_MAX])
var player_speed: float = 1.0

var judge: BattleJudge
var launch_frame: int = -1
var hold_steps: int = 0
var pending_launch: bool = false
const Circuit := preload("res://scripts/game/circuit.gd")
const BattleAudio := preload("res://scripts/game/battle_audio.gd")
var audio: BattleAudio
const BattleFX := preload("res://scripts/game/battle_fx.gd")
var fx: BattleFX
var circuit := Circuit.new()
var league := true
var departures: Array[Tween] = []
var autoplay: bool = false
var battles_left: int = 1
var hits: int = 0
var _was_touching: bool = false
var shots_dir: String = ""
var _aim_wait: float = 0.0
var aim_hold_s: float = 0.0
var _shot_times: Array[float] = []
var _frame_ms: Array[float] = []
# Fixed FPS supplies synthetic delta. Measure real intervals between process
# callbacks and elapsed time between launch and the deciding physics tick.
var _benchmark := false
var _start_us: int
var _last_us: int
var _intervals: Array[int] = []
var _result_wait: int = -1
var player_launch: PackedFloat64Array = []
var cpu_launch: PackedFloat64Array = []
var _max_arena_overlap: float = 0.0
var _max_top_overlap: float = 0.0
var _arena_overlap_t: float = 0.0
var _top_overlap_t: float = 0.0
var _max_speed: float = 0.0
var _max_radius: float = 0.0
var _finite: bool = true

# M2.3 display; reads the simulation, never writes it.
const HIT_RING_LIFE_S := 0.5
const HIT_TEXT_S := 1.5
const LOW_RPM_HINT := 300.0       # 5 x the judge's stop_rpm
var _fall_tilt_deg: float = 30.0   # set in _build_world
const Finish := preload("res://scripts/game/top_finish.gd")
const TopView := preload("res://scripts/game/top_view.gd")
var _gauges := {}                  # top -> {"rpm": ProgressBar, "tilt": ProgressBar, "text": Label}
var result_detail: Label
var result_panel: PanelContainer
var _rings: Array[Dictionary] = [] # {"node", "age", "radius"}
var _in_hit: bool = false
var _hit_j := Vector3.ZERO         # impulse on the player over this contact
var _hit_ring: Dictionary = {}
var _last_hit_dv: float = 0.0
var _last_hit_age: float = INF
var _max_hit_dv: float = 0.0


func _ready() -> void:
    var args := _parse_args()
    player_type = TOP_IDS.find(args.get("player_top", "standard"))
    cpu_type = TOP_IDS.find(args.get("cpu_top", "standard"))
    if player_type < 0 or cpu_type < 0:
        push_error("player_top and cpu_top must be standard, low, high or stamina")
        set_process(false)
        set_physics_process(false)
        set_process_unhandled_input(false)
        get_tree().quit(2)
        return
    seed_value = int(args.get("seed", "1"))
    autoplay = args.has("autoplay")
    brawling = args.has("brawl")
    league = not brawling and not args.has("classic") and (not autoplay or args.has("league"))
    _benchmark = args.has("benchmark")
    _no_fx = args.has("no_fx")
    tactics = not args.has("legacy_cpu")
    _autoplay_skills = args.has("skills")
    if args.has("level"):            # autoplay comparisons by CPU level
        difficulty = clampi(int(args["level"]), 0, 2)
    if autoplay and args.has("no_skill_edge"):
        challenge_skill = false
    if not autoplay and not _benchmark:
        camera_preferences.load_settings()
        # Headless runs (tests) keep the defaults so a player's settings cannot change them.
        if DisplayServer.get_name() != "headless":
            game_settings.load_settings()
            game_settings.apply(get_window(), game_settings.stored)
        audio = BattleAudio.new()
        audio.muted = args.has("mute")
        add_child(audio)
        jukebox = Jukebox.new()
        jukebox.source = _music_track
        add_child(jukebox)
        jukebox.set_muted(audio.muted)
        _apply_effects()
    battles_left = int(args.get("battles", "1"))
    shots_dir = str(args.get("shots", ""))
    aim_hold_s = float(args.get("aim", "1.0" if not shots_dir.is_empty() else "0.0"))
    if not shots_dir.is_empty():
        DirAccess.make_dir_recursive_absolute(shots_dir)
    player_launch = _parse_launch(str(args.get("player", "")))
    cpu_launch = _parse_launch(str(args.get("cpu", "")))
    var range_parts: PackedStringArray = str(args.get("cpu_range", "")).split(",")
    if range_parts.size() == 4:
        cpu_range = PackedFloat64Array([
            clampf(float(range_parts[0]), SPEED_MIN, SPEED_MAX),
            clampf(float(range_parts[1]), SPEED_MIN, SPEED_MAX),
            clampf(float(range_parts[2]), RPM_MIN, RPM_MAX),
            clampf(float(range_parts[3]), RPM_MIN, RPM_MAX)])
    base_case = load(BASE_CASE)
    _build_world()
    for key in ["player_parts", "cpu_parts"]:
        if args.has(key):
            var parts := Workshop.parse(args[key])
            if parts.x < 0:
                push_error("Use player_parts or cpu_parts with cap,lock,tip (1-8,1-6,1-8)")
                set_process(false)
                set_physics_process(false)
                set_process_unhandled_input(false)
                get_tree().quit(2)
                return
            var w: Workshop = workshops[player if key == "player_parts" else cpu]
            w.parts = parts
            w.active = true
    _new_battle()
    print("contact solver ", PerfOverlay.solver_name())
    if not autoplay and not _benchmark:
        menu = ArenaMenu.new()
        menu.jukebox = jukebox
        menu.camera_preferences = camera_preferences
        menu.camera_available = director != null
        menu.game_settings = game_settings
        menu.effects_locked = _no_fx
        menu.camera_changed.connect(_set_camera_effects)
        menu.display_changed.connect(func(): game_settings.apply(get_window()))
        add_child(menu)
        menu.saved_highlight_requested.connect(_open_saved_highlight)
        var top_layer := CanvasLayer.new()
        top_layer.layer = 40
        top_layer.process_mode = Node.PROCESS_MODE_ALWAYS
        add_child(top_layer)
        charge_gauge = ChargeGauge.new()
        battle_ui.add_child(charge_gauge)
        battle_ui.move_child(charge_gauge, 0)   # under the tournament board
        charge_gauge.setup(self)
        touch = TouchControls.new()
        top_layer.add_child(touch)
        touch.setup(self)
        perf = PerfOverlay.new()
        perf.game = self
        top_layer.add_child(perf)
        perf.visible = game_settings.perf
        perf.visibility_changed.connect(_perf_toggled)
        menu.perf_changed.connect(func(on: bool): perf.visible = on)
        menu.started.connect(_start_match)
        menu.resumed.connect(_resume_match)
        if args.has("menu") or (not args.has("quick") and get_tree().current_scene == self):
            brawling = true   # M9.0: the menu first offers the real-time mode
            _open_menu(false)


# M6.9: battle effects and the camera director follow the settings page. They
# change only between rounds, after the entrances and skill art are cleared.
func _tactic_label() -> String:
    return " · " + CpuTactics.LABELS[cpu_type] if tactics and difficulty > 0 and cpu_type >= 0 else ""


# M7.0: whether side i casts its charged skill without a key press.
# Factor on the chosen launch RPM for this top's preset (M7.5).
func launch_gain(top: DiagnosticTop) -> float:
    if workshops[top].active:
        return 1.0
    return 1.0 + LAUNCH_RPM_BONUS[player_type if top == player else cpu_type]


func _cpu_skill_edge() -> bool:
    return challenge_skill and difficulty == 2 and tactics and not local_duel


func skill_auto(i: int, t: float) -> bool:
    # The challenge CPU may cast from the launch, except the balance type: its
    # tactic casts as soon as it can, and at the launch that halves its speed.
    if t < 1.0 and not (i == 1 and _cpu_skill_edge() and cpu_type != 0):
        return false
    if i == 0:
        return autoplay            # tactics evaluation: the autoplay player casts at once
    if local_duel:
        return false
    if not tactics or difficulty == 0:
        return true                # legacy timing; the easy CPU keeps it
    return CpuTactics.should_cast(self, t)


# M8.0: turn each top's visual model by how far the top really turned in the
# physics steps of this frame (slow motion included); see Assembly.spin_view.
var _spin_frame := 0

func _show_spin() -> void:
    var frames := Engine.get_physics_frames()
    var steps := frames - _spin_frame
    _spin_frame = frames
    if autoplay or _benchmark:
        return
    for top in [player, cpu]:
        var model: Workshop.Assembly = workshops[top].preview
        if not model.visible:
            continue
        if phase == Phase.AIM or pending_launch:
            model.rest()
            continue
        if top.freeze:   # held after a burst or exit: keep the last look
            continue
        var axis: Vector3 = top.global_basis.orthonormalized().y
        var omega: float = top._true_omega.dot(axis)
        model.spin_view(omega * steps / test.physics_hz, omega * 60.0 / TAU)


func _effects_wanted() -> bool:
    return not autoplay and not _benchmark and not _no_fx and game_settings.effects


func _apply_effects() -> void:
    var want := _effects_wanted()
    if want and fx == null:
        fx = BattleFX.new()
        add_child(fx)
        director = Director.new()
        add_child(director)
        director.set_mode(camera_preferences.mode)
    elif not want and fx != null:
        director.stop()
        director.free()   # _exit_tree restores the physics step cap
        director = null
        fx.free()
        fx = null
    if menu:
        menu.set_effects_available(director != null)


func _perf_toggled() -> void:
    if game_settings.perf == perf.visible:
        return
    game_settings.perf = perf.visible
    if menu and menu.perf_check:
        menu.perf_check.set_pressed_no_signal(perf.visible)
    if game_settings.stored or DisplayServer.get_name() != "headless":
        game_settings.save()


func _set_camera_effects(mode: int) -> void:
    if director:
        director.set_mode(mode)


func _open_menu(continuing := true) -> void:
    if menu == null or menu.visible:
        return
    charging = false
    p2_charging = false
    if phase == Phase.AIM:
        locked.fill(false)
        p2_charge = 0.0
        charge = 0.0
        audio.loop.stop()
    paused_frame = Engine.get_physics_frames()
    if director:
        director.stop()
    battle_ui.hide()
    get_tree().paused = true
    menu.open(league, difficulty, continuing, local_duel, field, cup != null, career, brawling)


func _sync_unlocks() -> void:
    var w: Workshop = workshops[player]
    for slot in 3:
        for j in Workshop.CATALOG[slot].size():
            var locked_part := career and not menu.profile.unlocked(slot, j)
            w.selectors[slot].set_item_disabled(j, locked_part)
            w.selectors[slot].set_item_text(j, Workshop.CATALOG[slot][j] + (" · 未解鎖" if locked_part else ""))


func _resume_match() -> void:
    if phase == Phase.BATTLE and not pending_launch:
        launch_frame += Engine.get_physics_frames() - paused_frame
    _sync_unlocks()
    menu.hide()
    get_tree().paused = false
    battle_ui.show()


func _start_match(use_league: bool, level: int) -> void:
    if menu.resume.visible or cup or career:
        seed_value += 1
    if cup or career:
        if cup:
            cup.free()
            cup = null
        cpu_type = saved_cpu_type
        workshops[cpu].preset(cpu_type)
        workshops[cpu].active = saved_custom
        workshops[cpu].parts = saved_cpu_parts
    career = menu.career
    if career and workshops[player].active and not menu.profile.allowed(workshops[player].parts):
        _apply_type(player, player_type)
    if menu.cup or career:
        saved_cpu_type = cpu_type
        saved_cpu_parts = workshops[cpu].parts
        saved_custom = workshops[cpu].active
    if menu.cup:
        cup = Tournament.new()
        battle_ui.add_child(cup)
        cup.touch_play = touching()
        cup.begin(seed_value)
    local_duel = menu.local_duel
    first_name = "P1" if local_duel else "你"
    second_name = "P2" if local_duel else "CPU"
    aim_deg = 180.0
    spin_rpm = 1500.0
    field = menu.profile.wins % 3 if career else menu.field
    brawling = menu.mode == 2 and not career and not cup
    league = use_league and not brawling
    difficulty = menu.profile.difficulty() if career else level
    _resume_match()
    _new_battle(true)


func _parse_args() -> Dictionary:
    var args := {}
    for a in OS.get_cmdline_user_args():
        var eq := a.find("=")
        if eq > 0:
            args[a.substr(0, eq)] = a.substr(eq + 1)
        else:
            args[a] = true
    return args


# "<deg>,<m/s>,<rpm>" -> [deg, m/s, rpm]; empty if not given. Speed and spin
# are clamped to the player's ranges.
func _parse_launch(s: String) -> PackedFloat64Array:
    var parts := s.split(",")
    if parts.size() != 3:
        return PackedFloat64Array()
    return PackedFloat64Array([float(parts[0]),
        clampf(float(parts[1]), SPEED_MIN, SPEED_MAX),
        clampf(float(parts[2]), RPM_MIN, RPM_MAX)])


# ========================================
# World
# ========================================

func _build_world() -> void:
    var env_node := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(0.05, 0.06, 0.09)
    env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    env.ambient_light_color = Color(0.35, 0.37, 0.42)
    env_node.environment = env
    add_child(env_node)

    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-55.0, 150.0, 0.0)
    light.shadow_enabled = true
    # The arena is 0.3 m across: shadows only need to reach about 1 m.
    light.directional_shadow_max_distance = 1.0
    light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
    light.shadow_normal_bias = 1.0
    add_child(light)

    # Cool edge light separates the polished rims from the dark floor.
    var rim := DirectionalLight3D.new()
    rim.rotation_degrees = Vector3(-26, -35, 0)
    rim.light_color = Color("a5dfff")
    rim.light_energy = 0.62
    add_child(rim)
    camera = Camera3D.new()
    camera.near = 0.005
    camera.fov = 50.0
    add_child(camera)
    # From the far side, so the player (+x) stands on the left, above their
    # own panel, and the opponent on the right: screen right is -x, up is +z.
    camera.position = Vector3(0.0, 0.30, -0.26)
    camera.look_at(Vector3(0.0, 0.0, 0.0))
    camera.current = true
    if fx:
        venue = Venue.new()
        add_child(venue)
        venue.setup(camera)
    if not _benchmark and (not autoplay or not shots_dir.is_empty()):
        var stadium := preload("res://scripts/game/stadium.gd").new()
        stadium.rotation.y = PI   # it faces the camera
        add_child(stadium)

    # Bodies PhysicsStateReset expects. The arena case turns the engine
    # floor, wall and edge off: the arena is the analytic profile.
    floor_body = StaticBody3D.new()
    add_child(floor_body)
    floor_shape = CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(0.7, 0.2, 0.7)
    floor_shape.shape = box
    floor_shape.position.y = -0.1
    floor_body.add_child(floor_shape)
    wall_body = StaticBody3D.new()
    add_child(wall_body)
    wall_shape = CollisionShape3D.new()
    var wall_box := BoxShape3D.new()
    wall_box.size = Vector3(0.02, 0.06, 0.7)
    wall_shape.shape = wall_box
    wall_body.add_child(wall_shape)
    edge_body = StaticBody3D.new()
    add_child(edge_body)

    player = DiagnosticTop.new()
    player.name = "Player"
    add_child(player)
    cpu = DiagnosticTop.new()
    cpu.name = "Cpu"
    add_child(cpu)
    _paint_top(player, Color(0.15, 0.6, 1.0))
    _paint_top(cpu, Color(1.0, 0.3, 0.25))

    aim_arrow = MeshInstance3D.new()
    # A flat arrowhead by the top: the direction only; charge_gauge shows the power.
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for corner in [Vector3(0.011, 0, 0), Vector3(-0.007, 0, 0.010), Vector3(-0.003, 0, 0), Vector3(0.011, 0, 0), Vector3(-0.003, 0, 0), Vector3(-0.007, 0, -0.010)]:
        st.add_vertex(corner)
    var arrow_mesh := st.commit()
    aim_arrow.mesh = arrow_mesh
    var arrow_mat := StandardMaterial3D.new()
    arrow_mat.albedo_color = Color(1.0, 0.9, 0.2)
    arrow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    arrow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    aim_arrow.material_override = arrow_mat
    add_child(aim_arrow)
    p2_arrow = aim_arrow.duplicate()
    p2_arrow.material_override = arrow_mat.duplicate()
    p2_arrow.material_override.albedo_color = Color("ff765a")
    p2_arrow.hide()
    add_child(p2_arrow)

    studio_layer = CanvasLayer.new()
    studio_layer.layer = 10
    add_child(studio_layer)
    var ui := CanvasLayer.new()
    battle_ui = ui
    add_child(ui)
    hud = Label.new()
    hud.position = Vector2(16, 12)
    var hud_style := StyleBoxFlat.new()
    hud_style.bg_color = Color("071526da")
    hud_style.border_color = Color("5ce9e5")
    hud_style.border_width_left = 4
    hud_style.set_content_margin_all(9)
    hud_style.set_corner_radius_all(6)
    hud.add_theme_stylebox_override("normal", hud_style)
    hud.add_theme_color_override("font_color", Color("e4f6ff"))
    hud.add_theme_font_size_override("font_size", 18)
    ui.add_child(hud)
    # Result: a dark panel at the top centre, shown only after a battle.
    result_panel = PanelContainer.new()
    var rbg := StyleBoxFlat.new()
    rbg.bg_color = Color("09182df4")
    rbg.border_color = Color("5ce9e5")
    rbg.border_width_top = 4
    rbg.set_content_margin_all(16)
    rbg.set_corner_radius_all(8)
    result_panel.add_theme_stylebox_override("panel", rbg)
    var rbox := VBoxContainer.new()
    result_panel.add_child(rbox)
    result_label = Label.new()
    result_label.add_theme_font_size_override("font_size", 40)
    result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    rbox.add_child(result_label)
    result_detail = Label.new()
    result_detail.add_theme_font_size_override("font_size", 18)
    result_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
    rbox.add_child(result_detail)
    ui.add_child(result_panel)
    result_panel.visible = false

    # Draw one ring under the floor from the start, so its shader is
    # compiled before the first impact rather than during it.
    var warm: Dictionary = _spawn_ring(Vector3(0.0, -0.05, 0.0))
    _rings.erase(warm)
    (warm.node as Node3D).scale = Vector3.ONE * 0.01

    # The body's lower rim reaches a flat floor at this tilt, the tip
    # still on it: tan = (BODY_Y - HEIGHT / 2) / RADIUS, 29.2 deg.
    _fall_tilt_deg = rad_to_deg(atan2(
        DiagnosticTop.BODY_Y - DiagnosticTop.HEIGHT * 0.5, DiagnosticTop.RADIUS))
    _add_gauges(ui, player, "你", Color(0.15, 0.6, 1.0), false)
    _add_gauges(ui, cpu, "CPU", Color(1.0, 0.3, 0.25), true)


# A panel in a bottom corner: name, spin and tilt bars.
func _add_gauges(ui: CanvasLayer, top: DiagnosticTop, title: String,
        color: Color, right: bool) -> void:
    var panel := PanelContainer.new()
    var bg := StyleBoxFlat.new()
    bg.bg_color = Color("09182ded")
    bg.border_width_top = 3
    bg.border_color = color
    bg.set_content_margin_all(10)
    bg.set_corner_radius_all(6)
    panel.add_theme_stylebox_override("panel", bg)
    var box := VBoxContainer.new()
    box.custom_minimum_size = Vector2(260, 0)
    panel.add_child(box)
    var name_label := Label.new()
    name_label.text = title
    name_label.add_theme_font_size_override("font_size", 20)
    name_label.add_theme_color_override("font_color", color)
    box.add_child(name_label)
    var text := Label.new()
    text.add_theme_font_size_override("font_size", 16)
    box.add_child(text)
    var picker := HBoxContainer.new()
    box.add_child(picker)
    for i in TOP_IDS.size():
        var button := Button.new()
        button.text = TOP_NAMES[i].left(2)
        button.focus_mode = Control.FOCUS_NONE  # Space always charges
        button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        button.custom_minimum_size.y = 38
        button.toggle_mode = true
        button.pressed.connect(_select_type.bind(top, i))
        for state in ["normal", "hover", "pressed", "hover_pressed"]:
            var style := StyleBoxFlat.new()
            style.set_corner_radius_all(6)
            style.bg_color = Color("182337")
            if state == "hover":
                style.bg_color = Color("334564")
            elif state.ends_with("pressed"):
                style.bg_color = color.lightened(0.25)
                button.add_theme_color_override("font_" + state + "_color", Color("091328"))
            button.add_theme_stylebox_override(state, style)
        picker.add_child(button)
    var workshop := Workshop.new(top, box, _choose_part.bind(top))
    workshops[top] = workshop
    workshop.preset(0)
    var open := Button.new()
    open.text = "3D 組裝工坊   " + ("[G]" if right else "[F]")
    open.focus_mode = Control.FOCUS_NONE
    open.pressed.connect(_open_studio.bind(top))
    workshop.panel.add_child(open)
    var bars := {}
    for key in ["rpm", "tilt"]:
        var bar := ProgressBar.new()
        bar.show_percentage = false
        bar.custom_minimum_size = Vector2(240, 12)
        bar.max_value = RPM_MAX if key == "rpm" else _fall_tilt_deg
        var fill := StyleBoxFlat.new()
        fill.bg_color = color
        bar.add_theme_stylebox_override("fill", fill)
        var back := StyleBoxFlat.new()
        back.bg_color = Color(1.0, 1.0, 1.0, 0.12)
        bar.add_theme_stylebox_override("background", back)
        box.add_child(bar)
        bars[key] = bar
    ui.add_child(panel)
    panel.set_anchors_and_offsets_preset(
        Control.PRESET_BOTTOM_RIGHT if right else Control.PRESET_BOTTOM_LEFT,
        Control.PRESET_MODE_MINSIZE, 16)
    panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
    if right:
        panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
    var view: TopView
    if not autoplay and not _benchmark:
        view = TopView.new()
        ui.add_child(view)
        view.hide()
    _gauges[top] = {"view": view, "panel": panel, "picker": picker, "title": name_label, "rpm": bars.rpm, "tilt": bars.tilt, "text": text, "open": open,
        "right": right, "picking": null}


# M8.3: a panel keeps its aim-phase height after its picker hides, and at
# 960×540 that covered the result panel. Shrink it to its content again,
# still in its bottom corner.
func _fit_gauge(panel: PanelContainer, right: bool) -> void:
    panel.reset_size()
    panel.set_anchors_and_offsets_preset(
        Control.PRESET_BOTTOM_RIGHT if right else Control.PRESET_BOTTOM_LEFT,
        Control.PRESET_MODE_MINSIZE, 16)


func _update_gauges() -> void:
    for top in _gauges:
        var g: Dictionary = _gauges[top]
        var index := player_type if top == player else cpu_type
        g.title.text = (first_name if top == player else second_name) + " · " + TOP_NAMES[index]
        var picking := phase == Phase.AIM and not autoplay and not _busy(top)
        var w: Workshop = workshops[top]
        if w.active:
            g.title.text += " · " + Workshop.CAPS[w.parts.x]
        if fx:
            var light := top.get_node("SpinLight") as Finish
            var tint := Color(Workshop.COLORS[w.parts.x] if w.active else Finish.PALETTE[index])
            light.pulse(top.current_rpm() if phase == Phase.BATTLE and not pending_launch else 0.0, tint)
        var view: TopView = g.view
        if view:
            view.visible = picking and studio == null
            if view.visible:
                var area: Rect2 = g.panel.get_global_rect()
                var h := clampf(area.position.y - 155, 76, 152)
                view.size = Vector2(h * 360 / 284, h)
                view.position = Vector2(area.get_center().x - view.size.x / 2, area.position.y - h - 3)
                view.refresh(top, str(w.parts) if w.active else str(index))
        if brawling:
            g.title.text += "\n" + " · ".join(Brawl.SKILLS[index].map(func(s): return s.name))
        elif not autoplay and phase != Phase.RESULT:
            var side := 0 if top == player else 1
            var hotkey: String = "自動" if side == 1 and not local_duel else ("未預約" if touching() else ["Z", "O"][side])
            g.title.text += "\n" + skills.status(side, index, hotkey)
        w.panel.visible = picking
        g.picker.visible = picking
        if g.picking != picking:
            g.picking = picking
            _fit_gauge.call_deferred(g.panel, g.right)
        g.panel.visible = not brawling or phase == Phase.AIM   # its own display from the launch
        g.rpm.visible = not picking
        g.tilt.visible = not picking
        if picking:
            var bonus := "" if w.active or LAUNCH_RPM_BONUS[index] == 0.0 else " · 轉速 +%d%%" % roundi(LAUNCH_RPM_BONUS[index] * 100)
            g.open.text = "3D 組裝工坊" + ("" if touching() else "   [F]" if top == player else "   [G]")
            g.text.text = "%s · %.2f mm%s%s" % [
                "自訂" if w.active else TRAITS[index], top.center_of_mass.y * 1000.0, bonus,
                "" if touching() else " · [Q] 切換" if top == player else " · [E] 切換"]
            for i in TOP_IDS.size():
                g.picker.get_child(i).set_pressed_no_signal(not w.active and index == i)
            continue
        var rpm: float = top.current_rpm()
        var tilt: float = top.current_tilt_deg()
        g.rpm.value = rpm
        g.tilt.value = minf(tilt, _fall_tilt_deg)
        # Tilt bar from green to red as the rim nears the floor.
        var f: float = clampf(tilt / _fall_tilt_deg, 0.0, 1.0)
        var fill := g.tilt.get_theme_stylebox("fill") as StyleBoxFlat
        fill.bg_color = Color(0.3, 0.85, 0.35).lerp(Color(1.0, 0.25, 0.2), f)
        var notes: PackedStringArray = []
        if top.body_on_floor():
            notes.append("本體觸地")
        if phase != Phase.AIM and rpm < LOW_RPM_HINT:
            notes.append("快停了")
        g.text.text = "%5.0f RPM    傾斜 %4.1f°  %s" % [rpm, tilt, " ".join(notes)]


# Impacts: a ring at the contact, sized by the speed change the contact
# gives the player's top (|impulse| / mass, the same for the CPU's). One
# ring per contact; it grows while the tops touch, then fades.
func _track_hits() -> void:
    var info: Dictionary = player.other_top_impulse()
    if info.is_empty():
        if _in_hit:
            _in_hit = false
            _max_hit_dv = maxf(_max_hit_dv, _last_hit_dv)
        return
    if not _in_hit:
        _in_hit = true
        _hit_j = Vector3.ZERO
        _hit_ring = _spawn_ring(_ring_point(info.point))
    _hit_j += info.impulse
    (_hit_ring.node as Node3D).position = _ring_point(info.point)   # follows a sliding contact
    _last_hit_dv = _hit_j.length() / DiagnosticTop.MASS
    _last_hit_age = 0.0
    _hit_ring.radius = 0.012 + 0.012 * minf(_last_hit_dv, 3.0)
    _hit_ring.age = 0.0
    _max_hit_dv = maxf(_max_hit_dv, _last_hit_dv)


# Above the top faces, so the bodies do not hide the ring.
func _ring_point(p: Vector3) -> Vector3:
    return Vector3(p.x, maxf(p.y, DiagnosticTop.BODY_Y + DiagnosticTop.HEIGHT * 0.5 + 0.001), p.z)


func _spawn_ring(point: Vector3) -> Dictionary:
    var ring := MeshInstance3D.new()
    var mesh := TorusMesh.new()
    mesh.inner_radius = 0.85
    mesh.outer_radius = 1.0
    mesh.rings = 32
    ring.mesh = mesh
    var mat := StandardMaterial3D.new()
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.albedo_color = Color(1.0, 0.95, 0.5, 1.0)
    ring.material_override = mat
    ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    ring.position = point
    add_child(ring)
    var r := {"node": ring, "age": 0.0, "radius": 0.012}
    _rings.append(r)
    return r


func _update_rings(delta: float) -> void:
    for r in _rings.duplicate():
        r.age += delta
        var node: MeshInstance3D = r.node
        if r.age >= HIT_RING_LIFE_S:
            node.queue_free()
            _rings.erase(r)
            continue
        var f: float = r.age / HIT_RING_LIFE_S
        var s: float = r.radius * (1.0 + 0.6 * f)
        node.scale = Vector3(s, s * 0.3, s)
        var mat := node.material_override as StandardMaterial3D
        var c: Color = mat.albedo_color
        c.a = 1.0 - f
        mat.albedo_color = c


func _place_result_panel() -> void:
    result_panel.reset_size()
    var view: Vector2 = get_viewport().get_visible_rect().size
    result_panel.position = Vector2((view.x - result_panel.size.x) * 0.5, 60.0)


func _clear_hits() -> void:
    for r in _rings:
        (r.node as Node).queue_free()
    _rings.clear()
    _in_hit = false
    _hit_j = Vector3.ZERO
    _hit_ring = {}
    _last_hit_dv = 0.0
    _last_hit_age = INF
    _max_hit_dv = 0.0


# Colour the top's body and add a stripe across its top face, so its spin
# shows. Visual only: no collision shape is added.
func _paint_top(top: DiagnosticTop, color: Color) -> void:
    for child in top.get_children():
        if child is MeshInstance3D and child.mesh is CylinderMesh \
                and is_equal_approx(child.mesh.top_radius, DiagnosticTop.RADIUS):
            var mat := StandardMaterial3D.new()
            mat.albedo_color = color
            Finish.polish(mat, 0.40, 0.30)
            child.material_override = mat
    # Decorative meshes only. Each pattern sits on its own upper surface.
    var patterns := Node3D.new()
    patterns.name = "Patterns"
    top.add_child(patterns)
    # M8.0: every type is drawn as its parts since M7.4; a top that keeps the
    # balance preset never passes _apply_type, so start hidden here.
    patterns.hide()
    for i in TOP_IDS.size():
        var face := Node3D.new()
        patterns.add_child(face)
        face.visible = i == 0
        face.position.y = DiagnosticTop.BODY_Y + DiagnosticTop.HEIGHT * 0.5
        if i == 2:
            face.position.y = WEIGHT_CENTRES[i] + DiagnosticTop.WEIGHT_HEIGHT * 0.5
        Finish.crown(face, i, color)
    if fx:
        var light := Finish.new()
        light.name = "SpinLight"
        top.add_child(light)


# The arena's visible surface: its profile (floor, fillet, wall) turned
# about the vertical axis.
func _build_arena_mesh() -> void:
    var old := get_node_or_null("ArenaMesh")
    if old != null:
        remove_child(old)
        old.queue_free()
    var profile := PackedVector2Array()
    var rho_start: float = arena._cx + arena.fillet * arena._t.x
    for i in 17:
        var rho: float = rho_start * float(i) / 16.0
        profile.append(Vector2(rho, arena.floor_height(rho)))
    var a0: float = atan2(arena._t.y, arena._t.x)
    for i in range(1, 17):
        var a: float = lerpf(a0, 0.0, float(i) / 16.0)
        profile.append(Vector2(arena._cx, arena._cy) + arena.fillet * Vector2(cos(a), sin(a)))
    profile.append(Vector2(arena.radius, arena._cy + 0.03))
    profile.append(Vector2(arena.radius + 0.01, arena._cy + 0.03))
    profile.append(Vector2(arena.radius + 0.01, -0.01))

    if league:
        profile = PackedVector2Array([Vector2.ZERO, Vector2(0.125, 0), Vector2(0.15, 0)])
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var segments := 96
    for s in segments:
        var t0: float = TAU * float(s) / segments
        var t1: float = TAU * float(s + 1) / segments
        for k in profile.size() - 1:
            if league and k == 1 and Circuit.slot_angle((t0 + t1) * 0.5):
                continue
            var p0 := profile[k]
            var p1 := profile[k + 1]
            var a := Vector3(p0.x * cos(t0), p0.y, p0.x * sin(t0))
            var b := Vector3(p0.x * cos(t1), p0.y, p0.x * sin(t1))
            var c := Vector3(p1.x * cos(t1), p1.y, p1.x * sin(t1))
            var d := Vector3(p1.x * cos(t0), p1.y, p1.x * sin(t0))
            for vertex in ([a, c, b, a, d, c] if not league or k > 0 else [a, d, c]):
                st.set_uv(Vector2(vertex.x, vertex.z) / 0.30 + Vector2(0.5, 0.5))
                st.add_vertex(vertex)
    st.generate_normals()
    var mesh_node := MeshInstance3D.new()
    mesh_node.name = "ArenaMesh"
    mesh_node.mesh = st.commit()
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(Venue.FLOOR[field])
    mat.roughness = 0.6
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    preload("res://scripts/game/arena_art.gd").apply(mat, field)
    mesh_node.material_override = mat
    add_child(mesh_node)
    if league:
        Circuit.decorate(mesh_node)


# ========================================
# Battle flow
# ========================================

# One launch from the seed's sequence: (aim offset deg, m/s, RPM). Three
# draws in this order, so a seed gives the same battles as before.
func _random_launch() -> PackedFloat64Array:
    var aim: float = rng.randf_range(-CPU_AIM_SPREAD_DEG, CPU_AIM_SPREAD_DEG)
    var speed: float = rng.randf_range(cpu_range[0], cpu_range[1])
    var rpm: float = roundf(rng.randf_range(cpu_range[2], cpu_range[3]) / RPM_STEP) * RPM_STEP
    return PackedFloat64Array([aim, speed, rpm])


func _new_battle(restart := false) -> void:
    tape.clear()
    highlight_saved = false
    peak_dv = -1.0
    peak_time = -1.0
    for effect in skill_art:
        if is_instance_valid(effect):
            effect.free()
    skill_art.clear()
    for overlay in skill_screen:
        overlay.free()
    skill_screen.clear()
    _clear_brawl()
    _clear_showcase()
    if menu or fx:
        _apply_effects()
    if director:
        director.stop()
    skills = Skills.new()
    if _cpu_skill_edge():
        skills.energy[1] = 100.0
    for tween in departures:
        tween.kill()
    departures.clear()
    if audio:
        audio.clear()
    if fx:
        fx.reset()
    circuit.begin(restart)
    if circuit.round_no == 1 and circuit.score == Vector2i.ZERO:
        career_log = {"rounds": 0, "types": [], "finishes": [], "skill_wins": 0}
    for model in debris:
        model.free()
    debris.clear()
    player.show()
    cpu.show()
    rng.seed = seed_value
    test = base_case.duplicate()
    var hz_scale: int = maxi(1, int(ProjectSettings.get_setting(
        "spin_arena/physics_hz_scale", 1)))
    test.physics_hz *= hz_scale
    test.battle_time_limit_s = 30.0
    if league:
        test.arena_radius_m = 0.25  # Keep the analytic wall beyond the exit line.
    arena = ArenaProfile.from_test(test)
    _build_arena_mesh()
    if venue:
        venue.reset(field)

    # The CPU's launch for this seed: aimed roughly at the player's side.
    var cpu_pick: PackedFloat64Array = _random_launch()
    cpu_aim_deg = cpu_pick[0]
    cpu_speed = cpu_pick[1]
    cpu_rpm = cpu_pick[2]
    if tactics:
        var role := cpu_type
        if cup or career:
            role = Tournament.TYPES[menu.profile.rival() if career else cup.entrants[1]]
        var plan := CpuTactics.launch(role, cpu_pick, cpu_range, CPU_AIM_SPREAD_DEG, Vector2(RPM_MIN, RPM_MAX))
        cpu_aim_deg = plan[0]
        cpu_speed = plan[1]
        cpu_rpm = plan[2]
    # Keep the same random draws and all physical parameters for each level.
    if difficulty == 0:
        cpu_aim_deg *= 1.5
        cpu_speed *= 0.8
        cpu_rpm = maxf(RPM_MIN, cpu_rpm - 500.0)
    elif difficulty == 2:
        cpu_aim_deg *= 0.45
        cpu_rpm = minf(RPM_MAX, cpu_rpm + 600.0)
    if autoplay:
        var pick: PackedFloat64Array = _random_launch()
        aim_deg = 180.0 + pick[0]
        player_speed = pick[1]
        spin_rpm = pick[2]
        if not player_launch.is_empty():
            aim_deg = player_launch[0]
            player_speed = player_launch[1]
            spin_rpm = player_launch[2]
    if not cpu_launch.is_empty():
        cpu_aim_deg = cpu_launch[0]
        cpu_speed = cpu_launch[1]
        cpu_rpm = cpu_launch[2]

    locked.fill(false)
    p2_charging = false
    p2_charge = 0.0
    if local_duel:
        cpu_aim_deg = 0.0
        cpu_rpm = 1500.0
        cpu_speed = SPEED_MIN
        aim_deg = 180.0
        spin_rpm = 1500.0

    credited = false
    if cup or career:
        var rival: int = menu.profile.rival() if career else cup.entrants[1]
        second_name = Tournament.NAMES[rival]
        cpu_type = Tournament.TYPES[rival]
        workshops[cpu].preset(cpu_type)
        cpu_aim_deg *= Tournament.AIM[rival]
        cpu_speed = clampf(cpu_speed * Tournament.POWER[rival], SPEED_MIN, SPEED_MAX)
        cpu_rpm = clampf(cpu_rpm + Tournament.RPM[rival], RPM_MIN, RPM_MAX)
        if career:   # M7.2: rivals sharpen from the second season
            var boost: Vector2 = menu.profile.season_boost()
            cpu_aim_deg *= boost.x
            cpu_rpm = clampf(cpu_rpm + boost.y, RPM_MIN, RPM_MAX)
    PhysicsStateReset.reset(test, player, floor_body, floor_shape,
        wall_body, wall_shape, edge_body, cpu)
    for top in [player, cpu]:
        var w: Workshop = workshops[top]
        if w.active:
            _assemble(top, w.parts)
        else:
            var index := player_type if top == player else cpu_type
            if index != 0 or top == cpu:
                _apply_type(top, index)
            else:
                top.arena_floor_friction *= Venue.GRIP[field]
    edge_body.visible = false
    wall_body.visible = false
    player.hold(_start_xform(Vector2(START_RADIUS, 0.0), LAUNCH_TILT_DEG))
    cpu.hold(_start_xform(Vector2(-START_RADIUS, 0.0), -LAUNCH_TILT_DEG))
    judge = null
    hits = 0
    _was_touching = false
    charge = 0.0
    charging = false
    phase = Phase.AIM
    pending_launch = false
    result_label.text = ""
    result_detail.text = ""
    result_panel.visible = false
    _clear_hits()
    _shot_times = [0.3, 1.0, 3.0]
    _frame_ms = []
    _aim_wait = aim_hold_s
    if fx and not autoplay and not _benchmark:
        _present_round.call_deferred()
    if autoplay and _aim_wait <= 0.0:
        _launch()


# ========================================
# M6.2 presentation: VS card, entrances, celebration
# ========================================

# Deferred from _new_battle, so a round set up behind the menu or a paused
# tree shows nothing; the next round started from the menu presents.
func _present_round() -> void:
    if fx == null or phase != Phase.AIM or not showcase.is_empty() or studio != null:
        return
    if get_tree().paused or (menu and menu.visible):
        return
    var roles := [player_type, cpu_type]
    var types := []
    var marks := []
    for i in 2:
        types.append(_type_label(player if i == 0 else cpu, roles[i]))
        marks.append([Brawl.SKILLS[roles[i]][Brawl.ULTIMATE].name if brawling else Skills.NAMES[roles[i]], Skills.COLORS[roles[i]]])
    var card := Showcase.VsScreen.new()
    battle_ui.add_child(card)
    battle_ui.move_child(card, 0)
    card.setup([first_name, second_name], types, marks, roles, Showcase.TEAM,
        _stage_cue.bind(2, "vs", -12.0, 1.0))
    for i in 2:   # M7.3: a custom build shows its cap, a preset its assembly
        var shop: Workshop = workshops[player if i == 0 else cpu]
        card.pictures[i] = Workshop.part_art(0, shop.parts.x) if shop.active else Workshop.preset_art(roles[i])
    showcase.append(card)
    for i in 2:
        var entry := Showcase.Entrance.new()
        fx.add_child(entry)
        entry.begin(player if i == 0 else cpu, roles[i], [0.12, 0.32][i], Color(Skills.COLORS[roles[i]]),
            _stage_cue.bind(i, "entry", -17.0, [1.0, 0.78, 1.22, 1.1][roles[i]]))
        showcase.append(entry)


# M6.3: the jukebox asks every frame which track fits: the menu's, or the phase's.
func _music_track() -> String:
    if menu and menu.visible:
        return "menu"
    return ["aim", "battle", "result"][phase]


func _stage_cue(slot: int, key: String, gain: float, pitch: float) -> void:
    if audio:
        audio.stage(slot, key, gain, pitch)


func _type_label(top: DiagnosticTop, role: int) -> String:
    return ("工坊 " if workshops[top].active else "") + TOP_NAMES[role]


# End the entrances on their held poses and take the VS card away.
func _settle_showcase() -> void:
    for node in showcase:
        if not is_instance_valid(node):
            continue
        if node is Showcase.Entrance:
            node.finish()
        elif node is Showcase.VsScreen:
            node.hide()
            node.set_process(false)


func _clear_showcase() -> void:
    for node in showcase:
        if is_instance_valid(node):
            if node is Showcase.Entrance:
                node.finish(false)
            node.free()
    showcase.clear()


func _celebrate() -> void:
    if fx == null or judge == null or judge.winner == 0:
        return
    var i: int = judge.winner - 1
    var top: DiagnosticTop = player if i == 0 else cpu
    var role: int = player_type if i == 0 else cpu_type
    var accent := Color(Skills.COLORS[role])
    var complete := league and circuit.complete()
    var banner := Showcase.CelebrationScreen.new()
    battle_ui.add_child(banner)
    battle_ui.move_child(banner, 0)
    banner.setup(i, "CHAMPION" if complete else "VICTORY", "%s  ·  %s  ·  %s" % [
        first_name if i == 0 else second_name, _type_label(top, role), Brawl.SKILLS[role][Brawl.ULTIMATE].name if brawling else Skills.NAMES[role]],
        Showcase.TEAM[i], accent)
    showcase.append(banner)
    if top.visible:
        var crown := Showcase.Crown.new()
        fx.add_child(crown)
        crown.begin(top, Showcase.TEAM[i], accent, seed_value * 2 + i)
        showcase.append(crown)


func _start_xform(offset: Vector2, tilt_deg: float) -> Transform3D:
    var o := Vector3(offset.x, test.start_height_m, offset.y)
    o.y += arena.floor_height(offset.length())
    return Transform3D(Basis(Vector3.RIGHT, deg_to_rad(tilt_deg)), o)


func _launch() -> void:
    _settle_showcase()
    if not autoplay:
        player_speed = lerpf(SPEED_MIN, SPEED_MAX, charge)
    var dir := Vector3(cos(deg_to_rad(aim_deg)), 0.0, -sin(deg_to_rad(aim_deg)))
    var cpu_dir := Vector3(cos(deg_to_rad(cpu_aim_deg)), 0.0, -sin(deg_to_rad(cpu_aim_deg)))
    if brawling:
        _begin_brawl()
    test.launch_offset_m = Vector2(START_RADIUS, 0.0)
    test.launch_tilt_deg = LAUNCH_TILT_DEG
    test.launch_rpm = spin_rpm * (1.0 if brawling else launch_gain(player))
    test.launch_linear_velocity = dir * player_speed
    test.top2_launch_offset_m = Vector2(-START_RADIUS, 0.0)
    test.top2_launch_tilt_deg = -LAUNCH_TILT_DEG
    test.top2_launch_rpm = cpu_rpm * (1.0 if brawling else launch_gain(cpu))
    test.top2_launch_linear_velocity = cpu_dir * cpu_speed
    for top in [player, cpu]:
        var w: Workshop = workshops[top]
        if w.active:
            var ids := w.parts + Vector3i.ONE
            print("%s_parts=%d,%d,%d" % ["player" if top == player else "cpu", ids.x, ids.y, ids.z])
        elif workshops[player].active or workshops[cpu].active:
            print("%s_top=%s" % ["player" if top == player else "cpu",
                TOP_IDS[player_type if top == player else cpu_type]])
    if not workshops[player].active and not workshops[cpu].active and (player_type != 0 or cpu_type != 0):
        print("tops player=%s cpu=%s com_mm=%.2f,%.2f" % [
            TOP_IDS[player_type], TOP_IDS[cpu_type],
            player.center_of_mass.y * 1000.0, cpu.center_of_mass.y * 1000.0])
    var first: Workshop = workshops[player]
    var second: Workshop = workshops[cpu]
    burst.reset(not brawling and (first.active or second.active), Workshop.BLADES[first.parts.y], Workshop.BLADES[second.parts.y])
    judge = BattleJudge.new(test)
    _max_arena_overlap = 0.0
    _max_top_overlap = 0.0
    _max_speed = 0.0
    _max_radius = 0.0
    _finite = true
    hold_steps = 0
    pending_launch = true
    phase = Phase.BATTLE
    if audio:
        audio.loop.stop()
        audio.cue("launch")


# ========================================
# M9.0 real-time brawl
# ========================================

# The launch sets the opening spin: 80 to 100 % of the gauge by the power bar.
func _begin_brawl() -> void:
    var starts := Vector2(lerpf(80.0, 100.0, inverse_lerp(SPEED_MIN, SPEED_MAX, player_speed)), [86.0, 92.0, 98.0][difficulty])
    if local_duel:
        starts.y = lerpf(80.0, 100.0, inverse_lerp(SPEED_MIN, SPEED_MAX, cpu_speed))
    elif autoplay:
        starts = Vector2(92.0, 92.0)
    spin_rpm = Brawl.rpm_for(starts.x)
    cpu_rpm = Brawl.rpm_for(starts.y)
    brawl = Brawl.new()
    brawl.setup(self, starts)
    if autoplay and shots_dir.is_empty():
        return
    brawl_art = BrawlFX.new()
    add_child(brawl_art)
    brawl_art.setup(brawl, func(at: Vector3, speed: float):
        if fx:
            fx.impact(at, speed, brawl.time))
    brawl.art = brawl_art
    brawl_hud = BrawlHUD.new()
    battle_ui.add_child(brawl_hud)
    battle_ui.move_child(brawl_hud, 0)
    brawl_hud.setup(self)


func _clear_brawl() -> void:
    brawl = null
    if brawl_art:
        brawl_art.free()
        brawl_art = null
    if brawl_hud:
        brawl_hud.free()
        brawl_hud = null


# Held keys steer; the camera looks along +z, so up on screen is +z and right -x. A lone
# player may use the arrows as well.
func _brawl_input() -> void:
    for i in (2 if local_duel else 1):
        var keys: Array = Brawl.MOVE[i]
        var held := func(j: int) -> float:
            return 1.0 if Input.is_key_pressed(keys[j]) or (not local_duel and Input.is_key_pressed(Brawl.MOVE[1][j])) else 0.0
        var lean: Vector2 = touch.stick[i] if touch else Vector2.ZERO
        brawl.sides[i].wish = Vector3(held.call(0) - held.call(1) - lean.x, 0.0, held.call(2) - held.call(3) - lean.y).limit_length(1.0)


func _brawl_key(key: int) -> bool:
    for i in (2 if local_duel else 1):
        if Brawl.ACTIONS[i].has(key):
            brawl.act(self, i, Brawl.ACTIONS[i][key])
            return true
    return false


# A skill went off: its sound, and for an ultimate the caster's screen art.
func brawl_cast(i: int, role: int, slot: int, title: String) -> void:
    if audio:
        audio.special(i, Skills.CUES[role])
    if slot != Brawl.ULTIMATE or fx == null:
        return
    var overlay := preload("res://scripts/game/skill_screen.gd").new()
    battle_ui.add_child(overlay)
    battle_ui.move_child(overlay, 0)
    overlay.setup(i, role, Color(Skills.COLORS[role]), (first_name if i == 0 else second_name) + "  ·  " + title)
    skill_screen.append(overlay)
    if director:
        director.skill()


# A knocked-out top comes apart, so it looks and sounds like a burst.
func _look(reason: String) -> String:
    return {"ko": "burst", "both_ko": "both_burst"}.get(reason, reason)


func _physics_process(delta: float) -> void:
    if phase != Phase.BATTLE:
        return
    if pending_launch:
        # Launch on a step already at the case's rate (see the runner).
        var want: float = 1.0 / test.physics_hz
        if absf(delta - want) > want * 1e-6:
            return
        hold_steps += 1
        if hold_steps < 3:
            return
        PhysicsStateReset.launch(test, player)
        PhysicsStateReset.launch_second(test, cpu)
        pending_launch = false
        launch_frame = Engine.get_physics_frames()
        if not autoplay and not _benchmark:
            tape.append(player.global_transform)
            tape.append(cpu.global_transform)
        if _benchmark:
            _intervals.clear()
            _last_us = 0
            _start_us = Time.get_ticks_usec()
        return
    if not (player.active and cpu.active):
        return
    # The state after the last physics step.
    var step: int = Engine.get_physics_frames() - launch_frame
    var t: float = float(step) / test.physics_hz
    var touching := player.touching_other_top()
    if touching and not _was_touching:
        hits += 1
    _was_touching = touching
    var previous_contact := _in_hit
    _track_hits()
    if not autoplay and not _benchmark:
        if _in_hit and _last_hit_dv > peak_dv:
            peak_dv = _last_hit_dv
            peak_time = tape.size() / (2.0 * test.physics_hz)
        tape.append(player.global_transform)
        tape.append(cpu.global_transform)
    if fx and _in_hit and not previous_contact:
        venue.flash = 1.0
        fx.impact(_hit_ring.node.position, _last_hit_dv, t)
        if director:
            # Brawls trade many blows; only an ultimate slows them down.
            director.impact(minf(_last_hit_dv, 1.1) if brawl else _last_hit_dv)
    if audio and _in_hit and not previous_contact:
        audio.hit(t, _last_hit_dv)
    if league and _in_hit and not previous_contact:
        circuit.impact(t)
    for top in [player, cpu]:
        var o: Vector2 = top.last_overlaps()
        if o.x > _max_arena_overlap:
            _max_arena_overlap = o.x
            _arena_overlap_t = t
        if o.y > _max_top_overlap:
            _max_top_overlap = o.y
            _top_overlap_t = t
        _max_speed = maxf(_max_speed, top.linear_velocity.length())
        var p: Vector3 = top.global_position
        _max_radius = maxf(_max_radius, Vector2(p.x, p.z).length())
        if not (p.is_finite() and top.linear_velocity.is_finite()
                and top.angular_velocity.is_finite()):
            _finite = false
    if brawl:
        if not autoplay:
            _brawl_input()
        var over := brawl.tick(self, delta)
        if over != "":
            judge._finish([0, 2, 1, 0][brawl.lost], over, t, step)
            if over.ends_with("ko"):
                _scatter(brawl.lost)
            _end_battle()
        return
    if league and _check_exits(step, t):
        return
    var broken := burst.sample(_in_hit, _last_hit_dv)
    if broken != 0:
        judge._finish(0 if broken == 3 else 3 - broken, "both_burst" if broken == 3 else "burst", t, step)
        _scatter(broken)
        _end_battle()
        return
    judge.add(1, step, t, player.current_rpm(), player.body_on_floor())
    judge.add(2, step, t, cpu.current_rpm(), cpu.body_on_floor())
    if judge.finished():
        if league and judge.reason == "time_limit":
            var gap := player.current_rpm() - cpu.current_rpm()
            judge.winner = 0 if absf(gap) < 0.01 else (1 if gap > 0 else 2)
        _end_battle()
        return
    if (not autoplay or _autoplay_skills) and not _benchmark:
        var cast := skills.used.count(true)
        skills.tick(self, t, delta, _in_hit and not previous_contact)
        if director and skills.used.count(true) > cast:
            director.skill()
    if league:
        for i in 2:
            var previous: int = circuit.triggers[i]
            circuit.rail(player if i == 0 else cpu, i, t)
            if fx and t <= circuit.boosted[i]:
                fx.trace(i, player.global_transform if i == 0 else cpu.global_transform, t)
            if audio and circuit.triggers[i] != previous:
                audio.cue("rail", -16.0, 1.0 if i == 0 else 0.83)


func _check_exits(step: int, t: float) -> bool:
    var exits := [Circuit.exit_kind(player.global_position), Circuit.exit_kind(cpu.global_position)]
    if exits[0] == "" and exits[1] == "":
        return false
    if exits[0] != "" and exits[1] != "":
        judge._finish(0, "both_exit", t, step)
    else:
        var lost := 0 if exits[0] != "" else 1
        judge._finish(2 - lost, circuit.finish_reason(lost, exits[lost], t), t, step)
    for i in 2:
        var top: DiagnosticTop = player if i == 0 else cpu
        var start := top.global_position
        var velocity := top.linear_velocity
        top.hold(top.global_transform)
        if exits[i] != "":
            var tween := create_tween()
            departures.append(tween)
            tween.tween_method(_depart.bind(top, start, velocity, exits[i] == "pocket"), 0.0, 1.0, 0.48)
    _end_battle()
    return true


func _depart(u: float, top: DiagnosticTop, start: Vector3, v: Vector3, pocket: bool) -> void:
    var radial := Vector3(start.x, 0, start.z).normalized()
    var pos := start + u * (radial * (0.015 if pocket else 0.045) + v * 0.04)
    pos.y = start.y - 0.065 * u * u
    if not pocket:
        pos.y += 0.15 * u * (1.0 - u)
    top.global_position = pos
    if fx and top.visible:
        fx.trail(0 if top == player else 1, top.global_transform)
    if u >= 1.0:
        top.hide()


func _scatter(mask: int) -> void:
    for i in 2:
        var top: DiagnosticTop = player if i == 0 else cpu
        top.hold(top.global_transform)
        if not (mask & (1 << i)):
            continue
        var w: Workshop = workshops[top]
        var ids := w.parts
        var model := Workshop.Assembly.new()
        add_child(model)
        debris.append(model)
        model.global_position = Vector3(top.global_position.x, 0, top.global_position.z)
        model.build(ids, Workshop.HEIGHT_MM[ids.y] * 0.001, Workshop.SPOKES[ids.x],
            Workshop.BLADES[ids.y], Color(Workshop.COLORS[ids.x]), w.team)
        var view: Transform3D = top.global_transform * w.preview.transform
        for piece in model.pieces:
            piece.global_transform = view * piece.transform
        top.hide()
        model.scatter(0.0 if i == 0 else PI)


func _end_battle() -> void:
    if _benchmark:
        _report_benchmark(Time.get_ticks_usec() - _start_us)
    phase = Phase.RESULT
    if director:
        director.stop()
    for overlay in skill_screen:
        overlay.hide()
    for effect in skill_art:
        if is_instance_valid(effect):
            effect.hide()
    _settle_showcase()
    if fx:
        # M8.0: mark how the round ended at the losing top(s).
        for i in 2:
            if judge.winner == 0 or judge.winner == 2 - i:
                var loser: DiagnosticTop = player if i == 0 else cpu
                fx.finish(_look(judge.reason), loser.global_position, i)
    # Slow only the visual departure and debris after the deciding tick.
    if fx and (not departures.is_empty() or not debris.is_empty()):
        fx.speed = BattleFX.FINISH_SPEED
        for tween in departures:
            tween.set_speed_scale(fx.speed)
        for model in debris:
            model.motion.set_speed_scale(fx.speed)
    var text: String
    match judge.winner:
        0:
            text = "平手"
        1:
            text = "你贏了"
        _:
            text = "你輸了"
    if league:
        circuit.settle(judge.winner, judge.reason)
        if career and not career_log.is_empty():
            career_log.rounds = circuit.round_no
            career_log.types.append(player_type)
            if judge.winner == 1:
                career_log.finishes.append(judge.reason)
                if skills.used[0]:
                    career_log.skill_wins += 1
        if circuit.complete():
            text = "你贏得比賽" if judge.winner == 1 else second_name + " 贏得比賽"
        print("League round %d score %s rails %s" % [circuit.round_no, circuit.score, circuit.triggers])
    if local_duel and judge.winner != 0:
        text = "P%d %s" % [judge.winner, "贏得比賽" if league and circuit.complete() else "贏得本局"]
    if audio:
        var sound_winner := 1 if local_duel and judge.winner != 0 else judge.winner
        audio.finish(_look(judge.reason), sound_winner, league and circuit.complete())
    var why := {"dash": "衝刺落袋", "pocket": "落袋", "out": "出界", "both_exit": "同時離場",
        "burst": "爆裂分解", "both_burst": "同時分解", "fall": "倒地", "spin_out": "停轉", "time_limit": "時間到",
        "both_fall": "同時倒地", "both_spin_out": "同時停轉",
        "ko": "擊破", "both_ko": "同時擊破"}
    var accent := Color("ffcd79")
    if judge.winner != 0:
        accent = Color("64dfff") if judge.winner == 1 else Color("ff9775")
    result_label.add_theme_color_override("font_color", accent)
    result_panel.get_theme_stylebox("panel").border_color = accent
    result_label.text = "%s（%s）" % [text, why.get(judge.reason, judge.reason)]
    var d: PackedStringArray = []
    d.append("時間 %.2f 秒    碰撞 %d 次    最大撞擊 %.2f m/s" % [judge.end_time, hits, _max_hit_dv])
    if brawl:
        for i in 2:
            var s := brawl.sides[i]
            d.append("%s    造成傷害 %d    剩餘裝甲 %d%%    剩餘轉速 %d%%" % [first_name if i == 0 else second_name,
                roundi(s.dealt), ceili(100.0 * s.hp / s.max_hp), ceili(s.spin)])
        print("brawl hp=%.3f,%.3f spin=%.1f,%.1f dealt=%.0f,%.0f roles=%d,%d" % [brawl.sides[0].hp / brawl.sides[0].max_hp,
            brawl.sides[1].hp / brawl.sides[1].max_hp, brawl.sides[0].spin, brawl.sides[1].spin,
            brawl.sides[0].dealt, brawl.sides[1].dealt, player_type, cpu_type])
    else:
        d.append(first_name + "    發射 %.0f° %.2f m/s %.0f RPM → 結束時 %.0f RPM、傾斜 %.1f°" % [
            _shown(aim_deg), player_speed, spin_rpm, player.current_rpm(), player.current_tilt_deg()])
        d.append(second_name + "  發射 %.0f° %.2f m/s %.0f RPM → 結束時 %.0f RPM、傾斜 %.1f°" % [
            _shown(cpu_aim_deg), cpu_speed, cpu_rpm, cpu.current_rpm(), cpu.current_tilt_deg()])
    if league:
        d.append("%s %d 比 %d %s　本局 +%d%s" % [first_name, circuit.score.x, circuit.score.y, second_name,
            circuit.awarded, "" if touching() else "　R " + ("生涯選單" if career else ("對戰表" if cup else "新比賽")) if circuit.complete() else "下一局"])
    elif not touching():
        d.append("按 R 開始下一場")
    if career and circuit.complete() and not credited:
        credited = true
        d.append(menu.profile.reward(judge.winner == 1, circuit.score, career_log))
    if tape.size() >= 4 and not touching():
        d.append("P 重播本局（重播中按 C 切換鏡頭）" + ("   H 最強碰撞" if peak_time >= 0 else ""))
        d.append("J 儲存本局精彩片段（取代舊片段，最多 8 秒）")
    result_detail.text = "\n".join(d)
    result_panel.visible = true
    _place_result_panel.call_deferred()   # after the labels resize
    _celebrate()
    print("step ", "native" if player.pair.native_step else "reference")
    print("battle seed=%d player=(%.0f deg, %.2f m/s, %.0f rpm) cpu=(%.0f deg, %.2f m/s, %.0f rpm) hits=%d -> %s" % [
        seed_value, aim_deg, player_speed, spin_rpm, cpu_aim_deg, cpu_speed,
        cpu_rpm, hits, judge.summary()])
    print("check seed=%d arena_overlap=%.4f mm (t=%.3f s) top_overlap=%.4f mm (t=%.3f s) max_speed=%.3f m/s max_radius=%.4f m finite=%s" % [
        seed_value, _max_arena_overlap * 1000.0, _arena_overlap_t,
        _max_top_overlap * 1000.0, _top_overlap_t,
        _max_speed, _max_radius, _finite])
    if not _frame_ms.is_empty():
        var sorted_ms := _frame_ms.duplicate()
        sorted_ms.sort()
        var total := 0.0
        for ms in sorted_ms:
            total += ms
        print("frames seed=%d: %d frames, mean %.2f ms, p95 %.2f ms, max %.2f ms" % [
            seed_value, sorted_ms.size(), total / sorted_ms.size(),
            sorted_ms[int(sorted_ms.size() * 0.95)], sorted_ms[-1]])
    if autoplay:
        if not shots_dir.is_empty():
            _result_wait = 20   # frames, so the result shows in the shot
            return
        _next_autoplay()


func _next_autoplay() -> void:
    battles_left -= 1
    if battles_left <= 0:
        get_tree().quit(0)
        return
    seed_value += 1
    _new_battle()


func _shot(tag: String) -> void:
    if shots_dir.is_empty() or DisplayServer.get_name() == "headless":
        return
    var img := get_viewport().get_texture().get_image()
    img.save_png(shots_dir.path_join("seed%d_%s.png" % [seed_value, tag]))


# ========================================
# Input, HUD
# ========================================

func _process(delta: float) -> void:
    if studio != null:
        return
    _show_spin()
    if audio:
        if phase == Phase.AIM and (charging or p2_charging):
            audio.sustain("charge", 0.7 + (charge if charging else p2_charge) * 1.7)
        elif phase == Phase.BATTLE and not pending_launch:
            audio.sustain("spin", maxf(player.current_rpm(), cpu.current_rpm()) / 1400.0)
        elif audio.loop.playing:
            audio.loop.stop()
    if autoplay and phase == Phase.AIM and _aim_wait > 0.0:
        _aim_wait -= delta
        if _aim_wait <= 0.0:
            _shot("aim")
            _launch()
    if phase == Phase.BATTLE and launch_frame >= 0 and not pending_launch:
        if _benchmark:
            var now := Time.get_ticks_usec()
            if _last_us != 0:
                _intervals.append(now - _last_us)
            _last_us = now
        _frame_ms.append(delta * 1000.0)
        var t: float = float(Engine.get_physics_frames() - launch_frame) / test.physics_hz
        if not _shot_times.is_empty() and t >= _shot_times[0]:
            _shot("t%.1f" % _shot_times.pop_front())
    if _result_wait > 0:
        _result_wait -= 1
        if _result_wait == 0:
            _result_wait = -1
            _shot("result")
            _next_autoplay()
    if phase == Phase.AIM and not autoplay and not (cup and cup.visible):
        if not locked[0]:
            aim_deg = _turn(aim_deg, delta, KEY_A, KEY_D, not local_duel)
        if local_duel and not locked[1]:
            cpu_aim_deg = _turn(cpu_aim_deg, delta, KEY_LEFT, KEY_RIGHT)
            if p2_charging:
                p2_time += delta
                p2_charge = 0.5 - 0.5 * cos(TAU * p2_time / CHARGE_PERIOD_S)
        if charging:
            charge_t += delta
            charge = 0.5 - 0.5 * cos(TAU * charge_t / CHARGE_PERIOD_S)
    if fx:
        fx.advance(delta)
        venue.update_view(delta, player.global_position, cpu.global_position, phase == Phase.BATTLE,
            director.offset if director else Vector3.ZERO, director.kick if director else 0.0)
    _update_rings(delta * fx.speed if fx else delta)
    _last_hit_age += delta
    _update_arrow()
    _update_hud()
    _update_gauges()


func _turn(angle: float, delta: float, left: Key, right: Key, arrows := false) -> float:
    var plus := Input.is_key_pressed(left) or (arrows and Input.is_key_pressed(KEY_LEFT))
    var minus := Input.is_key_pressed(right) or (arrows and Input.is_key_pressed(KEY_RIGHT))
    var turn := int(plus) - int(minus)
    return fposmod(angle + turn * AIM_STEP_DEG * delta, 360.0)


func _open_studio(top: DiagnosticTop) -> void:
    if studio != null or charging or p2_charging or _busy(top) or autoplay or phase != Phase.AIM:
        return
    _settle_showcase()
    studio = Studio.new()
    if career:
        studio.profile = menu.profile
    studio.local_duel = local_duel
    studio.cpu = top == cpu
    if studio.cpu:
        studio.save_path = "user://spin_p2.cfg" if local_duel else "user://spin_cpu.cfg"
    studio.initial = workshops[top].parts
    studio.closed.connect(_close_studio.bind(top), CONNECT_ONE_SHOT)
    battle_ui.hide()
    studio_layer.add_child(studio)


func _close_studio(apply: bool, parts: Vector3i, top: DiagnosticTop) -> void:
    if apply:
        _assemble(top, parts)
    studio = null
    battle_ui.show()
    _update_gauges()


func _open_saved_highlight() -> void:
    var clip := highlight_archive.load_latest()
    if clip.is_empty():
        menu.show_replay_tip("沒有可讀取的精彩片段。對戰結算時按 J 儲存。")
        return
    var playback := Replay.new()
    playback.frames.assign(clip.frames)
    playback.hz = clip.hz
    playback.peak = clip.peak
    playback.begin_archive(self, clip.field)


func _unhandled_input(event: InputEvent) -> void:
    if not (event is InputEventKey) or event.echo:
        return
    var key: int = event.keycode
    if studio != null:
        if event.pressed and key == KEY_ESCAPE:
            studio._finish(false)
        return
    if event.pressed and not event.echo and phase == Phase.RESULT and key == KEY_J and tape.size() >= 4 and not (cup and cup.visible):
        if not highlight_saved:
            highlight_saved = highlight_archive.save(tape, test.physics_hz, peak_time, field)
            result_detail.text += "\n" + ("精彩片段已儲存。回選單可觀看。" if highlight_saved else "無法儲存精彩片段。")
        return
    if event.pressed and phase == Phase.RESULT and key in [KEY_P, KEY_H] and tape.size() >= 4 and not (cup and cup.visible):
        if key == KEY_H and peak_time < 0:
            return
        var playback := Replay.new()
        playback.frames = tape
        playback.peak = peak_time
        playback.hz = test.physics_hz
        playback.begin(self, key == KEY_H)
        return
    if event.pressed and key == KEY_ESCAPE:
        if menu:
            _open_menu()
        else:
            get_tree().quit(0)
        return
    if career:
        if key == KEY_N or (key == KEY_R and phase != Phase.RESULT):
            return
        if key == KEY_R and event.pressed and circuit.complete():
            _open_menu(false)
            return
    if cup:
        if cup.visible:
            if event.pressed and key == KEY_R:
                if cup.champion >= 0:
                    _open_menu(false)
                else:
                    cup.hide()
            return
        if key == KEY_N or (key == KEY_R and phase != Phase.RESULT):
            return
        if key == KEY_R and event.pressed and circuit.complete():
            cup.settle(circuit.score)
            if cup.champion < 0:
                seed_value += 1
                _new_battle(true)
            elif audio:
                audio.cue("champion")
            return
    if brawling and phase == Phase.BATTLE:
        # R and the other shortcuts would restart or cover a live fight.
        if event.pressed and not autoplay and not pending_launch and _brawl_key(key):
            return
        if key not in [KEY_C, KEY_M]:
            return
    if event.pressed and not autoplay and not brawling and phase != Phase.RESULT:
        if key == KEY_Z or (local_duel and key == KEY_O):
            skills.toggle(0 if key == KEY_Z else 1)
            return
    if event.pressed and key == KEY_C and venue:
        venue.tracking = not venue.tracking
        if not venue.tracking:
            camera.transform = venue.home
            camera.fov = 50
            venue.base = venue.home.origin
            venue.base_fov = 50.0
        return
    if event.pressed and key == KEY_M and audio:
        audio.toggle()
        jukebox.set_muted(audio.muted)
        return
    if event.pressed and key in [KEY_F, KEY_G]:
        _open_studio(player if key == KEY_F else cpu)
        return
    if league and event.pressed and key == KEY_N:
        seed_value += 1
        _new_battle(true)
        return
    if event.pressed and key == KEY_R:
        if not league or phase != Phase.BATTLE:
            seed_value += 1
        _new_battle()
        return
    if phase != Phase.AIM or autoplay:
        return
    if local_duel:
        _duel_key(key, event.pressed)
        return
    if event.pressed and not charging and key == KEY_Q:
        _select_type(player, (player_type + 1) % TOP_IDS.size())
    elif event.pressed and not charging and key == KEY_E:
        _select_type(cpu, (cpu_type + 1) % TOP_IDS.size())
    elif event.pressed and (key == KEY_UP or key == KEY_W):
        spin_rpm = minf(RPM_MAX, spin_rpm + RPM_STEP)
    elif event.pressed and (key == KEY_DOWN or key == KEY_S):
        spin_rpm = maxf(RPM_MIN, spin_rpm - RPM_STEP)
    elif key == KEY_SPACE:
        if event.pressed and not charging:
            charging = true
            charge_t = 0.0
            charge = 0.0
        elif not event.pressed and charging:
            charging = false
            _launch()


func _duel_key(key: int, down: bool) -> void:
    if down and key == KEY_Q:
        _select_type(player, (player_type + 1) % TOP_IDS.size())
    elif down and key == KEY_E:
        _select_type(cpu, (cpu_type + 1) % TOP_IDS.size())
    elif down and not locked[0] and key in [KEY_W, KEY_S]:
        spin_rpm = clampf(spin_rpm + (RPM_STEP if key == KEY_W else -RPM_STEP), RPM_MIN, RPM_MAX)
    elif down and not locked[1] and key in [KEY_UP, KEY_DOWN]:
        cpu_rpm = clampf(cpu_rpm + (RPM_STEP if key == KEY_UP else -RPM_STEP), RPM_MIN, RPM_MAX)
    elif key == KEY_SPACE and not locked[0]:
        if down and not charging:
            charging = true
            charge_t = 0.0
            charge = 0.0
        elif not down and charging:
            charging = false
            locked[0] = true
    elif key in [KEY_ENTER, KEY_KP_ENTER] and not locked[1]:
        if down and not p2_charging:
            p2_charging = true
            p2_time = 0.0
            p2_charge = 0.0
        elif not down and p2_charging:
            p2_charging = false
            locked[1] = true
    if locked[0] and locked[1]:
        cpu_speed = lerpf(SPEED_MIN, SPEED_MAX, p2_charge)
        _launch()


func _update_arrow() -> void:
    aim_arrow.visible = phase == Phase.AIM
    p2_arrow.visible = local_duel and phase == Phase.AIM
    if aim_arrow.visible:
        _point(aim_arrow, START_RADIUS, aim_deg)
    if p2_arrow.visible:
        _point(p2_arrow, -START_RADIUS, cpu_aim_deg)


func _point(arrow: MeshInstance3D, x: float, angle: float) -> void:
    var dir := Vector3(cos(deg_to_rad(angle)), 0.0, -sin(deg_to_rad(angle)))
    arrow.basis = Basis(Vector3.UP, deg_to_rad(angle))
    arrow.position = Vector3(x, 0.004, 0.0) + dir * 0.036


# A direction as seen on screen: 0 is right, 90 up.
func _shown(angle: float) -> float:
    return fposmod(angle + 180.0, 360.0)


func _duel_status(i: int, angle: float, rpm: float, power: float, held: bool) -> String:
    var hint := "拖曳瞄準" if touching() else ("A/D W/S 空白" if i == 0 else "←/→ ↑/↓ Enter")
    var status := "已就緒" if locked[i] else ("蓄力中" if held else hint)
    return "P%d  %.0f°  %.0f RPM  %.2f m/s  %s" % [i + 1, _shown(angle), rpm, lerpf(SPEED_MIN, SPEED_MAX, power), status]


func touching() -> bool:
    return touch != null and touch.on


func _update_hud() -> void:
    hud.visible = not brawling or phase == Phase.AIM
    var lines: PackedStringArray = []
    var sound_status := ""
    if audio:
        sound_status = ("    聲音 " if touching() else "    M 聲音 ") + ("關" if audio.muted else "開")
    if menu:
        sound_status += ("    同機雙人" if local_duel else "    CPU " + ArenaMenu.LEVELS[difficulty] + _tactic_label()) + ("" if touching() else "    Esc 選單")
    lines.append("SPIN ARENA    種子 %d" % seed_value + sound_status)
    if venue:
        lines.append("%s場   摩擦 ×%.1f    %s%s鏡頭" % [Venue.NAMES[field], Venue.GRIP[field], "" if touching() else "C ", "跟隨" if venue.tracking else "固定"])
    if league:
        lines.append("搶 4 分　第 %d 局　%s %d 比 %d %s　%s" % [
            circuit.round_no, first_name, circuit.score.x, circuit.score.y, second_name, Tournament.STAGES[mini(2, cup.stage)] if cup else ("生涯 Lv.%d" % menu.profile.level() if career else ("" if touching() else "N 新比賽"))])
    if brawling:
        lines.append("即時格鬥　裝甲歸零或停轉即敗，限時 60 秒")
        if touching():
            lines.append("往想發射的方向拖曳瞄準，按住蓄力鈕，放開%s　%d%%" % ["就緒" if local_duel else "發射", roundi(80 + 20 * charge)])
            lines.append("開戰後　%s拖曳移動，點按鈕衝刺、放技能、用道具" % ("各自在左右半邊" if local_duel else "左側"))
            hud.text = "\n".join(lines)
            return
        lines.append("P1 空白鍵、P2 Enter 蓄力，放開就緒。力道越大，開場轉速越高" if local_duel
            else "按住空白鍵蓄力，放開發射。力道越大，開場轉速越高　%d%%" % roundi(80 + 20 * charge))
        lines.append("P1 WASD・空白衝刺・123・R・Q/E　P2 方向鍵・Enter 衝刺・JKL・I・U/O" if local_duel
            else "開戰後　WASD 移動　空白鍵衝刺　1 2 3 技能　R 終極技　Q E 道具")
        hud.text = "\n".join(lines)
        return
    match phase:
        Phase.AIM:
            if local_duel:
                lines.append(_duel_status(0, aim_deg, spin_rpm, charge, charging))
                lines.append(_duel_status(1, cpu_aim_deg, cpu_rpm, p2_charge, p2_charging))
                hud.text = "\n".join(lines)
                return
            lines.append(("方向 %.0f°（拖曳）  轉速 %.0f RPM" if touching() else "方向 %.0f°（←/→）  轉速 %.0f RPM（↑/↓）") % [_shown(aim_deg), spin_rpm])
            lines.append(("按住蓄力鈕" if touching() else "按住空白鍵蓄力") + "，放開發射    力道 %.2f m/s" % lerpf(SPEED_MIN, SPEED_MAX, charge))
        _:
            var t: float = 0.0
            if launch_frame >= 0 and not pending_launch:
                t = float(Engine.get_physics_frames() - launch_frame) / test.physics_hz
            if phase == Phase.RESULT and judge != null and judge.end_time >= 0.0:
                t = judge.end_time   # the tops keep moving; the battle does not
            lines.append("時間 %.1f / %.0f 秒    碰撞 %d 次" % [minf(t, 30.0), test.battle_time_limit_s, hits])
            if league and phase == Phase.BATTLE:
                lines.append(("" if cup or career or touching() else "R 重打本局　") + "加速軌　%s %s　%s %s" % [first_name,
                    "衝刺中" if t <= circuit.boosted[0] else "—", second_name,
                    "衝刺中" if t <= circuit.boosted[1] else "—"])
            if burst.enabled:
                lines.append("固鎖剩餘   %s %d%%    %s %d%%" % [first_name,
                    ceili(100 * maxf(0, 1 - burst.damage.x)), second_name, ceili(100 * maxf(0, 1 - burst.damage.y))])
            if _last_hit_age < HIT_TEXT_S:
                lines.append("撞擊！速度變化 %.2f m/s" % _last_hit_dv)
    hud.text = "\n".join(lines)


func _report_benchmark(elapsed: int) -> void:
    var steps := Engine.get_physics_frames() - launch_frame
    _intervals.sort()
    var n := _intervals.size()
    var late := 0
    for us in _intervals:
        if us * 60 > 1000000:
            late += 1
    print("BENCH ", JSON.stringify({
        "seed": seed_value, "hz": test.physics_hz, "steps": steps,
        "display": DisplayServer.get_name(), "elapsed_us": elapsed,
        "engine": ProjectSettings.get_setting("physics/3d/physics_engine"),
        "frames": n, "over_60hz": late,
        "p95_us": _intervals[ceili(n * 0.95) - 1] if n else 0,
        "max_us": _intervals[-1] if n else 0,
    }))
