extends SceneTree

const PerfOverlay := preload("res://scripts/game/perf_overlay.gd")

# M6.5: the F3 performance readout and the solver report.
#   godot --headless --fixed-fps 60 --script res://scripts/game/test_perf.gd -- native_contact=off

var failures := 0

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)
        print("FAIL ", label)

func tap(key: Key) -> void:
    for state in [true, false]:
        var event := InputEventKey.new()
        event.keycode = key
        event.pressed = state
        root.push_input(event)

func wait_ms(ms: int) -> void:
    var end := Time.get_ticks_msec() + ms
    while Time.get_ticks_msec() < end:
        await process_frame

func run() -> void:
    change_scene_to_file("res://scenes/game/battle.tscn")
    await process_frame
    await process_frame
    var game = current_scene
    var perf: Label = game.perf
    check(perf != null and not perf.visible, "overlay hidden at start")
    check(perf.get_parent() is CanvasLayer and perf.get_parent().layer > game.menu.layer, "overlay above the menu")
    check(PerfOverlay.solver_name() == "GDScript", "native_contact=off reports GDScript")

    # over the menu
    tap(KEY_F3)
    await process_frame
    check(perf.visible and perf.text.begins_with("效能統計"), "F3 shows the overlay")
    await wait_ms(1150)
    check(perf.text.contains("fps") and perf.text.contains("每幀") and perf.text.contains("GDScript"), "menu readout: " + perf.text)
    check(not perf.text.contains("模擬速度"), "no simulation speed outside battle")

    # in battle
    game.menu.modes[1].pressed.emit()
    game.menu.start.pressed.emit()
    await process_frame
    game.charge = 0.3
    game._launch()
    await wait_ms(1150)
    if game.phase == game.Phase.BATTLE:
        check(perf.text.contains("模擬速度"), "battle readout: " + perf.text)
    else:
        print("battle ended before the readout; skipped the speed line")
    var lines := perf.text.split("\n")
    check(lines.size() == 3, "three lines")

    # F3 again hides it; hidden it does no work
    tap(KEY_F3)
    await process_frame
    check(not perf.visible, "F3 hides the overlay")
    var before := perf.text
    await wait_ms(1150)
    check(perf.text == before, "hidden overlay is idle")

    print("Perf failures: ", failures)
    if failures == 0:
        print("PERF PASS")
    quit(int(failures > 0))
