extends SceneTree

# godot --headless --path m03b --script res://scripts/tests/top_compare.gd
# Exercise every ordered part pair, including nearly parallel disc cores.
func _initialize() -> void:
    if not ClassDB.class_exists("SpinNative"):
        push_error("SpinNative is missing")
        quit(1)
        return
    var solver: Object = ClassDB.instantiate("SpinNative")
    if not solver.has_method("closest_pair") or not solver.has_method("solve_pair"):
        push_error("SpinNative 0.4 required")
        quit(1)
        return
    var a := DiagnosticTop.new()
    var b := DiagnosticTop.new()
    a.mass_model = "parts"
    b.mass_model = "parts"
    var ref := TopContact.new(a, b, 0.0, 0.0)
    var rng := RandomNumberGenerator.new()
    rng.seed = 3301
    var checked := 0
    var errors := 0
    for i in 1000:
        var axis := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
        var axis_b := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
        if i % 3 == 0:
            axis_b = (axis + Vector3.RIGHT * 0.00001).normalized()
        var offset := Vector3(rng.randf_range(-0.04, 0.04),
                rng.randf_range(-0.02, 0.02), rng.randf_range(-0.04, 0.04))
        if i == 0:
            axis_b = axis
            offset = Vector3.ZERO
        var parts_b := b.contact_parts(offset, axis_b)
        for pa in a.contact_parts(Vector3.ZERO, axis):
            for pb in parts_b:
                var expected := ref._closest(pa, pb)
                var actual: Dictionary = solver.closest_pair(pa, pb)
                checked += 1
                if actual != expected:
                    errors += 1
                    if errors <= 3:
                        print(i, " ", pa.part, "/", pb.part, " ", actual, " vs ", expected)
    a.free()
    b.free()
    print("TopContact closest: ", checked, " checked, ", errors, " differ")
    quit(0 if errors == 0 and checked == 16000 else 1)
