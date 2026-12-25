extends Control

# The launch power as an upright bar between the two tops, there from the start
# of the round and filling from the bottom. Two players get one each.

const TINT := [Color("ffdf2e"), Color("ff765a")]   # as the arrowheads
const TALL := 132.0
const WIDE := 20.0

var game
var _drawn := []


func setup(owner_game) -> void:
    game = owner_game
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func power(i: int) -> float:
    var busy: bool = game._busy(game.player if i == 0 else game.cpu)
    return (game.charge if i == 0 else game.p2_charge) if busy else 0.0


func box(i: int) -> Rect2:
    var x := size.x * 0.5
    if game.local_duel:
        x += -22.0 if i == 0 else 22.0
    return Rect2(x - WIDE * 0.5, size.y * 0.42 - TALL * 0.5, WIDE, TALL)


func _process(_delta: float) -> void:
    visible = game.phase == game.Phase.AIM and not game.autoplay
    var state := [power(0), power(1), game.local_duel, size]
    if visible and state != _drawn:
        _drawn = state
        queue_redraw()


func _draw() -> void:
    for i in (2 if game.local_duel else 1):
        var frame := box(i)
        draw_rect(frame.grow(4.0), Color("081428e8"))
        var fill := frame.size.y * power(i)
        draw_rect(Rect2(frame.position.x, frame.end.y - fill, frame.size.x, fill), TINT[i])
        for j in range(1, 4):
            var y := frame.end.y - frame.size.y * j / 4.0
            draw_line(Vector2(frame.position.x, y), Vector2(frame.end.x, y), Color(1, 1, 1, 0.35), 2.0)
        draw_rect(frame.grow(4.0), Color(TINT[i], 0.9), false, 2.0)
