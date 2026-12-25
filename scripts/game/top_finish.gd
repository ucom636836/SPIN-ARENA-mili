extends Node3D

const PALETTE := ["ffd779", "44efbd", "ff6546", "c09aff"]
const DARK := ["413667", "105664", "782633", "383b94"]
const LOBES := [4, 8, 3, 6]
const TWIST := [0.26, 0.03, 0.62, -0.36]

static func polish(mat: StandardMaterial3D, metalness: float, grain: float) -> void:
    mat.metallic = metalness
    mat.roughness = grain
    mat.rim_enabled = true
    mat.rim = 0.26
    mat.rim_tint = 0.42
    mat.clearcoat_enabled = true
    mat.clearcoat = 0.32
    mat.clearcoat_roughness = 0.22

static func metal(tint: Color, glow := 0.12) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.albedo_color = tint
    polish(mat, 0.66 if glow < 0.2 else 0.33, 0.24)
    mat.emission_enabled = true
    mat.emission = tint
    mat.emission_energy_multiplier = glow
    return mat

static func part(parent: Node3D, mesh: Mesh, mat: Material, y: float) -> MeshInstance3D:
    var item := MeshInstance3D.new()
    item.mesh = mesh
    item.material_override = mat
    item.position.y = y
    parent.add_child(item)
    return item

static func disc(parent: Node3D, r: float, y: float, sides: int, mat: Material) -> void:
    var shape := CylinderMesh.new()
    shape.top_radius = r * 0.9
    shape.bottom_radius = r
    shape.height = 0.001
    shape.radial_segments = sides
    part(parent, shape, mat, y)

static func crown(face: Node3D, index: int, team: Color) -> void:
    var count: int = LOBES[index]
    var accent := metal(Color(PALETTE[index]), 0.52)
    var steel := metal(Color("d5e3f4"))
    var dark := metal(Color(DARK[index]))
    var size := 0.019 if index == 2 else 0.023
    disc(face, size, 0.0004, count * 4, dark)
    # A swept, bevelled ridge made from two adjacent triangular faces.
    for layer in 2:
        var st := SurfaceTool.new()
        st.begin(Mesh.PRIMITIVE_TRIANGLES)
        for i in count:
            var theta := TAU * i / count
            var spread := TAU / count
            var lean: float = TWIST[index]
            var points: Array[Vector3] = []
            for spec in [Vector3(0.31, 0, 1), Vector3(1, lean, 1),
                    Vector3(0.88, lean + spread * 0.44, 2.3), Vector3(0.40, spread * 0.78, 1)]:
                var a: float = theta + spec.y
                points.append(Vector3(cos(a) * size * spec.x, spec.z * 0.001, sin(a) * size * spec.x))
            for j in ([0, 1, 2] if layer == 0 else [0, 2, 3]):
                st.add_vertex(points[j])
        st.generate_normals()
        var mat := steel if layer == 0 else accent
        mat.cull_mode = BaseMaterial3D.CULL_DISABLED
        part(face, st.commit(), mat, 0)
    disc(face, 0.009, 0.0016, 12, steel)
    disc(face, 0.0078, 0.0025, 12, metal(team, 0.55))
    disc(face, 0.005, 0.0033, count, accent)
    disc(face, 0.0026, 0.004, count, dark)
    disc(face, 0.00155, 0.0046, 6, steel)

var ink := StandardMaterial3D.new()

func _ready() -> void:
    ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    ink.cull_mode = BaseMaterial3D.CULL_DISABLED
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    for i in 3:
        for j in 20:
            var a := TAU * i / 3 + j * 0.072
            var u := Vector3(cos(a), 0, sin(a))
            var v := Vector3(cos(a + 0.072), 0, sin(a + 0.072))
            var inner := 0.026 + j * 0.0001
            for p in [u * inner, u * 0.028, v * 0.028, u * inner, v * 0.028, v * (inner + 0.0001)]:
                st.add_vertex(p)
    part(self, st.commit(), ink, 0.020).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    hide()

func pulse(rpm: float, color: Color) -> void:
    visible = rpm > 400.0
    if visible:
        ink.albedo_color = Color(color, clampf((rpm - 400) / 2200, 0.0, 0.92))
