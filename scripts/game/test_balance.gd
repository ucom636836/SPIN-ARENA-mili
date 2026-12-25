extends SceneTree

# M7.5: preset balance. Defense and attack weights sit at 14 and 22 mm and
# their launcher spins them 15% faster; custom workshop builds get no bonus.

func _initialize():
    call_deferred("run")

func run():
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    await process_frame
    # M8.0 regression: a fresh battle keeps the balance preset without
    # passing _apply_type; the old pattern discs must still stay hidden.
    for top in [game.player, game.cpu]:
        assert(not top.get_node("Patterns").visible and game.workshops[top].preview.visible)
    var com_mm := [18.0, 15.78, 18.98, 18.0]
    var gain := [1.0, 1.15, 1.15, 1.0]
    for i in 4:
        game._select_type(game.player, i)
        game._select_type(game.cpu, 3 - i)
        assert(is_equal_approx(game.player.center_of_mass.y * 1000.0, com_mm[i]))
        assert(is_equal_approx(game.launch_gain(game.player), gain[i]))
        assert(is_equal_approx(game.launch_gain(game.cpu), gain[3 - i]))
        game._update_gauges()
        var text: String = game._gauges[game.player].text.text
        assert(("轉速 +15%" in text) == (gain[i] > 1.0))
    # The bonus reaches the launch, on both seats.
    game._select_type(game.player, 2)
    game._select_type(game.cpu, 1)
    game.spin_rpm = 1600
    game.cpu_rpm = 2000
    game._launch()
    assert(is_equal_approx(game.test.launch_rpm, 1840.0))
    assert(is_equal_approx(game.test.top2_launch_rpm, 2300.0))
    # A custom build keeps the chosen RPM, whatever the preset was.
    game._new_battle()
    await process_frame
    game._select_type(game.player, 1)
    game.workshops[game.player].apply(game.player, Vector3i(0, 0, 1))
    assert(game.launch_gain(game.player) == 1.0)
    game._update_gauges()
    assert(not ("轉速 +" in game._gauges[game.player].text.text))
    print("BALANCE PASS")
    quit()
