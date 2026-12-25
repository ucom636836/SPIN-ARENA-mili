extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    var base = game.player.arena_floor_friction
    assert(base > 0)
    for i in [1, 2, 0]:
        game._open_menu()
        game.menu.fields[i].pressed.emit()
        game.menu.start.pressed.emit()
        var factor: float = [1.0, 0.8, 1.2][i]
        for top in [game.player, game.cpu]:
            assert(is_equal_approx(top.arena_floor_friction, base * factor))
            game._assemble(top, Vector3i.ZERO)
            assert(is_equal_approx(top.arena_floor_friction, 0.48 * factor))
            game._select_type(top, 0)
        game._new_battle()
        assert(is_equal_approx(game.player.arena_floor_friction, base * factor))
        game.venue.flash = 1.0
        game.venue.update_view(0.05, Vector3.ZERO, Vector3.RIGHT * 0.04, true)
        assert(game.camera.fov < 50 and game.venue.lamps[0].light_energy > 0.5)
        var event := InputEventKey.new()
        event.keycode = KEY_C
        event.pressed = true
        game._unhandled_input(event)
        assert(game.camera.fov == 50 and game.camera.transform == game.venue.home)
        game._unhandled_input(event)
        game.aim_deg = 0
        game.charge = 0.65
        game.cpu_aim_deg = 15
        game.cpu_speed = 1.0
        game._launch()
        for frame in 2000:
            await process_frame
            if game.phase == game.Phase.RESULT:
                break
        assert(game._finite and game.phase == game.Phase.RESULT)
    print("VENUE PASS")
    quit()
