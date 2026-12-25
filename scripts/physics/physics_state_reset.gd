class_name PhysicsStateReset
extends RefCounted

# Puts the world and the top into the exact initial state a
# PhysicsTestCase describes. Every run starts from here, so no
# state can leak from one run into the next.


# Godot Physics combines the two sides of a contact as
# friction = min(a, b) and bounce = clamp(a + b, 0, 1).
# Between runs the top waits here, far from every surface, so the
# broadphase drops all contact pairs and their cached impulses. A launch
# close to the floor would otherwise keep the last run's pair (it is
# inside contact_max_separation) and warm-start from its end state.
const PARK := Transform3D(Basis(), Vector3(0.0, 2.0, 0.0))
# The second top (M1.2) waits apart from the first.
const PARK2 := Transform3D(Basis(), Vector3(0.3, 2.0, 0.0))


static func effective_friction(test: PhysicsTestCase) -> float:
    return minf(test.top_friction, test.floor_friction)


static func effective_bounce(test: PhysicsTestCase) -> float:
    return clampf(test.top_bounce + test.floor_bounce, 0.0, 1.0)


# Replaces the edge body's collision shapes with the case's edge.
static func build_edge(test: PhysicsTestCase, edge_body: StaticBody3D) -> void:
    for child in edge_body.get_children():
        if child is CollisionShape3D:
            edge_body.remove_child(child)
            child.free()
    if not test.edge_enabled:
        return
    # Analytic: the top computes this contact itself (M1.0-5); no shapes.
    if test.edge_build == "analytic":
        return
    if test.edge_build == "mesh":
        var node := CollisionShape3D.new()
        node.shape = edge_mesh_shape(test)
        edge_body.add_child(node)
        return
    var profile := edge_profile(test)
    # Deep boxes: a thin box gives SAT a short axis (box edge x top axis)
    # with less overlap than the surface normal, and the contact normal
    # then points along it (B1-C, 5 mm boxes). Behind a concave edge the
    # boxes spread apart, so depth never reaches into the arena.
    var thickness := 0.02
    for i in range(profile.size() - 1):
        var a := profile[i]
        var b := profile[i + 1]
        var along := (b - a)
        var length: float = along.length()
        var t := along / length
        # Inward normal (toward the arena): t rotated by +90 deg.
        var n := Vector2(-t.y, t.x)
        var mid := (a + b) * 0.5 - n * (thickness * 0.5)
        var box := BoxShape3D.new()
        box.size = Vector3(length, thickness, 0.7)
        var node := CollisionShape3D.new()
        node.shape = box
        var basis := Basis(Vector3(t.x, t.y, 0.0), Vector3(n.x, n.y, 0.0), Vector3.BACK)
        node.transform = Transform3D(basis, Vector3(mid.x, mid.y, 0.0))
        edge_body.add_child(node)


static func edge_profile(test: PhysicsTestCase) -> PackedVector2Array:
    var x0: float = test.edge_x_m
    var r: float = test.edge_radius_m
    var profile := PackedVector2Array()
    # Lead-in rising 3 mm over 100 mm (1.7 deg) to the floor at x0: a box
    # corner at or just under the floor gets hit by a part sliding over the
    # seam (a ghost collision; the real arena runs on without a corner), so
    # the first corner is buried deeper than any part sinks and than Jolt's
    # speculative contact distance.
    profile.append(Vector2(x0 - 0.1, -0.003))
    profile.append(Vector2(x0, 0.0))
    for i in range(1, test.edge_segments + 1):
        var phi: float = PI * 0.5 * float(i) / test.edge_segments
        profile.append(Vector2(x0 + r * sin(phi), r - r * cos(phi)))
    profile.append(Vector2(x0 + r, r + 0.02))
    return profile


# Triangle mesh of the curved edge (see PhysicsTestCase.edge_*), faces
# toward the arena (-x, +y). Extends over z in [-0.35, 0.35].
static func edge_mesh_shape(test: PhysicsTestCase) -> ConcavePolygonShape3D:
    var profile := edge_profile(test)
    var zs := PackedFloat64Array()
    var n_z: int = 1
    if test.edge_z_step_m > 0.0:
        n_z = maxi(1, ceili(0.7 / test.edge_z_step_m))
    for k in range(n_z + 1):
        zs.append(-0.35 + 0.7 * float(k) / n_z)
    var faces := PackedVector3Array()
    for i in range(profile.size() - 1):
        var a := profile[i]
        var b := profile[i + 1]
        for k in range(n_z):
            var a0 := Vector3(a.x, a.y, zs[k])
            var a1 := Vector3(a.x, a.y, zs[k + 1])
            var b0 := Vector3(b.x, b.y, zs[k])
            var b1 := Vector3(b.x, b.y, zs[k + 1])
            faces.append_array([a0, b0, b1, a0, b1, a1])
    var shape := ConcavePolygonShape3D.new()
    shape.backface_collision = true
    shape.set_faces(faces)
    return shape


# How far point p lies inside the solid behind the curved edge (0 if in
# front of it), from the analytic surface, not the facets.
static func edge_depth(test: PhysicsTestCase, p: Vector3) -> float:
    var x0: float = test.edge_x_m
    var r: float = test.edge_radius_m
    if p.x <= x0:
        return 0.0
    if p.y >= r:
        return maxf(0.0, p.x - (x0 + r))
    return maxf(0.0, Vector2(p.x - x0, p.y - r).length() - r)


# Surface normal of the curved edge at the point on it nearest to p.
static func edge_normal(test: PhysicsTestCase, p: Vector3) -> Vector3:
    var x0: float = test.edge_x_m
    var r: float = test.edge_radius_m
    if p.y >= r:
        return Vector3.LEFT
    var c := Vector2(x0, r)
    var v := c - Vector2(p.x, p.y)
    if p.x <= x0 or v.length() < 1e-9:
        return Vector3.UP
    v = v.normalized()
    return Vector3(v.x, v.y, 0.0)


static func effective_wall_friction(test: PhysicsTestCase) -> float:
    return minf(test.top_friction, test.wall_friction)


static func effective_wall_bounce(test: PhysicsTestCase) -> float:
    return clampf(test.top_bounce + test.wall_bounce, 0.0, 1.0)


static func start_transform(test: PhysicsTestCase) -> Transform3D:
    var o := Vector3(test.launch_offset_m.x, test.start_height_m, test.launch_offset_m.y)
    if test.arena_enabled:
        o.y += ArenaProfile.from_test(test).floor_height(test.launch_offset_m.length())
    return Transform3D(
        Basis(Vector3.RIGHT, deg_to_rad(test.launch_tilt_deg)), o)


static func initial_angular_velocity(test: PhysicsTestCase) -> Vector3:
    var basis := start_transform(test).basis
    return (basis.y.normalized() * (test.launch_rpm * TAU / 60.0)
        + basis.x.normalized() * test.launch_transverse_radps)


# World settings, materials and frozen tops at their parking poses. top2
# (M1.2) is configured like top and parked apart; the runner launches it
# only when the case enables it.
static func reset(
    test: PhysicsTestCase,
    top: DiagnosticTop,
    floor_body: StaticBody3D,
    floor_shape: CollisionShape3D,
    wall_body: StaticBody3D,
    wall_shape: CollisionShape3D,
    edge_body: StaticBody3D = null,
    top2: DiagnosticTop = null
) -> void:
    Engine.physics_ticks_per_second = test.physics_hz
    Engine.max_physics_steps_per_frame = maxi(8, ceili(test.physics_hz / 15.0))

    configure_top(test, top)
    if top2 != null:
        configure_top(test, top2)
        # Top-to-top contact: the engine's, or TopContact with the engine's
        # switched off between the two.
        top.pair = null
        top2.pair = null
        # Only drop an exception that is there.

        if top2 in top.get_collision_exceptions():
            top.remove_collision_exception_with(top2)
        if test.top2_enabled and test.top_contact == "analytic":
            var pair := TopContact.new(top, top2, test.top_top_friction, test.top_top_bounce)
            top.pair = pair
            top2.pair = pair
            top.add_collision_exception_with(top2)

    var bias: float = test.contact_bias
    if bias < 0.0:
        bias = float(ProjectSettings.get_setting(
            "physics/3d/solver/default_contact_bias", 0.8))
    PhysicsServer3D.space_set_param(top.get_world_3d().space,
        PhysicsServer3D.SPACE_PARAM_CONTACT_DEFAULT_BIAS, bias)

    var floor_mat := PhysicsMaterial.new()
    floor_mat.friction = test.floor_friction
    floor_mat.bounce = test.floor_bounce
    floor_body.physics_material_override = floor_mat
    floor_shape.disabled = not test.floor_enabled

    var wall_mat := PhysicsMaterial.new()
    wall_mat.friction = test.wall_friction
    wall_mat.bounce = test.wall_bounce
    wall_body.physics_material_override = wall_mat
    wall_shape.disabled = not test.wall_enabled
    # The wall box is 0.02 m thick; its face sits at x = wall_x_m.
    wall_body.position = Vector3(test.wall_x_m + 0.01, 0.0, 0.0)
    wall_body.visible = test.wall_enabled

    if edge_body != null:
        var edge_mat := PhysicsMaterial.new()
        edge_mat.friction = test.edge_friction
        edge_mat.bounce = test.edge_bounce
        edge_body.physics_material_override = edge_mat
        build_edge(test, edge_body)
        edge_body.visible = test.edge_enabled

    top.hold(PARK)
    if top2 != null:
        top2.hold(PARK2)


# Mass, materials and contact settings of one top.
static func configure_top(test: PhysicsTestCase, top: DiagnosticTop) -> void:
    top.air_drag_coefficient = test.air_drag_coefficient
    top.gyroscopic_correction = test.gyroscopic_correction
    top.configure_mass(test.mass_model, test.com_height_m)
    top.continuous_cd = test.continuous_cd
    top.touch_tolerance = test.contact_touch_tolerance_m
    top.edge_analytic = test.edge_enabled and test.edge_build == "analytic"
    top.edge_x = test.edge_x_m
    top.edge_r = test.edge_radius_m
    top.edge_friction = minf(test.top_friction, test.edge_friction)
    top.edge_bounce = clampf(test.top_bounce + test.edge_bounce, 0.0, 1.0)
    top.arena = ArenaProfile.from_test(test) if test.arena_enabled else null
    top.arena_floor_friction = effective_friction(test)
    top.arena_floor_bounce = effective_bounce(test)
    top.gravity_scale = 1.0 if test.gravity_enabled else 0.0
    var top_mat := PhysicsMaterial.new()
    top_mat.friction = test.top_friction
    top_mat.bounce = test.top_bounce
    top.physics_material_override = top_mat


static func launch(test: PhysicsTestCase, top: DiagnosticTop) -> void:
    top.launch(start_transform(test), initial_angular_velocity(test),
        test.launch_linear_velocity)


# M1.2: the second top from the case's top2_* fields. Its tilt is about
# +x like the first top's; top2_launch_rpm is signed (negative spins it
# the other way).
static func launch_second(test: PhysicsTestCase, top2: DiagnosticTop) -> void:
    var basis := Basis(Vector3.RIGHT, deg_to_rad(test.top2_launch_tilt_deg))
    var o := Vector3(test.top2_launch_offset_m.x, test.start_height_m,
        test.top2_launch_offset_m.y)
    if test.arena_enabled:
        o.y += ArenaProfile.from_test(test).floor_height(test.top2_launch_offset_m.length())
    top2.launch(Transform3D(basis, o),
        basis.y.normalized() * (test.top2_launch_rpm * TAU / 60.0),
        test.top2_launch_linear_velocity)


# The case as seen by the second top: its own launch, no cross-case
# checks, test_id with "-T2". The runner judges top2's runs against it.
static func second_top_case(test: PhysicsTestCase) -> PhysicsTestCase:
    var t2: PhysicsTestCase = test.duplicate()
    t2.test_id = test.test_id + "-T2"
    t2.launch_rpm = absf(test.top2_launch_rpm)
    t2.launch_tilt_deg = absf(test.top2_launch_tilt_deg)
    t2.launch_offset_m = test.top2_launch_offset_m
    t2.launch_linear_velocity = test.top2_launch_linear_velocity
    t2.top2_enabled = false
    t2.reference_test_id = ""
    t2.independent_of_test_id = ""
    return t2