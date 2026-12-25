extends SceneTree


func _initialize() -> void:
    call_deferred("run")


func key(game, code: int) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = true
    game._unhandled_input(event)


func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    key(game, KEY_F)
    await process_frame
    var s = game.studio
    s.rng.seed = 4343
    assert(s != null and not game.battle_ui.visible and not s.cpu)
    var player_path = s.save_path
    var path := "user://test_studio_%d.cfg" % Time.get_ticks_usec()
    s.save_path = path
    var original = s.editor.parts
    s._load_slot()
    assert(s.editor.parts == original)
    var old_camera = s.camera.transform
    s._process(0.2)
    assert(s.camera.transform != old_camera)
    var drag := InputEventMouseMotion.new()
    drag.button_mask = MOUSE_BUTTON_MASK_LEFT
    drag.relative = Vector2(24, -45)
    s._drag(drag)
    assert(not s.spin and s.pitch < 0.3)
    assert(s.page.get_global_rect().size.x <= 961)
    assert(s.page.get_global_rect().size.y <= 541)
    var old_scores = s.scores
    s.editor.selectors[2].item_selected.emit(7)
    assert(old_scores != s.scores)
    s._shuffle()
    var saved = s.editor.parts
    s._save()
    assert(FileAccess.file_exists(path))
    s._shuffle()
    assert(s.editor.parts != saved)
    s._load_slot()
    assert(s.editor.parts == saved)
    var cfg := ConfigFile.new()
    cfg.set_value("v1", "parts", "4,7,1")
    assert(cfg.save(path) == OK)
    s._load_slot()
    assert(s.editor.parts == saved)
    DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
    key(game, KEY_R)
    key(game, KEY_SPACE)
    assert(not game.charging and game.seed_value == 1)
    key(game, KEY_ESCAPE)
    assert(game.studio == null and game.battle_ui.visible)
    assert(not game.workshops[game.player].active)
    await process_frame
    key(game, KEY_G)
    await process_frame
    s = game.studio
    assert(s.cpu and s.save_path != player_path)
    for cap in 8:
        for lock in 6:
            for tip in 8:
                s._refresh(Vector3i(cap, lock, tip))
                assert(s.scores.size() == 5 and s.model.inertia_valid)
                for value in s.scores:
                    assert(is_finite(value) and value > 0 and value <= 1)
    s._refresh(saved)
    var inertia = s.model.inertia
    s._finish(true)
    assert(game.workshops[game.cpu].parts == saved and game.cpu.inertia == inertia)
    assert(not game.workshops[game.player].active)
    key(game, KEY_R)
    assert(game.workshops[game.cpu].parts == saved)
    key(game, KEY_SPACE)
    key(game, KEY_F)
    assert(game.studio == null)
    game.cpu_speed = 2.0
    game.cpu_aim_deg = 0.0
    game.cpu_rpm = 600
    game.spin_rpm = 600
    game.charge = 1.0
    var release := InputEventKey.new()
    release.keycode = KEY_SPACE
    game._unhandled_input(release)
    assert(game.phase == game.Phase.BATTLE)
    while game.phase != game.Phase.RESULT:
        await process_frame
    assert(game._finite and game.cpu.inertia == inertia)
    print("STUDIO PASS 384")
    quit()
