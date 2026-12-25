extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func key(code: int) -> InputEventKey:
    var event := InputEventKey.new()
    event.pressed = true
    event.keycode = code
    return event

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    game.menu.profile = preload("res://scripts/game/career.gd").new()
    var profile = game.menu.profile
    profile.prefix = "user://replay_test_%d_" % Time.get_ticks_usec()
    game.menu.opponents[3].pressed.emit()
    game.menu.start.pressed.emit()
    game.circuit.score = Vector2i(3, 3)
    game.aim_deg = 180
    game.charge = 0.75
    game.cpu_aim_deg = 0
    game.cpu_speed = 1.3
    game._launch()
    for frame in 5000:
        await process_frame
        if game.phase == game.Phase.RESULT:
            break
    assert(game.phase == game.Phase.RESULT and game.tape.size() >= 4)
    assert(game.peak_time >= 0 and profile.games == 1)
    var score: Vector2i = game.circuit.score
    var coins: int = profile.coins
    var pos: Transform3D = game.player.global_transform
    game._unhandled_input(key(KEY_H))
    var replay = game.get_child(-1)
    assert(paused and replay.speed() == 0.25 and not game.battle_ui.visible)
    assert(replay.ghosts[0].get_child_count() > 0 and replay.ghosts[1].get_child_count() > 0)
    replay._input(key(KEY_SPACE))
    var before: float = replay.cursor
    await process_frame
    assert(replay.cursor == before)
    for i in 4:
        replay._input(key(KEY_C))
        assert(replay.angle == i and replay.lens.transform.is_finite())
    replay._input(key(KEY_RIGHT))
    replay._input(key(KEY_LEFT))
    replay._input(key(KEY_ESCAPE))
    assert(not paused and game.camera.current and game.battle_ui.visible)
    assert(game.player.global_transform == pos)
    await process_frame
    game._unhandled_input(key(KEY_P))
    replay = game.get_child(-1)
    assert(replay.cursor == 0 and replay.ghosts[0].transform.is_equal_approx(game.tape[0]))
    replay._process(300)
    replay._process(0.6)
    await process_frame
    game.peak_time = -1
    game._unhandled_input(key(KEY_H))
    assert(not paused)
    game._unhandled_input(key(KEY_P))
    replay = game.get_child(-1)
    assert(replay.speed() == 1.0 and not replay.caption.text.contains("最強碰撞"))
    replay._input(key(KEY_P))
    assert(not paused and profile.games == 1 and profile.coins == coins and game.circuit.score == score)
    game._new_battle(true)
    assert(game.tape.is_empty() and game.peak_time < 0)
    for i in 2:
        DirAccess.remove_absolute(profile.path(i))
    print("REPLAY PASS")
    quit()
