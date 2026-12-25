extends RefCounted

const Director := preload("res://scripts/game/director.gd")
var path := "user://spin_camera.cfg"
var mode: int = Director.Mode.FULL


func load_settings() -> void:
    mode = Director.Mode.FULL
    var config := ConfigFile.new()
    if config.load(path) == OK:
        var value = config.get_value("camera", "mode", Director.Mode.FULL)
        if typeof(value) == TYPE_INT and value in [Director.Mode.FULL, Director.Mode.SOFT, Director.Mode.OFF]:
            mode = value


func save_mode(value: int) -> bool:
    if value not in [Director.Mode.FULL, Director.Mode.SOFT, Director.Mode.OFF]:
        return false
    var config := ConfigFile.new()
    config.set_value("camera", "mode", value)
    if config.save(path) != OK:
        return false
    mode = value
    return true
