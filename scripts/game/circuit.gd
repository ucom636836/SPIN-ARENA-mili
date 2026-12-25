extends RefCounted

var score := Vector2i.ZERO
var round_no := 1
var settled := false
var awarded := 0
var ready := [true, true]
var boosted := [-1.0, -1.0]
var assisted := [-1.0, -1.0]
var triggers := [0, 0]

func complete() -> bool:
    return maxi(score.x, score.y) >= 4

func begin(restart := false) -> void:
    if restart or complete():
        score = Vector2i.ZERO
        round_no = 1
    elif settled:
        round_no += 1
    settled = false
    awarded = 0
    ready.fill(true)
    boosted.fill(-1.0)
    assisted.fill(-1.0)
    triggers.fill(0)

func settle(winner: int, reason: String) -> void:
    if settled:
        return
    settled = true
    if winner > 0:
        awarded = {"dash": 3, "pocket": 2, "out": 2, "burst": 2}.get(reason, 1)
        score[winner - 1] += awarded

static func slot_angle(a: float) -> bool:
    return absf(cos(a)) <= sin(PI / 12.0)

static func exit_kind(p: Vector3) -> String:
    var r := Vector2(p.x, p.z).length()
    if r >= 0.125 and slot_angle(atan2(p.z, p.x)) and p.y <= 0.012:
        return "pocket"
    return "out" if r >= 0.15 else ""

func impact(t: float) -> void:
    for i in 2:
        if t <= boosted[i]:
            assisted[i] = t + 0.45

func finish_reason(lost: int, kind: String, t: float) -> String:
    return "dash" if kind == "pocket" and t <= assisted[1 - lost] else kind

func rail(top: DiagnosticTop, i: int, t: float) -> void:
    var tip := top.global_position
    var flat := Vector3(tip.x, 0, tip.z)
    var r := flat.length()
    if r < 0.084 and t > boosted[i]:
        ready[i] = true
    if not ready[i] or absf(r - 0.102) > 0.006 or absf(flat.z) > absf(flat.x):
        return
    if tip.y > 0.0015 or top.current_tilt_deg() > 28:
        return
    var axis := top.global_basis.y.normalized()
    var spin := top._true_omega.dot(axis)
    var radial := flat.normalized()
    var v := top.linear_velocity
    var horizontal := Vector3(v.x, 0, v.z)
    if absf(spin) < 60 or horizontal.dot(radial) <= 0.0:
        return
    # Target up to 18% of spin energy as translation at 80% efficiency.
    var available := 0.18 * top.inertia.y * spin * spin / top.mass
    var speed := minf(2.35, sqrt(horizontal.length_squared() + available))
    if speed <= horizontal.length():
        return
    var tangent := Vector3.UP.cross(radial) * signf(spin)
    var target := (tangent - 2.8 * radial).normalized() * speed
    var cost := top.mass * (speed * speed - horizontal.length_squared()) / 0.8
    var new_spin := signf(spin) * sqrt(maxf(0, spin * spin - cost / top.inertia.y))
    top.apply_central_impulse(top.mass * (target - horizontal))
    top.apply_torque_impulse(axis * top.inertia.y * (new_spin - spin))
    ready[i] = false
    triggers[i] += 1
    boosted[i] = t + 0.40

static func decorate(parent: Node3D) -> void:
    _strip(parent, 0.146, 0.15, 0.0002, "fa9257", "rim")
    _strip(parent, 0.125, 0.15, -0.006, "4a1635", "pocket")
    _strip(parent, 0.122, 0.125, 0.0002, "ff336b", "pocket")
    _strip(parent, 0.096, 0.108, 0.0002, "112840", "rail")
    _strip(parent, 0.099, 0.105, 0.0004, "28efff", "rail")
    _strip(parent, 0.046, 0.047, 0.0002, "8495ad", "all")

static func _strip(parent: Node3D, inner: float, outer: float, y: float, color: String, mode: String) -> void:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in 96:
        var a := TAU * i / 96
        var b := TAU * (i + 1) / 96
        var mid := (a + b) * 0.5
        if mode == "rim" and slot_angle(mid):
            continue
        if mode == "pocket" and not slot_angle(mid):
            continue
        if mode == "rail" and (absf(sin(mid)) > absf(cos(mid)) or i % 4 == 0):
            continue
        var u := Vector3(cos(a), 0, sin(a))
        var v := Vector3(cos(b), 0, sin(b))
        for point in [u*inner, v*inner, v*outer, u*inner, v*outer, u*outer]:
            st.add_vertex(point + Vector3.UP * y)
    var strip := MeshInstance3D.new()
    strip.mesh = st.commit()
    var mat := StandardMaterial3D.new()
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.albedo_color = Color(color)
    strip.material_override = mat
    parent.add_child(strip)
