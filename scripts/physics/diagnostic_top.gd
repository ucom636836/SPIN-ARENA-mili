class_name DiagnosticTop
extends RigidBody3D

# Spinning top rigid body, carried over from M0.3-A.
# SI units: kg, m, s, rad/s.
#
# The top only simulates and measures. Initial conditions come from
# PhysicsStateReset; every physics step it hands one sample to
# `collector` (a DiagnosticCollector) if one is set.

const MASS: float = 0.05
const RADIUS: float = 0.025
const HEIGHT: float = 0.008
const BODY_Y: float = 0.018
const TIP_RADIUS: float = 0.0025
# Shaft between tip and body, for top-to-top contact only (contact_parts).
const SHAFT_RADIUS: float = 0.0025

# "parts" mass model: tip sphere + body disc + weight disc. The weight
# disc height is solved from the case's target centre of mass; centre
# of mass and inertia tensor both follow from the parts.
const PART_TIP_MASS: float = 0.002
const PART_BODY_MASS: float = 0.028
const PART_WEIGHT_MASS: float = 0.020
const WEIGHT_RADIUS: float = 0.020
const WEIGHT_HEIGHT: float = 0.003

# Collision shapes are added in this order in _ready(), so the
# engine's local shape index tells which part a contact belongs to.
const SHAPE_BODY: int = 0
const SHAPE_TIP: int = 1
const SHAPE_WEIGHT: int = 2

# A contact this far apart or less counts as touching (m).
var touch_tolerance: float = 0.0001
var mass_model: String = "uniform"
# Centre height of the weight disc ("parts" model only).
var weight_y: float = 0.0
var _weight_node: CollisionShape3D
var _weight_visual: MeshInstance3D

var air_drag_coefficient: float = 0.000000000015
var residual_contact_torque_nm: float = 0.0

# GodotPhysics3D integrates d(omega)/dt = I^-1 * torque and keeps omega
# fixed while it rotates the body, which drops the gyroscopic term of
# Euler's equations: a torque-free top keeps omega fixed instead of
# angular momentum (see test B0-02). When on, the torque-free rotation
# is integrated exactly instead (see _hand_over_step). This completes
# the equations of motion; it adds no torque and no damping.
var gyroscopic_correction: bool = true

# Project gravity; potential energy uses gravity * gravity_scale.
var gravity: float = 9.8

var collector: DiagnosticCollector = null

var active: bool = false
var inertia_valid: bool = false

var step_index: int = 0
var time_s: float = 0.0

var _pending_launch: bool = false
var _launch_transform: Transform3D = Transform3D.IDENTITY
var _launch_angular: Vector3 = Vector3.ZERO
var _launch_linear: Vector3 = Vector3.ZERO
# Orientation at the previous callback: the one the engine used for its
# last velocity update.
var _prev_basis: Basis = Basis.IDENTITY
# With gyroscopic_correction: world angular momentum carried between
# steps, the true angular velocity I^-1 L, and the angular velocity
# handed to the engine for its attitude update.
var _momentum: Vector3 = Vector3.ZERO
var _true_omega: Vector3 = Vector3.ZERO
var _given_omega: Vector3 = Vector3.ZERO

# Per-step check of the engine's attitude update. The engine rotates the
# body by its angular velocity plus a hidden "biased" angular velocity
# from contact position correction. attitude_residual_rad is the angle of
# the rotation not explained by the angular velocity; bias_energy_step_j
# is the change in rotational energy that rotation causes at constant
# angular momentum (gyroscopic correction only).
var attitude_residual_rad: float = 0.0

# Analytic curved edge (M1.0-5), set by PhysicsStateReset. See _solve_edge.
const EDGE_ITERATIONS: int = 8
const EDGE_BOUNCE_THRESHOLD: float = 0.001
# Depth left in place, as the engines' allowed penetration (0.2 mm).
const EDGE_SLOP: float = 0.0002
# The round arena has no engine contact driving the top in, only the
# step's finite rotation (second order: a rolling tip sinks a little each
# step and target 0 never lifts it back). Remove nearly all of it.
const ARENA_SLOP: float = 0.000001
# Start directions across the arc's quarter for the deepest-point search.
const EDGE_SEARCH_STARTS: int = 7
const EDGE_CULL_MARGIN: float = 0.002
# Gap below which a part counts as on the surface for restitution.
const CONTACT_GAP: float = 0.000001
var edge_analytic: bool = false
var edge_x: float = 0.06
var edge_r: float = 0.03
var edge_friction: float = 0.0
var edge_bounce: float = 0.0
# One solver per top. The M3.1 library has shape queries only.
var _native_solver: Object
var _native_checked := false
var _edge_contacts: Array[Dictionary] = []
# Largest projection in a run: how far the engine drove the top into the edge.
var edge_max_shift: float = 0.0
# M1.1 round arena (ArenaProfile), set by PhysicsStateReset; replaces the
# engine's floor. Friction and bounce per piece: "floor" and "edge".
var arena: ArenaProfile = null
var arena_floor_friction: float = 0.0
var arena_floor_bounce: float = 0.0
# Deepest part behind the arena surface after this step's projection.
var arena_depth: float = 0.0
# M1.3 analytic contact with the other top (TopContact), or null.
var pair: TopContact = null
# This step's attitude, as read at the start of the step (prepare_step).
var _rot_now := Basis.IDENTITY
# M1.4: an arena or edge impact at time tau into this step (-1 if none):
# the motion before it and after it, so the engine's single step can be
# given the blend (see finish_step); _lin_fix restores the true velocity
# at the start of the next step.
var _impact_tau: float = -1.0
var _impact_v_pre := Vector3.ZERO
var _impact_v_post := Vector3.ZERO
var _impact_l_pre := Vector3.ZERO
var _lin_fix := Vector3.ZERO
var bias_energy_step_j: float = 0.0


func _ready() -> void:
    gravity = float(ProjectSettings.get_setting(
        "physics/3d/default_gravity", 9.8))

    mass = MASS
    center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM

    can_sleep = false
    continuous_cd = true
    contact_monitor = true
    max_contacts_reported = 8

    linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
    angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
    linear_damp = 0.0
    angular_damp = 0.0

    freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
    freeze = true

    # Order matters: see SHAPE_BODY / SHAPE_TIP.
    var body_shape := CylinderShape3D.new()
    body_shape.radius = RADIUS
    body_shape.height = HEIGHT
    _add_shape(body_shape, BODY_Y)

    var tip_shape := SphereShape3D.new()
    tip_shape.radius = TIP_RADIUS
    _add_shape(tip_shape, TIP_RADIUS)

    # Weight disc, only collides in the "parts" model.
    var weight_shape := CylinderShape3D.new()
    weight_shape.radius = WEIGHT_RADIUS
    weight_shape.height = WEIGHT_HEIGHT
    _weight_node = _add_shape(weight_shape, BODY_Y)
    _weight_visual = MeshInstance3D.new()
    var weight_mesh := CylinderMesh.new()
    weight_mesh.top_radius = WEIGHT_RADIUS
    weight_mesh.bottom_radius = WEIGHT_RADIUS
    weight_mesh.height = WEIGHT_HEIGHT
    _weight_visual.mesh = weight_mesh
    var weight_material := StandardMaterial3D.new()
    weight_material.albedo_color = Color(0.85, 0.65, 0.2)
    _weight_visual.material_override = weight_material
    add_child(_weight_visual)

    configure_mass("uniform", BODY_Y)

    var visual := MeshInstance3D.new()
    var mesh := CylinderMesh.new()
    mesh.top_radius = RADIUS
    mesh.bottom_radius = RADIUS
    mesh.height = HEIGHT
    visual.mesh = mesh
    visual.position.y = BODY_Y
    var material := StandardMaterial3D.new()
    material.albedo_color = Color(0.1, 0.7, 0.9)
    visual.material_override = material
    add_child(visual)


func _add_shape(shape: Shape3D, y: float) -> CollisionShape3D:
    var node := CollisionShape3D.new()
    node.shape = shape
    node.position.y = y
    add_child(node)
    return node


# "uniform": one solid cylinder (the body shape) of mass MASS with the
# centre of mass at com_height (B0-B2 use BODY_Y, its own centre).
# "parts": tip sphere, body disc and weight disc. The weight disc is put
# where the centre of mass comes out at com_height, and the inertia
# tensor about that centre of mass is summed from the parts (parallel
# axis theorem), so the two always agree with the mass distribution.
func configure_mass(model: String, com_height: float) -> void:
    if model == "parts":
        mass_model = "parts"
        weight_y = solve_weight_y(com_height)
        var com_y: float = parts_com_y(weight_y)
        var d: float = TIP_RADIUS - com_y
        # Tip: solid sphere.
        var ix: float = 0.4 * PART_TIP_MASS * TIP_RADIUS * TIP_RADIUS + PART_TIP_MASS * d * d
        var iy: float = 0.4 * PART_TIP_MASS * TIP_RADIUS * TIP_RADIUS
        # Body and weight: solid cylinders.
        for part in [[PART_BODY_MASS, RADIUS, HEIGHT, BODY_Y],
                [PART_WEIGHT_MASS, WEIGHT_RADIUS, WEIGHT_HEIGHT, weight_y]]:
            var m: float = part[0]
            var r: float = part[1]
            var h: float = part[2]
            d = part[3] - com_y
            ix += m * (3.0 * r * r + h * h) / 12.0 + m * d * d
            iy += 0.5 * m * r * r
        inertia = Vector3(ix, iy, ix)
        center_of_mass = Vector3(0.0, com_y, 0.0)
        _weight_node.position.y = weight_y
        _weight_node.disabled = false
        _weight_visual.position.y = weight_y
        _weight_visual.visible = true
    else:
        mass_model = "uniform"
        inertia = Vector3(
            MASS * (3.0 * RADIUS * RADIUS + HEIGHT * HEIGHT) / 12.0,
            MASS * RADIUS * RADIUS / 2.0,
            MASS * (3.0 * RADIUS * RADIUS + HEIGHT * HEIGHT) / 12.0)
        center_of_mass = Vector3(0.0, com_height, 0.0)
        _weight_node.disabled = true
        _weight_visual.visible = false
    inertia_valid = _check_inertia()


static func parts_com_y(w_y: float) -> float:
    return (PART_TIP_MASS * TIP_RADIUS + PART_BODY_MASS * BODY_Y
        + PART_WEIGHT_MASS * w_y) / MASS


static func solve_weight_y(com_height: float) -> float:
    return (MASS * com_height - PART_TIP_MASS * TIP_RADIUS
        - PART_BODY_MASS * BODY_Y) / PART_WEIGHT_MASS


# Allowed weight-disc centre heights: its bottom no lower than the tip
# centre, its centre at most 40 mm up.
static func weight_y_range() -> Vector2:
    return Vector2(TIP_RADIUS + WEIGHT_HEIGHT * 0.5, 0.040)


# Principal moments must be positive, finite and satisfy the
# triangle inequality of a real mass distribution.
func _check_inertia() -> bool:
    var i := inertia
    if not (i.x > 0.0 and i.y > 0.0 and i.z > 0.0
            and is_finite(i.x) and is_finite(i.y) and is_finite(i.z)):
        return false
    return i.x + i.y >= i.z and i.y + i.z >= i.x and i.z + i.x >= i.y


# M2: what the game reads between steps, without a collector. Spin about
# the top's own axis (RPM, from the angular velocity of the last step) and
# whether its body touched the arena floor in the last step (analytic
# arena contacts; the same pair the battle judge counts in the tests).
func current_rpm() -> float:
    var axis: Vector3 = global_transform.basis.orthonormalized().y
    return absf(_true_omega.dot(axis)) * 60.0 / TAU


func current_tilt_deg() -> float:
    var axis: Vector3 = global_transform.basis.orthonormalized().y
    return rad_to_deg(acos(clampf(axis.y, -1.0, 1.0)))


func body_on_floor() -> bool:
    if pair != null and pair.native_step:
        return pair.flags_of(self) & 2 != 0
    for c in _edge_contacts:
        if c.part == "body" and c.other == "floor":
            return true
    return false


# Contacts from TopContact name the other top; arena ones say floor/edge.
func touching_other_top() -> bool:
    if pair != null and pair.native_step:
        return pair.flags_of(self) & 1 != 0
    for c in _edge_contacts:
        if c.other != "floor" and c.other != "edge":
            return true
    return false


# M2.1: deepest overlap the last step's analytic contacts started from (m,
# 0 if none), x with the arena and y with the other top; the same
# -separation the collector records as top-top penetration.
func last_overlaps() -> Vector2:
    if pair != null and pair.native_step:
        return pair.overlaps_of(self)
    var out := Vector2.ZERO
    for c in _edge_contacts:
        var o: float = maxf(0.0, -float(c.separation))
        if c.other == "floor" or c.other == "edge":
            out.x = maxf(out.x, o)
        else:
            out.y = maxf(out.y, o)
    return out


# M2.3: the last step's contacts with the other top, for the impact
# display: impulse on this top summed (N s) and the mean contact point;
# empty if none. Read only.
func other_top_impulse() -> Dictionary:
    if pair != null and pair.native_step:
        return pair.impulse_of(self) if pair.flags_of(self) & 1 else {}
    var j := Vector3.ZERO
    var p := Vector3.ZERO
    var n: int = 0
    for c in _edge_contacts:
        if c.other == "floor" or c.other == "edge":
            continue
        j += c.impulse
        p += c.position
        n += 1
    if n == 0:
        return {}
    return {"impulse": j, "point": p / n}

# Freeze at a pose: nothing moves until launch().
func hold(xform: Transform3D) -> void:
    _pending_launch = false
    active = false
    freeze = true
    global_transform = xform
    linear_velocity = Vector3.ZERO
    angular_velocity = Vector3.ZERO


# Unfreeze and set the exact initial state inside the next
# physics step, so the first sample is the launch state.
func launch(xform: Transform3D, initial_angular: Vector3,
        initial_linear: Vector3 = Vector3.ZERO) -> void:
    _launch_transform = xform
    _launch_angular = initial_angular
    _launch_linear = initial_linear
    _pending_launch = true
    freeze = false


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
    if _pending_launch:
        _pending_launch = false
        if pair != null:
            pair.launched()
        state.transform = _launch_transform
        state.linear_velocity = _launch_linear
        var rot0: Basis = _launch_transform.basis.orthonormalized()
        _true_omega = _launch_angular
        _momentum = _world_tensor(rot0) * _launch_angular
        _prev_basis = rot0
        active = true
        step_index = 0
        time_s = 0.0
        state.angular_velocity = _launch_angular
        _given_omega = _launch_angular
        attitude_residual_rad = 0.0
        bias_energy_step_j = 0.0
        _edge_contacts = []
        edge_max_shift = 0.0
        arena_depth = 0.0
        _impact_tau = -1.0
        _lin_fix = Vector3.ZERO
        _emit(state, _true_omega)
        if _use_gyroscopic():
            _hand_over_step(state, rot0)
        return

    if not active:
        return
    # With two tops, the first callback of a step runs both (TopContact).
    if pair != null and (pair.handled_this_frame(self) or pair.run_native(self, state)):
        return
    prepare_step(state)
    if pair != null:
        pair.run_pair(self, state)
    finish_step(state)


# The start of a step: fold the engine's changes into the angular momentum
# and take the arena or straight-edge contacts. TopContact may call it for
# the other top from this top's callback.
func prepare_step(state: PhysicsDirectBodyState3D) -> void:
    if _lin_fix != Vector3.ZERO:
        state.linear_velocity += _lin_fix
        _lin_fix = Vector3.ZERO
    _impact_tau = -1.0
    step_index += 1
    time_s += _step_seconds()

    var rot_now: Basis = state.transform.basis.orthonormalized()

    # Attitude the engine should have reached from its angular velocity.
    var omega_obs: Vector3 = state.angular_velocity
    var w_len: float = omega_obs.length()
    var expected: Basis = _prev_basis
    if w_len > 1e-12:
        expected = (Basis(omega_obs / w_len, w_len * _step_seconds())
            * _prev_basis).orthonormalized()
    attitude_residual_rad = (rot_now * expected.transposed()) \
        .get_rotation_quaternion().get_angle()
    if attitude_residual_rad > PI:
        attitude_residual_rad = TAU - attitude_residual_rad
    bias_energy_step_j = 0.0

    if _use_gyroscopic():
        # Whatever the engine added to the omega we handed it came from
        # torques and contact impulses during the step: I(R_prev) * dw.
        _momentum += _world_tensor(_prev_basis) * (
            omega_obs - _given_omega)
        _true_omega = _world_inverse(rot_now) * _momentum
        bias_energy_step_j = 0.5 * _momentum.dot(_true_omega) \
            - 0.5 * _momentum.dot(_world_inverse(expected) * _momentum)
    else:
        _true_omega = omega_obs
    _prev_basis = rot_now
    _rot_now = rot_now

    _edge_contacts = []
    if edge_analytic or arena != null:
        _solve_edge(state, rot_now)



# The rest of a step after the contacts: axial drag, the sample and the
# hand-over. TopContact may call it for this top from the other top's
# callback of the same step.
func finish_step(state: PhysicsDirectBodyState3D) -> void:
    # The attitude read at the start of the step, not read again: a
    # position projection writes the transform back, and the engine's copy
    # of the basis can come back different in the last bits.
    var rot_now: Basis = _rot_now
    var axis: Vector3 = rot_now.y
    var spin: float = _true_omega.dot(axis)

    # Axial drag. The spin axis is a principal axis, so its
    # moment of inertia is inertia.y.
    var drag := Vector3.ZERO
    if absf(spin) > 0.001 and inertia_valid:
        var torque: float = (
            maxf(0.0, residual_contact_torque_nm)
            + maxf(0.0, air_drag_coefficient) * spin * spin)
        # Never brake past zero spin in one step.
        var limit: float = absf(spin) * inertia.y / _step_seconds()
        drag = -signf(spin) * minf(torque, limit) * axis
        # With two tops (TopContact) one top's step runs from the other
        # top's callback; rather than rely on how each engine treats a
        # torque given to a body outside its own callback, add the drag's
        # angular impulse to the angular momentum, for both tops alike.
        if pair == null or not _use_gyroscopic():
            state.apply_torque(drag)

    _emit(state, _true_omega)

    if _use_gyroscopic():
        if pair != null:
            _momentum += drag * _step_seconds()
            _true_omega = _world_inverse(rot_now) * _momentum
        if _impact_tau >= 0.0:
            _hand_over_impact(state, rot_now)
        else:
            _hand_over_step(state, rot_now)


# M1.4: the step with an impact at time tau into it. The engine moves the
# top through the whole step with the velocities it is given, but the top
# moved with the old ones until the impact: give it the blend, the old
# motion for tau and the new for the rest, and put the new velocity back
# at the start of the next step (_lin_fix). Without it the first impact
# on the fillet matches at every rate, yet the top leaves it 0.7 deg
# further tilted at 960 Hz than at 1920 Hz.
func _hand_over_impact(state: PhysicsDirectBodyState3D, rot: Basis) -> void:
    var h: float = _step_seconds()
    var tau: float = clampf(_impact_tau, 0.0, h)
    var v_post: Vector3 = state.linear_velocity
    var v_set: Vector3 = v_post + (_impact_v_pre - _impact_v_post) * (tau / h)
    state.linear_velocity = v_set
    _lin_fix = v_post - v_set
    var r_mid: Basis = (_free_turn(rot, _impact_l_pre, tau) * rot).orthonormalized()
    var r_end: Basis = (_free_turn(r_mid, _momentum, h - tau) * r_mid).orthonormalized()
    var q: Quaternion = (r_end * rot.transposed()).get_rotation_quaternion()
    var angle: float = q.get_angle()
    if angle < 1e-12:
        _given_omega = Vector3.ZERO
    else:
        var rot_axis: Vector3 = q.get_axis().normalized()
        var expected: float = ((_world_inverse(rot) * _impact_l_pre) * tau
            + (_world_inverse(r_mid) * _momentum) * (h - tau)).dot(rot_axis)
        angle += TAU * roundf((expected - angle) / TAU)
        _given_omega = rot_axis * (angle / h)
    state.angular_velocity = _given_omega


# Exact torque-free turn of the symmetric top over dt (see _step_omega).
func _free_turn(rot: Basis, l: Vector3, dt: float) -> Basis:
    var l_len: float = l.length()
    if l_len < 1e-12 or dt <= 0.0:
        return Basis.IDENTITY
    var precession := Basis(l / l_len, l_len / inertia.x * dt)
    var roll := Basis(rot.y, (1.0 / inertia.y - 1.0 / inertia.x) * l.dot(rot.y) * dt)
    return precession * roll


func world_inverse(rot: Basis) -> Basis:
    return _world_inverse(rot)


# Angular velocity for contact velocities after a contact angular momentum
# change dl this step (see _solve_edge).
func contact_omega(rot: Basis, dl: Vector3) -> Vector3:
    if _use_gyroscopic():
        return _step_omega(rot, _momentum + dl)
    return _true_omega + _world_inverse(rot) * dl


# Apply a contact's velocity and angular momentum change (TopContact).
func apply_contact_change(state: PhysicsDirectBodyState3D, dv: Vector3, dl: Vector3,
        contacts: Array[Dictionary]) -> void:
    _edge_contacts.append_array(contacts)
    state.linear_velocity += dv
    var rot: Basis = state.transform.basis.orthonormalized()
    if _use_gyroscopic():
        _momentum += dl
        _true_omega = _world_inverse(rot) * _momentum
    else:
        _true_omega += _world_inverse(rot) * dl
        state.angular_velocity = _true_omega


# Parts for top-to-top contact (TopContact): rounded discs (a disc core
# swept by a sphere of half the thickness), the tip sphere and the shaft
# (a segment swept by SHAFT_RADIUS, from the top of the tip to the bottom
# of the body).
# M2.1: without the shaft the tip (0 to 5 mm up the axis) and the body (14
# to 22 mm) left a 9 mm gap, and the other top's 8 mm body slid through it
# under this one's body: the two interlocked with no contact between them.
# The arena needs no shaft: it lies inside the hull of the tip and the
# body, and the arena's inside is convex, so the deepest point is never on
# it.
func contact_parts(origin: Vector3, axis: Vector3) -> Array[Dictionary]:
    var shaft_lo: float = 2.0 * TIP_RADIUS + SHAFT_RADIUS
    var shaft_hi: float = BODY_Y - HEIGHT * 0.5
    var out: Array[Dictionary] = [
        {"part": "tip", "center": origin + axis * TIP_RADIUS, "axis": axis,
            "core_radius": 0.0, "sweep": TIP_RADIUS},
        {"part": "shaft", "center": origin + axis * (0.5 * (shaft_lo + shaft_hi)),
            "axis": axis, "core_radius": 0.0, "core_half": 0.5 * (shaft_hi - shaft_lo),
            "sweep": SHAFT_RADIUS},
        {"part": "body", "center": origin + axis * BODY_Y, "axis": axis,
            "core_radius": RADIUS - HEIGHT * 0.5, "sweep": HEIGHT * 0.5},
    ]
    if mass_model == "parts":
        out.append({"part": "body", "center": origin + axis * weight_y, "axis": axis,
            "core_radius": WEIGHT_RADIUS - WEIGHT_HEIGHT * 0.5, "sweep": WEIGHT_HEIGHT * 0.5})
    return out


func _gravity_vector() -> Vector3:
    return Vector3.DOWN * gravity * gravity_scale


# Length of the engine's physics step. state.step can still hold the
# previous rate right after the runner changes physics_ticks_per_second,
# and the exact rotation below needs the step the engine will take.
func _step_seconds() -> float:
    return 1.0 / Engine.physics_ticks_per_second


# The closed form below needs an axisymmetric body (I_x == I_z).
func _use_gyroscopic() -> bool:
    return (gyroscopic_correction and inertia_valid
        and absf(inertia.x - inertia.z) <= 0.000001 * inertia.x)


func _world_tensor(rot: Basis) -> Basis:
    return rot * Basis.from_scale(inertia) * rot.transposed()


func _world_inverse(rot: Basis) -> Basis:
    return rot * Basis.from_scale(Vector3.ONE / inertia) * rot.transposed()


# Torque-free motion of an axisymmetric body is known exactly: with
# angular momentum L and symmetry axis a, the body precesses about L at
# |L| / I_x while it rolls about a at (1/I_y - 1/I_x) * (L . a). The
# engine rotates the body by a single angular velocity per step, so we
# hand it the one whose rotation equals those two composed over the
# step. Attitude and L then stay exact without external torque; the
# engine still adds gravity and contact impulses, which are folded back
# into L at the next callback. Nothing is damped or stabilised.
func _hand_over_step(state: PhysicsDirectBodyState3D, rot: Basis) -> void:
    _given_omega = _step_omega(rot, _momentum)
    state.angular_velocity = _given_omega


# The angular velocity whose rotation over one step equals the exact
# torque-free motion with angular momentum l from attitude rot.
func _step_omega(rot: Basis, l: Vector3) -> Vector3:
    var h: float = _step_seconds()
    var l_len: float = l.length()
    if l_len < 1e-12:
        return Vector3.ZERO

    var axis: Vector3 = rot.y
    var precession := Basis(l / l_len, l_len / inertia.x * h)
    var roll := Basis(axis,
        (1.0 / inertia.y - 1.0 / inertia.x) * l.dot(axis) * h)
    var q: Quaternion = (precession * roll).get_rotation_quaternion()

    var angle: float = q.get_angle()
    if angle < 1e-12:
        return Vector3.ZERO
    var rot_axis: Vector3 = q.get_axis().normalized()

    # A rotation only fixes the angle modulo a full turn; above one
    # turn per step pick the multiple closest to the true spin, so the
    # contact solver sees the real surface speed.
    var expected: float = (_world_inverse(rot) * l).dot(rot_axis) * h
    angle += TAU * roundf((expected - angle) / TAU)
    return rot_axis * (angle / h)


# M1.0-5: contact with the curved edge from its equation, not from
# collision shapes. The edge is the quarter cylinder about the line
# x = edge_x, y = edge_r (along z) with radius edge_r, then a vertical face
# at x = edge_x + edge_r. For each part (tip sphere, body disc, weight
# disc) we find its point furthest behind the surface and solve normal and
# Coulomb friction impulses at those points together, with accumulated
# clamping (sequential impulses). A part still apart by s may approach at
# most s in this step, so it arrives on the surface (speculative contact);
# restitution acts only on parts already touching.
# The engine's own contacts (the floor) are solved after this callback and
# can still drive a part in: a top leaning on the edge pivots on its tip
# into it. So depth beyond EDGE_SLOP is removed by moving the top out along
# the normal (a position projection: no velocity, so no energy, is added;
# the potential energy it adds is the lift the collector already counts).
# Impulses change v and L directly: L stays the gyroscopic integrator's
# state, so the closed-form step that follows carries them.

func _solve_edge(state: PhysicsDirectBodyState3D, rot: Basis) -> void:
    if not _native_checked:
        _native_checked = true
        var args := OS.get_cmdline_user_args()
        if not args.has("native_contact=off") and ClassDB.class_exists("SpinNative"):
            var candidate: Object = ClassDB.instantiate("SpinNative")
            if candidate != null and candidate.has_method("solve_edge"):
                _native_solver = candidate
        if args.has("native_contact=on") and _native_solver == null:
            push_error("native_contact=on requires SpinNative M3.2, using GDScript")
    if _native_solver == null:
        _solve_edge_reference(state, rot)
        return

    if arena != null:
        _native_solver.set_arena(arena.radius, arena.fillet, arena.dish_radius)
    else:
        _native_solver.set_edge(edge_x, edge_r)
    var origin := state.transform.origin
    var gyro := _use_gyroscopic()
    var start := state.linear_velocity
    var result: Dictionary = _native_solver.solve_edge({
        "rot": rot, "origin": origin, "offset": center_of_mass,
        "parts": _edge_parts(origin, rot.y), "arena": arena != null,
        "gyro": gyro, "l": _momentum, "w": _true_omega, "v": start,
        "inertia": inertia, "mass": MASS, "h": _step_seconds(),
        "gravity": _gravity_vector(), "gap": CONTACT_GAP,
        "margin": EDGE_CULL_MARGIN, "threshold": EDGE_BOUNCE_THRESHOLD,
        "iterations": EDGE_ITERATIONS, "touch": touch_tolerance,
        "slop": ARENA_SLOP if arena != null else EDGE_SLOP,
        "mu": edge_friction, "bounce": edge_bounce,
        "floor_mu": arena_floor_friction, "floor_bounce": arena_floor_bounce,
    })
    if result.is_empty():
        return
    state.linear_velocity = result.v
    if gyro:
        if result.tau >= 0.0:
            _impact_tau = result.tau
            _impact_v_pre = start
            _impact_v_post = result.v
            _impact_l_pre = _momentum
        _momentum += result.dl
        _true_omega = _world_inverse(rot) * _momentum
    else:
        _true_omega = result.w
        state.angular_velocity = _true_omega
    var shift: Vector3 = result.shift
    if shift != Vector3.ZERO:
        var xf := state.transform
        xf.origin += shift
        state.transform = xf
        edge_max_shift = maxf(edge_max_shift, shift.length())
    arena_depth = result.depth
    _edge_contacts.append_array(result.contacts)


func _solve_edge_reference(state: PhysicsDirectBodyState3D, rot: Basis) -> void:
    var h: float = _step_seconds()
    var origin: Vector3 = state.transform.origin
    var axis: Vector3 = rot.y
    var com: Vector3 = origin + rot * center_of_mass
    var inv_i: Basis = _world_inverse(rot)
    var v: Vector3 = state.linear_velocity
    # Contact velocities use the angular velocity the engine will turn the
    # top with this step (_step_omega), not the instantaneous one: they
    # differ by O(h), and a tip held still under the instantaneous one
    # slips under the other (M1.1: 960 Hz tilt 8.2 deg vs 5.9 converged).
    var gyro: bool = _use_gyroscopic()
    var w: Vector3 = _step_omega(rot, _momentum) if gyro else _true_omega
    var dl := Vector3.ZERO
    var v_start: Vector3 = v
    var l_start: Vector3 = _momentum

    var parts: Array = _edge_parts(origin, axis)
    var near: Array = range(parts.size())
    if arena != null:
        near = _near_parts(parts, axis, com, v, w, h)
        parts = near.map(func(i): return parts[i])

    # M1.4: a part that reaches the surface within this step meets it
    # partway through, somewhere else along a curved surface (4 m/s at
    # 960 Hz is 4 mm along the 30 mm fillet, 3 deg of normal). Find the
    # earliest such impact and solve every contact at the pose of that
    # moment: the top moved on by v and turned freely with its angular
    # momentum for tau. finish_step then gives the engine the blend of the
    # motion before and after it (_hand_over_impact).
    var tau_min: float = -1.0
    # Deepest points at the start-of-step pose; with no impact predicted
    # the rows below are built at this same pose, so they reuse them.
    var hits0: Array[Dictionary] = []
    if gyro:
        for p in parts:
            var hit0: Dictionary = _part_deepest(p[1], axis, p)
            hits0.append(hit0)
            if hit0.is_empty():
                continue
            var s0: float = -float(hit0.depth)
            if s0 <= CONTACT_GAP:
                continue
            var vn0: float = (v + w.cross(hit0.point - com)).dot(hit0.normal)
            if vn0 < 0.0 and vn0 * h < -s0:
                var t0: float = s0 / -vn0
                if tau_min < 0.0 or t0 < tau_min:
                    tau_min = t0
    var rot_s: Basis = rot
    var com_s: Vector3 = com
    if tau_min >= 0.0:
        rot_s = (_free_turn(rot, _momentum, tau_min) * rot).orthonormalized()
        com_s = com + v * tau_min
        inv_i = _world_inverse(rot_s)
        w = _step_omega(rot_s, _momentum)
        var all_s: Array = _edge_parts(com_s - rot_s * center_of_mass, rot_s.y)
        parts = near.map(func(i): return all_s[i])

    var rows: Array[Dictionary] = []
    for pi in parts.size():
        var p: Array = parts[pi]
        var hit: Dictionary
        if tau_min < 0.0 and pi < hits0.size():
            hit = hits0[pi]
        else:
            hit = _part_deepest(p[1], rot_s.y, p)
        if hit.is_empty():
            continue
        var com_hit: Vector3 = com_s
        var row_tau: float = tau_min
        var piece: String = hit.get("piece", "edge")
        var mu: float = edge_friction
        var bounce: float = edge_bounce
        if piece == "floor":
            mu = arena_floor_friction
            bounce = arena_floor_bounce
        # Every part is a candidate, however far: the approach limit only
        # acts on a part that would reach the surface within this step.
        var sep: float = -float(hit.depth)
        var n: Vector3 = hit.normal
        var r: Vector3 = hit.point - com_hit
        var vp: Vector3 = v + w.cross(r)
        var vn: float = vp.dot(n)
        var target: float = 0.0
        # Any gap left may close in this step and no more, so a resting
        # part settles on the surface itself, not anywhere within the
        # reporting band touch_tolerance (M1.1: a tip hovering up to
        # 0.1 mm moved m g 0.1 mm of potential energy with no work done).
        if sep > CONTACT_GAP:
            target = -sep / h
            # M1.4: a part fast enough to reach the surface within this
            # step hits it during the step, so it bounces now (otherwise
            # it would only arrive at rest and the bounce would be lost);
            # it stops short by at most the gap it had.
            if bounce > 0.0 and vn < -EDGE_BOUNCE_THRESHOLD and vn * h < -sep:
                target = maxf(target, -bounce * vn)
        elif vn < -EDGE_BOUNCE_THRESHOLD:
            target = -bounce * vn
        # The engine adds this step's gravity after the callback, so the
        # velocity it moves the top with is v + g h: aim for that one.
        target -= _gravity_vector().dot(n) * h
        var kn: float = 1.0 / MASS + n.dot((inv_i * r.cross(n)).cross(r))
        rows.append({"part": p[0], "point": hit.point, "depth": hit.depth,
            "n": n, "r": r, "sep": sep, "target": target, "kn": kn,
            "v0": vp, "jn": 0.0, "jt": Vector3.ZERO, "piece": piece, "mu": mu,
            "tau": row_tau})
    if rows.is_empty():
        return

    for it in EDGE_ITERATIONS:
        # A pass that changes no impulse leaves every later pass the same,
        # and an unchanged impulse leaves v and w as they are: skipping
        # both gives the same result with fewer _step_omega evaluations
        # (performance, M1.5 follow-up).
        var changed: bool = false
        for c in rows:
            var n: Vector3 = c.n
            var r: Vector3 = c.r
            var vn: float = (v + w.cross(r)).dot(n)
            var jn: float = maxf(0.0, c.jn + (c.target - vn) / c.kn)
            if jn != c.jn:
                changed = true
                var j: Vector3 = n * (jn - c.jn)
                c.jn = jn
                v += j / MASS
                dl += r.cross(j)
                w = _step_omega(rot_s, _momentum + dl) if gyro else w + inv_i * r.cross(j)

            if c.mu <= 0.0:
                continue
            var vp: Vector3 = v + w.cross(r)
            var vt: Vector3 = vp - n * vp.dot(n)
            var vt_len: float = vt.length()
            if vt_len < 1e-12:
                continue
            var t: Vector3 = vt / vt_len
            var kt: float = 1.0 / MASS + t.dot((inv_i * r.cross(t)).cross(r))
            var jt: Vector3 = c.jt - t * (vt_len / kt)
            var limit: float = c.mu * c.jn
            if jt.length() > limit:
                jt = jt.normalized() * limit if jt.length() > 0.0 else Vector3.ZERO
            if jt == c.jt:
                continue
            changed = true
            var jf: Vector3 = jt - c.jt
            c.jt = jt
            v += jf / MASS
            dl += r.cross(jf)
            w = _step_omega(rot_s, _momentum + dl) if gyro else w + inv_i * r.cross(jf)
        if not changed:
            break

    state.linear_velocity = v
    if gyro:
        _momentum += dl
        _true_omega = _world_inverse(rot) * _momentum
        # The earliest impact this step that the solver acted on.
        for c in rows:
            if c.tau >= 0.0 and (c.jn > 0.0 or c.jt != Vector3.ZERO):
                if _impact_tau < 0.0 or c.tau < _impact_tau:
                    _impact_tau = c.tau
        if _impact_tau >= 0.0:
            _impact_v_pre = v_start
            _impact_v_post = v
            _impact_l_pre = l_start
    else:
        _true_omega = w
        state.angular_velocity = w

    var shift := Vector3.ZERO
    var slop: float = ARENA_SLOP if arena != null else EDGE_SLOP
    for c in rows:
        var depth: float = c.depth - shift.dot(c.n)
        if depth > slop:
            shift += c.n * (depth - slop)
    if shift != Vector3.ZERO:
        var xf: Transform3D = state.transform
        xf.origin += shift
        state.transform = xf
        edge_max_shift = maxf(edge_max_shift, shift.length())

    arena_depth = -INF
    for c in rows:
        arena_depth = maxf(arena_depth, c.depth - shift.dot(c.n))
    for c in rows:
        if c.sep > touch_tolerance and c.jn <= 0.0:
            continue
        var depth: float = c.depth - shift.dot(c.n)
        _edge_contacts.append({
            "part": c.part,
            "other": c.piece,
            "position": c.point + shift,
            "collider_position": c.point + shift + c.n * depth,
            "normal": c.n,
            "velocity": c.v0,
            "separation": c.sep,
            "impulse": c.n * c.jn + c.jt,
        })


# M1.1: point of a convex part furthest behind the arena surface, with
# depth, inward normal and piece (ArenaProfile.surface). A sphere's is
# exact from its centre (the arena's curvature radii are far larger than
# the tip's). For a disc, iterate "support along the outward normal at the
# support point" from several starts in the vertical plane through the
# disc's centre (straight down to straight out) and keep the deepest.
# Parts for the arena or edge contact: [name, centre, radius, half height,
# sphere, height of the centre above the origin along the axis].
func _edge_parts(origin: Vector3, axis: Vector3) -> Array:
    var parts: Array = [
        ["tip", origin + axis * TIP_RADIUS, TIP_RADIUS, 0.0, true, TIP_RADIUS],
        ["body", origin + axis * BODY_Y, RADIUS, HEIGHT * 0.5, false, BODY_Y],
    ]
    if mass_model == "parts":
        parts.append(["body", origin + axis * weight_y, WEIGHT_RADIUS,
            WEIGHT_HEIGHT * 0.5, false, weight_y])
    return parts


# Performance (M1.5 follow-up): the disc search below costs about 90 us a
# part at 960 Hz, most of a step. Leave out a disc that cannot come near
# the arena surface within this step: ArenaProfile.cylinder_gap_bound never
# exceeds the disc's true gap, and a disc is left out when that bound is
# more than twice the furthest its surface can move toward the arena in
# this step (centre speed, the turn of the axis, gravity; spin about its
# own axis turns the disc into itself and moves no surface) plus 2 mm: no row
# of it could act, unless other contacts changed its speed by more than
# that within the step. The tip sphere is always kept (one evaluation).
# Returns the indices of the parts kept.
func _near_parts(parts: Array, axis: Vector3, com: Vector3, v: Vector3,
        w: Vector3, h: float) -> Array:
    var kept: Array = []
    for i in parts.size():
        var p: Array = parts[i]
        if p[4]:
            kept.append(i)
            continue
        var center: Vector3 = p[1]
        var bound: float = sqrt(float(p[2]) * float(p[2]) + float(p[3]) * float(p[3]))
        var gap: float = arena.cylinder_gap_bound(center, axis, float(p[2]), float(p[3]))
        var w_perp: Vector3 = w - axis * w.dot(axis)
        var speed: float = v.length() + w_perp.length() * ((center - com).length() + bound)
        var reach: float = speed * h + _gravity_vector().length() * h * h
        if gap <= 2.0 * reach + EDGE_CULL_MARGIN:
            kept.append(i)
    return kept


func _part_deepest(center: Vector3, axis: Vector3, p: Array) -> Dictionary:
    if arena != null:
        return _arena_deepest(center, axis, p[2], p[3], p[4])
    return _edge_deepest(center, axis, p[2], p[3], p[4])


func _arena_deepest(center: Vector3, axis: Vector3, radius: float,
        half_h: float, sphere: bool) -> Dictionary:
    if sphere:
        var c: Dictionary = arena.surface(center)
        c.depth = float(c.depth) + radius
        c.point = center - c.normal * radius
        return c
    # Shortcut (performance, M2): on a flat floor, a disc that lies wholly
    # inside the flat part (every point at a radius below where the fillet
    # starts) meets only the floor and, behind it, the plane of the wall.
    # The first start below is straight down: it lands on the disc's
    # lowest point, whose floor normal sends it straight down again, so it
    # stops there. Every other start that lands on the floor ends at that
    # same point, and one that lands on the wall's plane is at least a
    # fillet's width away from it, so it cannot be deeper than a lowest
    # point less than that above the floor. The search below then returns
    # exactly this point; take it directly in that case.
    if arena.dish_radius <= 0.0:
        var rho_max: float = Vector2(center.x, center.z).length() \
            + sqrt(radius * radius + half_h * half_h)
        if rho_max < arena._cx:
            var low: Vector3 = _support(center, axis, radius, half_h, sphere, Vector3.DOWN)
            var low_hit: Dictionary = arena.surface(low)
            if float(low_hit.depth) > -arena.fillet:
                return low_hit
    var out_dir := Vector3(center.x, 0.0, center.z)
    out_dir = out_dir.normalized() if out_dir.length() > 1e-9 else Vector3.RIGHT
    var starts: Array[Vector3] = []
    for k in EDGE_SEARCH_STARTS:
        var phi: float = PI * 0.5 * float(k) / (EDGE_SEARCH_STARTS - 1)
        starts.append(out_dir * sin(phi) + Vector3.DOWN * cos(phi))
    var best := {}
    for u0 in starts:
        var u: Vector3 = u0
        var s: Vector3 = _support(center, axis, radius, half_h, sphere, u)
        var hit: Dictionary = arena.surface(s)
        for k in 8:
            var nu: Vector3 = -hit.normal
            if nu.distance_to(u) < 1e-10:
                break
            u = nu
            s = _support(center, axis, radius, half_h, sphere, u)
            hit = arena.surface(s)
        if best.is_empty() or hit.depth > best.depth:
            best = hit
    return best


# Point of a convex part furthest behind the curved edge: depth (> 0 when
# behind the surface), inward normal and the point. Empty in front of the
# arc's start (x <= edge_x), where the floor takes over.
func _edge_deepest(center: Vector3, axis: Vector3, radius: float,
        half_h: float, sphere: bool) -> Dictionary:
    # The part's point furthest from the arc's axis is a fixed point of
    # "support along the radial direction". A disc has more than one, and
    # a start from its centre's direction can settle on the far side of
    # the rim (B1-F01: a 2 mm deep point missed while the rim lay low in
    # the arc), so start from directions across the arc's quarter too and
    # keep the deepest. The vertical face's point is the support along +x.
    # Each point is scored by where it actually lies.
    var starts: Array[Vector3] = [Vector3.RIGHT]
    var radial0 := Vector3(center.x - edge_x, center.y - edge_r, 0.0)
    if radial0.length() > 1e-9:
        starts.append(radial0.normalized())
    for k in EDGE_SEARCH_STARTS:
        var phi: float = PI * 0.5 * float(k) / (EDGE_SEARCH_STARTS - 1)
        starts.append(Vector3(sin(phi), -cos(phi), 0.0))
    var best := {}
    for u0 in starts:
        var u: Vector3 = u0
        var s: Vector3 = _support(center, axis, radius, half_h, sphere, u)
        if u0 != Vector3.RIGHT:
            for k in 8:
                var radial := Vector3(s.x - edge_x, s.y - edge_r, 0.0)
                if radial.length() < 1e-9:
                    break
                var nu: Vector3 = radial.normalized()
                var done: bool = nu.distance_to(u) < 1e-10
                u = nu
                if done:
                    break
                s = _support(center, axis, radius, half_h, sphere, u)
        var hit := _edge_surface(s)
        if not hit.is_empty() and (best.is_empty() or hit.depth > best.depth):
            best = hit
    return best


# Signed depth of point p behind the curved edge (negative in front of it)
# and the normal of the nearest piece; empty in front of the arc's start.
# Same pieces as PhysicsStateReset.edge_depth and edge_normal.
func _edge_surface(p: Vector3) -> Dictionary:
    if p.y >= edge_r:
        return {"depth": p.x - (edge_x + edge_r), "normal": Vector3.LEFT, "point": p}
    if p.x <= edge_x:
        return {}
    var d := Vector2(p.x - edge_x, p.y - edge_r)
    var n := Vector3(-d.x, -d.y, 0.0).normalized()
    return {"depth": d.length() - edge_r, "normal": n, "point": p}


# Support point of a sphere or a disc (cylinder of radius, half height)
# along unit direction d.
func _support(center: Vector3, axis: Vector3, radius: float, half_h: float,
        sphere: bool, d: Vector3) -> Vector3:
    if sphere:
        return center + d * radius
    var ad: float = axis.dot(d)
    var out: Vector3 = center + axis * (half_h * signf(ad))
    var radial: Vector3 = d - axis * ad
    if radial.length() > 1e-9:
        out += radial.normalized() * radius
    return out


# Furthest point of the collision shapes along unit direction d.
func _max_extent(origin: Vector3, axis: Vector3, d: Vector3) -> float:
    var ad: float = clampf(absf(axis.dot(d)), 0.0, 1.0)
    var body: float = ((origin + axis * BODY_Y).dot(d)
        + RADIUS * sqrt(1.0 - ad * ad) + HEIGHT * 0.5 * ad)
    var tip: float = (origin + axis * TIP_RADIUS).dot(d) + TIP_RADIUS
    var out: float = maxf(body, tip)
    if mass_model == "parts":
        out = maxf(out, (origin + axis * weight_y).dot(d)
            + WEIGHT_RADIUS * sqrt(1.0 - ad * ad) + WEIGHT_HEIGHT * 0.5 * ad)
    return out


# Height of the lowest point of the body (and weight disc) above y = 0.
func rim_clearance(origin: Vector3, axis: Vector3) -> float:
    var up: float = clampf(absf(axis.y), 0.0, 1.0)
    var low: float = (origin.y + axis.y * BODY_Y
        - RADIUS * sqrt(1.0 - up * up)
        - HEIGHT * 0.5 * up)
    if mass_model == "parts":
        low = minf(low, origin.y + axis.y * weight_y
            - WEIGHT_RADIUS * sqrt(1.0 - up * up)
            - WEIGHT_HEIGHT * 0.5 * up)
    return low


func _emit(state: PhysicsDirectBodyState3D, omega: Vector3) -> void:
    if collector == null:
        return

    var rot: Basis = state.transform.basis.orthonormalized()
    var axis: Vector3 = rot.y
    var spin: float = omega.dot(axis)

    # World inertia tensor from the principal moments.
    var tensor: Basis = rot * Basis.from_scale(inertia) * rot.transposed()
    var momentum: Vector3 = tensor * omega

    var tensor_mismatch: float = 0.0
    if omega.length() > 0.000001:
        tensor_mismatch = (
            (state.inverse_inertia_tensor * momentum - omega).length()
            / omega.length())

    var com: Vector3 = state.transform.origin + rot * center_of_mass
    var lin_vel: Vector3 = state.linear_velocity

    var e_lin: float = 0.5 * MASS * lin_vel.length_squared()
    var e_rot: float = 0.5 * omega.dot(momentum)
    var e_pot: float = MASS * gravity * gravity_scale * com.y

    # A contact counts if it touches or the solver pushed through it. Jolt
    # also reports speculative contacts, up to speculative_contact_distance
    # apart; one that carries no impulse is not contact, one that does is
    # the impact itself, caught before the bodies meet (M1.0).
    var contacts: Array[Dictionary] = []
    var speculative: int = 0
    for i in state.get_contact_count():
        var shape: int = state.get_contact_local_shape(i)
        var other_obj: Object = state.get_contact_collider_object(i)
        var n: Vector3 = state.get_contact_local_normal(i)
        var separation: float = 0.0
        if n.length() > 0.0:
            separation = -(state.get_contact_collider_position(i)
                - state.get_contact_local_position(i)).dot(n.normalized())
        var impulse: Vector3 = state.get_contact_impulse(i)
        if separation > touch_tolerance and impulse.length() <= 0.0:
            speculative += 1
            continue
        contacts.append({
            # The weight disc counts as part of the body.
            "part": "tip" if shape == SHAPE_TIP else "body",
            "other": String(other_obj.name).to_lower() if other_obj is Node else "unknown",
            "position": state.get_contact_local_position(i),
            "collider_position": state.get_contact_collider_position(i),
            "normal": state.get_contact_local_normal(i),
            "velocity": state.get_contact_local_velocity_at_position(i),
            "separation": separation,
            "impulse": impulse,
        })

    contacts.append_array(_edge_contacts)

    collector.record({
        "speculative_contacts": speculative,
        "edge_shift": edge_max_shift,
        "arena_depth": arena_depth if arena != null else NAN,
        "step": step_index,
        "time": time_s,
        "rpm_signed": spin * 60.0 / TAU,
        "rpm": absf(spin) * 60.0 / TAU,
        "omega": omega,
        "omega_axial": spin,
        "omega_transverse": (omega - axis * spin).length(),
        "momentum": momentum,
        "e_lin": e_lin,
        "e_rot": e_rot,
        "e_pot": e_pot,
        "weight": MASS * gravity * gravity_scale,
        "e_total": e_lin + e_rot + e_pot,
        "tilt": rad_to_deg(acos(clampf(axis.dot(Vector3.UP), -1.0, 1.0))),
        "contacts": contacts,
        "tip_clearance": state.transform.origin.y + axis.y * TIP_RADIUS - TIP_RADIUS,
        "rim_clearance": rim_clearance(state.transform.origin, axis),
        "com_y": com.y,
        "com": com,
        "linear_velocity": lin_vel,
        "tensor_mismatch": tensor_mismatch,
        "origin_y": state.transform.origin.y,
        "max_x": _max_extent(state.transform.origin, axis, Vector3.RIGHT),
        "attitude_residual": attitude_residual_rad,
        "bias_energy": bias_energy_step_j,
    })
