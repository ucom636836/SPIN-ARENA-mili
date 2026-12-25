extends SceneTree

# M3: call-by-call comparison of the native contact code (SpinNative) with
# the GDScript reference. Same random inputs to both; every output must be
# bit for bit the same.
#
#   godot --headless --path m03b --script res://scripts/tests/native_compare.gd [-- n=20000 seed=1]
#
# Exit code 0 when every result matches, 1 otherwise.

const PARTS: Array = [
    # [name, radius, half height, sphere]
    ["tip", DiagnosticTop.TIP_RADIUS, 0.0, true],
    ["body", DiagnosticTop.RADIUS, DiagnosticTop.HEIGHT * 0.5, false],
    ["weight", DiagnosticTop.WEIGHT_RADIUS, DiagnosticTop.WEIGHT_HEIGHT * 0.5, false],
]
const ARENAS: Array = [
    # [radius, fillet, dish radius], as in the test cases
    [0.15, 0.03, 0.0],
    [0.15, 0.03, 0.4],
]

var rng := RandomNumberGenerator.new()
var checked: int = 0
var failed: int = 0
var shown: int = 0


func _init() -> void:
    var n: int = 20000
    var seed_value: int = 1
    for a in OS.get_cmdline_user_args():
        if a.begins_with("n="):
            n = int(a.substr(2))
        elif a.begins_with("seed="):
            seed_value = int(a.substr(5))
    if not ClassDB.class_exists("SpinNative"):
        print("NATIVE missing: SpinNative is not loaded")
        quit(1)
        return
    rng.seed = seed_value
    var native: Object = ClassDB.instantiate("SpinNative")
    var top := DiagnosticTop.new()
    print("NATIVE %s on %s, n=%d seed=%d" % [native.call("version"),
        Engine.get_version_info().string, n, seed_value])

    for cfg in ARENAS:
        var arena := ArenaProfile.new(cfg[0], cfg[1], cfg[2])
        native.call("set_arena", cfg[0], cfg[1], cfg[2])
        top.arena = arena
        var tag: String = "dish %.2f" % cfg[2]
        _compare_surface(native, arena, n, tag)
        _compare_gap(native, arena, n, tag)
        _compare_deepest(native, top, n, tag, true)

    top.arena = null
    top.edge_x = 0.06
    top.edge_r = 0.03
    native.call("set_edge", top.edge_x, top.edge_r)
    _compare_deepest(native, top, n, "edge", false)
    top.free()

    print("NATIVE result: %d checked, %d differ" % [checked, failed])
    quit(0 if failed == 0 else 1)


func _compare_surface(native: Object, arena: ArenaProfile, n: int, tag: String) -> void:
    var t_ref: int = 0
    var t_nat: int = 0
    for i in n:
        var p: Vector3 = _arena_point(arena)
        var t0: int = Time.get_ticks_usec()
        var want: Dictionary = arena.surface(p)
        var t1: int = Time.get_ticks_usec()
        var got: Dictionary = native.call("arena_surface", p)
        var t2: int = Time.get_ticks_usec()
        t_ref += t1 - t0
        t_nat += t2 - t1
        _check("surface %s" % tag, [p], want, got)
    _report("surface " + tag, n, t_ref, t_nat)


func _compare_gap(native: Object, arena: ArenaProfile, n: int, tag: String) -> void:
    var t_ref: int = 0
    var t_nat: int = 0
    for i in n:
        var c: Vector3 = _arena_point(arena)
        var a: Vector3 = _axis()
        var p: Array = PARTS[1 + rng.randi_range(0, 1)]
        var t0: int = Time.get_ticks_usec()
        var want: float = arena.cylinder_gap_bound(c, a, p[1], p[2])
        var t1: int = Time.get_ticks_usec()
        var got: float = native.call("arena_gap_bound", c, a, p[1], p[2])
        var t2: int = Time.get_ticks_usec()
        t_ref += t1 - t0
        t_nat += t2 - t1
        _check("gap %s %s" % [tag, p[0]], [c, a], {"gap": want}, {"gap": got})
    _report("gap_bound " + tag, n, t_ref, t_nat)


func _compare_deepest(native: Object, top: DiagnosticTop, n: int, tag: String,
        on_arena: bool) -> void:
    var t_ref: int = 0
    var t_nat: int = 0
    var method: String = "arena_deepest" if on_arena else "edge_deepest"
    for i in n:
        var center: Vector3 = _arena_point(top.arena) if on_arena else _edge_point()
        var axis: Vector3 = _axis()
        var p: Array = PARTS[i % PARTS.size()]
        var part: Array = [p[0], center, p[1], p[2], p[3], 0.0]
        var t0: int = Time.get_ticks_usec()
        var want: Dictionary = top._part_deepest(center, axis, part)
        var t1: int = Time.get_ticks_usec()
        var got: Dictionary = native.call(method, center, axis, p[1], p[2], p[3])
        var t2: int = Time.get_ticks_usec()
        t_ref += t1 - t0
        t_nat += t2 - t1
        _check("deepest %s %s" % [tag, p[0]], [center, axis], want, got)
    _report("deepest " + tag, n, t_ref, t_nat)


# A point around the arena's surface: inside, on and just behind the
# floor, fillet and wall, all round the centre.
func _arena_point(arena: ArenaProfile) -> Vector3:
    var rho: float = rng.randf_range(0.0, arena.radius + 0.02)
    var phi: float = rng.randf_range(-PI, PI)
    var y: float = arena.floor_height(minf(rho, arena._cx)) + rng.randf_range(-0.01, 0.06)
    return Vector3(rho * cos(phi), y, rho * sin(phi))


func _edge_point() -> Vector3:
    return Vector3(rng.randf_range(0.0, 0.12), rng.randf_range(-0.005, 0.06),
        rng.randf_range(-0.05, 0.05))


# A unit axis tilted up to 100 deg from vertical, any azimuth; one in ten
# exactly vertical.
func _axis() -> Vector3:
    if rng.randi_range(0, 9) == 0:
        return Vector3.UP
    var tilt: float = deg_to_rad(rng.randf_range(0.0, 100.0))
    var az: float = rng.randf_range(-PI, PI)
    return Vector3(sin(tilt) * cos(az), cos(tilt), sin(tilt) * sin(az)).normalized()


func _check(what: String, inputs: Array, want: Dictionary, got: Dictionary) -> void:
    checked += 1
    var same: bool = want.size() == got.size()
    if same:
        for k in want:
            if not got.has(k) or typeof(got[k]) != typeof(want[k]) or got[k] != want[k]:
                same = false
                break
    if same:
        return
    failed += 1
    if shown < 10:
        shown += 1
        print("DIFF %s inputs=%s" % [what, var_to_str(inputs).replace("\n", " ")])
        print("  gdscript=%s" % var_to_str(want).replace("\n", " "))
        print("  native  =%s" % var_to_str(got).replace("\n", " "))


func _report(what: String, n: int, t_ref: int, t_nat: int) -> void:
    print("NATIVE %-18s n=%d  gdscript %.2f us/call  native %.2f us/call (incl. call)" % [
        what, n, float(t_ref) / n, float(t_nat) / n])
