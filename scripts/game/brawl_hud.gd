extends Control

# M9.0: the brawl's battle display, drawn at viewport resolution. Armour in
# segments with the spin gauge below, the clock between them, the action
# buttons at the bottom and damage numbers over the tops.
#
# Every polygon, arc or circle drawn on its own gets new GPU buffers each
# frame, about 150 here; browsers spent 30 ms a frame on them. So the shapes
# are collected into one triangle list, drawn first; pictures and text follow.

const Workshop := preload("res://scripts/game/workshop.gd")
const TEAM := [Color("42edff"), Color("ff765a")]
const INK := Color("e8f4ff")
const DARK := Color("081428e8")
const SEGMENTS := 10
const CODES := [[KEY_1, KEY_2, KEY_3, KEY_R, KEY_SPACE, KEY_Q, KEY_E], [KEY_J, KEY_K, KEY_L, KEY_I, KEY_ENTER, KEY_U, KEY_O]]
const KEYS := [["1", "2", "3", "R", "空白", "Q", "E"], ["J", "K", "L", "I", "Enter", "U", "O"]]

var game
var brawl
var pictures: Array[Texture2D] = []
var names := ["", ""]
var ghost := [1.0, 1.0]       # the bar's slower, pale trail
var font: Font
var hits: Array[Dictionary] = []   # {at, r, key} of each button, for touch
var _points := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _later: Array[Callable] = []   # what goes over the shapes


func setup(owner_game) -> void:
    game = owner_game
    brawl = game.brawl
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    font = get_theme_default_font()
    for i in 2:
        var shop: Workshop = game.workshops[brawl.sides[i].top]
        var role: int = brawl.sides[i].role
        pictures.append(Workshop.part_art(0, shop.parts.x) if shop.active else Workshop.preset_art(role))
        names[i] = (game.first_name if i == 0 else game.second_name) + "  " + game.TOP_NAMES[role]


func _process(delta: float) -> void:
    for i in 2:
        var now: float = brawl.sides[i].hp / brawl.sides[i].max_hp
        ghost[i] = maxf(now, move_toward(ghost[i], now, delta * 0.35))
    queue_redraw()


func scale_now() -> float:
    return maxf(0.5, minf(size.x / 1152.0, size.y / 648.0))


func _text(at: Vector2, text: String, points: float, tint: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, outline := 4) -> void:
    _later.append(_write.bind(at, text, maxi(8, roundi(points)), tint, align, width, outline))


func _write(at: Vector2, text: String, px: int, tint: Color, align: int, width: float, outline: int) -> void:
    if outline > 0:
        draw_string_outline(font, at, text, align, width, px, outline, Color(0.02, 0.04, 0.09, tint.a))
    draw_string(font, at, text, align, width, px, tint)


func _draw() -> void:
    if brawl == null:
        return
    hits.clear()
    var k := scale_now()
    _side(0, k)
    _side(1, k)
    _clock(k)
    if game.phase == game.Phase.BATTLE:
        var touch: bool = game.touching()
        if game.local_duel:
            var near := k * (1.0 if touch else 0.86)
            _buttons(0, Vector2(26, size.y - 22 * k), near, false)
            _buttons(1, Vector2(size.x - 26, size.y - 22 * k), near, true)
        elif not game.autoplay:
            _buttons(0, Vector2(size.x - 26, size.y - 22 * k), k * (1.25 if touch else 1.0), true)
            if not touch:
                _text(Vector2(24 * k, size.y - 24 * k), "WASD 移動　Esc 選單", 15 * k, Color(INK, 0.7))
    _numbers(k)
    if not _indices.is_empty():
        RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _indices, _points, _colors)
    for call in _later:
        call.call()
    _points.clear()
    _colors.clear()
    _indices.clear()
    _later.clear()


# ---- shapes ----

func _convex(points: PackedVector2Array, tint: Color) -> void:
    var base := _points.size()
    _points.append_array(points)
    for j in points.size():
        _colors.append(tint)
    for j in range(2, points.size()):
        _indices.append_array([base, base + j - 1, base + j])


# A line through the points with soft edges, `wide` pixels across.
func _stroke(points: PackedVector2Array, tint: Color, wide: float) -> void:
    var count := points.size()
    var loop := points[0].distance_to(points[count - 1]) < 0.01
    var base := _points.size()
    var clear := Color(tint, 0.0)
    var solid := maxf(0.0, wide * 0.5 - 0.5)
    for j in count:
        var before := points[j] - points[j - 1] if j > 0 else (points[0] - points[count - 2] if loop else points[1] - points[0])
        var after := points[j + 1] - points[j] if j < count - 1 else (points[1] - points[0] if loop else before)
        var side := before.normalized().orthogonal()
        var mitre := (side + after.normalized().orthogonal()).normalized()
        mitre /= maxf(0.5, mitre.dot(side))
        for offset in [solid + 1.0, solid, -solid, -solid - 1.0]:
            _points.append(points[j] + mitre * offset)
        _colors.append_array([clear, tint, tint, clear])
        if j > 0:
            var a := base + j * 4 - 4
            for q in 3:
                _indices.append_array([a + q, a + q + 1, a + q + 4, a + q + 1, a + q + 5, a + q + 4])


func _line(from: Vector2, to: Vector2, tint: Color, wide: float) -> void:
    _stroke(PackedVector2Array([from, to]), tint, wide)


func _arc(c: Vector2, r: float, from: float, to: float, steps: int, tint: Color, wide: float) -> void:
    if to - from < 0.001:
        return
    var points := PackedVector2Array()
    for j in steps:
        points.append(c + Vector2.from_angle(lerpf(from, to, float(j) / (steps - 1))) * r)
    _stroke(points, tint, wide)


func _circle(c: Vector2, r: float, tint: Color) -> void:
    var points := PackedVector2Array()
    for j in 32:
        points.append(c + Vector2.from_angle(TAU * j / 32) * r)
    _convex(points, tint)


func _box(box: Rect2, tint: Color) -> void:
    _convex(PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]), tint)


# x runs inwards from this side's edge of the screen.
func _point(i: int, x: float, y: float, k: float) -> Vector2:
    return Vector2(x * k if i == 0 else size.x - x * k, y * k)


func _shape(i: int, points: Array, k: float) -> PackedVector2Array:
    var out := PackedVector2Array()
    for p in points:
        out.append(_point(i, p.x, p.y, k))
    return out


func _slab(i: int, x0: float, x1: float, y0: float, y1: float, slant: float, tint: Color, k: float) -> void:
    if x1 - x0 > 0.2:
        _convex(_shape(i, [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1 - slant, y1), Vector2(x0 - slant, y1)], k), tint)


func _side(i: int, k: float) -> void:
    var s = brawl.sides[i]
    var team: Color = TEAM[i]
    _convex(_shape(i, [Vector2(20, 14), Vector2(512, 14), Vector2(486, 82), Vector2(20, 82)], k), DARK)
    _line(_point(i, 20, 82, k), _point(i, 486, 82, k), team, 3 * k)
    var frame := Rect2(_point(i, 28 if i == 0 else 88, 18, k), Vector2.ONE * 60 * k)
    _box(frame, Color(team, 0.16))
    _later.append(draw_texture_rect.bind(pictures[i], frame, false))
    _later.append(draw_rect.bind(frame, team, false, 2 * k))
    var share: float = s.hp / s.max_hp
    var align := HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_RIGHT
    var left := _point(i, 98 if i == 0 else 488, 32, k)
    _text(left, names[i], 16 * k, team, align, 390 * k)
    _text(left, "%d" % ceili(s.hp), 16 * k, INK, HORIZONTAL_ALIGNMENT_RIGHT if i == 0 else HORIZONTAL_ALIGNMENT_LEFT, 390 * k)
    var tint := Color("49c8ff") if share > 0.5 else (Color("ffc247") if share > 0.25 else Color("ff4f4f"))
    var step := 39.0
    for j in SEGMENTS:
        var x := 102.0 + step * j
        var filled := clampf(share * SEGMENTS - j, 0.0, 1.0)
        var trail := clampf(ghost[i] * SEGMENTS - j, 0.0, 1.0)
        _slab(i, x, x + step - 4, 39, 56, 5, Color("1d3350"), k)
        _slab(i, x, x + (step - 4) * trail, 39, 56, 5, Color(1, 1, 1, 0.6), k)
        _slab(i, x, x + (step - 4) * filled, 39, 56, 5, tint, k)
    var wide := 340.0
    _slab(i, 98, 98 + wide, 61, 69, 3, Color("33301c"), k)
    _slab(i, 98, 98 + wide * s.spin / 100.0, 61, 69, 3, Color("ffd34d") if s.spin > 25.0 else Color("ff7d3c"), k)
    _text(_point(i, 442 if i == 0 else 490, 71, k), "%d%%" % ceili(s.spin), 13 * k, Color("ffe49a"), align, 48 * k)
    _slab(i, 98, 98 + wide, 73, 78, 2, Color("251f38"), k)
    _slab(i, 98, 98 + wide * s.energy / 100.0, 73, 78, 2, Color("c79bff") if s.energy < 100.0 else Color.WHITE, k)


func _clock(k: float) -> void:
    var c := Vector2(size.x * 0.5, 46 * k)
    var shape := PackedVector2Array()
    for j in 7:
        shape.append(c + Vector2.from_angle(TAU * j / 6 + PI / 6) * 40 * k)
    _convex(shape.slice(0, 6), DARK)
    var left := maxi(0, ceili(brawl.TIME_LIMIT - brawl.time))
    var tint := Color("55ece5") if left > 10 else Color("ff6b5e")
    _stroke(shape, tint, 3 * k)
    _text(c + Vector2(-40, 11) * k, str(left), 31 * k, INK, HORIZONTAL_ALIGNMENT_CENTER, 80 * k)


# Items, dash and skills from the corner; `corner` is the row's outer end.
func _buttons(i: int, corner: Vector2, k: float, right: bool) -> void:
    var s = brawl.sides[i]
    var list := []
    for slot in 3:
        var skill: Dictionary = brawl.SKILLS[s.role][slot]
        list.append([skill.name, slot, s.cooldown[slot], skill.cd, game.Skills.COLORS[s.role], skill.kind])
    list.append(["衝刺", 4, s.dash_cd, brawl.DASH_CD, "49c8ff", "dash"])
    var gap := 78.0 * k
    var start := corner.x - gap * 3.5 if right else corner.x + gap * 0.5
    for j in 4:
        _button(i, Vector2(start + gap * j, corner.y - 42 * k), 29 * k, list[j], k)
    var ult: Dictionary = brawl.SKILLS[s.role][3]
    var up := corner.y - 142 * k
    _button(i, Vector2(start + gap * 3, up), 35 * k, [ult.name, 3, 100.0 - s.energy, 100.0, game.Skills.COLORS[s.role], "ultimate"], k)
    for j in 2:
        _button(i, Vector2(start + gap * (j + 1), up + 8 * k), 22 * k, [["修復", "補轉"][j] + " ×%d" % s.items[j], 5 + j,
            0.0 if s.items[j] > 0 else 1.0, 1.0, ["67f58c", "ffd34d"][j], ["mend", "spin"][j]], k)


func _button(i: int, c: Vector2, r: float, item: Array, k: float) -> void:
    hits.append({"at": c, "r": r, "key": CODES[i][item[1]]})
    var tint := Color(item[4])
    var wait: float = item[2]
    var is_ready := wait <= 0.0001
    _circle(c, r, DARK)
    if is_ready:
        _circle(c, r - 3 * k, Color(tint, 0.22))
    _icon(c, r * 0.55, item[5], tint if is_ready else Color(tint, 0.3))
    _arc(c, r, 0, TAU, 40, Color(tint, 0.3), 3 * k)
    _arc(c, r, -PI / 2, -PI / 2 + TAU * clampf(1.0 - wait / item[3], 0.0, 1.0), 40, tint, 3.5 * k)
    if not is_ready and item[5] not in ["mend", "ultimate"] and item[3] > 1.0:
        _text(c + Vector2(-r, 7 * k), "%.1f" % wait, 19 * k, INK, HORIZONTAL_ALIGNMENT_CENTER, r * 2)
    elif not is_ready and item[5] == "ultimate":
        _text(c + Vector2(-r, 7 * k), "%d%%" % floori(maxf(0.0, 100.0 - wait)), 18 * k, INK, HORIZONTAL_ALIGNMENT_CENTER, r * 2)
    _text(c + Vector2(-46 * k, r + 15 * k), item[0], 13 * k, INK if is_ready else Color(INK, 0.6), HORIZONTAL_ALIGNMENT_CENTER, 92 * k)
    if game.touching():
        return
    var cap_text: String = KEYS[i][item[1]]
    var wide := font.get_string_size(cap_text, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(8, roundi(12 * k))).x + 9 * k
    var cap := Rect2(c + Vector2(r * 0.72 - wide * 0.5, -r - 5 * k), Vector2(wide, 17 * k))
    _box(cap, Color("e9f2fb"))
    _text(cap.position + Vector2(0, 13 * k), cap_text, 12 * k, Color("0a1730"), HORIZONTAL_ALIGNMENT_CENTER, wide, 0)


func _icon(c: Vector2, r: float, kind: String, tint: Color) -> void:
    var w := maxf(1.5, r * 0.17)
    match kind:
        "bolt":
            _line(c + Vector2(-r, r) * 0.8, c + Vector2(r, -r) * 0.3, tint, w)
            _circle(c + Vector2(r, -r) * 0.45, r * 0.36, tint)
        "pull":
            for j in 3:
                _arc(c, r * (0.35 + 0.3 * j), j * 1.6, j * 1.6 + 4.2, 20, tint, w)
        "zone":
            _circle(c, r * 0.4, Color(tint, tint.a * 0.6))
            _arc(c, r * 0.95, 0, TAU, 28, tint, w)
        "blast", "ultimate":
            for j in 8:
                var d := Vector2.from_angle(TAU * j / 8)
                _line(c + d * r * 0.42, c + d * r * (1.05 if j % 2 == 0 else 0.75), tint, w)
            _circle(c, r * 0.28, tint)
        "shield":
            _convex(PackedVector2Array([c + Vector2(0, -r), c + Vector2(r * 0.8, -r * 0.6), c + Vector2(r * 0.65, r * 0.35),
                c + Vector2(0, r), c + Vector2(-r * 0.65, r * 0.35), c + Vector2(-r * 0.8, -r * 0.6)]), tint)
        "charge", "dash":
            for j in 2:
                var x := (j - 0.7) * r * 0.75
                _stroke(PackedVector2Array([c + Vector2(x - r * 0.3, -r * 0.7), c + Vector2(x + r * 0.45, 0), c + Vector2(x - r * 0.3, r * 0.7)]), tint, w * 1.3)
        "mend":
            _line(c + Vector2(-r, 0) * 0.8, c + Vector2(r, 0) * 0.8, tint, w * 2.2)
            _line(c + Vector2(0, -r) * 0.8, c + Vector2(0, r) * 0.8, tint, w * 2.2)
        "spin":
            _arc(c, r * 0.75, 0.5, TAU - 0.5, 24, tint, w * 1.2)
            var tip := c + Vector2.from_angle(0.5) * r * 0.75
            _convex(PackedVector2Array([tip + Vector2(-r * 0.4, 0), tip + Vector2(r * 0.35, r * 0.1), tip + Vector2(r * 0.05, -r * 0.55)]), tint)


func _numbers(k: float) -> void:
    var lens: Camera3D = game.camera
    for n in brawl.numbers:
        if lens.is_position_behind(n.at):
            continue
        var u: float = n.age / 0.9
        var at: Vector2 = lens.unproject_position(n.at) + Vector2((-26.0 if n.side == 0 else 26.0) * k, -46 * k * (1.0 - pow(1.0 - u, 2)))
        var points: float = (17.0 if n.small else 22.0 + minf(16.0, n.amount / 60.0)) * (1.0 + 0.5 * maxf(0.0, 1.0 - u * 7.0)) * k
        var mark := "+" if n.tint == Color("67f58c") else ""
        _text(at + Vector2(-80 * k, 0), mark + str(maxi(1, roundi(n.amount))), points, Color(n.tint, 1.0 - smoothstep(0.6, 1.0, u)),
            HORIZONTAL_ALIGNMENT_CENTER, 160 * k, 6)
