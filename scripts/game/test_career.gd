extends SceneTree

const Profile := preload("res://scripts/game/career.gd")

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    var profile := Profile.new()
    profile.prefix = "user://test_career_%d_" % Time.get_ticks_usec()
    game.menu.profile = profile
    for i in 8:
        game._open_menu(false)
        game.menu.opponents[3].pressed.emit()
        game.menu.start.pressed.emit()
        assert(game.career and game.league and game.field == profile.wins % 3)
        var winner := 2 if i == 0 else 1
        game._launch()
        game.circuit.score = Vector2i(3, 3)
        game.circuit.round_no = 7   # a long match by fall meets no M7.2 challenge
        game.judge._finish(winner, "fall", 0.1, 96)
        game._end_battle()
        game._end_battle()
        assert(profile.games == i + 1 and profile.wins == i)
        assert(profile.warning == "")
    var loaded := Profile.new()
    loaded.prefix = profile.prefix
    loaded.restore()
    assert(loaded.wins == 7 and loaded.games == 8 and loaded.rival() == 1)
    assert(loaded.history.size() == 8 and loaded.history[0][1] == 6)
    assert(loaded.history[0][2] > 3 and loaded.history[7][3] > 3)
    assert(loaded.level() == 4 and loaded.xp == 390 and loaded.coins == 220)
    var file := FileAccess.open(loaded.path(loaded.last_slot), FileAccess.WRITE)
    file.store_string("{")
    file.close()
    var backup := Profile.new()
    backup.prefix = profile.prefix
    backup.restore()
    assert(backup.games == 7 and backup.wins == 6 and not backup.warning.is_empty())
    file = FileAccess.open(backup.path(backup.last_slot), FileAccess.WRITE)
    file.store_string("invalid")
    file.close()
    var broken := Profile.new()
    broken.prefix = profile.prefix
    broken.restore()
    assert(broken.blocked and not broken.save())
    assert(FileAccess.get_file_as_string(backup.path(backup.last_slot)) == "invalid")
    for i in 2:
        DirAccess.remove_absolute(profile.path(i))
    print("CAREER PASS")
    quit()
