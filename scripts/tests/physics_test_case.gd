class_name PhysicsTestCase
extends Resource

# One physics test: initial conditions, world settings, run
# length and PASS/FAIL limits. Saved as .tres files under
# res://resources/test_cases/ and loaded by PhysicsTestRunner.
#
# A negative limit means "not checked".

@export var test_id: String = ""
@export_multiline var description: String = ""

@export_group("Launch")
@export var launch_rpm: float = 900.0
@export var launch_tilt_deg: float = 4.0
# Initial angular velocity across the spin axis (wobble kick).
@export var launch_transverse_radps: float = 0.0
# Height of the body origin (bottom of the tip) at launch.
@export var start_height_m: float = 0.035
# Centre-of-mass velocity at launch.
@export var launch_linear_velocity: Vector3 = Vector3.ZERO

@export_group("Arena")
# Curved arena edge: the floor turns up along a quarter circle of radius
# edge_radius_m that starts tangent to the floor at x = edge_x_m and ends
# vertical at x = edge_x_m + edge_radius_m, then a vertical face up to
# edge_radius_m + 0.02 m. Built as a triangle mesh with edge_segments
# facets on the curve.
@export var edge_enabled: bool = false
@export var edge_x_m: float = 0.06
@export var edge_radius_m: float = 0.03
@export var edge_segments: int = 48
# Facet length along z. Long thin triangles give bad cylinder contacts in
# GodotPhysics3D; 0 builds one facet over the whole 0.7 m (B1-C first run).
@export var edge_z_step_m: float = 0.01
# "mesh": one ConcavePolygonShape3D. "boxes": one thin BoxShape3D per
# facet, 5 mm thick behind the surface, 0.7 m long in z.
# analytic: no collision shapes; the top computes the contact from the
# arc's equation (M1.0-5, DiagnosticTop._solve_edge).
@export_enum("mesh", "boxes", "analytic") var edge_build: String = "boxes"
@export var edge_friction: float = 0.4
@export var edge_bounce: float = 0.0
# A straight wall whose face is the plane x = wall_x_m, normal -x.
# M1.1 round arena from its equation (ArenaProfile): floor (flat, or a
# spherical dish of arena_dish_radius_m), a fillet of arena_fillet_m and a
# vertical wall at arena_radius_m from the centre. Replaces the engine's
# floor: set floor_enabled = false. The floor piece uses floor_friction and
# floor_bounce, fillet and wall use edge_friction and edge_bounce.
@export var arena_enabled: bool = false
@export var arena_radius_m: float = 0.15
@export var arena_fillet_m: float = 0.03
@export var arena_dish_radius_m: float = 0.0
# Launch point (x, z) from the arena's centre; the top starts
# start_height_m above the floor there.
@export var launch_offset_m: Vector2 = Vector2.ZERO
@export_group("Second top")
# M1.2: a second, identical top in the same world. Its runs are judged on
# their own against a copy of this case with the top2_* launch (test_id
# "<id>-T2"); the checks below compare the two tops.
@export var top2_enabled: bool = false
# Signed: negative spins the second top the other way.
@export var top2_launch_rpm: float = 900.0
@export var top2_launch_tilt_deg: float = 4.0
@export var top2_launch_offset_m: Vector2 = Vector2.ZERO
@export var top2_launch_linear_velocity: Vector3 = Vector3.ZERO
# "engine": the engine's collision shapes; "analytic": TopContact (M1.3),
# with the engine's contact between the tops switched off. Friction and
# restitution between the tops are given directly.
@export_enum("engine", "analytic") var top_contact: String = "engine"
@export var top_top_friction: float = 0.42
@export var top_top_bounce: float = 0.0
# Fail if the two tops ever touch (M1.2 is free motion only).
@export var forbid_top_contact: bool = true
# The second top is the first one's image under a symmetry of the arena
# (rotation about the centre, or mirror with opposite spin): its RPM and
# tilt must follow the first top's within these, step by step. -1 skips.
@export var max_symmetry_rpm_diff: float = -1.0
@export var max_symmetry_tilt_diff_deg: float = -1.0
# The first top must follow its run in this single-top case step by step
# (the second top's presence changes nothing): largest RPM and tilt gaps.
@export var independent_of_test_id: String = ""
@export var max_independence_diff: float = 0.0
# M1.3, for cases without gravity, floor or arena: the two tops' total
# linear momentum and angular momentum (about the origin) must stay put
# within these fractions of their launch scale, and total energy must not
# rise by more than this fraction of the launch energy. -1 skips each.
@export var max_system_momentum_drift: float = -1.0
@export var max_system_angular_drift: float = -1.0
@export var max_system_energy_rise: float = -1.0
# Head-on: relative velocity of the centres along the line between them,
# after over before, must match this within max_top_restitution_error.
@export var expected_top_restitution: float = -1.0
@export var max_top_restitution_error: float = 0.05
# The first top's |RPM| at the end of each run must match this within
# max_final_rpm_error (a collision's spin change from Coulomb friction).
@export var expected_final_rpm: float = -1.0
# M1.4: deepest overlap allowed between the two tops (TopContact). -1 off.
@export var max_top_penetration_m: float = -1.0

@export_group("Battle")
# M1.5: judge the two tops as a battle (BattleJudge) and end the run when
# it is decided. A top loses when its body stays on the floor for
# battle_fall_hold_s, or its spin drops below battle_stop_rpm; reaching
# battle_time_limit_s with both still in is a draw.
@export var battle_enabled: bool = false
@export var battle_time_limit_s: float = 60.0
@export var battle_stop_rpm: float = 60.0
@export var battle_fall_hold_s: float = 0.1
# Expected result: -1 any, 0 draw, 1 or 2 the winner; and the reason
# ("" any). Every run of the case must end the same way at the same step.
@export var expected_winner: int = -1
@export var expected_battle_reason: String = ""
@export var max_final_rpm_error: float = 0.5

@export_group("Walls")
@export var wall_enabled: bool = false
@export var wall_x_m: float = 0.08
@export var wall_friction: float = 1.0
@export var wall_bounce: float = 0.0

@export_group("World")
@export var physics_hz: int = 120
@export var gravity_enabled: bool = true
@export var floor_enabled: bool = true
@export var air_drag_coefficient: float = 0.000000000015
# Integrate the gyroscopic term GodotPhysics3D leaves out.
# Height of the centre of mass above the tip bottom, along the spin axis.
@export var com_height_m: float = 0.018
# "uniform": one solid cylinder; com_height_m moves only the centre of
# mass (B0-B2 keep it at the cylinder centre, 18 mm).
# "parts": tip sphere 2 g + body disc 28 g + weight disc 20 g (R 20 mm,
# H 3 mm). The weight disc is placed so the centre of mass lands at
# com_height_m; the inertia tensor is summed from the parts and the
# weight disc collides. See DiagnosticTop.configure_mass().
@export_enum("uniform", "parts") var mass_model: String = "uniform"
# Godot's continuous collision detection for the top (linear motion only).
@export var continuous_cd: bool = true
# Contacts further apart than this are speculative, not touching (m).
@export var contact_touch_tolerance_m: float = 0.0001
# false: the regression check compares only PASS/FAIL, for a case whose
# metrics differ between processes (B1-C on GodotPhysics3D).
@export var regression_metrics: bool = true
@export var gyroscopic_correction: bool = true
# Contact position-correction strength for this case (space parameter
# contact_default_bias); negative = use the project setting.
@export var contact_bias: float = -1.0

@export_group("Materials")
@export var top_friction: float = 0.42
@export var top_bounce: float = 0.0
@export var floor_friction: float = 0.45
@export var floor_bounce: float = 0.0

@export_group("Run")
@export var repeats: int = 5
@export var max_duration_s: float = 30.0
# Stop once RPM drops below this after the first second (0 = off).
@export var stop_rpm: float = 60.0

@export_group("Pass criteria")
# Largest rise of total mechanical energy above its lowest earlier
# value, as a fraction of the launch energy. Without external work
# energy can only fall. Uses the penetration-corrected total: potential
# energy counted as if the lowest point sat on the floor. One free-fall
# step of integration error, 1/2 m (g h)^2, is allowed on top: a step
# that loses contact dips the total that much and it comes back.
@export var max_energy_rebound_ratio: float = 0.0001
# Deepest penetration into the floor or wall, on top of one step of travel
# at the fastest impact speed: collision is checked once per step, so a
# part arriving at speed v can sink about v * step before any contact
# exists. Limit = max_penetration_m + v_impact / physics_hz.
@export var max_penetration_m: float = 0.001
# Largest RPM difference between repeats at the same step.
@export var max_repeat_rpm_diff: float = 1.0
# |L(t) - L(0)| / |L(0)|: only meaningful without external torque.
@export var max_momentum_drift_ratio: float = -1.0
# |E(t) - E(0)| / E(0): only meaningful without dissipation.
@export var max_energy_drift_ratio: float = -1.0
# First sample RPM must match launch_rpm within this fraction.
@export var initial_rpm_tolerance_ratio: float = 0.001
@export var max_tensor_mismatch: float = 0.001
# Wall restitution measured from the centre-of-mass normal velocity may
# not exceed the effective wall bounce by more than this.
@export var max_restitution_excess: float = 0.05
# Only impacts arriving at least this fast are judged. In slow, long
# contacts the floor friction at the tip changes the centre-of-mass
# velocity more than the wall does, so the ratio means nothing there.
@export var min_restitution_speed_mps: float = 0.1
# Every contact normal must line up with the surface normal (floor +y,
# wall -x) at least this well (|cos|).
@export var min_normal_alignment: float = 0.99
# Steady precession rate (azimuth of the horizontal angular momentum,
# measured from precession_from_s to the end) against the exact slow
# root for a top whose centre of mass stays put (frictionless floor):
#   I_x cos(theta) W^2 - I_y w W + m g l = 0,
# l = centre of mass to the centre of the round tip. Negative = off.
@export var max_precession_error_ratio: float = -1.0
@export var precession_from_s: float = 2.0
# M1.1: in a frictionless dish the tip slides like a bead on a sphere of
# radius arena_dish_radius_m - tip radius: small oscillations about the
# centre have period 2 pi sqrt(R / g). -1 skips the check.
@export var max_period_error_ratio: float = -1.0

@export_group("Convergence")
# Compare with another case in the same suite (usually the same setup
# at a finer physics rate): the mean max tilt must agree within
# max_tilt_diff_deg.
@export var reference_test_id: String = ""
@export var max_tilt_diff_deg: float = -1.0


# Problems that make the case unusable, empty if valid.
func validate() -> PackedStringArray:
    var problems := PackedStringArray()
    if test_id.is_empty():
        problems.append("test_id is empty")
    if battle_enabled and not top2_enabled:
        problems.append("battle_enabled needs top2_enabled")
    if battle_enabled and max_duration_s < battle_time_limit_s:
        problems.append("max_duration_s is shorter than battle_time_limit_s")
    if repeats < 1:
        problems.append("repeats must be >= 1")
    if max_duration_s <= 0.0 or max_duration_s > 30.0:
        problems.append("max_duration_s must be in (0, 30]")
    if physics_hz < 30 or physics_hz > 4000:
        problems.append("physics_hz must be in [30, 4000]")
    if launch_rpm < 0.0:
        problems.append("launch_rpm must be >= 0")
    if com_height_m <= DiagnosticTop.TIP_RADIUS or com_height_m > 0.05:
        problems.append("com_height_m must be in (tip radius, 0.05]")
    if mass_model == "parts":
        var wy: float = DiagnosticTop.solve_weight_y(com_height_m)
        var span: Vector2 = DiagnosticTop.weight_y_range()
        if wy < span.x or wy > span.y:
            problems.append("com_height_m %.4f needs the weight disc at %.4f m, outside [%.4f, %.4f]"
                % [com_height_m, wy, span.x, span.y])
    if arena_enabled:
        if floor_enabled or edge_enabled:
            problems.append("arena_enabled needs floor_enabled and edge_enabled off")
        if arena_fillet_m <= 0.0 or arena_radius_m <= arena_fillet_m:
            problems.append("arena needs 0 < arena_fillet_m < arena_radius_m")
        if arena_dish_radius_m > 0.0 and arena_dish_radius_m <= arena_radius_m:
            problems.append("arena_dish_radius_m must be 0 (flat) or > arena_radius_m")
    if edge_enabled and (edge_radius_m <= 0.0 or edge_segments < 4):
        problems.append("edge_radius_m must be > 0 and edge_segments >= 4")
    for v in [top_friction, top_bounce, floor_friction, floor_bounce,
            wall_friction, wall_bounce, edge_friction, edge_bounce]:
        if v < 0.0:
            problems.append("material values must be >= 0")
            break
    return problems
