extends Control

var elapsed := 0.0

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _process(delta: float) -> void:
    if is_visible_in_tree():
        elapsed = fmod(elapsed + delta, TAU * 100.0)
        queue_redraw()

func _draw() -> void:
    var radius := minf(size.y * 0.43, size.x * 0.25)
    for side in 2:
        var center := Vector2(size.x * (0.07 if side == 0 else 0.93), size.y * (0.72 if side == 0 else 0.28))
        var ink := Color("51e5ff") if side == 0 else Color("ff905f")
        var angle := elapsed * (0.18 if side == 0 else -0.22)
        for ring in 5:
            var r := radius * (0.52 + ring * 0.14)
            draw_arc(center, r, 0, TAU, 128, Color(ink, 0.12), 1.5, true)
            for i in 6:
                var a := TAU * i / 6 + angle * (1 if ring % 2 else -1) + ring * 0.4
                draw_arc(center, r, a, a + 0.42, 18, Color(ink, 0.42), 3 if ring % 2 else 6, true)
        for i in 72:
            var d := Vector2.from_angle(TAU * i / 72 - angle)
            draw_line(center + d * radius * 0.88, center + d * radius * (0.82 if i % 6 else 0.76), Color(ink, 0.5), 2, true)
        for i in 6:
            var a := i * TAU / 6 + angle * 2
            var points := PackedVector2Array()
            for polar in [Vector2(0.14, 0), Vector2(0.47, 0.35), Vector2(0.39, 0.94), Vector2(0.27, 0.58)]:
                points.append(center + Vector2.from_angle(a + polar.y) * radius * polar.x)
            draw_colored_polygon(points, Color(ink, 0.23))
        draw_arc(center, radius * 0.12, 0, TAU, 48, Color(ink, 0.7), 4, true)
