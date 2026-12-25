extends SceneTree
# M6.9 settings page: storage, effects between rounds, F3 sync, 960 × 540 fit.
# godot --headless --fixed-fps 60 --script res://scripts/game/test_settings.gd -- native_contact=off

const GameSettings := preload("res://scripts/game/game_settings.gd")
var failures := 0
var temp := ""


func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)
        print("FAIL ", label)


func key(code: Key) -> void:
    for down in [true, false]:
        var event := InputEventKey.new()
        event.keycode = code
        event.pressed = down
        root.push_input(event)


func _initialize() -> void:
    change_scene_to_file.call_deferred("res://scenes/game/battle.tscn")
    scene_changed.connect(run, CONNECT_ONE_SHOT)


func run() -> void:
    temp = "user://test_settings_%d.cfg" % OS.get_process_id()
    root.size = Vector2i(960, 540)
    for frame in 4:
        await process_frame
    var game = current_scene
    var menu = game.menu

    # Headless runs keep the defaults and never read a player's file.
    check(not game.game_settings.stored and game.fx != null and game.director != null, "headless defaults")
    check(not game.perf.visible, "overlay hidden by default")

    # Storage: round trip, invalid values, failed save.
    var a := GameSettings.new()
    a.path = temp
    a.fullscreen = true
    a.size_index = 2
    a.vsync = false
    a.fps_index = 1
    a.effects = false
    a.perf = true
    check(a.save(), "save")
    var b := GameSettings.new()
    b.path = temp
    b.load_settings()
    check(b.stored and b.fullscreen and b.size_index == 2 and not b.vsync and b.fps_index == 1
        and not b.effects and b.perf, "round trip")
    var bad := ConfigFile.new()
    bad.set_value("display", "fullscreen", "yes")
    bad.set_value("display", "size", 9)
    bad.set_value("display", "fps", -1)
    bad.set_value("display", "effects", 0)
    check(bad.save(temp) == OK, "invalid fixture written")
    var c := GameSettings.new()
    c.path = temp
    c.load_settings()
    check(not c.fullscreen and c.size_index == 0 and c.fps_index == GameSettings.DEFAULT_FPS
        and c.effects and c.vsync, "invalid values fall back")
    var d := GameSettings.new()
    d.path = "user://no_such_dir_%d/x/settings.cfg" % OS.get_process_id()
    check(not d.save(), "failed save reported")

    # The page opens from the main menu and closes with Esc.
    game.game_settings.path = temp
    game.game_settings.effects = true
    game.game_settings.perf = false
    game.game_settings.save()
    menu.prefs_button.pressed.emit()
    await process_frame
    await process_frame
    check(menu.prefs.visible and not menu.settings.visible, "page opens")
    check(menu.size_choice.item_count == GameSettings.SIZES.size() and menu.fps_choice.item_count == 4, "choices")
    check(menu.effects_check.button_pressed and not menu.perf_check.button_pressed, "controls follow settings")
    check(menu.sliders.size() == 2 and menu.prefs.is_ancestor_of(menu.sliders[0])
        and menu.prefs.is_ancestor_of(menu.camera_choice), "volume and camera moved to the page")
    check(menu.prefs_back.get_global_rect().end.y <= 540, "page fits 960 x 540")
    menu.screen_choice.select(1)
    menu.screen_choice.item_selected.emit(1)
    check(game.game_settings.fullscreen and menu.size_choice.disabled, "full screen disables the size")
    menu.screen_choice.select(0)
    menu.screen_choice.item_selected.emit(0)
    check(not game.game_settings.fullscreen and not menu.size_choice.disabled, "windowed again")
    menu.fps_choice.select(1)
    menu.fps_choice.item_selected.emit(1)
    var saved := GameSettings.new()
    saved.path = temp
    saved.load_settings()
    check(saved.fps_index == 1 and menu.prefs_note.text.contains("已保存"), "change saved at once")
    key(KEY_ESCAPE)
    await process_frame
    await process_frame
    check(not menu.prefs.visible and menu.settings.visible, "Esc closes the page")
    check(menu.help.get_global_rect().end.y <= 540, "main menu fits 960 x 540")

    # Effects switch off only when the next round starts.
    var cap := Engine.max_physics_steps_per_frame
    menu.effects_check.button_pressed = false
    check(not game.game_settings.effects and game.fx != null, "effects stay until the next round")
    check(menu.prefs_note.text.contains("下一局"), "next-round note")
    game._new_battle()
    await process_frame
    check(game.fx == null and game.director == null, "effects removed between rounds")
    check(menu.camera_choice.disabled and menu.camera_choice.selected == 2, "camera choice locked off")
    check(Engine.max_physics_steps_per_frame == cap, "step cap restored")
    menu.effects_check.button_pressed = true
    game._new_battle()
    await process_frame
    check(game.fx != null and game.director != null and game.director.mode == game.camera_preferences.mode, "effects back")
    check(not menu.camera_choice.disabled and menu.camera_choice.selected == game.camera_preferences.mode, "camera choice back")

    # -- no_fx keeps effects off whatever the setting.
    game._no_fx = true
    menu.effects_locked = true
    game._new_battle()
    menu._sync_prefs()
    check(game.fx == null and menu.effects_check.disabled and not menu.effects_check.button_pressed, "no_fx locks effects")
    game._no_fx = false
    menu.effects_locked = false
    game._new_battle()
    check(game.fx != null, "effects after no_fx test")

    # F3 and the check box stay in step, and the choice is saved.
    menu.perf_check.button_pressed = true
    check(game.perf.visible and game.game_settings.perf, "check box shows the overlay")
    key(KEY_F3)
    await process_frame
    check(not game.perf.visible and not game.game_settings.perf and not menu.perf_check.button_pressed, "F3 updates the check box")
    saved = GameSettings.new()
    saved.path = temp
    saved.load_settings()
    check(not saved.perf, "F3 choice saved")

    DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
    print("Settings failures: %d" % failures)
    if failures == 0:
        print("SETTINGS PASS")
    quit(1 if failures else 0)
