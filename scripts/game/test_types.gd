extends SceneTree

func _initialize():
    call_deferred("run")

func run():
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    await process_frame
    await process_frame
    assert(game.player.mass_model == "uniform")
    var picker = game._gauges[game.player].picker
    var other = game._gauges[game.cpu].picker
    assert(picker.visible and picker.get_child_count() == 4)
    assert(picker.get_global_rect().end.x < other.global_position.x)
    assert(other.get_global_rect().end.y <= 540 and other.get_global_rect().end.x <= 960)
    for i in [1, 2, 3, 0]:
        picker.get_child(i).pressed.emit()
        assert(game.player_type == i and game.cpu_type == 0)
        # M7.4: each type is drawn as its preset's parts, not as body patterns.
        var shop = game.workshops[game.player]
        assert(not game.player.get_node("Patterns").visible and not shop.body.visible)
        assert(shop.preview.visible and shop.parts == shop.PRESETS[i])
        for j in 4:
            assert(picker.get_child(j).button_pressed == (i == j))
        assert(game.player.air_drag_coefficient == game.test.air_drag_coefficient * (0.75 if i == 3 else 1.0))
    press(game, KEY_Q)
    press(game, KEY_E)
    press(game, KEY_E)
    assert(is_equal_approx(game.player.center_of_mass.y, 0.01578))
    assert(is_equal_approx(game.cpu.center_of_mass.y, 0.01898))
    assert(game.cpu.inertia_valid and game.player.inertia_valid)
    press(game, KEY_SPACE)
    press(game, KEY_Q)
    picker.get_child(3).pressed.emit()
    game._update_gauges()
    assert(not picker.visible)
    assert(game.player_type == 1)
    press(game, KEY_SPACE, false)
    press(game, KEY_E)
    assert(game.cpu_type == 2)
    await physics_frame
    press(game, KEY_R)
    assert(is_equal_approx(game.player.center_of_mass.y, 0.01578))
    assert(is_equal_approx(game.cpu.center_of_mass.y, 0.01898))
    press(game, KEY_E)
    assert(game.cpu.mass_model == "uniform")
    assert(game.cpu_type == 3)
    press(game, KEY_R)
    assert(game.cpu.air_drag_coefficient < game.test.air_drag_coefficient)
    press(game, KEY_E)
    assert(game.cpu_type == 0 and game.cpu.air_drag_coefficient == game.test.air_drag_coefficient)
    print("INPUT PASS")
    quit()

func press(game, code, down = true):
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = down
    game._unhandled_input(event)
