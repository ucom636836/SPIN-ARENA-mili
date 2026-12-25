extends ColorRect

const NAMES := ["你", "逐風", "岩盾", "流星", "霜羽", "赤牙", "夜航", "金曜"]
const TYPES := [0, 3, 1, 2, 3, 2, 0, 1]
const AIM := [1.0, 1.1, 0.75, 0.54, 0.9, 0.48, 0.8, 0.6]
const POWER := [1.0, 0.84, 0.78, 1.17, 0.72, 1.26, 1.0, 0.93]
const RPM := [0, 100, 0, -100, 300, 0, 200, 250]
const STAGES := ["八強", "四強", "決賽"]
var rng := RandomNumberGenerator.new()
var entrants := [0, 1, 2, 3, 4, 5, 6, 7]
var history: Array[String] = []
var champion := -1
var stage := 0
var board := Label.new()
var banner := Label.new()
var hint := Label.new()
var elapsed := 0.0

func _ready() -> void:
    color = Color("071329f9")
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    for label in [banner, board, hint]:
        add_child(label)
        label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    banner.anchor_bottom = 0.22
    banner.add_theme_font_size_override("font_size", 30)
    banner.modulate = Color("ffda78")
    board.anchor_top = 0.21
    board.anchor_bottom = 0.80
    board.add_theme_font_size_override("font_size", 19)
    hint.anchor_top = 0.81
    hint.modulate = Color("63eee1")
    hint.add_theme_font_size_override("font_size", 17)
    # The text is left-aligned in a block as wide as its longest line, centred on the screen.
    for label in [board, hint]:
        label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
        label.anchor_left = 0.5
        label.anchor_right = 0.5
        label.grow_horizontal = Control.GROW_DIRECTION_BOTH
    hide()

var touch_play := false   # the board shows no key hints

func begin(seed_value: int) -> void:
    rng.seed = seed_value
    for i in range(7, 1, -1):
        var j := rng.randi_range(1, i)
        var swap: int = entrants[i]
        entrants[i] = entrants[j]
        entrants[j] = swap
    present()

func present() -> void:
    var lines := history.duplicate()
    if champion < 0:
        banner.text = "SPIN CUP    /    " + STAGES[stage]
        for i in range(0, entrants.size(), 2):
            lines.append("%s    %s   vs   %s" % [STAGES[stage], NAMES[entrants[i]], NAMES[entrants[i+1]]])
        hint.text = ("" if touch_play else "R 進入搶四分賽    ·    Esc 選單\n") + "其他場次依電腦實力隨機模擬"
    else:
        banner.text = "冠軍    " + NAMES[champion]
        hint.text = ("" if touch_play else "R 返回主選單    ·    ") + "電腦間場次為模擬結果"
    board.text = "\n".join(lines)
    for label in [board, hint]:   # one width for both, so they share the left edge
        label.custom_minimum_size.x = 0
    var width := maxf(board.get_minimum_size().x, hint.get_minimum_size().x)
    for label in [board, hint]:
        label.custom_minimum_size.x = width
        label.offset_left = -width * 0.5
        label.offset_right = width * 0.5
    elapsed = 0
    show()

func settle(score: Vector2i) -> void:
    if champion >= 0 or visible or maxi(score.x, score.y) < 4:
        return
    while entrants.size() > 1:
        var winners := []
        for i in range(0, entrants.size(), 2):
            var a: int = entrants[i]
            var b: int = entrants[i+1]
            var result := score
            if a != 0:
                var chance := 0.5 + (a - b) * 0.035
                result = Vector2i.ZERO
                while maxi(result.x, result.y) < 4:
                    result[0 if rng.randf() < chance else 1] += 1
            var winner := a if result.x > result.y else b
            winners.append(winner)
            history.append("%s    %s  %d : %d  %s    →    %s%s" % [STAGES[stage],
                NAMES[a], result.x, result.y, NAMES[b], NAMES[winner], "  (模擬)" if a else ""])
        entrants = winners
        stage += 1
        if entrants.size() == 1:
            champion = entrants[0]
        if entrants[0] == 0:
            break
    present()

func _process(delta: float) -> void:
    if visible and champion >= 0:
        elapsed += delta
        queue_redraw()

func _draw() -> void:
    if champion < 0:
        return
    var gold := Color("ffca57")
    var center := Vector2(size.x * 0.5 - 166, size.y * 0.11)
    center.y -= 80 * pow(maxf(0, 1 - elapsed * 1.8), 2)
    draw_set_transform(center, 0, Vector2.ONE)
    for side in [-1, 1]:
        draw_arc(Vector2(side * 17, -8), 12, 0, TAU, 24, gold, 4, true)
    draw_colored_polygon(PackedVector2Array([Vector2(-22,-23),Vector2(22,-23),Vector2(12,4),Vector2(0,12),Vector2(-12,4)]), gold)
    draw_rect(Rect2(-3, 8, 6, 12), gold)
    draw_rect(Rect2(-16, 19, 32, 5), gold)
    for i in 66:
        var x := fmod(i * 117.3, size.x * 0.21)
        if i % 2:
            x = size.x - x
        var y := fmod(i * 73 + elapsed * (90 + i), size.y)
        draw_set_transform(Vector2(x, y), elapsed * 3 + i)
        draw_rect(Rect2(-3,-5,6,10), [gold, Color("52efe1"), Color("ff7766")][i % 3])
