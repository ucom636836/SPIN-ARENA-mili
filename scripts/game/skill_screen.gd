extends Control

# Draw at viewport resolution behind the HUD. Each caster owns one edge.
var side: int
var role: int
var tint: Color
var title: String
var elapsed := 0.0
const LIFE := 0.82

func setup(index: int, kind: int, color: Color, text: String) -> void:
    side = index
    role = kind
    tint = color
    title = text
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _process(delta: float) -> void:
    elapsed += delta
    if elapsed >= LIFE:
        hide()
        set_process(false)
    else:
        queue_redraw()

func _draw() -> void:
    var u := clampf(elapsed / LIFE, 0, 1)
    var fade := smoothstep(0.0, 0.11, u) * (1.0 - smoothstep(0.58, 1.0, u))
    var k := minf(size.x / 960.0, size.y / 540.0)
    if k <= 0:
        return
    var mirror := 1.0 if side == 0 else -1.0
    var edge := 0.0 if side == 0 else size.x
    draw_set_transform(Vector2(edge, size.y * 0.5), 0, Vector2(mirror * k, k))
    var h := size.y / k
    var w := size.x / k
    for j in 10:
        draw_rect(Rect2(0, -h/2, 9 + j * 10, h), Color(tint, 0.026 * fade))
    for i in 14:
        var y := (i / 13.0 - 0.5) * h
        var v := fmod(u * 1.6 + i * 0.38197, 1.0)
        var a := Vector2(0, y)
        var dir := Vector2(w * 0.5, -y)
        var p := a + dir * v * 0.42
        var ink := Color(tint, fade * (1.0 - v) * 0.67)
        match role:
            0:
                draw_arc(p, 22 + 32 * v, -1.3 + u * 5, 1.7 + u * 5, 22, ink, 2, true)
            1:
                var path := PackedVector2Array()
                for j in 7:
                    path.append(p + Vector2.from_angle(j * TAU / 6) * (12 + v * 19))
                draw_polyline(path, ink, 2, true)
            2:
                draw_colored_polygon(PackedVector2Array([p, p + dir * 0.31, p + Vector2(0, 7)]), ink)
            3:
                var bolt := PackedVector2Array()
                for j in 7:
                    var offset := sin(i * 3 + j * 13.7 + u * 30) * 10
                    bolt.append(p + Vector2(j * 12, offset))
                draw_polyline(bolt, ink, 2, true)
    var x := w * 0.30 - 95 - (1.0 - fade) * 90
    var y0 := -h * 0.235
    var shape := PackedVector2Array([Vector2(x-8,y0-21), Vector2(x+200,y0-21),
        Vector2(x+183,y0+21), Vector2(x-25,y0+21)])
    draw_colored_polygon(shape, Color(0.025, 0.055, 0.12, fade * 0.93))
    draw_line(shape[3], shape[2], Color(tint, fade), 3)
    draw_set_transform(Vector2(edge + mirror * (x+87) * k, size.y * 0.265), 0, Vector2.ONE * k)
    draw_string(get_theme_default_font(), Vector2(-96, 8), title, HORIZONTAL_ALIGNMENT_CENTER,
        192, 21, Color(tint, fade))
