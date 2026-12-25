extends Node3D

# M9.0: what the brawl's skills look like. Reads brawl.gd's zones and bolts;
# nothing here touches the simulation.

const COLORS := [Color("ffd779"), Color("44efbd"), Color("ff6546"), Color("c09aff")]
const PLATE := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color;
uniform float life = 1.0;
uniform int kind = 0;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
    vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    float r = length(p);
    float a = atan(p.y, p.x);
    float edge = 0.93 + 0.05 * sin(a * 7.0 + TIME * 1.5) * noise(p * 4.0);
    float inside = 1.0 - smoothstep(edge - 0.03, edge, r);
    float rim = smoothstep(edge - 0.12, edge - 0.03, r) * inside;
    float glow = 0.0; vec3 dark = tint.rgb * 0.12;
    if (kind == 2) {
        float n = noise(p * 6.0 + TIME * 0.25) - noise(p * 6.0 - TIME * 0.2 + 7.0);
        glow = 1.0 - smoothstep(0.02, 0.16, abs(n));
    } else if (kind == 3) {
        float n = noise(vec2(a * 4.0, r * 5.0 - TIME * 3.0)) - 0.5;
        glow = (1.0 - smoothstep(0.0, 0.05, abs(n))) * step(0.35, fract(TIME * 5.0 + r));
    } else if (kind == 1) {
        vec2 q = abs(fract(p * 4.0) - 0.5);
        glow = smoothstep(0.42, 0.49, max(q.x, q.y)) * (0.6 + 0.4 * sin(TIME * 4.0 - r * 9.0));
    } else {
        glow = smoothstep(0.86, 1.0, noise(p * 18.0 + TIME * 0.6)) + 0.45 * smoothstep(0.7, 1.0, sin(a * 3.0 + r * 9.0 - TIME * 3.0));
    }
    ALBEDO = mix(dark, tint.rgb * 1.25, clamp(glow + rim, 0.0, 1.0));
    ALPHA = inside * (0.62 + 0.38 * clamp(glow + rim, 0.0, 1.0)) * life * (1.0 - smoothstep(0.121, 0.125, length(world.xz)));
}"""
const WAVE := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_add, shadows_disabled;
uniform vec4 tint : source_color;
uniform float u = 0.0;
uniform bool inward = false;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
    vec2 p = UV * 2.0 - 1.0;
    float r = length(p);
    float front = inward ? 1.0 - u : 1.0 - pow(1.0 - u, 3.0);
    float ring = smoothstep(front - 0.30, front, r) * (1.0 - smoothstep(front, front + 0.03, r));
    float rays = 0.6 + 0.4 * sin(atan(p.y, p.x) * 18.0 + (inward ? 14.0 : 5.0) * u + r * 8.0);
    float core = (1.0 - smoothstep(0.0, 0.55, r)) * (1.0 - smoothstep(0.0, 0.45, u));
    ALBEDO = mix(tint.rgb, vec3(1.0), 0.45 * core + 0.35 * ring);
    ALPHA = clamp(ring * rays + core * 0.8, 0.0, 1.0) * (1.0 - u) * step(r, 1.0) * (1.0 - smoothstep(0.136, 0.142, length(world.xz)));
}"""
const BUBBLE := """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color;
uniform float life = 1.0;
void fragment() {
    float f = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.2);
    float bands = 0.75 + 0.25 * sin(UV.y * 60.0 - TIME * 6.0);
    ALBEDO = tint.rgb;
    ALPHA = clamp(f * bands + 0.05, 0.0, 1.0) * life;
}"""

var brawl
var zones: Array = []     # [zone, node]
var bolts: Array = []     # [bolt, node, trail]
var flashes: Array = []   # {node, age, life, follow}
var shields: Array[MeshInstance3D] = []
var rings: Array[MeshInstance3D] = []
var sparks: Callable
var _shaders := {}


func setup(state, spark: Callable) -> void:
    brawl = state
    sparks = spark
    for i in 2:
        var ball := SphereMesh.new()
        ball.radius = 0.034
        ball.height = 0.052
        shields.append(_mesh(ball, BUBBLE, COLORS[1]))
        shields[i].hide()
        # A team-coloured ring marks whose top is whose under the skills.
        var ring := TorusMesh.new()
        ring.inner_radius = 0.0285
        ring.outer_radius = 0.0305
        var node := MeshInstance3D.new()
        node.mesh = ring
        var ink := StandardMaterial3D.new()
        ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        ink.albedo_color = Color(["42edff", "ff765a"][i], 0.85)
        node.material_override = ink
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        node.scale.y = 0.35
        add_child(node)
        rings.append(node)
    # Compile the shaders now, not at the first skill.
    for warm in [PLATE, WAVE, BUBBLE]:
        var node := _disc(0.001, warm, COLORS[0])
        node.position.y = -0.05
        flashes.append({"node": node, "age": 0.0, "life": 0.1})


func _mesh(shape: Mesh, code: String, tint: Color) -> MeshInstance3D:
    if not _shaders.has(code):
        var shader := Shader.new()
        shader.code = code
        _shaders[code] = shader
    var mat := ShaderMaterial.new()
    mat.shader = _shaders[code]
    mat.set_shader_parameter("tint", tint)
    var node := MeshInstance3D.new()
    node.mesh = shape
    node.material_override = mat
    node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(node)
    return node


func _disc(radius: float, code: String, tint: Color) -> MeshInstance3D:
    var plane := PlaneMesh.new()
    plane.size = Vector2.ONE * radius * 2.0
    return _mesh(plane, code, tint)


func add_zone(zone: Dictionary, role: int) -> void:
    var node := _disc(brawl.ZONE_R, PLATE, COLORS[role])
    node.position = zone.at + Vector3.UP * (0.0012 + 0.0004 * zones.size())
    node.material_override.set_shader_parameter("kind", role)
    node.material_override.render_priority = -1
    zones.append([zone, node])


func add_bolt(bolt: Dictionary, role: int) -> void:
    var ball := SphereMesh.new()
    ball.radius = 0.0065
    ball.height = 0.013
    var tail := CylinderMesh.new()
    tail.top_radius = 0.0
    tail.bottom_radius = 0.005
    tail.height = 0.05
    var nodes: Array[MeshInstance3D] = []
    for shape in [ball, tail]:
        var node := MeshInstance3D.new()
        node.mesh = shape
        var ink := StandardMaterial3D.new()
        ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        ink.albedo_color = COLORS[role].lightened(0.45) if shape == ball else Color(COLORS[role], 0.65)
        node.material_override = ink
        node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(node)
        nodes.append(node)
    bolts.append([bolt, nodes[0], nodes[1]])


func blast(at: Vector3, radius: float, role: int, inward := false) -> void:
    var node := _disc(radius, WAVE, COLORS[role])
    node.position = Vector3(at.x, 0.024, at.z)
    node.material_override.set_shader_parameter("inward", inward)
    flashes.append({"node": node, "age": 0.0, "life": 0.5})


func pulse(top: Node3D, tint: Color) -> void:
    var node := _disc(0.05, WAVE, tint)
    node.position = top.global_position + Vector3.UP * 0.024
    flashes.append({"node": node, "age": 0.0, "life": 0.6, "follow": top})


func bounce(at: Vector3, speed: float) -> void:
    sparks.call(Vector3(at.x, 0.018, at.z), speed)


func _process(delta: float) -> void:
    for entry in zones.duplicate():
        if entry[0].left <= 0.0:
            entry[1].queue_free()
            zones.erase(entry)
        else:
            var grow := clampf((brawl.ZONE_S - entry[0].left) * 5.0, 0.05, 1.0)
            entry[1].scale = Vector3(grow, 1.0, grow)
            entry[1].material_override.set_shader_parameter("life", minf(1.0, entry[0].left * 2.0))
    for entry in bolts.duplicate():
        if entry[0].left <= 0.0:
            entry[1].queue_free()
            entry[2].queue_free()
            bolts.erase(entry)
            continue
        var at: Vector3 = entry[0].at + Vector3.UP * 0.018
        var dir: Vector3 = entry[0].v.normalized()
        entry[1].position = at
        entry[2].basis = Basis(dir.cross(Vector3.UP), -dir, Vector3.UP)
        entry[2].position = at - dir * 0.025
    for f in flashes.duplicate():
        f.age += delta
        if f.age >= f.life:
            f.node.queue_free()
            flashes.erase(f)
            continue
        f.node.material_override.set_shader_parameter("u", f.age / f.life)
        if f.has("follow"):
            f.node.position = f.follow.global_position + Vector3.UP * 0.024
    for i in 2:
        var side = brawl.sides[i]
        var here: Vector3 = side.top.global_position
        shields[i].visible = side.shield > 0.0 and side.top.visible
        shields[i].position = here + Vector3.UP * 0.016
        shields[i].material_override.set_shader_parameter("life", minf(1.0, side.shield * 3.0))
        rings[i].visible = side.top.visible
        rings[i].position = Vector3(here.x, 0.002, here.z)
