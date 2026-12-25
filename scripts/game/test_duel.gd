extends SceneTree

var failures := 0
var game

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)

func key(code: Key, down: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = down
    root.push_input(event)

func hold_direction(code: Key, down: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = down
    Input.parse_input_event(event)
    Input.flush_buffered_events()

func tap(code: Key) -> void:
    key(code, true)
    key(code, false)

func _initialize() -> void:
    change_scene_to_file.call_deferred("res://scenes/game/battle.tscn")
    scene_changed.connect(run, CONNECT_ONE_SHOT)

func run() -> void:
    game = current_scene
    var menu = game.menu
    root.size = Vector2i(960, 540)
    for frame in 4:
        await process_frame
    check(menu.help.get_global_rect().end.y <= 540, "menu fits")
    menu.modes[0].pressed.emit()   # M9.0: the menu opens on the brawl
    menu.opponents[1].pressed.emit()
    check(not menu.difficulty_row.visible, "no CPU settings")
    menu.start.pressed.emit()
    await process_frame
    await process_frame
    check(game.local_duel and game.p2_arrow.visible and game.aim_arrow.visible, "two arrows")
    hold_direction(KEY_A, true)
    for frame in 3:
        await process_frame
    hold_direction(KEY_A, false)
    check(game.aim_deg > 180 and game.cpu_aim_deg == 0, "P1 aim")
    var angle = game.aim_deg
    hold_direction(KEY_LEFT, true)
    for frame in 3:
        await process_frame
    hold_direction(KEY_LEFT, false)
    check(game.aim_deg == angle and game.cpu_aim_deg > 0, "P2 aim")
    tap(KEY_Q)
    check(game.player_type == 1 and game.cpu_type == 0, "P1 type")
    tap(KEY_E)
    check(game.cpu_type == 1 and game.player_type == 1, "P2 type")
    tap(KEY_G)
    check(game.studio.local_duel and game.studio.save_path == "user://spin_p2.cfg", "P2 workshop")
    game.studio._finish(false)
    await process_frame
    tap(KEY_W)
    tap(KEY_DOWN)
    check(game.spin_rpm == 1600 and game.cpu_rpm == 1400, "independent RPM")
    key(KEY_ENTER, true)
    for frame in 6:
        await process_frame
    key(KEY_ENTER, false)
    tap(KEY_UP)
    tap(KEY_E)
    tap(KEY_Q)
    check(game.locked == [false, true] and game.cpu_rpm == 1400 and game.cpu_type == 1 and game.player_type == 2, "lock P2 only")
    tap(KEY_ESCAPE)
    tap(KEY_ESCAPE)
    check(game.locked == [false, false] and not paused, "cancel ready")
    key(KEY_SPACE, true)
    key(KEY_ENTER, true)
    for frame in 5:
        await process_frame
    key(KEY_SPACE, false)
    check(game.locked[0] and game.p2_charging and game.phase == game.Phase.AIM, "wait for P2")
    for frame in 6:
        await process_frame
    key(KEY_ENTER, false)
    check(game.phase == game.Phase.BATTLE and game.player_speed < game.cpu_speed, "independent power")
    # M7.5: attack and defense presets launch 15% faster.
    check(is_equal_approx(game.test.launch_rpm, 1600 * 1.15) and is_equal_approx(game.test.top2_launch_rpm, 1400 * 1.15), "both applied")
    tap(KEY_R)
    check(not game.pending_launch and game.locked == [false, false], "retry")
    game._select_type(game.player, 0)
    game._select_type(game.cpu, 0)
    for round_index in 2:
        game.aim_deg = -45
        game.cpu_aim_deg = 40
        game.spin_rpm = 2000
        game.cpu_rpm = 2000
        key(KEY_ENTER, true)
        game.p2_charge = inverse_lerp(game.SPEED_MIN, game.SPEED_MAX, 1.25)
        key(KEY_ENTER, false)
        key(KEY_SPACE, true)
        game.charge = 0.42
        key(KEY_SPACE, false)
        for frame in 120:
            await process_frame
            if game.phase == game.Phase.RESULT:
                break
        check(game.judge.reason == "dash" and game.circuit.score.x == 3 * (round_index + 1), "P2 first")
        check("P1" in game.result_label.text and "CPU" not in game.result_detail.text, "local score")
        tap(KEY_R)
    check(game.circuit.score == Vector2i.ZERO, "match reset")
    game.aim_deg = 0
    game.cpu_aim_deg = 15
    game.spin_rpm = 2000
    game.cpu_rpm = 2000
    key(KEY_SPACE, true)
    game.charge = 0.65
    key(KEY_SPACE, false)
    key(KEY_ENTER, true)
    game.p2_charge = inverse_lerp(game.SPEED_MIN, game.SPEED_MAX, 1.0)
    key(KEY_ENTER, false)
    for frame in 120:
        await process_frame
        if game.phase == game.Phase.RESULT:
            break
    check(game.circuit.score == Vector2i(0, 2) and "P2" in game.result_label.text, "P2 win")
    tap(KEY_ESCAPE)
    menu.modes[1].pressed.emit()
    menu.start.pressed.emit()
    check(game.local_duel and not game.league, "classic")
    tap(KEY_SPACE)
    tap(KEY_ENTER)
    check(game.phase == game.Phase.BATTLE, "classic launch")
    tap(KEY_ESCAPE)
    menu.opponents[0].pressed.emit()
    menu.start.pressed.emit()
    tap(KEY_SPACE)
    check(not game.local_duel and game.phase == game.Phase.BATTLE, "solo restored")
    print("Duel failures: ", failures)
    quit(int(failures > 0))
