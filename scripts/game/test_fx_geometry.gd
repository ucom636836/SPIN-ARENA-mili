extends SceneTree

class Capture extends "res://scripts/game/battle_fx.gd":
    var points := PackedVector3Array()

    func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
        points.append(a)
        points.append(b)
        points.append(c)
        points.append(d)

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var fx := Capture.new()
    root.add_child(fx)
    var ok := true
    var reference := PackedVector3Array()
    fx.surface.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
    for step in [0.0, 0.13, 0.42, 0.91, 0.995]:
        var center := Vector3(-0.012, 0.021, 0.123)
        var basis := Basis.from_euler(Vector3(0.3, -0.7, 0.2))
        var fade: float = 1.0 - step
        fx._echo({"center": center, "x": basis.x, "z": basis.z, "team": 1,
            "age": step, "life": 1.0})
        var left := basis.x
        var radius := 0.013 + 0.005 * fade
        for i in 20:
            var theta := TAU * (i + 1) / 20
            var right := basis.x * cos(theta) + basis.z * sin(theta)
            reference.append_array(PackedVector3Array([center + left * radius, center + right * radius,
                center + right * (radius - 0.003), center + left * (radius - 0.003)]))
            left = right
        var power := 0.72
        fx._wave({"age": step, "life": 1.0, "origin": center, "power": power})
        radius = 0.008 + (0.025 + 0.042 * power) * (1.0 - fade * fade)
        for i in 36:
            if i % 12 >= 10:
                continue
            var a: float = TAU * i / 36 + step * 0.65
            var b := a + TAU / 36
            left = Vector3(cos(a), 0, sin(a))
            var right := Vector3(cos(b), 0, sin(b))
            var width := 0.004 * fade * (1.0 - (i % 12) * 0.08)
            reference.append_array(PackedVector3Array([center + left * radius, center + right * radius,
                center + right * (radius - width), center + left * (radius - width),
                center + left * (radius - width), center + right * (radius - width),
                center + right * (radius - width * 3), center + left * (radius - width * 3)]))
    fx.surface.surface_add_vertex(Vector3.ZERO)
    fx.surface.surface_add_vertex(Vector3.RIGHT)
    fx.surface.surface_add_vertex(Vector3.FORWARD)
    fx.surface.surface_end()
    ok = fx.points.size() == reference.size()
    var worst := 0.0
    if ok:
        for i in reference.size():
            worst = maxf(worst, fx.points[i].distance_to(reference[i]))
        ok = worst <= 0.0000001
    print("FX GEOMETRY ", "PASS" if ok else "FAIL", " corners=", reference.size(), " max_error_m=", worst)
    quit(int(not ok))
