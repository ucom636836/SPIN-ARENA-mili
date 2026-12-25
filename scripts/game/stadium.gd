extends Node3D

# Visual geometry only. Keep every raised surface outside the playing field.
func _ready() -> void:
    name = "Stadium"
    _band(0.160, 0.200, -0.027, -0.015, "172942", 1, 0.0)
    _band(0.196, 0.199, -0.015, -0.012, "438fbc", 48, 0.08, true)
    _band(0.166, 0.193, -0.016, -0.009, "364c65", 24, 0.035)
    _band(0.168, 0.171, -0.009, -0.008, "71efff", 48, 0.18, true)
    _band(0.177, 0.189, -0.009, -0.008, "10223a", 24, 0.13)
    _band(0.181, 0.184, -0.008, -0.007, "fca356", 12, 0.64, true)
    _band(0.201, 0.224, -0.030, -0.022, "15263f", 48, 0.11)
    _band(0.219, 0.221, -0.022, -0.021, "427494", 96, 0.22, true)
    _band(0.225, 0.45, -0.043, -0.033, "0b1629", 32, 0.01)

func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
    for point in [a, b, c, a, c, d]:
        st.add_vertex(point)

func _band(inner: float, outer: float, base: float, height: float, tint: String,
        count: int, gap: float, lit := false) -> void:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var steps := maxi(1, 192 / count)
    var up := Vector3.UP * height
    var down := Vector3.UP * (base - height)
    for i in count:
        for j in steps:
            var a := TAU * (i + gap * 0.5 + (1.0 - gap) * j / steps) / count
            var b := a + TAU * (1.0 - gap) / (steps * count)
            var u := Vector3(cos(a), 0, sin(a))
            var v := Vector3(cos(b), 0, sin(b))
            var p := up + u * inner
            var q := up + u * outer
            var r := up + v * outer
            var s := up + v * inner
            _quad(st, p, q, r, s)
            _quad(st, q, q + down, r + down, r)
            _quad(st, s, s + down, p + down, p)
            if gap > 0 and j == 0:
                _quad(st, p, p + down, q + down, q)
            if gap > 0 and j == steps - 1:
                _quad(st, r, r + down, s + down, s)
    st.generate_normals()
    var band := MeshInstance3D.new()
    band.mesh = st.commit()
    var mat := StandardMaterial3D.new()
    mat.albedo_color = Color(tint)
    mat.metallic = 0.4
    mat.roughness = 0.34
    if lit:
        mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    band.material_override = mat
    band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(band)
