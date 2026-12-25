extends SceneTree

# Same synthetic input for interleaved before/after runs. Measures the CPU-side
# FX update (including mesh submission), not a rendered GPU frame.
const FX := preload("res://scripts/game/battle_fx.gd")
const STEP := 1.0 / 120.0

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var fx := FX.new()
    root.add_child(fx)
    var samples := PackedInt64Array()
    var counts := Vector3i.ZERO
    for i in 2640:
        var t := i * STEP
        var pose := Transform3D(Basis.from_euler(Vector3(0.2, t, -0.1)), Vector3(t * 0.001, 0.01, 0.02))
        fx.trace(0, pose, t)
        fx.trace(1, pose.translated(Vector3(0.03, 0.0, -0.01)), t)
        if i % 5 == 0:
            fx.impact(pose.origin, 0.7 + 0.45 * (i % 4), t)
        fx.speed = 0.45 if i % 144 < 48 else 1.0
        var start := Time.get_ticks_usec()
        fx.advance(STEP)
        var elapsed := Time.get_ticks_usec() - start
        if i >= 240:
            samples.append(elapsed)
            counts += Vector3i(fx.echoes.size(), fx.waves.size(), fx.sparks.size())
    var surface_count := fx.surface.get_surface_count()
    samples.sort()
    print("FXBENCH n=%d p50_us=%d p95_us=%d echo=%d wave=%d spark=%d surfaces=%d"
        % [samples.size(), samples[1199], samples[2279], counts.x, counts.y, counts.z, surface_count])
    quit(int(surface_count != 1 or counts.x <= 0 or counts.y <= 0 or counts.z <= 0))
