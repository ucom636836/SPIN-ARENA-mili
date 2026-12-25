class_name PhysicsTestRunner
extends Node3D

# Loads PhysicsTestCase resources, runs each one `repeats` times from
# an identical reset, collects every physics step, writes CSVs and
# marks each case PASS / FAIL against its own limits.
#
# Command line (after "--"):
#   cases=B0-01,B0-02   run only these test ids (default: all)
#   out=<folder>        results folder (default: user://results/<time>)
#   autoquit            quit when done (always on in --headless);
#                       exit code 0 = all PASS and no regression,
#                       1 = any FAIL/INVALID or regression
#   baseline=<file>     baseline summary to compare with (default
#                       res://resources/baseline/test_summary_baseline.csv,
#                       or test_summary_baseline_jolt.csv on Jolt)
#   save_baseline       write this run's summary as the baseline instead
#                       of comparing (do it only after reviewing a change)
#
# Besides the CSVs, every run writes regression.csv and report.md.

const CASE_DIR := "res://resources/test_cases"
const HOLD_STEPS := 3

const SUMMARY_HEADER := (
    "test_id,status,max_tilt,fall_time,energy_change,"
    + "runs,stable_spin_duration,energy_rebound_j,energy_rebound_ratio,"
    + "max_penetration_mm,momentum_drift,energy_drift,repeat_rpm_diff,"
    + "initial_rpm,launch_rpm,top_friction,top_bounce,floor_friction,floor_bounce,"
    + "effective_friction,effective_bounce,physics_hz,gyroscopic_correction,"
    + "wall_friction,wall_bounce,effective_wall_friction,effective_wall_bounce,"
    + "wall_impacts,mean_restitution,max_restitution,max_wall_penetration_mm,"
    + "tilt_at_wall,max_tilt_after_wall,air_episodes,max_air_height_mm,"
    + "max_up_velocity,min_normal_alignment,precession_rate,precession_theory,"
    + "precession_error,com_height_mm,mass_model,inertia_x,inertia_y,weight_y_mm,"
    + "continuous_cd,max_floor_impact_speed,max_wall_impact_speed,"
    + "floor_pen_per_step_travel,wall_pen_per_step_travel,"
    + "edge_contact_time,max_edge_penetration_mm,max_edge_impact_speed,"
    + "max_com_rise_mm,max_air_time,speculative_steps,max_edge_shift_mm,"
    + "oscillation_period_s,period_theory_s,notes")

const RUN_HEADER := (
    "test_id,run,end_reason,end_time,steps,first_rpm,final_rpm,"
    + "max_tilt,fall_time,stable_spin_duration,energy_start,energy_end,"
    + "energy_rebound_j,max_penetration_mm,momentum_drift,energy_drift,"
    + "collisions,max_tensor_mismatch,max_attitude_residual_rad,bias_energy_sum_j,"
    + "raw_energy_rebound_j,wall_impacts,restitutions,max_wall_penetration_mm,"
    + "tilt_at_wall,max_tilt_after_wall,air_episodes,max_air_height_mm,"
    + "max_up_velocity,min_normal_alignment")

var cases: Array[PhysicsTestCase] = []
var case_index: int = 0
var run: int = 0
var phase: String = "idle"
var hold_steps: int = 0
var auto_quit: bool = false

var top: DiagnosticTop
# M1.2 second top, parked unless the case enables it; judged against
# test2 (PhysicsStateReset.second_top_case).
var top2: DiagnosticTop
var test2: PhysicsTestCase
var collector2: DiagnosticCollector
var case_runs2: Array[DiagnosticCollector] = []
# M1.5: the battle judge of the current run, and those of the case's runs.
var judge: BattleJudge = null
var case_battles: Array = []
var floor_body: StaticBody3D
var floor_shape: CollisionShape3D
var wall_body: StaticBody3D
var wall_shape: CollisionShape3D
var edge_body: StaticBody3D
var status_label: Label

var exporter: CSVExporter
var collector: DiagnosticCollector
var case_runs: Array[DiagnosticCollector] = []

var summary_lines: Array[String] = []
# One entry per case, turned into summary_lines at the end so that
# cross-case (convergence) checks can see every case first.
var case_results: Array[Dictionary] = []
var run_lines: Array[String] = []
var failed_cases: int = 0

var baseline_path: String = RegressionBaseline.default_path()
var save_baseline: bool = false
var run_info := {}
var started_msec: int = 0


func _ready() -> void:
    _build_world()

    var args := _parse_args()
    auto_quit = DisplayServer.get_name() == "headless" or args.has("autoquit")
    baseline_path = str(args.get("baseline", RegressionBaseline.default_path()))
    save_baseline = args.has("save_baseline")
    started_msec = Time.get_ticks_msec()

    var stamp := Time.get_datetime_string_from_system().replace("-", "") \
        .replace(":", "").replace("T", "_")
    exporter = CSVExporter.new(args.get("out", "user://results/" + stamp))

    cases = _load_cases(str(args.get("cases", "")))
    summary_lines = [SUMMARY_HEADER]
    run_lines = [RUN_HEADER]
    _write_run_info()

    if cases.is_empty():
        push_error("No test cases found in " + CASE_DIR)
        failed_cases += 1
        _finish()
        return

    _start_case()


# ========================================
# World
# ========================================

func _build_world() -> void:
    var env_node := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_COLOR
    env.background_color = Color(0.06, 0.08, 0.12)
    env_node.environment = env
    add_child(env_node)

    var camera := Camera3D.new()
    camera.position = Vector3(0.13, 0.12, 0.17)
    add_child(camera)
    camera.look_at(Vector3(0.0, 0.016, 0.0))
    camera.current = true

    var light := DirectionalLight3D.new()
    light.rotation_degrees = Vector3(-45.0, -30.0, 0.0)
    add_child(light)

    # 0.2 m slab with its top at y = 0 (validated in M0.2).
    floor_body = StaticBody3D.new()
    floor_body.name = "Floor"
    add_child(floor_body)

    floor_shape = CollisionShape3D.new()
    var box := BoxShape3D.new()
    box.size = Vector3(0.7, 0.2, 0.7)
    floor_shape.shape = box
    floor_shape.position.y = -0.1
    floor_body.add_child(floor_shape)

    var floor_mesh := MeshInstance3D.new()
    var visual_box := BoxMesh.new()
    visual_box.size = box.size
    floor_mesh.mesh = visual_box
    floor_mesh.position.y = -0.1
    floor_body.add_child(floor_mesh)

    # Straight arena wall, enabled per case. Face at x = wall_x_m.
    wall_body = StaticBody3D.new()
    wall_body.name = "Wall"
    add_child(wall_body)
    wall_shape = CollisionShape3D.new()
    var wall_box := BoxShape3D.new()
    wall_box.size = Vector3(0.02, 0.06, 0.7)
    wall_shape.shape = wall_box
    wall_shape.position.y = 0.03
    wall_body.add_child(wall_shape)
    var wall_mesh := MeshInstance3D.new()
    var wall_visual := BoxMesh.new()
    wall_visual.size = wall_box.size
    wall_mesh.mesh = wall_visual
    wall_mesh.position.y = 0.03
    wall_body.add_child(wall_mesh)

    # Curved arena edge, enabled per case; PhysicsStateReset rebuilds its
    # collision shapes at every reset.
    edge_body = StaticBody3D.new()
    edge_body.name = "Edge"
    add_child(edge_body)

    top = DiagnosticTop.new()
    top.name = "DiagnosticTop"
    add_child(top)
    top2 = DiagnosticTop.new()
    top2.name = "DiagnosticTop2"
    add_child(top2)
    top2.hold(PhysicsStateReset.PARK2)

    var ui := CanvasLayer.new()
    add_child(ui)
    var panel := PanelContainer.new()
    panel.position = Vector2(20, 20)
    panel.custom_minimum_size = Vector2(380, 0)
    ui.add_child(panel)
    status_label = Label.new()
    panel.add_child(status_label)


func _parse_args() -> Dictionary:
    var args := {}
    for a in OS.get_cmdline_user_args():
        var eq := a.find("=")
        if eq > 0:
            args[a.substr(0, eq)] = a.substr(eq + 1)
        else:
            args[a] = true
    return args


func _load_cases(filter: String) -> Array[PhysicsTestCase]:
    var wanted := filter.split(",", false)
    var found: Array[PhysicsTestCase] = []
    # Every case's physics rate times this (project setting, default 1).
    # jolt_override.cfg sets 2: Jolt converges at 960 Hz, not 480 (M1.0-6),
    # so on Jolt 480 Hz cases run at 960 and the 960 Hz reference at 1920.
    var hz_scale: int = maxi(1, int(ProjectSettings.get_setting(
        "spin_arena/physics_hz_scale", 1)))
    for file in DirAccess.get_files_at(CASE_DIR):
        var file_name := file.trim_suffix(".remap")
        if not file_name.ends_with(".tres"):
            continue
        var res := load(CASE_DIR.path_join(file_name))
        if res is PhysicsTestCase:
            if wanted.is_empty() or wanted.has(res.test_id):
                if hz_scale != 1:
                    res = res.duplicate()
                    res.physics_hz *= hz_scale
                found.append(res)
    found.sort_custom(func(a, b): return a.test_id < b.test_id)
    return found


func _write_run_info() -> void:
    var info := Engine.get_version_info()
    var lines: Array[String] = ["key,value"]
    lines.append("godot_version,%s" % info.string)
    run_info["godot_version"] = info.string
    for key in [
        "physics/3d/physics_engine",
        "physics/3d/default_gravity",
        "physics/3d/solver/contact_max_allowed_penetration",
        "physics/3d/solver/contact_recycle_radius",
        "physics/3d/solver/contact_max_separation",
        "physics/3d/solver/solver_iterations",
        "physics/3d/solver/default_contact_bias",
        "spin_arena/physics_hz_scale",
        # Jolt Physics (Godot 4.4+); see jolt_override.cfg.
        "physics/jolt_physics_3d/limits/max_angular_velocity",
        "physics/jolt_physics_3d/simulation/penetration_slop",
        "physics/jolt_physics_3d/simulation/speculative_contact_distance",
        "physics/jolt_physics_3d/simulation/bounce_velocity_threshold",
        "physics/jolt_physics_3d/simulation/allow_sleep",
        "physics/jolt_physics_3d/simulation/body_pair_contact_cache_enabled",
    ]:
        lines.append("%s,%s" % [key, str(ProjectSettings.get_setting(key, "<missing>"))])
        run_info[key] = str(ProjectSettings.get_setting(key, "<missing>"))
    run_info["started_at"] = Time.get_datetime_string_from_system()
    lines.append("started_at,%s" % run_info.started_at)
    lines.append("cases,%s" % ";".join(cases.map(func(c): return c.test_id)))
    exporter.write_lines("run_info.csv", lines)


# ========================================
# Case and run sequencing
# ========================================

func _current() -> PhysicsTestCase:
    return cases[case_index]


func _start_case() -> void:
    var test := _current()
    var problems := test.validate()
    if not problems.is_empty():
        case_results.append({"test": test, "invalid": problems})
        _next_case()
        return
    run = 0
    case_runs = []
    case_runs2 = []
    case_battles = []
    test2 = PhysicsStateReset.second_top_case(test) if test.top2_enabled else null
    _start_run()


func _start_run() -> void:
    collector = DiagnosticCollector.new()
    collector.begin(_current(), run + 1)
    top.collector = collector
    collector2 = null
    if test2 != null:
        collector2 = DiagnosticCollector.new()
        collector2.begin(test2, run + 1)
    top2.collector = collector2
    judge = null
    if collector2 != null and _current().battle_enabled:
        judge = BattleJudge.new(_current())
        collector.judge = judge
        collector.judge_slot = 1
        collector2.judge = judge
        collector2.judge_slot = 2
    PhysicsStateReset.reset(_current(), top, floor_body, floor_shape,
        wall_body, wall_shape, edge_body, top2)
    hold_steps = 0
    phase = "hold"


func _physics_process(delta: float) -> void:
    match phase:
        "hold":
            # A few frozen steps parked away from every surface, so
            # contacts from the last run clear. A new physics rate only
            # takes effect at the next frame, and one frame can hold many
            # steps, so count only steps that already run at the case's
            # rate; otherwise the launch can land on an old-rate step.
            var want: float = 1.0 / _current().physics_hz
            if absf(delta - want) > want * 1e-6:
                hold_steps = 0
                return
            hold_steps += 1
            if hold_steps >= HOLD_STEPS:
                PhysicsStateReset.launch(_current(), top)
                if test2 != null:
                    PhysicsStateReset.launch_second(_current(), top2)
                phase = "run"
        "run":
            if top.active:
                var reason := _end_reason()
                if not reason.is_empty():
                    _end_run(reason)
    _update_status()


func _end_reason() -> String:
    var test := _current()
    if collector.anomaly or (collector2 != null and collector2.anomaly):
        return "abnormal"
    if judge != null and judge.finished():
        return "battle_end"
    if collector.last_time >= test.max_duration_s:
        return "max_duration"
    if (test.stop_rpm > 0.0 and collector.last_time > 1.0
            and collector.last_rpm < test.stop_rpm):
        return "stopped"
    return ""


func _end_run(reason: String) -> void:
    top.collector = null
    top.hold(PhysicsStateReset.PARK)
    top2.collector = null
    top2.hold(PhysicsStateReset.PARK2)
    exporter.write_run(collector)
    run_lines.append(_run_line(collector, reason))
    case_runs.append(collector)
    if collector2 != null:
        exporter.write_run(collector2)
        run_lines.append(_run_line(collector2, reason))
        case_runs2.append(collector2)
    if judge != null:
        case_battles.append(judge)
    run += 1
    if run < _current().repeats:
        _start_run()
    else:
        var r1 := _evaluate_case(_current(), case_runs)
        if test2 != null:
            _check_two_tops(_current(), r1)
            case_results.append(r1)
            case_results.append(_evaluate_case(test2, case_runs2))
        else:
            case_results.append(r1)
        _next_case()


# M1.2 checks between the two tops of a case: no contact between them,
# and the second top as the first one's symmetric image, step by step.
func _check_two_tops(test: PhysicsTestCase, r: Dictionary) -> void:
    var failures: PackedStringArray = r.failures
    var info: PackedStringArray = r.info
    var touched := -1.0
    for c in case_runs + case_runs2:
        if c.first_top_contact >= 0.0 and (touched < 0.0 or c.first_top_contact < touched):
            touched = c.first_top_contact
    if touched >= 0.0:
        var text := "tops touched at %.4f s" % touched
        if test.forbid_top_contact:
            failures.append(text)
        else:
            info.append(text)
    else:
        info.append("tops never touched")
    _check_system(test, failures, info)
    _check_battle(test, failures, info)
    var rpm_gap := 0.0
    var tilt_gap := 0.0
    for i in mini(case_runs.size(), case_runs2.size()):
        var a: DiagnosticCollector = case_runs[i]
        var b: DiagnosticCollector = case_runs2[i]
        for k in mini(a.rpm_series.size(), b.rpm_series.size()):
            rpm_gap = maxf(rpm_gap, absf(a.rpm_series[k] - b.rpm_series[k]))
            tilt_gap = maxf(tilt_gap, absf(a.tilt_series[k] - b.tilt_series[k]))
    if test.max_symmetry_rpm_diff >= 0.0 or test.max_symmetry_tilt_diff_deg >= 0.0:
        var text := "symmetry: RPM gap %s, tilt gap %s deg" % [_sci(rpm_gap), _sci(tilt_gap)]
        if (test.max_symmetry_rpm_diff >= 0.0 and rpm_gap > test.max_symmetry_rpm_diff) \
                or (test.max_symmetry_tilt_diff_deg >= 0.0 and tilt_gap > test.max_symmetry_tilt_diff_deg):
            failures.append(text + " (limits %s, %s)" % [
                _sci(test.max_symmetry_rpm_diff), _sci(test.max_symmetry_tilt_diff_deg)])
        else:
            info.append(text)
    r.failures = failures
    r.info = info


func _next_case() -> void:
    case_index += 1
    if case_index < cases.size():
        _start_case()
    else:
        _finish()


func _finish() -> void:
    phase = "done"
    _check_references()
    for r in case_results:
        summary_lines.append(_summary_line(r))
    exporter.write_lines("test_summary.csv", summary_lines)
    exporter.write_lines("runs_summary.csv", run_lines)
    for line in summary_lines:
        print(line)

    # Regression check against the stored baseline.
    var regression := RegressionBaseline.new()
    if save_baseline:
        if RegressionBaseline.write_file(baseline_path, summary_lines):
            print("Baseline saved: ", ProjectSettings.globalize_path(baseline_path))
        else:
            exporter.errors.append("could not write baseline " + baseline_path)
        regression.missing = true
    else:
        var status_only: Array = []
        for c in cases:
            if not c.regression_metrics:
                status_only.append(c.test_id)
        regression.compare(RegressionBaseline.read_file(baseline_path), summary_lines,
            status_only)
    exporter.write_lines("regression.csv", regression.csv_lines())
    var elapsed: float = (Time.get_ticks_msec() - started_msec) / 1000.0
    exporter.write_lines("report.md", ReportWriter.build(
        summary_lines, run_info, regression, baseline_path, elapsed))
    if regression.missing and not save_baseline:
        print("No baseline at ", baseline_path, ": regression not checked")
    elif not regression.missing:
        print("Regressions: ", regression.regressions)
        var by_case := regression.failures_by_case()
        for id in by_case:
            print("  ", id, ": ", "; ".join(by_case[id]))

    print("Results: ", exporter.absolute_root())
    for e in exporter.errors:
        push_error("CSV export failed: " + e)
    status_label.text = "Done: %d case(s), %d not passed, %d regression(s)\n%s" % [
        cases.size(), failed_cases, regression.regressions, exporter.absolute_root()]
    if auto_quit:
        var bad: bool = (failed_cases > 0 or regression.regressions > 0
            or not exporter.errors.is_empty())
        get_tree().quit(1 if bad else 0)


# ========================================
# Evaluation
# ========================================

func _run_line(c: DiagnosticCollector, reason: String) -> String:
    return "%s,%d,%s,%.6f,%d,%.4f,%.4f,%.4f,%.6f,%.6f,%.9f,%.9f,%.9f,%.4f,%.9f,%.9f,%d,%.9f,%.9f,%.12f,%.9f,%d,%s,%.4f,%.4f,%.4f,%d,%.4f,%.5f,%.6f" % [
        c.test.test_id, c.run_index, reason, c.last_time, c.rpm_series.size(),
        c.first_rpm, c.last_rpm, c.max_tilt, c.fall_time, c.stable_spin_duration(),
        c.e0, c.e_end, c.energy_rebound, c.max_penetration * 1000.0,
        c.momentum_drift, c.energy_drift, c.collision_count, c.max_tensor_mismatch,
        c.max_attitude_residual, c.bias_energy_sum, c.raw_energy_rebound,
        c.wall_impacts, ";".join(Array(c.restitutions).map(func(r): return "%.4f" % r)),
        c.max_wall_penetration * 1000.0, c.tilt_at_wall, c.max_tilt_after_wall,
        c.air_episodes, c.max_air_height * 1000.0, c.max_up_velocity,
        c.min_normal_alignment]


func _evaluate_case(test: PhysicsTestCase, runs: Array[DiagnosticCollector]) -> Dictionary:
    var notes := PackedStringArray()   # failed checks
    var info := PackedStringArray()    # remarks that do not fail the case

    var rebound := 0.0
    var rebound_ratio := 0.0
    var penetration := 0.0
    # Penetration beyond what one step of travel at the impact speed
    # explains (see PhysicsTestCase.max_penetration_m).
    var floor_excess := -INF
    var floor_allow := 0.0
    var wall_excess := -INF
    var wall_allow := 0.0
    var edge_excess := -INF
    var edge_allow := 0.0
    var floor_speed := 0.0
    var wall_speed := 0.0
    var edge_speed := 0.0
    var floor_ratio := -1.0
    var wall_ratio := -1.0
    var edge_pen := 0.0
    var edge_time := 0.0
    var com_rise := 0.0
    var air_time := 0.0
    var spec_steps := 0
    var edge_shift := 0.0
    var step_s: float = 1.0 / test.physics_hz
    var m_drift := 0.0
    var e_drift := 0.0
    var tensor := 0.0
    var rpm_error := 0.0
    var tilt_sum := 0.0
    var change_sum := 0.0
    var spin_sum := 0.0
    var fall_sum := 0.0
    var fall_runs := 0
    var impacts := 0
    var rest_sum := 0.0
    var rest_count := 0
    var rest_max := -1.0
    var wall_pen := 0.0
    var tilt_wall_sum := 0.0
    var tilt_wall_runs := 0
    var tilt_after := 0.0
    var air_eps := 0
    var air_height := 0.0
    var up_vel := 0.0
    var alignment := 1.0
    var prec_rate := -1.0
    var prec_theory := -1.0
    var prec_error := -1.0
    var reference_rate := -2.0

    # A step without contact is a free-fall step, and the engine's
    # semi-implicit Euler turns only half of the potential energy lost in
    # it into kinetic energy: total energy dips by 1/2 m (g h)^2 and comes
    # back when contact returns. That recovery is not an energy gain.
    var g_eff: float = top.gravity if test.gravity_enabled else 0.0
    var step_dip: float = 0.5 * DiagnosticTop.MASS * pow(g_eff * step_s, 2.0)
    # A rise counts only if both the raw and the penetration-corrected
    # energy show it. Each has an artifact the other lacks: the raw energy
    # rises when the solver lifts a part out of its allowed penetration;
    # the corrected energy rises when a part sinks while the top pivots on
    # another contact (the centre of mass drops less than the depth the
    # correction adds back; B2-01 on Jolt, M1.0-6). Work done on the top
    # raises both.
    var rebound_excess := -INF
    for c in runs:
        var judged: float = minf(c.energy_rebound, c.raw_energy_rebound)
        rebound = maxf(rebound, judged)
        if absf(c.e0) > 0.0:
            rebound_ratio = maxf(rebound_ratio, judged / absf(c.e0))
            rebound_excess = maxf(rebound_excess, (judged - step_dip) / absf(c.e0))
        penetration = maxf(penetration, c.max_penetration)
        var fa: float = c.max_floor_impact_speed * step_s
        if c.max_penetration - fa > floor_excess:
            floor_excess = c.max_penetration - fa
            floor_allow = fa
        floor_speed = maxf(floor_speed, c.max_floor_impact_speed)
        wall_speed = maxf(wall_speed, c.max_wall_impact_speed)
        edge_speed = maxf(edge_speed, c.max_edge_impact_speed)
        if fa > 0.0:
            floor_ratio = maxf(floor_ratio, c.max_penetration / fa)
        var ea: float = c.max_edge_impact_speed * step_s
        if c.max_edge_penetration - ea > edge_excess:
            edge_excess = c.max_edge_penetration - ea
            edge_allow = ea
        edge_pen = maxf(edge_pen, c.max_edge_penetration)
        edge_time = maxf(edge_time, c.edge_contact_steps * step_s)
        # Highest centre of mass above its launch height.
        if c.max_com_y > -INF and not is_nan(c.start_com_y):
            com_rise = maxf(com_rise, c.max_com_y - c.start_com_y)
        air_time = maxf(air_time, c.max_air_time)
        spec_steps = maxi(spec_steps, c.speculative_steps)
        edge_shift = maxf(edge_shift, c.max_edge_shift)
        var wa: float = c.max_wall_impact_speed * step_s
        if wa > 0.0:
            wall_ratio = maxf(wall_ratio, c.max_wall_penetration / wa)
        if c.max_wall_penetration - wa > wall_excess:
            wall_excess = c.max_wall_penetration - wa
            wall_allow = wa
        m_drift = maxf(m_drift, c.momentum_drift)
        e_drift = maxf(e_drift, c.energy_drift)
        tensor = maxf(tensor, c.max_tensor_mismatch)
        if test.launch_rpm > 0.0:
            rpm_error = maxf(rpm_error, absf(c.first_rpm - test.launch_rpm) / test.launch_rpm)
        tilt_sum += c.max_tilt
        change_sum += c.e_end - c.e0
        spin_sum += c.stable_spin_duration()
        if c.fall_time >= 0.0:
            fall_sum += c.fall_time
            fall_runs += 1
        if c.anomaly:
            notes.append("run %d abnormal state at %.3f s" % [c.run_index, c.last_time])
        impacts = maxi(impacts, c.wall_impacts)
        for r in c.restitutions:
            rest_sum += r
            rest_count += 1
        rest_max = maxf(rest_max, c.max_restitution)
        wall_pen = maxf(wall_pen, c.max_wall_penetration)
        if c.tilt_at_wall >= 0.0:
            tilt_wall_sum += c.tilt_at_wall
            tilt_wall_runs += 1
        tilt_after = maxf(tilt_after, c.max_tilt_after_wall)
        air_eps = maxi(air_eps, c.air_episodes)
        air_height = maxf(air_height, c.max_air_height)
        up_vel = maxf(up_vel, c.max_up_velocity)
        alignment = minf(alignment, c.min_normal_alignment)
        if test.max_precession_error_ratio >= 0.0:
            var rate: float = c.precession_rate()
            # Exact reference with the landing nutation (M1.0-6), once per case.
            if reference_rate < -1.5:
                reference_rate = PrecessionReference.mean_rate(test, top.inertia.x,
                    top.inertia.y, DiagnosticTop.MASS,
                    top.gravity * (1.0 if test.gravity_enabled else 0.0),
                    DiagnosticTop.TIP_RADIUS)
            var theory: float = reference_rate
            if rate > 0.0 and theory > 0.0:
                var err: float = absf(rate - theory) / theory
                if err > prec_error:
                    prec_error = err
                    prec_rate = rate
                    prec_theory = theory
            else:
                notes.append("run %d precession not measurable" % c.run_index)

    # M1.1 dish oscillation against the bead-on-a-sphere period.
    var period := -1.0
    var period_theory := -1.0
    if test.arena_enabled and test.arena_dish_radius_m > 0.0 and test.gravity_enabled \
            and PhysicsStateReset.effective_friction(test) <= 0.0:
        period_theory = TAU * sqrt((test.arena_dish_radius_m - DiagnosticTop.TIP_RADIUS)
            / top.gravity)
    var period_n := 0
    var period_sum := 0.0
    for c in runs:
        var pc: float = c.oscillation_period()
        if pc > 0.0:
            period_sum += pc
            period_n += 1
    if period_n > 0:
        period = period_sum / period_n
    if test.max_period_error_ratio >= 0.0:
        if period <= 0.0 or period_theory <= 0.0:
            notes.append("dish oscillation period not measurable")
        elif absf(period - period_theory) / period_theory > test.max_period_error_ratio:
            notes.append("dish period %.4f s vs theory %.4f s (error %.4f, limit %.4f)" % [
                period, period_theory, absf(period - period_theory) / period_theory,
                test.max_period_error_ratio])
        else:
            info.append("dish period %.4f s vs theory %.4f s (error %.5f)" % [
                period, period_theory, absf(period - period_theory) / period_theory])

    # Repeatability: largest RPM gap to run 1 at the same step.
    var repeat_diff := 0.0
    var base := runs[0].rpm_series
    for k in range(1, runs.size()):
        var other := runs[k].rpm_series
        if other.size() != base.size():
            notes.append("run %d has %d steps, run 1 has %d" % [
                runs[k].run_index, other.size(), base.size()])
        for i in mini(base.size(), other.size()):
            repeat_diff = maxf(repeat_diff, absf(other[i] - base[i]))

    if not top.inertia_valid:
        notes.append("inertia tensor invalid")
    if test.max_energy_rebound_ratio >= 0.0 and rebound_excess > test.max_energy_rebound_ratio:
        notes.append("energy rose %s of launch energy (limit %s + one free-fall step %s J)" % [
            _sci(rebound_ratio), _sci(test.max_energy_rebound_ratio), _sci(step_dip)])
    elif test.max_energy_rebound_ratio >= 0.0 and rebound_ratio > test.max_energy_rebound_ratio:
        info.append("energy rise %s of launch energy within one free-fall step (%s J)" % [
            _sci(rebound_ratio), _sci(step_dip)])
    if (test.floor_enabled or test.arena_enabled) and test.max_penetration_m >= 0.0 and floor_excess > test.max_penetration_m:
        notes.append("penetration %.3f mm (limit %.3f mm + one step at impact speed %.3f mm)" % [
            (floor_excess + floor_allow) * 1000.0, test.max_penetration_m * 1000.0,
            floor_allow * 1000.0])
    elif (test.floor_enabled or test.arena_enabled) and floor_allow > 0.0 and penetration > test.max_penetration_m:
        info.append("penetration %.3f mm within one step at impact speed (%.3f mm)" % [
            penetration * 1000.0, floor_allow * 1000.0])
    if runs.size() > 1 and test.max_repeat_rpm_diff >= 0.0 and repeat_diff > test.max_repeat_rpm_diff:
        notes.append("repeat RPM diff %.4f (limit %.4f)" % [repeat_diff, test.max_repeat_rpm_diff])
    if test.max_momentum_drift_ratio >= 0.0 and m_drift > test.max_momentum_drift_ratio:
        notes.append("angular momentum drift %s (limit %s)" % [_sci(m_drift), _sci(test.max_momentum_drift_ratio)])
    if test.max_energy_drift_ratio >= 0.0 and e_drift > test.max_energy_drift_ratio:
        notes.append("energy drift %s (limit %s)" % [_sci(e_drift), _sci(test.max_energy_drift_ratio)])
    if test.initial_rpm_tolerance_ratio >= 0.0 and rpm_error > test.initial_rpm_tolerance_ratio:
        notes.append("initial RPM off by %s" % _sci(rpm_error))
    if test.max_tensor_mismatch >= 0.0 and tensor > test.max_tensor_mismatch:
        notes.append("inertia tensor mismatch %s" % _sci(tensor))
    if test.wall_enabled:
        if impacts == 0:
            notes.append("top never reached the wall")
        if test.max_penetration_m >= 0.0 and wall_excess > test.max_penetration_m:
            notes.append("wall penetration %.3f mm (limit %.3f mm + one step at impact speed %.3f mm)" % [
                (wall_excess + wall_allow) * 1000.0, test.max_penetration_m * 1000.0,
                wall_allow * 1000.0])
        var allowed: float = PhysicsStateReset.effective_wall_bounce(test) + test.max_restitution_excess
        if test.max_restitution_excess >= 0.0 and rest_max > allowed:
            notes.append("wall restitution %.4f above effective bounce %.3f + %.3f" % [
                rest_max, PhysicsStateReset.effective_wall_bounce(test), test.max_restitution_excess])
    if test.max_precession_error_ratio >= 0.0 and prec_error > test.max_precession_error_ratio:
        notes.append("precession %.4f rad/s vs theory %.4f (error %.4f, limit %.4f)" % [
            prec_rate, prec_theory, prec_error, test.max_precession_error_ratio])
    elif prec_error >= 0.0:
        info.append("precession %.4f rad/s vs theory %.4f (error %.5f)" % [
            prec_rate, prec_theory, prec_error])
    if test.edge_enabled or test.arena_enabled:
        if test.edge_enabled and edge_time <= 0.0:
            notes.append("top never reached the edge")
        if test.max_penetration_m >= 0.0 and edge_excess > test.max_penetration_m:
            notes.append("edge penetration %.3f mm (limit %.3f mm + one step at impact speed %.3f mm)" % [
                edge_pen * 1000.0, test.max_penetration_m * 1000.0, edge_allow * 1000.0])
    if test.min_normal_alignment >= 0.0 and alignment < test.min_normal_alignment:
        notes.append("contact normal off its surface normal: |cos| %.4f (limit %.4f)" % [
            alignment, test.min_normal_alignment])

    if test.contact_bias >= 0.0:
        info.append("contact_bias %.3f" % test.contact_bias)
    if fall_runs < runs.size() and test.floor_enabled:
        info.append("no body contact in %d of %d runs" % [runs.size() - fall_runs, runs.size()])

    var n := float(runs.size())
    return {
        "test": test,
        "failures": notes,
        "info": info,
        "mean_max_tilt": tilt_sum / n,
        # Run 1, for M1.2's independence check.
        "rpm_series": runs[0].rpm_series,
        "tilt_series": runs[0].tilt_series,
        # Summary columns between status and notes, in header order.
        "values": [
            tilt_sum / n,
            fall_sum / fall_runs if fall_runs > 0 else -1.0,
            change_sum / n, runs.size(), spin_sum / n,
            rebound, _sci(rebound_ratio), penetration * 1000.0,
            _sci(m_drift), _sci(e_drift), repeat_diff,
            runs[0].first_rpm, test.launch_rpm,
            test.top_friction, test.top_bounce, test.floor_friction, test.floor_bounce,
            PhysicsStateReset.effective_friction(test),
            PhysicsStateReset.effective_bounce(test),
            test.physics_hz, str(test.gyroscopic_correction),
            test.wall_friction, test.wall_bounce,
            PhysicsStateReset.effective_wall_friction(test),
            PhysicsStateReset.effective_wall_bounce(test),
            impacts, rest_sum / rest_count if rest_count > 0 else -1.0, rest_max,
            wall_pen * 1000.0,
            tilt_wall_sum / tilt_wall_runs if tilt_wall_runs > 0 else -1.0,
            tilt_after, air_eps, air_height * 1000.0, up_vel, alignment,
            prec_rate, prec_theory, prec_error, test.com_height_m * 1000.0,
            test.mass_model, _sci(top.inertia.x), _sci(top.inertia.y),
            top.weight_y * 1000.0 if test.mass_model == "parts" else -1.0,
            str(test.continuous_cd), floor_speed, wall_speed, floor_ratio, wall_ratio,
            edge_time, edge_pen * 1000.0, edge_speed, com_rise * 1000.0, air_time, spec_steps, edge_shift * 1000.0,
            period, period_theory],
    }


# Convergence: a case with reference_test_id must match that case's
# mean max tilt within max_tilt_diff_deg.
func _check_references() -> void:
    var by_id := {}
    for r in case_results:
        by_id[r.test.test_id] = r
    for r in case_results:
        var test: PhysicsTestCase = r.test
        if not r.has("invalid") and not test.independent_of_test_id.is_empty():
            _check_independence(r, by_id.get(test.independent_of_test_id, {}))
        if r.has("invalid") or test.reference_test_id.is_empty():
            continue
        # Packed arrays are values in a Dictionary: edit a copy, store it back.
        var failures: PackedStringArray = r.failures
        var info: PackedStringArray = r.info
        var ref: Dictionary = by_id.get(test.reference_test_id, {})
        if ref.is_empty() or ref.has("invalid"):
            failures.append("reference %s was not run" % test.reference_test_id)
        else:
            var diff: float = absf(r.mean_max_tilt - ref.mean_max_tilt)
            var text := "max tilt %.3f deg vs %.3f deg in %s (diff %.3f)" % [
                r.mean_max_tilt, ref.mean_max_tilt, test.reference_test_id, diff]
            if test.max_tilt_diff_deg >= 0.0 and diff > test.max_tilt_diff_deg:
                failures.append(text + ", limit %.3f" % test.max_tilt_diff_deg)
            else:
                info.append(text)
        r.failures = failures
        r.info = info


# M1.3: totals of the two-top system per step, run by run. Linear
# momentum m (v1 + v2); angular momentum about the origin, orbital
# m (c x v) plus each top's own L; raw total energy.
const SYSTEM_L_TAIL_STEPS: int = 10


# M1.5: every run of a battle case must end with the same result at the
# same step (the simulation is deterministic), and match the expected
# winner and reason when the case gives them.
func _check_battle(test: PhysicsTestCase, failures: PackedStringArray,
        info: PackedStringArray) -> void:
    if not test.battle_enabled:
        return
    if case_battles.is_empty():
        failures.append("battle: no runs")
        return
    var first: BattleJudge = case_battles[0]
    if not first.finished():
        failures.append("battle not decided within the run")
        return
    info.append("battle: " + first.summary())
    for j in case_battles:
        var b: BattleJudge = j
        if not b.finished() or b.winner != first.winner or b.reason != first.reason \
                or b.end_step != first.end_step:
            failures.append("battle not reproducible: " + b.summary())
            break
    if test.expected_winner >= 0 and first.winner != test.expected_winner:
        failures.append("battle winner %d, expected %d" % [first.winner, test.expected_winner])
    if not test.expected_battle_reason.is_empty() and first.reason != test.expected_battle_reason:
        failures.append("battle reason %s, expected %s" % [first.reason, test.expected_battle_reason])


func _check_system(test: PhysicsTestCase, failures: PackedStringArray,
        info: PackedStringArray) -> void:
    var want_any: bool = (test.max_system_momentum_drift >= 0.0
        or test.max_system_angular_drift >= 0.0 or test.max_system_energy_rise >= 0.0
        or test.expected_top_restitution >= 0.0 or test.expected_final_rpm >= 0.0
        or test.max_top_penetration_m >= 0.0)
    if not want_any:
        return
    var m: float = DiagnosticTop.MASS
    var p_drift := 0.0
    var l_drift := 0.0
    var e_rise := 0.0
    var rest_err := -1.0
    var rest_val := -1.0
    for i in mini(case_runs.size(), case_runs2.size()):
        var a: DiagnosticCollector = case_runs[i]
        var b: DiagnosticCollector = case_runs2[i]
        var n: int = mini(a.vel_series.size(), b.vel_series.size())
        if n < 2:
            continue
        var p0: Vector3 = m * (a.vel_series[0] + b.vel_series[0])
        var l0: Vector3 = (m * a.com_series[0].cross(a.vel_series[0]) + a.mom_series[0]
            + m * b.com_series[0].cross(b.vel_series[0]) + b.mom_series[0])
        var p_scale: float = maxf(1e-12, m * (a.vel_series[0].length() + b.vel_series[0].length()))
        var l_scale: float = maxf(1e-12, a.mom_series[0].length() + b.mom_series[0].length()
            + m * (a.com_series[0].cross(a.vel_series[0]).length()
            + b.com_series[0].cross(b.vel_series[0]).length()))
        # Energy rises count only when both the raw and the
        # penetration-corrected totals rise (as for a single top).
        var e0: float = a.energy_series[0] + b.energy_series[0]
        var e_min: float = e0
        var c0: float = a.energy_corr_series[0] + b.energy_corr_series[0]
        var c_min: float = c0
        # Angular momentum about the origin is judged up to a little after
        # the last contact between the tops: once they fly apart, r x p of
        # each grows with the distance and the stored single-precision
        # positions alone move the sum by about 1e-6 of it (M1.4, T4-D).
        var l_end: int = n
        var last: int = maxi(a.last_top_contact_index, b.last_top_contact_index)
        if last >= 0:
            l_end = mini(n, last + 1 + SYSTEM_L_TAIL_STEPS)
        for k in n:
            var p: Vector3 = m * (a.vel_series[k] + b.vel_series[k])
            var l: Vector3 = (m * a.com_series[k].cross(a.vel_series[k]) + a.mom_series[k]
                + m * b.com_series[k].cross(b.vel_series[k]) + b.mom_series[k])
            p_drift = maxf(p_drift, (p - p0).length() / p_scale)
            if k < l_end:
                l_drift = maxf(l_drift, (l - l0).length() / l_scale)
            var e: float = a.energy_series[k] + b.energy_series[k]
            var ec: float = a.energy_corr_series[k] + b.energy_corr_series[k]
            e_min = minf(e_min, e)
            c_min = minf(c_min, ec)
            if absf(e0) > 0.0:
                e_rise = maxf(e_rise, minf(e - e_min, ec - c_min) / absf(e0))
        if test.expected_top_restitution >= 0.0:
            var line: Vector3 = b.com_series[0] - a.com_series[0]
            line.y = 0.0
            line = line.normalized()
            var before: float = (b.vel_series[0] - a.vel_series[0]).dot(line)
            var after: float = (b.vel_series[n - 1] - a.vel_series[n - 1]).dot(line)
            if before < 0.0:
                var e_val: float = -after / before
                var err: float = absf(e_val - test.expected_top_restitution)
                if err > rest_err:
                    rest_err = err
                    rest_val = e_val
    var checks := [
        ["system momentum drift", p_drift, test.max_system_momentum_drift],
        ["system angular momentum drift", l_drift, test.max_system_angular_drift],
        ["system energy rise", e_rise, test.max_system_energy_rise]]
    for c in checks:
        if c[2] < 0.0:
            continue
        var text := "%s %s" % [c[0], _sci(c[1])]
        if c[1] > c[2]:
            failures.append(text + " (limit %s)" % _sci(c[2]))
        else:
            info.append(text)
    if test.max_top_penetration_m >= 0.0:
        var pen := 0.0
        var speed := 0.0
        for c in case_runs:
            pen = maxf(pen, c.max_top_penetration)
            speed = maxf(speed, c.max_top_impact_speed)
        var text := "top-top penetration %.4f mm at up to %.2f m/s" % [pen * 1000.0, speed]
        if pen > test.max_top_penetration_m:
            failures.append(text + " (limit %.4f mm)" % (test.max_top_penetration_m * 1000.0))
        else:
            info.append(text)
    if test.expected_final_rpm >= 0.0:
        var worst := 0.0
        var worst_rpm := 0.0
        for c in case_runs:
            var err: float = absf(c.last_rpm - test.expected_final_rpm)
            if err >= worst:
                worst = err
                worst_rpm = c.last_rpm
        var text := "final RPM %.3f (expected %.3f)" % [worst_rpm, test.expected_final_rpm]
        if worst > test.max_final_rpm_error:
            failures.append(text + ", limit +-%.3f" % test.max_final_rpm_error)
        else:
            info.append(text)
    if test.expected_top_restitution >= 0.0:
        if rest_err < 0.0:
            failures.append("top-top restitution not measurable")
        else:
            var text := "top-top restitution %.4f (expected %.3f)" % [rest_val, test.expected_top_restitution]
            if rest_err > test.max_top_restitution_error:
                failures.append(text + ", limit +-%.3f" % test.max_top_restitution_error)
            else:
                info.append(text)


# M1.2: the first top of a two-top case against the same top alone.
func _check_independence(r: Dictionary, ref: Dictionary) -> void:
    var test: PhysicsTestCase = r.test
    var failures: PackedStringArray = r.failures
    var info: PackedStringArray = r.info
    if ref.is_empty() or ref.has("invalid"):
        failures.append("independence reference %s was not run" % test.independent_of_test_id)
    else:
        var a: PackedFloat64Array = r.rpm_series
        var b: PackedFloat64Array = ref.rpm_series
        var at: PackedFloat64Array = r.tilt_series
        var bt: PackedFloat64Array = ref.tilt_series
        var gap := 0.0
        for k in mini(a.size(), b.size()):
            gap = maxf(gap, maxf(absf(a[k] - b[k]), absf(at[k] - bt[k])))
        var text := "vs %s alone: largest RPM or tilt gap %s over %d steps" % [
            test.independent_of_test_id, _sci(gap), mini(a.size(), b.size())]
        if a.size() != b.size():
            text += " (lengths %d and %d)" % [a.size(), b.size()]
        if gap > test.max_independence_diff or a.size() != b.size():
            failures.append(text + ", limit %s" % _sci(test.max_independence_diff))
        else:
            info.append(text)
    r.failures = failures
    r.info = info


func _summary_line(r: Dictionary) -> String:
    var test: PhysicsTestCase = r.test
    if r.has("invalid"):
        failed_cases += 1
        return "%s,INVALID%s,%s" % [
            test.test_id, ",".repeat(SUMMARY_HEADER.count(",") - 2),
            CSVExporter.quote("; ".join(r.invalid))]
    var failures: PackedStringArray = r.failures
    var status := "PASS" if failures.is_empty() else "FAIL"
    if status == "FAIL":
        failed_cases += 1
    var notes := failures.duplicate()
    notes.append_array(r.info)
    return ("%s,%s,%.4f,%.6f,%.9f,%d,%.6f,%.9f,%s,%.4f,%s,%s,%.6f,"
        + "%.4f,%.1f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%d,%s,"
        + "%.3f,%.3f,%.3f,%.3f,%d,%.4f,%.4f,%.4f,%.4f,%.4f,%d,%.4f,%.5f,%.5f,"
        + "%.5f,%.5f,%.6f,%.2f,%s,%s,%s,%.3f,"
        + "%s,%.4f,%.4f,%.3f,%.3f,"
        + "%.4f,%.4f,%.4f,%.3f,%.4f,%d,%.4f,%.5f,%.5f,%s") % (
        [test.test_id, status] + r.values + [CSVExporter.quote("; ".join(notes))])


# Short scientific notation (GDScript % has no %e).
static func _sci(x: float) -> String:
    if x == 0.0:
        return "0"
    var exponent := floori(log(absf(x)) / log(10.0))
    return "%.3fe%d" % [x / pow(10.0, exponent), exponent]


func _update_status() -> void:
    if status_label == null or phase == "done" or cases.is_empty():
        return
    var test := _current()
    status_label.text = "%s  run %d/%d\n%s\nt %.2f s | RPM %.1f | tilt %.2f deg" % [
        test.test_id, run + 1, test.repeats, test.description,
        collector.last_time if collector else 0.0,
        collector.last_rpm if collector else 0.0,
        collector.last_tilt if collector else 0.0]
