extends SceneTree

const Archive := preload("res://scripts/game/highlight_archive.gd")
var failed := 0

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, name: String) -> void:
    if not ok:
        failed += 1
        print("FAIL ", name)

func key(code: int) -> InputEventKey:
    var e := InputEventKey.new()
    e.pressed = true
    e.keycode = code
    return e

func run() -> void:
    var prefix := "user://test_highlight_%d" % OS.get_process_id()
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    game.highlight_archive.path = prefix
    game._open_menu()
    game.menu.saved_highlight_requested.emit()
    check(game.menu.replay_tip.visible, "empty state")
    game._resume_match()
    game.aim_deg = 180
    game.charge = 0.75
    game.cpu_aim_deg = 0
    game.cpu_speed = 1.3
    game._launch()
    for i in 300:
        await process_frame
        if game.phase == game.Phase.RESULT:
            break
    check(game.phase == game.Phase.RESULT and game.peak_time >= 0, "interactive fixture reaches result with a collision")
    var score: Vector2i = game.circuit.score
    game._unhandled_input(key(KEY_J))
    check(game.highlight_saved and game.result_detail.text.contains("已儲存"), "save from result via J")
    var a := Archive.new()
    a.path = prefix
    var clip := a.load_latest()
    check(not clip.is_empty(), "separate reader can reopen the clip")
    if clip.is_empty():
        quit(1)
        return
    game._unhandled_input(key(KEY_J))
    check(a.load_latest().serial == 1, "same round does not duplicate save")
    game._unhandled_input(key(KEY_R))
    check(game.tape.is_empty() and not game.highlight_saved and game.circuit.score == score, "next round preserves score and stored clip")
    game._open_menu()
    game.menu.saved_highlight_requested.emit()
    var replay = game.get_child(-1)
    check(replay.archived and not game.menu.visible and paused and replay.ghosts.size() == 2, "normal menu route opens separate playback")
    replay._input(key(KEY_H))
    check(replay.angle == 3 and replay.lens.transform.is_finite(), "highlight jump")
    replay._input(key(KEY_ESCAPE))
    check(game.menu.visible and paused and game.circuit.score == score, "exit restores paused menu and score")
    game._resume_match()
    game.queue_free()
    await process_frame
    game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    game.highlight_archive.path = prefix
    game._open_menu()
    game.menu.saved_highlight_requested.emit()
    replay = game.get_child(-1)
    check(replay.archived and replay.frames.size() == clip.frames.size(), "fresh game instance can play")
    replay.finish()
    game._resume_match()

    var long_tape: Array[Transform3D] = []
    for i in 4000:
        long_tape.append(Transform3D.IDENTITY)
        long_tape.append(Transform3D.IDENTITY)
    check(a.save(long_tape, 120.0, -1.0, 2), "no-contact round saves tail")
    clip = a.load_latest()
    check(clip.serial == 2 and clip.field == 2 and clip.peak == -1.0
        and (clip.frames.size() / 2.0 - 1) / clip.hz <= 8.0, "bounded playback length")
    check(a.save(long_tape, 120.0, 20.0, 1), "rotate and save again")
    clip = a.load_latest()
    check(clip.serial == 3 and is_equal_approx(clip.peak, 3.0), "highlight timestamp preserved after trimming")
    var damaged := FileAccess.open(a._slot(1), FileAccess.WRITE)
    damaged.store_string("bad")
    damaged.close()
    check(a.load_latest().get("serial", 0) == 2, "fallback when latest clip is corrupt")
    DirAccess.remove_absolute(ProjectSettings.globalize_path(a._slot(0)))
    DirAccess.remove_absolute(ProjectSettings.globalize_path(a._slot(1)))
    if failed == 0:
        print("HIGHLIGHT PASS")
    quit(int(failed > 0))
