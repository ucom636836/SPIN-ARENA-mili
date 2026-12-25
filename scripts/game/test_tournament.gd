extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func key(game, code: Key) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = true
    game._unhandled_input(event)

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    game._select_type(game.cpu, 2)
    for loss in [-1, 0, 1, 2]:
        game._open_menu(false)
        game.menu.opponents[2].pressed.emit()
        game.menu.start.pressed.emit()
        var cup = game.cup
        assert(game.league and cup.visible and cup.entrants.size() == 8)
        for i in 3:
            key(game, KEY_R)
            assert(not cup.visible and game.circuit.score == Vector2i.ZERO)
            var rival = game.cpu_type
            key(game, KEY_E)
            assert(game.cpu_type == rival)
            game._launch()
            key(game, KEY_R)
            assert(game.phase == game.Phase.BATTLE)
            game.circuit.score = Vector2i(3, 3)
            game.judge._finish(2 if i == loss else 1, "fall", 0.1, 96)
            game._end_battle()
            key(game, KEY_R)
            assert(cup.visible)
            if cup.champion >= 0:
                break
        assert(cup.history.size() == 7 and cup.champion >= 0)
        assert((cup.champion == 0) == (loss == -1))
        await process_frame
        key(game, KEY_R)
        assert(game.menu.visible)
        game.menu.opponents[0].pressed.emit()
        game.menu.start.pressed.emit()
        assert(game.cup == null and game.cpu_type == 2)
    print("CUP PASS")
    quit()
