extends SceneTree

const Director := preload("res://scripts/game/director.gd")
const Preferences := preload("res://scripts/game/camera_preferences.gd")
var failures := 0


func _initialize() -> void:
    run.call_deferred()


func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        print("FAIL ", label)


func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    game.camera_preferences.path = "user://m65_camera_test_%d.cfg" % OS.get_process_id()
    root.add_child(game)
    await process_frame
    var choice: OptionButton = game.menu.camera_choice
    var director = game.director
    if OS.get_cmdline_user_args().has("no_fx"):
        check(director == null and choice.disabled and choice.selected == 2, "no_fx locks the UI off")
        check(not FileAccess.file_exists(game.camera_preferences.path), "no_fx does not write preferences")
        quit(int(failures > 0))
        if failures == 0:
            print("CAMERA NO_FX PASS")
        return
    check(choice.selected == 0 and director.mode == Director.Mode.FULL, "default full")
    var cap := Engine.max_physics_steps_per_frame
    director.impact(30.0)
    check(director.slowed() and director.shake == Director.MAX_SHAKE, "full unchanged")
    choice.select(1)
    choice.item_selected.emit(1)
    check(director.mode == Director.Mode.SOFT and Engine.max_physics_steps_per_frame == cap, "changing mode resets active slow motion")
    director.impact(30.0)
    director.skill()
    check(not director.slowed() and is_equal_approx(director.shake, Director.MAX_SHAKE * 0.35)
        and is_equal_approx(director.kick, Director.MAX_KICK * 0.35), "soft reduces shake and zoom, no slow motion")
    var loaded := Preferences.new()
    loaded.path = game.camera_preferences.path
    loaded.load_settings()
    check(loaded.mode == Director.Mode.SOFT, "soft persists")
    choice.select(2)
    choice.item_selected.emit(2)
    director.impact(30.0)
    director.skill()
    check(director.mode == Director.Mode.OFF and director.shake == 0.0 and director.kick == 0.0
        and Engine.max_physics_steps_per_frame == cap, "off ignores camera effects")
    loaded.load_settings()
    check(loaded.mode == Director.Mode.OFF, "off persists")
    var fixture_path: String = game.camera_preferences.path
    var config := ConfigFile.new()
    config.set_value("camera", "mode", 99)
    check(config.save(fixture_path) == OK, "invalid-mode fixture written")
    loaded.load_settings()
    check(loaded.mode == Director.Mode.FULL, "invalid value falls back")
    game.camera_preferences.path = "user://nonexistent_camera_test_dir/sub/config.cfg"
    choice.select(1)
    choice.item_selected.emit(1)
    check(director.mode == Director.Mode.OFF and choice.selected == 2, "failed save keeps existing mode")
    DirAccess.remove_absolute(ProjectSettings.globalize_path(fixture_path))
    game.queue_free()
    await process_frame
    if failures == 0:
        print("CAMERA PREFERENCES PASS")
    quit(int(failures > 0))
