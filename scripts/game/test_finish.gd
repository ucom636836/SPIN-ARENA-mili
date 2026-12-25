extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    for frame in 4:
        await process_frame
    var top = game.player
    var view = game._gauges[top].view
    for i in 4:
        game._select_type(top, i)
        assert(view.signature == str(i) and view.model.get_child_count() >= 7)
        assert(view.get_global_rect().end.y <= game._gauges[top].panel.global_position.y)
    var inertia = top.inertia
    var light = top.get_node("SpinLight")
    light.pulse(2000, Color.RED)
    assert(light.visible and light.ink.albedo_color.a > 0.5)
    light.pulse(300, Color.RED)
    assert(not light.visible and top.inertia == inertia)
    game._assemble(top, Vector3i(1, 2, 3))
    game._update_gauges()
    assert(view.signature == str(Vector3i(1, 2, 3)))
    assert(view.model.get_child_count() > 10)
    game._launch()
    game._update_gauges()
    assert(not view.visible)
    print("FINISH PASS")
    quit()
