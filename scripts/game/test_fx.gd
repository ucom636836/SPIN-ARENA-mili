extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    var fx = game.fx
    for i in 100:
        fx.impact(Vector3.ZERO, 2.0, i * 0.05)
        fx.trace(i % 2, Transform3D.IDENTITY, i * 0.05)
    check(fx.sparks.size() == 96 and fx.echoes.size() == 28, "bounded effects")
    fx.advance(0.01)
    check(fx.surface.get_surface_count() == 1, "single surface")
    fx.advance(0.3)
    check(fx.surface.get_surface_count() == 0, "expired geometry")
    fx.reset()
    game.aim_deg = -45
    game.charge = 0.42
    game.spin_rpm = 2000
    game.cpu_aim_deg = 40
    game.cpu_speed = 1.25
    game.cpu_rpm = 2000
    game._launch()
    for frame in 120:
        await process_frame
        if game.phase == game.Phase.RESULT:
            break
    check(game.judge.reason == "dash" and game.circuit.score.x == 3, "dash")
    check(not fx.sparks.is_empty() and not fx.echoes.is_empty(), "real contact and rail")
    check(fx.speed < 1.0 and Engine.time_scale == 1.0, "local slowdown")
    await create_timer(0.55).timeout
    check(game.cpu.visible, "departure in progress")
    await create_timer(0.65).timeout
    check(not game.cpu.visible, "departure finished")
    fx.impact(Vector3.ZERO, 1.0, 2.0)
    fx.advance(0.01)
    game._new_battle()
    check(fx.speed == 1.0 and game.cpu.visible and fx.surface.get_surface_count() == 0, "reset")
    print("FX failures: ", failures)
    quit(int(failures > 0))
