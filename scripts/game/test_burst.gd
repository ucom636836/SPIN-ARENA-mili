extends SceneTree


func _initialize() -> void:
    call_deferred("run")


func run() -> void:
    var meter := preload("res://scripts/game/burst.gd").new()
    meter.reset(false, 3, 3)
    assert(meter.sample(true, 4) == 0)
    meter.reset(true, 3, 9)
    assert(meter.sample(true, 0.6) == 0 and meter.damage == Vector2.ZERO)
    assert(meter.sample(true, 1.4) == 0)
    var damage := meter.damage
    assert(meter.sample(true, 1.3) == 0 and meter.damage == damage)
    assert(meter.sample(true, 1.4) == 0 and meter.damage == damage)
    meter.sample(false, 0)
    assert(meter.sample(true, 1.4) == 1)
    meter.reset(true, 9, 3)
    assert(meter.sample(true, 1.9) == 2)
    meter.reset(true, 3, 3)
    assert(meter.sample(true, 1.9) == 3)
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    game._open_studio(game.player)
    var editor = game.studio.editor
    game.studio._refresh(Vector3i(0, 0, 1))
    var model = editor.preview
    assert(model.pieces.size() == 3 and model.pieces[0].position.y > 0.0181)
    await create_timer(0.7).timeout
    assert(is_equal_approx(model.pieces[0].position.y, 0.018))
    assert(is_equal_approx(model.pieces[1].position.y, 0.008))
    game.studio._finish(true)
    for same in [false, true]:
        game._assemble(game.cpu, Vector3i(0, 0, 1) if same else Vector3i(7, 5, 7))
        game.charge = 1.0
        game.cpu_speed = 2
        game.cpu_aim_deg = 0
        game.spin_rpm = 600
        game.cpu_rpm = 600
        game._launch()
        while game.phase != game.Phase.RESULT:
            await process_frame
        assert(game.judge.reason == ("both_burst" if same else "burst"))
        assert(game.judge.winner == (0 if same else 2))
        assert(game.debris.size() == (2 if same else 1))
        assert(not game.player.visible and game.cpu.visible != same)
        await create_timer(0.75).timeout
        if game.fx:
            for group in game.debris:
                assert(group.motion.is_running())
            await create_timer(0.85).timeout
        for group in game.debris:
            assert(group.pieces.size() == 3 and not group.motion.is_running())
            assert(is_equal_approx(group.pieces[0].position.y, 0.004))
        game._new_battle()
        assert(game.debris.is_empty() and game.player.visible and game.cpu.visible)
    game._select_type(game.player, 0)
    # M7.4: a preset is drawn as its parts too, not as the plain body.
    var shop = game.workshops[game.player]
    assert(not shop.active and not shop.body.visible and shop.preview.visible)
    assert(shop.parts == shop.PRESETS[0] and shop.preview.pieces.size() == 3)
    print("BURST PASS")
    quit()
