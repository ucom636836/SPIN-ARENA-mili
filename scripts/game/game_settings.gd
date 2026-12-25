extends RefCounted
# M6.9 display and effects settings, stored apart from volume (spin_settings.cfg),
# camera effects (spin_camera.cfg) and the career files.

const SIZES := [Vector2i(1152, 648), Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]
const FPS := [30, 60, 120, 0]       # 0 = no cap
const DEFAULT_FPS := 3

var path := "user://spin_display.cfg"
var fullscreen := false
var size_index := 0
var vsync := true
var fps_index := DEFAULT_FPS
var effects := true
var perf := false
var stored := false                 # true once a saved file was read or written


func load_settings() -> void:
    var config := ConfigFile.new()
    if config.load(path) != OK:
        return
    stored = true
    fullscreen = _flag(config, "fullscreen", false)
    size_index = _index(config, "size", 0, SIZES.size())
    vsync = _flag(config, "vsync", true)
    fps_index = _index(config, "fps", DEFAULT_FPS, FPS.size())
    effects = _flag(config, "effects", true)
    perf = _flag(config, "perf", false)


func _flag(config: ConfigFile, key: String, fallback: bool) -> bool:
    var value = config.get_value("display", key, fallback)
    return value if typeof(value) == TYPE_BOOL else fallback


func _index(config: ConfigFile, key: String, fallback: int, count: int) -> int:
    var value = config.get_value("display", key, fallback)
    return value if typeof(value) == TYPE_INT and value >= 0 and value < count else fallback


func save() -> bool:
    var config := ConfigFile.new()
    config.set_value("display", "fullscreen", fullscreen)
    config.set_value("display", "size", size_index)
    config.set_value("display", "vsync", vsync)
    config.set_value("display", "fps", fps_index)
    config.set_value("display", "effects", effects)
    config.set_value("display", "perf", perf)
    if config.save(path) != OK:
        return false
    stored = true
    return true


# Window size, full screen, V-Sync and the frame cap. The physics step stays
# 1/960 s whatever the frame rate, so none of this changes battle results.
func apply(window: Window, resize := true) -> void:
    if DisplayServer.get_name() == "headless":
        return
    DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
    Engine.max_fps = FPS[fps_index]
    if OS.has_feature("web"):   # the page sets the size
        return
    if fullscreen:
        window.mode = Window.MODE_FULLSCREEN
        return
    if window.mode != Window.MODE_WINDOWED:
        window.mode = Window.MODE_WINDOWED
    if resize:
        var area := DisplayServer.screen_get_usable_rect(window.current_screen)
        var wanted: Vector2i = SIZES[size_index]
        var fit := Vector2i(mini(wanted.x, area.size.x), mini(wanted.y, area.size.y))
        window.size = fit
        window.position = area.position + (area.size - fit) / 2
