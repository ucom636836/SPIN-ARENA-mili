extends SceneTree

var game
var failures := 0

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)

func press(key: Key) -> void:
    var event := InputEventKey.new()
    event.keycode = key
    event.pressed = true
    game._unhandled_input(event)

func play(angle: float, charge: float, aim: float, speed: float, reason: String, score: Vector2i) -> void:
    game.aim_deg = angle
    game.charge = charge
    game.spin_rpm = 2000
    game.cpu_aim_deg = aim
    game.cpu_speed = speed
    game.cpu_rpm = 2000
    game._launch()
    for frame in 2000:
        await process_frame
        if game.phase == game.Phase.RESULT:
            break
    check(game.judge.reason == reason and game.circuit.score == score, reason)

func run() -> void:
    var rules := preload("res://scripts/game/circuit.gd").new()
    rules.settle(1, "burst")
    rules.settle(1, "burst")
    check(rules.score.x == 2, "single award")
    rules.begin()
    rules.settle(0, "both_exit")
    check(rules.awarded == 0, "draw")
    rules.begin()
    rules.settle(2, "spin_out")
    check(rules.score == Vector2i(2, 1), "spin")
    game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    await play(-45, 0.42, 40, 1.25, "dash", Vector2i(3, 0))
    press(KEY_R)
    check(game.circuit.round_no == 2, "next round")
    await play(-45, 0.42, 40, 1.25, "dash", Vector2i(6, 0))
    check(game.circuit.complete(), "win")
    press(KEY_R)
    check(game.circuit.round_no == 1, "new match")
    await play(-45, 0.65, -15, 1, "out", Vector2i(0, 2))
    press(KEY_N)
    check(game.circuit.score == Vector2i.ZERO, "reset")
    await play(0, 0.65, 15, 1, "pocket", Vector2i(0, 2))
    print("Circuit failures: ", failures)
    quit(int(failures > 0))
