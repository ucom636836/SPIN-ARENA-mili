extends SceneTree

var failures := 0

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)

func _initialize() -> void:
    change_scene_to_file.call_deferred("res://scenes/game/battle.tscn")
    scene_changed.connect(run, CONNECT_ONE_SHOT)

func tap(key: Key) -> void:
    for state in [true, false]:
        var event := InputEventKey.new()
        event.keycode = key
        event.pressed = state
        root.push_input(event)

func run() -> void:
    var game = current_scene
    var menu = game.menu
    root.size = Vector2i(960, 540)
    for frame in 4:
        await process_frame
    check(menu.visible and paused and not menu.resume.visible, "main menu")
    check(menu.start.has_focus(), "keyboard focus")
    menu.help.pressed.emit()
    check(menu.guide.visible and not menu.settings.visible, "guide")
    await process_frame
    check(menu.back.get_global_rect().end.y <= 540, "guide fits")
    tap(KEY_ESCAPE)
    check(menu.settings.visible and menu.visible, "back from help")
    var rpm = game.cpu_rpm
    var angle = game.cpu_aim_deg
    menu.modes[1].pressed.emit()
    menu.levels[0].pressed.emit()
    menu.start.grab_focus()
    tap(KEY_ENTER)
    check(not paused and not game.league and game.cpu_rpm == rpm - 500, "classic easy")
    check(is_equal_approx(game.cpu_aim_deg, angle * 1.5), "easy aim")
    game.charging = true
    tap(KEY_ESCAPE)
    check(not game.charging and menu.resume.visible, "cancel charge")
    menu.modes[0].pressed.emit()
    menu.levels[2].pressed.emit()
    tap(KEY_ESCAPE)
    check(not game.league and game.difficulty == 0, "discard draft")
    tap(KEY_ESCAPE)
    menu.modes[0].pressed.emit()
    menu.levels[2].pressed.emit()
    menu.start.pressed.emit()
    check(game.league and game.difficulty == 2 and absf(game.cpu_aim_deg) <= 15.75 and game.cpu_rpm >= 2000, "challenge")
    game.aim_deg = -45
    game.charge = 0.42
    game.spin_rpm = 2000
    game.cpu_aim_deg = 40
    game.cpu_speed = 1.25
    game.cpu_rpm = 2000
    game._launch()
    for i in 3:
        await process_frame
    tap(KEY_ESCAPE)
    var pos = game.player.global_position
    for i in 25:
        await process_frame
    check(game.player.global_position == pos and game.phase == game.Phase.BATTLE, "paused")
    tap(KEY_ESCAPE)
    for i in 100:
        await process_frame
        if game.phase == game.Phase.RESULT:
            break
    check(game.judge.reason == "dash" and game.circuit.score.x == 3, "resume")
    check(is_equal_approx(game.judge.end_time, 150.0 / 960), "exclude paused ticks")
    tap(KEY_ESCAPE)
    menu.start.pressed.emit()
    check(game.circuit.score == Vector2i.ZERO and game.phase == game.Phase.AIM, "reset")
    print("Menu failures: ", failures)
    quit(int(failures > 0))
