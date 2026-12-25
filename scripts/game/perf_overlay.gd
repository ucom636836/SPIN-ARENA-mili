extends Label

# M6.5: performance readout, toggled with F3. Once a second it shows the frame
# rate, mean and worst frame time, physics steps per frame, how fast the
# battle runs against real time, the contact solver in use and draw calls.
# Real time comes from the wall clock, so the slow motion of M6.4 shows as a
# lower simulation speed and is labelled as such.

var game
var _since := 0.0
var _frames := 0
var _worst := 0.0
var _steps := 0
var _last_step := 0
var _last_us := 0
var _wall := 0.0
var _slowed := false


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    add_theme_font_size_override("font_size", 14)
    add_theme_color_override("font_color", Color("b8f5ee"))
    add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
    add_theme_constant_override("outline_size", 4)
    set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
    horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    grow_horizontal = Control.GROW_DIRECTION_BEGIN
    position = Vector2(-14, 10)
    hide()
    visibility_changed.connect(_restart)


func _restart() -> void:
    _since = 0.0
    _frames = 0
    _worst = 0.0
    _steps = 0
    _wall = 0.0
    _slowed = false
    _last_step = Engine.get_physics_frames()
    _last_us = Time.get_ticks_usec()
    if visible:
        text = "效能統計中…"


# The solver the tops pick, by the same test they make (DiagnosticTop for the
# arena, TopContact for the pair).
static func solver_name() -> String:
    if OS.get_cmdline_user_args().has("native_contact=off") or not ClassDB.class_exists("SpinNative"):
        return "GDScript"
    var arena := ClassDB.class_has_method("SpinNative", "solve_edge")
    var pair := ClassDB.class_has_method("SpinNative", "solve_pair")
    if arena and pair:
        return "C++"
    return "C++（部分）" if arena or pair else "GDScript"


func _input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
        visible = not visible
        get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
    if not visible:
        return
    var now := Time.get_ticks_usec()
    var ms := (now - _last_us) / 1000.0
    _last_us = now
    var step := Engine.get_physics_frames()
    _steps += step - _last_step
    _last_step = step
    _frames += 1
    _worst = maxf(_worst, ms)
    _wall += ms / 1000.0
    if game and game.director and game.director.slowed():
        _slowed = true
    if _wall < 1.0:
        return
    var hz := float(Engine.physics_ticks_per_second)
    var lines := PackedStringArray()
    lines.append("%.0f fps    平均 %.1f ms    最慢 %.1f ms" % [_frames / _wall, _wall * 1000.0 / _frames, _worst])
    var fighting: bool = game != null and game.phase == game.Phase.BATTLE and not get_tree().paused
    if fighting:
        var speed := _steps / hz / _wall * 100.0
        lines.append("物理 %.0f Hz    每幀 %.1f 步    模擬速度 %.0f%%%s" % [hz, float(_steps) / _frames, speed,
            "（含慢動作）" if _slowed else ("    跟不上" if speed < 95.0 else "")])
    else:
        lines.append("物理 %.0f Hz    每幀 %.1f 步" % [hz, float(_steps) / _frames])
    lines.append("接觸求解 %s    繪製呼叫 %d" % [solver_name(),
        Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
    text = "\n".join(lines)
    if OS.has_feature("web"):   # to the browser console
        print("perf | ", " | ".join(lines))
    _frames = 0
    _worst = 0.0
    _steps = 0
    _wall = 0.0
    _slowed = false
