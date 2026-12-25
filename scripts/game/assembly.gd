extends Node3D

# M7.4: the three parts drawn after the design sheets in docs/art/parts.
# All lengths in metres. Visual meshes only: no collision, and the physics
# never reads them (mass, inertia and contact come from workshop.gd).

const Finish := preload("res://scripts/game/top_finish.gd")

# Caps A01-A08: wing family, main colour, accent stripes, underside.
const CAP_FAMILY := ["hook", "bolt", "block", "knob", "swirl", "crescent", "diamond", "hook"]
const CAP_MAIN := ["e8642c", "d6a63c", "5fc2a2", "2e98bb", "c9cfd8", "a58fd0", "c9a248", "c63462"]
const CAP_ACCENT := ["a9232c", "f2d27a", "c3cad1", "cfd5db", "9cc8e6", "d9dbe4", "4d2b8f", "bfc3cb"]
# Share of each wing's period that the wing covers, as on the sheets.
const CAP_FILL := {"hook": 0.86, "bolt": 0.92, "block": 0.62, "knob": 0.52, "swirl": 0.8, "crescent": 0.72, "diamond": 0.34}
const CAP_UNDER := ["8a1f22", "8e6b1f", "3e8c76", "2b3d8f", "8fb6d6", "6b4fa0", "3a1f70", "8a1838"]
const EMBLEM := "res://art/emblems/A%02d.png"
# Locks B01-B06: hooked ramps or square blocks round the ring.
const LOCK_HOOK := [true, true, false, false, true, false]
const STEEL := "c3cbd4"
const GUNMETAL := "7f8892"
const CAP_Y := 0.018          # cap above the body, as before M7.4
const TIP_Y := 0.005          # the tip's lowest point ends 5 mm below this

static var _meshes := {}
static var _materials := {}

var pieces: Array[Node3D] = []
var motion: Tween
# M8.0 spin view: the cap's wing nodes, the blur disc and its material.
var spinning: Array[Node3D] = []
var blur: MeshInstance3D
var blur_ink: StandardMaterial3D
var wing_count := 3
var view_turn := 0.0
const BLUR_RPM := Vector2(450.0, 1100.0)   # blur fades in over this range
const BLUR_ALPHA := 1.0
const STROBE_LIMIT := 0.3                  # most of a wing gap shown per frame


# ---------- materials and meshes, shared by every assembly ----------

static func _material(hex: String, metal := 0.6, grain := 0.3, glow := 0.1) -> StandardMaterial3D:
    var key := "%s/%s/%s/%s" % [hex, metal, grain, glow]
    if not _materials.has(key):
        var mat := StandardMaterial3D.new()
        mat.albedo_color = Color(hex)
        Finish.polish(mat, metal, grain)
        mat.emission_enabled = glow > 0
        mat.emission = Color(hex) * glow
        _materials[key] = mat
    return _materials[key]


static func _emblem_material(cap: int) -> StandardMaterial3D:
    var key := "emblem%d" % cap
    if not _materials.has(key):
        var mat := StandardMaterial3D.new()
        mat.albedo_texture = load(EMBLEM % (cap + 1))
        mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
        mat.alpha_scissor_threshold = 0.5
        mat.roughness = 0.75
        mat.metallic_specular = 0.15
        mat.emission_enabled = true
        mat.emission_texture = mat.albedo_texture
        mat.emission_energy_multiplier = 0.08
        _materials[key] = mat
    return _materials[key]


# Godot treats clockwise faces as front faces: emit each triangle so that
# its front faces 'want', with a flat normal.
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, want: Vector3) -> void:
    var front := -(b - a).cross(c - a)
    if front.length_squared() < 1e-20:
        return
    if front.dot(want) < 0:
        var t := b
        b = c
        c = t
        front = -front
    st.set_normal(front.normalized())
    for v in [a, b, c]:
        st.add_vertex(v)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, want: Vector3) -> void:
    _tri(st, a, b, c, want)
    _tri(st, a, c, d, want)


static func _area(outline: PackedVector2Array) -> float:
    var s := 0.0
    for i in outline.size():
        var p := outline[i]
        var q := outline[(i + 1) % outline.size()]
        s += p.x * q.y - q.x * p.y
    return s * 0.5


# A flat-shaded prism: the outline (x outward, y sideways) between y0 and y1.
static func _prism(key: String, outline: PackedVector2Array, y0: float, y1: float) -> ArrayMesh:
    if _meshes.has(key):
        return _meshes[key]
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var tris := Geometry2D.triangulate_polygon(outline)
    for k in range(0, tris.size(), 3):
        var p := [outline[tris[k]], outline[tris[k + 1]], outline[tris[k + 2]]]
        _tri(st, Vector3(p[0].x, y1, p[0].y), Vector3(p[1].x, y1, p[1].y), Vector3(p[2].x, y1, p[2].y), Vector3.UP)
        _tri(st, Vector3(p[0].x, y0, p[0].y), Vector3(p[1].x, y0, p[1].y), Vector3(p[2].x, y0, p[2].y), Vector3.DOWN)
    var ccw := _area(outline) > 0
    for i in outline.size():
        var p := outline[i]
        var q := outline[(i + 1) % outline.size()]
        var e := q - p
        var out := Vector2(e.y, -e.x) if ccw else Vector2(-e.y, e.x)
        _quad(st, Vector3(p.x, y0, p.y), Vector3(q.x, y0, q.y), Vector3(q.x, y1, q.y), Vector3(p.x, y1, p.y),
            Vector3(out.x, 0, out.y))
    _meshes[key] = st.commit()
    return _meshes[key]


# A ring from r_in out to a lugged rim: 'lugs' bumps of 'extra' metres over
# 'base', each 'frac' of its period wide; hooked lugs ramp up then drop.
static func _ring(key: String, r_in: float, base: float, lugs: int, extra: float, frac: float,
        hook: bool, y0: float, y1: float) -> ArrayMesh:
    if _meshes.has(key):
        return _meshes[key]
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var n := maxi(48, lugs * 24)
    var rim := PackedVector2Array()
    for i in n:
        var t := TAU * i / n
        var r := base
        if lugs > 0:
            var phase := fposmod(t * lugs / TAU, 1.0)
            if phase < frac:
                var u := phase / frac
                r += extra * (u if hook else smoothstep(0.0, 0.15, u) * smoothstep(1.0, 0.85, u))
        rim.append(Vector2(cos(t), sin(t)) * r)
    for i in n:
        var t0 := TAU * i / n
        var t1 := TAU * (i + 1) / n
        var a := rim[i]
        var b := rim[(i + 1) % n]
        var c := Vector2(cos(t1), sin(t1)) * r_in
        var d := Vector2(cos(t0), sin(t0)) * r_in
        for y in [y0, y1]:
            _quad(st, Vector3(d.x, y, d.y), Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), Vector3(c.x, y, c.y),
                Vector3.UP if y == y1 else Vector3.DOWN)
        var e := b - a
        _quad(st, Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y),
            Vector3(e.y, 0, -e.x))
        var mid := (c + d) * 0.5
        _quad(st, Vector3(d.x, y0, d.y), Vector3(c.x, y0, c.y), Vector3(c.x, y1, c.y), Vector3(d.x, y1, d.y),
            Vector3(-mid.x, 0, -mid.y))
    _meshes[key] = st.commit()
    return _meshes[key]


static func _cylinder(top: float, bottom: float, h: float, sides := 32) -> CylinderMesh:
    var key := "cyl/%s/%s/%s/%d" % [top, bottom, h, sides]
    if not _meshes.has(key):
        var shape := CylinderMesh.new()
        shape.top_radius = top
        shape.bottom_radius = bottom
        shape.height = h
        shape.radial_segments = sides
        shape.rings = 1
        _meshes[key] = shape
    return _meshes[key]


# A curved blade along an arc, from r0 to r1 while turning 'sweep' radians,
# 'w0' wide at the root and 'w1' at the tip.
static func _blade(r0: float, r1: float, sweep: float, w0: float, w1: float) -> PackedVector2Array:
    var left := PackedVector2Array()
    var right := PackedVector2Array()
    for i in 9:
        var s := i / 8.0
        var r := lerpf(r0, r1, s)
        var a := sweep * s * s
        var centre := Vector2(cos(a), sin(a)) * r
        var across := Vector2(-sin(a), cos(a)) * lerpf(w0, w1, s) * 0.5
        left.append(centre + across)
        right.append(centre - across)
    right.reverse()
    return left + right


static func wing_outline(family: String) -> PackedVector2Array:
    match family:
        "hook":
            return PackedVector2Array([Vector2(0.0125, -0.0030), Vector2(0.0205, -0.0044), Vector2(0.0243, -0.0006),
                Vector2(0.0214, 0.0004), Vector2(0.0230, 0.0030), Vector2(0.0174, 0.0022), Vector2(0.0130, 0.0040)])
        "bolt":
            return PackedVector2Array([Vector2(0.0120, -0.0060), Vector2(0.0195, -0.0085), Vector2(0.0245, -0.0020),
                Vector2(0.0205, -0.0008), Vector2(0.0238, 0.0062), Vector2(0.0168, 0.0030), Vector2(0.0125, 0.0068)])
        "block":
            return PackedVector2Array([Vector2(0.0155, -0.0042), Vector2(0.0233, -0.0050), Vector2(0.0245, -0.0018),
                Vector2(0.0245, 0.0018), Vector2(0.0233, 0.0050), Vector2(0.0155, 0.0042)])
        "knob":
            return PackedVector2Array([Vector2(0.0165, -0.0036), Vector2(0.0214, -0.0037), Vector2(0.0245, -0.0015),
                Vector2(0.0245, 0.0015), Vector2(0.0214, 0.0037), Vector2(0.0165, 0.0036)])
        "swirl":
            return _blade(0.0125, 0.0242, 0.62, 0.0050, 0.0016)
        "crescent":
            return _blade(0.0140, 0.0244, 0.48, 0.0034, 0.0008)
        "diamond":
            return PackedVector2Array([Vector2(0.0100, 0.0), Vector2(0.0172, -0.0036), Vector2(0.0248, 0.0), Vector2(0.0172, 0.0036)])
    return PackedVector2Array()


# Spread an outline round the axis so it covers 'fill' of its 2*PI/count
# period, bending it along the circle (edges are split first to stay smooth).
static func widen(outline: PackedVector2Array, count: int, fill: float) -> PackedVector2Array:
    return bend(outline, spread(outline, count, fill))


static func spread(outline: PackedVector2Array, count: int, fill: float) -> float:
    var low := INF
    var high := -INF
    for p in _dense(outline):
        low = minf(low, p.angle())
        high = maxf(high, p.angle())
    return clampf(fill * TAU / count / maxf(high - low, 0.01), 0.5, 4.0)


static func bend(outline: PackedVector2Array, k: float) -> PackedVector2Array:
    var out := PackedVector2Array()
    for p in _dense(outline):
        out.append(Vector2.from_angle(p.angle() * k) * p.length())
    return out


static func _dense(outline: PackedVector2Array) -> PackedVector2Array:
    var dense := PackedVector2Array()
    for i in outline.size():
        var p := outline[i]
        var q := outline[(i + 1) % outline.size()]
        var steps := maxi(1, ceili(p.distance_to(q) / 0.0015))
        for s in steps:
            dense.append(p.lerp(q, float(s) / steps))
    return dense



static func _shrink(outline: PackedVector2Array, k: float) -> PackedVector2Array:
    var centre := Vector2.ZERO
    for p in outline:
        centre += p
    centre /= outline.size()
    var out := PackedVector2Array()
    for p in outline:
        out.append(centre + (p - centre) * k)
    return out


# ---------- building ----------

func _put(parent: Node3D, shape: Mesh, mat: Material, y := 0.0, turn := 0.0, at := Vector3.ZERO) -> MeshInstance3D:
    var node := MeshInstance3D.new()
    node.mesh = shape
    node.material_override = mat
    node.rotation.y = turn
    node.position = at.rotated(Vector3.UP, turn) + Vector3(0, y, 0)
    parent.add_child(node)
    return node


# 'enamel' is kept for callers; the cap's own colours come from CAP_MAIN.
func build(parts: Vector3i, height: float, spokes: int, blades: int,
        enamel: Color, team: Color) -> void:
    if motion != null:
        motion.kill()
    for child in pieces:
        child.free()
    pieces.clear()
    spinning.clear()
    view_turn = 0.0
    rotation.y = 0.0
    wing_count = maxi(spokes, 1)
    # The cap always sits on top; a high lock is drawn just below it (its
    # mass height is the physics', not the picture's).
    for y in [CAP_Y, minf(height, CAP_Y - 0.0048), TIP_Y]:
        var group := Node3D.new()
        add_child(group)
        group.position.y = y
        pieces.append(group)
    _build_cap(pieces[0], parts.x, spokes, team)
    _build_lock(pieces[1], parts.y, blades, pieces[1].position.y)
    _build_tip(pieces[2], parts.z)
    visible = true


func _build_cap(cap: Node3D, i: int, spokes: int, team: Color) -> void:
    var main := _material(CAP_MAIN[i], 0.55, 0.26, 0.12)
    var accent := _material(CAP_ACCENT[i], 0.7, 0.24, 0.1)
    var under := _material(CAP_UNDER[i], 0.5, 0.34, 0.08)
    var band := _material(team.to_html(false), 0.3, 0.3, 0.55)
    _put(cap, _cylinder(0.0190, 0.0185, 0.0030), under, -0.0025)
    _put(cap, _ring("teamband", 0.0168, 0.0192, 0, 0, 0, false, -0.0036, -0.0020), band)
    _put(cap, _ring("caprim", 0.0122, 0.0166, 0, 0, 0, false, -0.0005, 0.0028), main)
    _put(cap, _cylinder(0.0108, 0.0110, 0.0030), _material(CAP_UNDER[i], 0.5, 0.3, 0.05), 0.0015)
    var family: String = CAP_FAMILY[i]
    var shape := wing_outline(family)
    var arc := spread(shape, spokes, CAP_FILL[family])
    var outline := bend(shape, arc)
    var tag := "%s/%d" % [family, spokes]
    var wing := _prism("wing/" + tag, outline, -0.0006, 0.0030)
    var stripe := _prism("stripe/" + tag, bend(_shrink(shape, 0.62), arc), 0.0030, 0.0040)
    if family == "diamond":   # A07: purple hooks under the gold diamonds
        var hook := _prism("under/%d" % spokes, widen(wing_outline("hook"), spokes, 0.6), -0.0010, 0.0022)
        for k in spokes:
            spinning.append(_put(cap, hook, accent, 0, TAU * (k + 0.5) / spokes))
    for k in spokes:
        var turn := TAU * k / spokes
        spinning.append(_put(cap, wing, main, 0, turn))
        spinning.append(_put(cap, stripe, accent, 0, turn))
    _add_blur(cap, i, family, spokes, outline)
    # Three clamps round the emblem, one at the front as on every sheet.
    var clamp := _prism("clamp", PackedVector2Array([Vector2(0.0084, -0.0021), Vector2(0.0132, -0.0026),
        Vector2(0.0140, 0.0), Vector2(0.0132, 0.0026), Vector2(0.0084, 0.0021)]), 0.0028, 0.0054)
    var light := _material(Color(CAP_MAIN[i]).lightened(0.18).to_html(false), 0.55, 0.24, 0.12)
    for k in 3:
        _put(cap, clamp, light, 0, PI * 0.5 + TAU * k / 3)
    _put(cap, _ring("emblemrim", 0.0080, 0.0098, 0, 0, 0, false, 0.0030, 0.0046), band)
    var face := PlaneMesh.new()
    face.size = Vector2(0.0164, 0.0164)
    _put(cap, face, _emblem_material(i), 0.0047)


# The wings seen at speed: at each radius, the share of the turn the wings
# cover, as a translucent disc in the cap's colours (a long-exposure look).
func _add_blur(cap: Node3D, i: int, family: String, spokes: int, outline: PackedVector2Array) -> void:
    var key := "blur/%d/%d" % [i, spokes]
    if not _materials.has(key):
        var extra := PackedVector2Array()
        if family == "diamond":
            extra = widen(wing_outline("hook"), spokes, 0.6)
        var size := 96
        var picture := Image.create(size, size, false, Image.FORMAT_RGBA8)
        var cover := coverage(outline, extra, spokes, 48)
        var main := Color(CAP_MAIN[i])
        var accent := Color(CAP_ACCENT[i])
        for y in size:
            for x in size:
                var r := Vector2(x + 0.5 - size * 0.5, y + 0.5 - size * 0.5).length() / (size * 0.5) * 0.025
                var c := _sample(cover, r)
                var tint := main.lerp(accent, 0.25 + 0.2 * sin(r * 900.0)).darkened(0.08)
                tint.a = pow(clampf(c * 1.3, 0.0, 1.0), 0.8)
                picture.set_pixel(x, y, tint)
        _materials[key] = ImageTexture.create_from_image(picture)
    blur_ink = StandardMaterial3D.new()
    blur_ink.albedo_texture = _materials[key]
    blur_ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    blur_ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    blur_ink.cull_mode = BaseMaterial3D.CULL_DISABLED
    blur_ink.albedo_color = Color(1, 1, 1, 0)
    var disc := PlaneMesh.new()
    disc.size = Vector2(0.05, 0.05)
    blur = _put(cap, disc, blur_ink, 0.0031)
    blur.name = "SpinBlur"
    blur.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    blur.visible = false


# Share of the circle at each of 'bins' radii (0..25 mm) inside the wings.
static func coverage(outline: PackedVector2Array, extra: PackedVector2Array, count: int, bins: int) -> PackedFloat32Array:
    var out := PackedFloat32Array()
    var samples := 240
    for b in bins:
        var r := (b + 0.5) / bins * 0.025
        var inside := 0
        for s in samples:
            var p := Vector2.from_angle(TAU * s / samples) * r
            if Geometry2D.is_point_in_polygon(p, outline) or (not extra.is_empty()
                    and Geometry2D.is_point_in_polygon(p.rotated(-PI / count), extra)):
                inside += 1
        out.append(minf(1.0, float(inside) * count / samples))
    return out


static func _sample(cover: PackedFloat32Array, r: float) -> float:
    var f := r / 0.025 * cover.size() - 0.5
    if f < 0 or f > cover.size() - 1:
        return 0.0
    var k := int(f)
    return lerpf(cover[k], cover[mini(k + 1, cover.size() - 1)], f - k)


# Show one frame of spin. 'body_turn' is how far the top turned about its
# axis since the last frame and 'rpm' its spin. Wings shown never move more
# than STROBE_LIMIT of a wing gap per frame, in the true direction, so they
# do not seem to stand still or run backwards; above BLUR_RPM they fade into
# the blur disc. Only this visual turns: the body and its physics do not.
func spin_view(body_turn: float, rpm: float) -> void:
    var limit := STROBE_LIMIT * TAU / wing_count
    var shown := clampf(body_turn, -limit, limit)
    view_turn = wrapf(view_turn + shown - body_turn, -PI, PI)
    rotation.y = view_turn
    var amount := smoothstep(BLUR_RPM.x, BLUR_RPM.y, absf(rpm))
    if blur:
        blur.visible = amount > 0.01
        blur_ink.albedo_color.a = amount * BLUR_ALPHA
    for node in spinning:
        node.visible = amount < 0.97


func rest() -> void:
    spin_view(0.0, 0.0)
    view_turn = 0.0
    rotation.y = 0.0


func _build_lock(lock: Node3D, i: int, blades: int, height: float) -> void:
    var steel := _material(STEEL, 0.85, 0.22, 0.06)
    var dark := _material(GUNMETAL, 0.8, 0.3, 0.04)
    var hook: bool = LOCK_HOOK[i]
    _put(lock, _ring("lock/%d/%d" % [blades, int(hook)], 0.0075, 0.0158, blades, 0.0042,
        0.55 if hook else 0.30, hook, -0.0016, 0.0016), steel)
    _put(lock, _ring("lockcollar", 0.0074, 0.0097, 0, 0, 0, false, 0.0016, 0.0030), dark)
    var post := BoxMesh.new()
    post.size = Vector3(0.0016, 0.0022, 0.0034)
    for k in 4:
        _put(lock, post, steel, 0.0038, TAU * k / 4, Vector3(0.0086, 0, 0))
    # A high lock stands on a core down to the tip's collar.
    var drop := height - (TIP_Y + 0.0045)
    if drop > 0.002:
        _put(lock, _cylinder(0.0066, 0.0066, drop, 24), dark, -0.0016 - drop * 0.5)


func _build_tip(tip: Node3D, i: int) -> void:
    var steel := _material(STEEL, 0.85, 0.22, 0.06)
    var dark := _material(GUNMETAL, 0.8, 0.3, 0.04)
    _put(tip, _ring("tipcollar", 0.0052, 0.0088, 0, 0, 0, false, 0.0025, 0.0040), steel)
    _put(tip, _cylinder(0.0068, 0.0046, 0.0040), dark, 0.0005)
    var rib := BoxMesh.new()
    rib.size = Vector3(0.0012, 0.0036, 0.0014)
    for k in 10:
        _put(tip, rib, steel, 0.0006, TAU * k / 10, Vector3(0.0058, 0, 0))
    if i != 4:   # every tip but the cone narrows to a neck
        _put(tip, _cylinder(0.0028, 0.0026, 0.0020), steel, -0.0025)
    match i:
        0:   # flat
            _put(tip, _cylinder(0.0032, 0.0032, 0.0012), steel, -0.0044)
        1:   # gear flat
            _put(tip, _cylinder(0.0034, 0.0034, 0.0012), steel, -0.0044)
            var tooth := BoxMesh.new()
            tooth.size = Vector3(0.0010, 0.0012, 0.0008)
            for k in 16:
                _put(tip, tooth, dark, -0.0044, TAU * k / 16, Vector3(0.0036, 0, 0))
        2:   # wide flat
            _put(tip, _cylinder(0.0046, 0.0046, 0.0012), steel, -0.0044)
        3:   # jumping spikes
            _put(tip, _cylinder(0.0030, 0.0030, 0.0008), steel, -0.0036)
            var spike := _cylinder(0.0006, 0.0, 0.0012, 8)
            _put(tip, spike, steel, -0.0044)
            for k in 8:
                _put(tip, spike, steel, -0.0044, TAU * k / 8, Vector3(0.0021, 0, 0))
        4:   # cone
            _put(tip, _cylinder(0.0040, 0.0001, 0.0045), steel, -0.00275)
        5:   # ball
            var ball := SphereMesh.new()
            ball.radius = 0.0026
            ball.height = 0.0052
            _put(tip, ball, steel, -0.0024)
        6:   # thin wide disc with a small flat centre
            _put(tip, _cylinder(0.0070, 0.0068, 0.0006, 48), steel, -0.0033)
            _put(tip, _cylinder(0.0016, 0.0016, 0.0014), dark, -0.0043)
        7:   # fine spike
            _put(tip, _cylinder(0.0024, 0.0010, 0.0010), steel, -0.0040)
            _put(tip, _cylinder(0.0008, 0.0, 0.0006, 12), steel, -0.0047)


func assemble() -> void:
    if motion != null:
        motion.kill()
    motion = create_tween().set_parallel()
    for i in 3:
        var part := pieces[i]
        var target := part.position.y
        var offset: float = [0.014, 0.006 if target > 0.018 else -0.005, -0.012][i]
        part.position.y += offset
        part.rotation.y = -0.8
        var delay := (2 - i) * 0.085
        motion.tween_property(part, "position:y", target, 0.36).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
        motion.tween_property(part, "rotation:y", 0.0, 0.36).set_delay(delay).set_trans(Tween.TRANS_SINE)


# Post-decision animation, independent of the physics tick rate.
func scatter(direction: float) -> void:
    var origins: Array[Transform3D] = []
    for part in pieces:
        origins.append(part.transform)
    motion = create_tween()
    motion.tween_method(_flight.bind(origins, direction), 0.0, 0.65, 0.65)


func _flight(t: float, origins: Array[Transform3D], direction: float) -> void:
    for i in 3:
        var part := pieces[i]
        var angle := direction + TAU * i / 3
        var travel := Vector3(cos(angle), 0, sin(angle)) * (0.045 + 0.008 * i)
        var u := minf(1.0, t / (0.4 + 0.09 * i))
        var floor_y: float = [0.004, 0.002, 0.005][i]
        var destination := origins[i].origin + travel
        var centre := Vector2(global_position.x, global_position.z)
        var landing := (centre + Vector2(destination.x, destination.z)).limit_length(0.115) - centre
        destination.x = landing.x
        destination.z = landing.y
        destination.y = floor_y
        part.position = origins[i].origin.lerp(destination, u)
        part.position.y += (0.14 + 0.02 * i) * u * (1.0 - u)
        var base := origins[i].basis.orthonormalized().slerp(Basis(Vector3.UP, direction), u)
        part.basis = base * Basis(Vector3.UP, TAU * (2 * u - u * u)) * Basis(Vector3.RIGHT, TAU * u)
