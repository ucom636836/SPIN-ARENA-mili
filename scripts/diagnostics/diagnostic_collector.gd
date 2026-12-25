class_name DiagnosticCollector
extends RefCounted

# Collects one run: a CSV row per physics step, collision events,
# and the running metrics that PhysicsTestRunner checks.
# Extends the M0.3-A per-step logging.

const STEP_HEADER := (
    "test_id,run,step,time,rpm,rpm_signed,tilt_deg,"
    + "linear_speed,angular_speed,omega_axial,omega_transverse,"
    + "angular_momentum_x,angular_momentum_y,angular_momentum_z,"
    + "kinetic_energy,kinetic_linear_j,kinetic_rotational_j,"
    + "potential_j,total_mechanical_j,total_mechanical_corrected_j,"
    + "contact_count,tip_contacts,body_contacts,wall_contacts,"
    + "tip_clearance_m,rim_clearance_m,wall_clearance_m,"
    + "velocity_x,vertical_velocity,"
    + "tensor_mismatch,attitude_residual_rad,bias_energy_step_j,abnormal")

const EVENT_HEADER := (
    "test_id,run,step,time,event,pair,"
    + "contact_position,contact_normal,relative_velocity,"
    + "value,energy_before,energy_after")

const FLOOR_NORMAL := Vector3.UP
const WALL_NORMAL := Vector3.LEFT     # wall face x = wall_x_m points to -x


var test: PhysicsTestCase
var run_index: int = 0

var step_lines: Array[String] = []
var event_lines: Array[String] = []
var rpm_series := PackedFloat64Array()

# Latest values, for stop conditions and display.
var last_time: float = 0.0
var last_rpm: float = 0.0
var last_tilt: float = 0.0
var anomaly: bool = false

# Energy checks use the penetration-corrected total (see record()); the
# raw rebound is kept for reference.
var raw_energy_rebound: float = 0.0
var _raw_e_min: float = INF

var first_rpm: float = -1.0
var e0: float = 0.0
var e_end: float = 0.0
var e_min: float = INF
var energy_rebound: float = 0.0
var energy_drift: float = 0.0
var l0 := Vector3.ZERO
var momentum_drift: float = 0.0
var max_tilt: float = 0.0
var max_penetration: float = 0.0          # floor, tip or rim
var max_wall_penetration: float = 0.0
# Fastest normal approach speed when a contact begins, per surface.
# Collision is checked once per step, so a part arriving at speed v can
# sink about v * step before the first contact exists.
var max_floor_impact_speed: float = 0.0
var max_wall_impact_speed: float = 0.0
var max_edge_impact_speed: float = 0.0
# Curved edge: deepest contact (from the contact points on both sides,
# along the normal), highest centre of mass reached, worst normal match.
var max_edge_penetration: float = 0.0
var max_com_y: float = -INF
var start_com_y: float = NAN
var edge_contact_steps: int = 0
# Steps with speculative (not touching) contacts, which are left out.
var speculative_steps: int = 0
# Analytic edge: largest position projection (DiagnosticTop._solve_edge).
var max_edge_shift: float = 0.0
var max_tensor_mismatch: float = 0.0
var first_tip_contact: float = -1.0       # tip on the floor
var fall_time: float = -1.0               # body on the floor
var collision_count: int = 0
# Contact position correction (see DiagnosticTop.attitude_residual_rad).
var max_attitude_residual: float = 0.0
var bias_energy_sum: float = 0.0

# Contact geometry: worst |cos| between a contact normal and its surface.
var min_normal_alignment: float = 1.0

# Wall impacts. Restitution = centre-of-mass normal speed leaving the
# wall / normal speed arriving.
var wall_impacts: int = 0
var max_restitution: float = -1.0
var restitutions := PackedFloat64Array()
var tilt_at_wall: float = -1.0
var max_tilt_after_wall: float = 0.0
# Bouncing: after the first floor contact, no contact at all for at least
# AIR_MIN_STEPS steps in a row (a single step without contact happens
# while resting, see the free-fall allowance of the energy check).
const AIR_MIN_STEPS := 3
var air_episodes: int = 0
var max_air_time: float = 0.0
var _air_steps: int = 0
var max_air_height: float = 0.0
var max_up_velocity: float = 0.0

# Precession: unwrapped azimuth of the horizontal angular momentum, and
# the mean tilt and axial spin over the same window.
var precession_angle: float = 0.0
var precession_time: float = 0.0
var precession_tilt_sum: float = 0.0
var precession_spin_sum: float = 0.0
var precession_samples: int = 0
var _prev_azimuth: float = NAN
# Least-squares fit of the unwrapped azimuth against time. The endpoint
# difference was off by up to 1 % when the axis loops after landing (B3-P1:
# tilt 3.3..4.9 deg around a 4 deg launch); the slope is not (M1.0-6).
var _ls_n: int = 0
var _ls_t0: float = 0.0
var _ls_st: float = 0.0
var _ls_sa: float = 0.0
var _ls_stt: float = 0.0
var _ls_sta: float = 0.0
var _prev_azimuth_t: float = 0.0

var _prev_e: float = NAN
var _prev_lin_vel := Vector3.ZERO
var _prev_pairs := {}   # "tip_floor" etc. -> contact count in the previous step
var _rim_below: bool = false
var _airborne: bool = false
var _wall_v_before: float = 0.0
# M1.1 dish oscillation: times the horizontal velocity along the launch
# offset changes sign (turning points), after the landing.
var _osc_times: Array[float] = []
# M1.2: steps with a contact against the other top, and the tilt per step
# (with rpm_series, for the symmetry and independence checks).
var top_contact_steps: int = 0
# M1.4: deepest overlap between the two tops, from the separation each
# step starts with (so it is the result of the step before), and the
# fastest approach of the two tops at a contact.
var max_top_penetration: float = 0.0
var max_top_impact_speed: float = 0.0
# Index (into the *_series arrays) of the last sample in contact with the
# other top, -1 if never.
var last_top_contact_index: int = -1
# M1.5: the battle judge this top reports to, and which top it is (1, 2).
var judge: BattleJudge = null
var judge_slot: int = 1
var first_top_contact: float = -1.0
var tilt_series := PackedFloat64Array()
# M1.3: per-step state for the two-top system totals (runner).
var com_series := PackedVector3Array()
var vel_series := PackedVector3Array()
var mom_series := PackedVector3Array()
var energy_series := PackedFloat64Array()
var energy_corr_series := PackedFloat64Array()
var _osc_prev: float = 0.0


func begin(case_data: PhysicsTestCase, run: int) -> void:
    test = case_data
    run_index = run
    step_lines = [STEP_HEADER]
    event_lines = [EVENT_HEADER]
    rpm_series = PackedFloat64Array()


func record(s: Dictionary) -> void:
    var t: float = s.time
    var e_raw: float = s.e_total
    var omega: Vector3 = s.omega
    var momentum: Vector3 = s.momentum
    var lin_vel: Vector3 = s.linear_velocity

    # Contacts per part and surface ("tip_floor", "body_wall", ...).
    var pairs := {"tip_floor": 0, "body_floor": 0, "tip_wall": 0, "body_wall": 0,
        "tip_edge": 0, "body_edge": 0}
    var edge_lift: float = 0.0
    var first_of := {}
    var arena: ArenaProfile = ArenaProfile.from_test(test) if test.arena_enabled else null
    var touching_top: bool = false
    for c in s.contacts:
        if String(c.other).begins_with("diagnostictop"):
            touching_top = true
            max_top_penetration = maxf(max_top_penetration, -float(c.get("separation", 0.0)))
            var vrel: Vector3 = c.get("velocity", Vector3.ZERO)
            var nrm: Vector3 = c.get("normal", Vector3.ZERO)
            max_top_impact_speed = maxf(max_top_impact_speed, -vrel.dot(nrm))
            continue
        var pair: String = c.part + "_" + c.other
        pairs[pair] = pairs.get(pair, 0) + 1
        if not first_of.has(pair):
            first_of[pair] = c
        var expected: Vector3 = FLOOR_NORMAL
        if c.other == "wall":
            expected = WALL_NORMAL
        elif c.other == "edge" and arena == null:
            expected = PhysicsStateReset.edge_normal(test, c.position)
        var n: Vector3 = c.normal
        if arena != null and (c.other == "floor" or c.other == "edge"):
            # M1.1: every arena contact is analytic. Same depth and lift
            # as the edge below, from the arena's own surface.
            var hit: Dictionary = arena.surface(c.position)
            expected = hit.normal
            var depth: float = maxf(0.0, hit.depth)
            if c.other == "edge":
                max_edge_penetration = maxf(max_edge_penetration, depth)
            else:
                max_penetration = maxf(max_penetration, depth)
            edge_lift = maxf(edge_lift, depth * maxf(0.0, n.normalized().y))
        elif c.other == "edge":
            # Depth of the top's contact point behind the analytic surface;
            # lifting the top out along n raises the centre of mass by
            # depth * n.y.
            var depth: float = PhysicsStateReset.edge_depth(test, c.position)
            max_edge_penetration = maxf(max_edge_penetration, depth)
            edge_lift = maxf(edge_lift, depth * maxf(0.0, n.normalized().y))
        if n.length() > 0.0:
            var align: float = absf(n.normalized().dot(expected))
            if align < min_normal_alignment and align < 0.99:
                # Each new worst off-surface normal, with where it was.
                _event(s, "normal_off", pair, _vec(c.position), _vec(n.normalized()),
                    _vec(expected), "%.5f" % align, s.e_total)
            min_normal_alignment = minf(min_normal_alignment, align)

    # The contact solver lets a resting contact sink up to its allowed
    # penetration and the depth wanders inside that band, which moves
    # potential energy without any work being done. For parts the engine
    # reports in contact with the floor, count potential energy as if that
    # part sat on the floor. A part that only overshot into the floor
    # during a fall, before any contact exists, is not corrected: its
    # kinetic energy still holds the whole fall.
    var lift: float = 0.0
    if pairs.tip_floor > 0 and arena == null:
        lift = maxf(lift, -s.tip_clearance)
    if pairs.body_floor > 0 and arena == null:
        lift = maxf(lift, -s.rim_clearance)
    lift = maxf(lift, edge_lift)
    var e: float = e_raw + s.weight * lift
    _raw_e_min = minf(_raw_e_min, e_raw)
    raw_energy_rebound = maxf(raw_energy_rebound, e_raw - _raw_e_min)

    if first_rpm < 0.0:
        first_rpm = s.rpm
        e0 = e
        l0 = momentum

    # Energy: any rise above the lowest earlier value is unphysical
    # without external work.
    e_min = minf(e_min, e)
    energy_rebound = maxf(energy_rebound, e - e_min)
    if absf(e0) > 0.0:
        energy_drift = maxf(energy_drift, absf(e - e0) / absf(e0))
    if l0.length() > 0.0:
        momentum_drift = maxf(momentum_drift,
            (momentum - l0).length() / l0.length())
    e_end = e

    max_tilt = maxf(max_tilt, s.tilt)
    if test.max_precession_error_ratio >= 0.0 and t >= test.precession_from_s:
        var lh := Vector2(momentum.x, momentum.z)
        if lh.length() > 1e-12:
            var az: float = atan2(lh.y, lh.x)
            if not is_nan(_prev_azimuth):
                precession_angle += wrapf(az - _prev_azimuth, -PI, PI)
                precession_time += t - _prev_azimuth_t
            _prev_azimuth = az
            _prev_azimuth_t = t
            if _ls_n == 0:
                _ls_t0 = t
            var x: float = t - _ls_t0
            _ls_n += 1
            _ls_st += x
            _ls_sa += precession_angle
            _ls_stt += x * x
            _ls_sta += x * precession_angle
            precession_tilt_sum += s.tilt
            precession_spin_sum += absf(s.omega_axial)
            precession_samples += 1
    max_tensor_mismatch = maxf(max_tensor_mismatch, s.tensor_mismatch)
    max_attitude_residual = maxf(max_attitude_residual, s.attitude_residual)
    bias_energy_sum += s.bias_energy

    var lowest: float = minf(s.tip_clearance, s.rim_clearance)
    if test.floor_enabled:
        max_penetration = maxf(max_penetration, -minf(lowest, 0.0))
    var wall_clearance: float = test.wall_x_m - s.max_x if test.wall_enabled else INF
    if test.wall_enabled:
        max_wall_penetration = maxf(max_wall_penetration, -minf(wall_clearance, 0.0))

    # Begin/end events with contact geometry.
    var all_pairs: Array = pairs.keys()
    for p in _prev_pairs.keys():
        if not all_pairs.has(p):
            all_pairs.append(p)
    for pair in all_pairs:
        var before: int = _prev_pairs.get(pair, 0)
        var now: int = pairs.get(pair, 0)
        if now > 0 and before == 0:
            collision_count += 1
            var c: Dictionary = first_of[pair]
            var n: Vector3 = c.normal
            var v: Vector3 = c.velocity
            _event(s, pair + "_begin", pair,
                _vec(c.position), _vec(n), _vec(v),
                "%.6f" % v.dot(n), e)
            var approach: float = maxf(0.0, -v.dot(n))
            if c.other == "wall":
                max_wall_impact_speed = maxf(max_wall_impact_speed, approach)
            elif c.other == "edge":
                max_edge_impact_speed = maxf(max_edge_impact_speed, approach)
            else:
                max_floor_impact_speed = maxf(max_floor_impact_speed, approach)
            if pair == "tip_floor" and first_tip_contact < 0.0:
                first_tip_contact = t
            if pair == "body_floor" and fall_time < 0.0:
                fall_time = t
        elif now == 0 and before > 0:
            _event(s, pair + "_end", pair, "", "", "", "", e)

    # Wall impacts and restitution.
    var wall_now: int = pairs.tip_wall + pairs.body_wall
    var wall_before: int = _prev_pairs.get("tip_wall", 0) + _prev_pairs.get("body_wall", 0)
    if wall_now > 0 and wall_before == 0:
        wall_impacts += 1
        _wall_v_before = _prev_lin_vel.dot(WALL_NORMAL)
        if tilt_at_wall < 0.0:
            tilt_at_wall = s.tilt
    elif wall_now == 0 and wall_before > 0 and _wall_v_before < -0.0001:
        var r: float = lin_vel.dot(WALL_NORMAL) / -_wall_v_before
        # Only the launch impact (the first) is judged: restitution from the
        # centre of mass means nothing once the top tips over and rolls into
        # the wall (B1-B01 on Jolt at 960 Hz: 0.17 at 3.35 s, M1.0-6).
        var judged: bool = (-_wall_v_before >= test.min_restitution_speed_mps
            and wall_impacts == 1)
        if judged:
            restitutions.append(r)
            max_restitution = maxf(max_restitution, r)
        _event(s, "wall_restitution" if judged else "wall_restitution_slow",
            "wall", "", "", "", "%.6f@%.4fm/s" % [r, -_wall_v_before], e)
    if tilt_at_wall >= 0.0:
        max_tilt_after_wall = maxf(max_tilt_after_wall, s.tilt)

    # Bouncing off the floor after the first landing.
    if first_tip_contact >= 0.0 and test.floor_enabled:
        if s.contacts.is_empty():
            _air_steps += 1
            if _air_steps >= AIR_MIN_STEPS:
                max_air_height = maxf(max_air_height, lowest)
                max_air_time = maxf(max_air_time, _air_steps / float(test.physics_hz))
                if not _airborne:
                    air_episodes += 1
                    _event(s, "airborne", "", "", "", "", "%.7f" % lowest, e)
                _airborne = true
        else:
            _air_steps = 0
            _airborne = false
        max_up_velocity = maxf(max_up_velocity, lin_vel.y)
    max_com_y = maxf(max_com_y, s.com_y)
    if is_nan(start_com_y):
        start_com_y = s.com_y
    if pairs.tip_edge + pairs.body_edge > 0:
        edge_contact_steps += 1
    max_edge_shift = maxf(max_edge_shift, float(s.get("edge_shift", 0.0)))
    if int(s.get("speculative_contacts", 0)) > 0:
        speculative_steps += 1

    if test.floor_enabled:
        var below: bool = s.rim_clearance <= 0.0
        if below and not _rim_below:
            _event(s, "rim_geometry_ground_crossing", "body_floor",
                "", "", "", "%.7f" % s.rim_clearance, e)
        _rim_below = below

    if test.arena_enabled and test.launch_offset_m.length() > 0.0 \
            and first_tip_contact >= 0.0 and t > first_tip_contact + 0.05:
        var dir := Vector3(test.launch_offset_m.x, 0.0, test.launch_offset_m.y).normalized()
        var vx: float = lin_vel.dot(dir)
        if _osc_prev != 0.0 and signf(vx) != signf(_osc_prev) and vx != 0.0:
            # Linear interpolation between the two samples.
            var h: float = 1.0 / Engine.physics_ticks_per_second
            _osc_times.append(t - h * vx / (vx - _osc_prev))
        _osc_prev = vx

    var finite: bool = (is_finite(e) and is_finite(s.tilt)
        and is_finite(momentum.length()))
    var arena_depth: float = float(s.get("arena_depth", NAN))
    anomaly = (not finite
        or lin_vel.length() > 20.0
        or omega.length() > 2000.0
        or (test.floor_enabled and s.origin_y < -0.02)
        or (test.arena_enabled and is_finite(arena_depth) and arena_depth > 0.02))
    if anomaly:
        _event(s, "abnormal", "", "", "", "", "", e)

    last_time = t
    last_rpm = s.rpm
    last_tilt = s.tilt
    if judge != null:
        judge.add(judge_slot, int(s.step), t, s.rpm, pairs.body_floor > 0)
    rpm_series.append(s.rpm)
    tilt_series.append(s.tilt)
    com_series.append(s.get("com", Vector3.ZERO))
    vel_series.append(lin_vel)
    mom_series.append(momentum)
    energy_series.append(e_raw)
    energy_corr_series.append(e)
    if touching_top:
        top_contact_steps += 1
        last_top_contact_index = vel_series.size() - 1
        if first_top_contact < 0.0:
            first_top_contact = t
            _event(s, "top_contact_begin", "top_top", "", "", "", "", e)
    _prev_e = e
    _prev_lin_vel = lin_vel
    _prev_pairs = pairs

    step_lines.append(
        ("%s,%d,%d,%.6f,%.6f,%.6f,%.6f,"
        + "%.6f,%.6f,%.6f,%.6f,"
        + "%.9f,%.9f,%.9f,"
        + "%.9f,%.9f,%.9f,"
        + "%.9f,%.9f,%.9f,"
        + "%d,%d,%d,%d,"
        + "%.7f,%.7f,%.7f,"
        + "%.6f,%.6f,"
        + "%.6f,%.9f,%.12f,%d") % [
            test.test_id, run_index, s.step, t, s.rpm, s.rpm_signed, s.tilt,
            lin_vel.length(), omega.length(), s.omega_axial, s.omega_transverse,
            momentum.x, momentum.y, momentum.z,
            s.e_lin + s.e_rot, s.e_lin, s.e_rot,
            s.e_pot, e_raw, e,
            s.contacts.size(), pairs.tip_floor + pairs.tip_wall,
            pairs.body_floor + pairs.body_wall, wall_now,
            s.tip_clearance, s.rim_clearance,
            wall_clearance if test.wall_enabled else -1.0,
            lin_vel.x, lin_vel.y,
            s.tensor_mismatch, s.attitude_residual, s.bias_energy, int(anomaly)])


# energy_before is the previous step's total energy.
func _event(s: Dictionary, kind: String, pair: String,
        pos: String, normal: String, vel: String,
        value: String, e_after: float) -> void:
    var e_before: float = e_after if is_nan(_prev_e) else _prev_e
    event_lines.append("%s,%d,%d,%.6f,%s,%s,%s,%s,%s,%s,%.9f,%.9f" % [
        test.test_id, run_index, s.step, s.time, kind, pair,
        pos, normal, vel, value, e_before, e_after])


# Vectors are written as x;y;z so they stay in one CSV column.
static func _vec(v: Vector3) -> String:
    return "%.6f;%.6f;%.6f" % [v.x, v.y, v.z]


# Measured precession rate (rad/s, magnitude); -1 when not measured.
# Least-squares slope of the unwrapped azimuth. Compared with
# PrecessionReference.mean_rate (exact equations with the landing nutation),
# which replaced the steady-precession root in M1.0-6.
# Mean period of the dish oscillation from successive turning points
# (two per period); -1 with fewer than three.
func oscillation_period() -> float:
    var n: int = _osc_times.size()
    if n < 3:
        return -1.0
    return 2.0 * (_osc_times[n - 1] - _osc_times[0]) / float(n - 1)


func precession_rate() -> float:
    if precession_time <= 0.0 or _ls_n < 3:
        return -1.0
    var den: float = _ls_n * _ls_stt - _ls_st * _ls_st
    if den <= 0.0:
        return -1.0
    return absf((_ls_n * _ls_sta - _ls_st * _ls_sa) / den)


# Time spinning on the tip before the body first touches the floor.
func stable_spin_duration() -> float:
    if first_tip_contact < 0.0:
        return 0.0
    var end_t: float = fall_time if fall_time >= 0.0 else last_time
    return maxf(0.0, end_t - first_tip_contact)
