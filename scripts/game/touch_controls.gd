extends Control

# Touch play. Buttons send the same key events the keyboard would, so every
# mode, the result and the replay work unchanged; the stick and the aim are
# analogue. Shown from the first touch until a real key is pressed.

const Replay := preload("res://scripts/game/replay.gd")
const SENDER := 7701             # marks our own key events
const REACH := 70.0              # stick travel, viewport pixels
const DEAD := 0.12
const TEAM := [Color("42edff"), Color("ff765a")]
const INK := Color("e8f4ff")

var game
var on := false
var stick: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _fingers := {}               # index -> {kind, key, side, from, at}
var _items: Array[Dictionary] = []
var _drawn := ""
var _font: Font


func setup(owner_game) -> void:
    game = owner_game
    process_mode = Node.PROCESS_MODE_ALWAYS
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    _font = get_theme_default_font()
    on = DisplayServer.is_touchscreen_available()


func _replay() -> Node:
    for node in game.get_children():
        if node is Replay and not node.is_queued_for_deletion():
            return node
    return null


func _add(at: Vector2, label: String, key: Key, wide := 104.0, tint := TEAM[0], radius := 0.0) -> void:
    _items.append({"at": at, "label": label, "key": key, "tint": tint, "r": radius,
        "half": Vector2.ONE * radius if radius > 0.0 else Vector2(wide, 48.0) * 0.5})


func _row(y: float, list: Array) -> void:
    var gap := 10.0
    var total := -gap
    for item in list:
        total += item[2] + gap
    var x := (size.x - total) * 0.5
    for item in list:
        _add(Vector2(x + item[2] * 0.5, y), item[0], item[1], item[2])
        x += item[2] + gap


# What can be tapped now; the brawl's own buttons are drawn by its HUD.
func _layout() -> void:
    _items.clear()
    if not on or game.autoplay or game.studio != null or (game.menu and game.menu.visible):
        return
    var c := size.x * 0.5
    var replay := _replay()
    if replay:
        var list := [["暫停" if not replay.stopped else "繼續", KEY_SPACE, 104.0], ["倒退", KEY_LEFT, 104.0], ["快轉", KEY_RIGHT, 104.0], ["鏡頭", KEY_C, 104.0]]
        if replay.peak >= 0:
            list.append(["最強碰撞", KEY_H, 130.0])
        list.append(["返回", KEY_ESCAPE, 104.0])
        _row(size.y - 104.0, list)
        return
    if game.cup and game.cup.visible:
        _row(size.y - 124.0, [["返回主選單" if game.cup.champion >= 0 else "進入比賽", KEY_R, 150.0], ["選單", KEY_ESCAPE, 104.0]])
        return
    var top: float = 44.0 if game.phase == game.Phase.AIM or not game.brawling else 122.0
    _add(Vector2(size.x - 68.0, top), "選單", KEY_ESCAPE)
    if game.phase == game.Phase.RESULT:
        var done: bool = game.league and game.circuit.complete()
        var next := "下一局" if not done else ("生涯選單" if game.career else ("對戰表" if game.cup else "新比賽"))
        var list := [[next, KEY_R, 130.0]]
        if game.tape.size() >= 4:
            list.append(["重播", KEY_P, 104.0])
            if game.peak_time >= 0:
                list.append(["最強碰撞", KEY_H, 130.0])
            if not game.highlight_saved:
                list.append(["儲存片段", KEY_J, 130.0])
        _row(size.y - 40.0, list)
    elif game.phase == game.Phase.AIM:
        if game.local_duel:
            for i in 2:
                if not game.locked[i]:
                    _add(Vector2(c - 66.0 + 132.0 * i, size.y - 74.0), "P%d 蓄力" % (i + 1), [KEY_SPACE, KEY_ENTER][i], 0.0, TEAM[i], 56.0)
        else:
            _add(Vector2(c, size.y - 82.0), "按住蓄力", KEY_SPACE, 0.0, TEAM[0], 64.0)
        if not game.brawling:
            _skills(size.y - 244.0)
            for i in (2 if game.local_duel else 1):
                var x := c + (0.0 if not game.local_duel else -66.0 + 132.0 * i)
                var wide := 60.0 if game.local_duel else 104.0
                _add(Vector2(x - wide * 0.52, size.y - 188.0), "轉速－" if wide > 80.0 else "－", [KEY_S, KEY_DOWN][i], wide, TEAM[i])
                _add(Vector2(x + wide * 0.52, size.y - 188.0), "轉速＋" if wide > 80.0 else "＋", [KEY_W, KEY_UP][i], wide, TEAM[i])


    elif not game.brawling:
        _skills(size.y - 40.0)


# The league's and the classic round's one skill each, booked or taken back.
func _skills(y: float) -> void:
    for i in (2 if game.local_duel else 1):
        if not game.skills.used[i]:
            var name := "取消技能" if game.skills.armed[i] else "預約技能"
            _add(Vector2(size.x * 0.5 + (0.0 if not game.local_duel else -66.0 + 132.0 * i), y), name, [KEY_Z, KEY_O][i], 122.0, TEAM[i])


func _send(key: Key, down: bool) -> void:
    if down:
        get_viewport().gui_release_focus()   # Space or Enter must not press a focused button
    var event := InputEventKey.new()
    event.device = SENDER
    event.keycode = key
    event.pressed = down
    Input.parse_input_event(event)


func release_all() -> void:
    for index in _fingers.keys():
        _lift(index)


func _lift(index: int) -> void:
    if not _fingers.has(index):
        return
    var finger: Dictionary = _fingers[index]
    _fingers.erase(index)
    if finger.kind == "key":
        _send(finger.key, false)
    elif finger.kind == "stick":
        stick[finger.side] = Vector2.ZERO


func _input(event: InputEvent) -> void:
    if event is InputEventKey:
        if event.pressed and event.device != SENDER and on:
            on = false
            release_all()
        return
    if event is InputEventScreenTouch:
        if event.pressed:
            on = true
            _layout()
            if _touch(event.index, event.position):
                get_viewport().set_input_as_handled()
        elif _fingers.has(event.index):
            _lift(event.index)
            get_viewport().set_input_as_handled()
    elif event is InputEventScreenDrag and _fingers.has(event.index):
        _move(_fingers[event.index], event.position)
        get_viewport().set_input_as_handled()


func _touch(index: int, at: Vector2) -> bool:
    _lift(index)
    for item in _items:
        var off: Vector2 = (at - item.at).abs() - item.half
        if at.distance_to(item.at) < item.r + 10.0 if item.r > 0.0 else maxf(off.x, off.y) < 6.0:
            return _press(index, item.key, at)
    if _items.is_empty() or _replay() or (game.cup and game.cup.visible):
        return false
    var side := int(game.local_duel and at.x > size.x * 0.5)
    if game.phase == game.Phase.BATTLE and game.brawl_hud:
        var best := {}
        for hit in game.brawl_hud.hits:
            var share: float = at.distance_to(hit.at) / (hit.r * 1.3)
            if share < 1.0 and (best.is_empty() or share < best.share):
                best = {"share": share, "key": hit.key}
        if not best.is_empty():
            return _press(index, best.key, at)
        if game.local_duel or at.x < size.x * 0.55:
            return _hold(index, "stick", side, at)
    elif game.phase == game.Phase.AIM and (at.y < size.y - 285.0 or absf(at.x - size.x * 0.5) < 125.0):
        return _hold(index, "aim", side, at)
    return false


func _press(index: int, key: Key, at: Vector2) -> bool:
    _fingers[index] = {"kind": "key", "key": key, "from": at, "at": at, "side": 0}
    _send(key, true)
    return true


func _hold(index: int, kind: String, side: int, at: Vector2) -> bool:
    for finger in _fingers.values():
        if finger.kind == kind and finger.side == side:
            return false   # one finger steers
    _fingers[index] = {"kind": kind, "key": 0, "side": side, "from": at, "at": at}
    return true


func _move(finger: Dictionary, at: Vector2) -> void:
    finger.at = at
    var pull: Vector2 = at - finger.from
    if finger.kind == "stick":
        if pull.length() > REACH:   # the base follows a finger that runs away
            finger.from = at - pull.limit_length(REACH)
            pull = at - finger.from
        stick[finger.side] = pull / REACH if pull.length() > REACH * DEAD else Vector2.ZERO
    elif finger.kind == "aim" and pull.length() > 18.0 and game.phase == game.Phase.AIM and not game.locked[finger.side]:
        var angle := fposmod(rad_to_deg(atan2(pull.y, -pull.x)), 360.0)   # screen right is -x
        if finger.side == 0:
            game.aim_deg = angle
        else:
            game.cpu_aim_deg = angle


func _process(_delta: float) -> void:
    _layout()
    for index in _fingers.keys():   # a stick or aim does not outlive its phase
        var kind: String = _fingers[index].kind
        if (kind == "stick" and game.phase != game.Phase.BATTLE) or (kind == "aim" and game.phase != game.Phase.AIM) \
                or (kind != "key" and _items.is_empty()):
            _lift(index)
    var state := "%s%s%s%s" % [_items, _fingers, size, [game.charge, game.p2_charge] if game.charging or game.p2_charging else []]
    if state != _drawn:
        _drawn = state
        queue_redraw()


func _held(key: Key) -> bool:
    for finger in _fingers.values():
        if finger.kind == "key" and finger.key == key:
            return true
    return false


func _draw() -> void:
    for item in _items:
        var held := _held(item.key)
        if item.r > 0.0:
            var power: float = game.p2_charge if item.key == KEY_ENTER else game.charge
            draw_circle(item.at, item.r, Color("081428e8"))
            draw_circle(item.at, item.r - 6.0, Color(item.tint, 0.45 if held else 0.2))
            draw_arc(item.at, item.r, 0.0, TAU, 48, Color(item.tint, 0.4), 5.0, true)
            if held:
                draw_arc(item.at, item.r, -PI / 2, -PI / 2 + TAU * power, 48, item.tint, 7.0, true)
        else:
            var box := StyleBoxFlat.new()
            box.bg_color = Color(item.tint.darkened(0.55), 0.95) if held else Color("0b1c33e0")
            box.border_color = Color(item.tint, 0.75)
            box.set_border_width_all(2)
            box.set_corner_radius_all(12)
            draw_style_box(box, Rect2(item.at - item.half, item.half * 2.0))
        draw_string(_font, item.at + Vector2(-item.half.x, 7.0), item.label, HORIZONTAL_ALIGNMENT_CENTER, item.half.x * 2.0, 20, INK)
    if _items.is_empty() or _replay():
        return
    var resting: bool = game.brawling and game.phase == game.Phase.BATTLE and not game.local_duel
    for finger in _fingers.values():
        if finger.kind == "stick":
            resting = false
            _pad(finger.from, finger.from + (finger.at - finger.from).limit_length(REACH), TEAM[finger.side], 1.0)
        elif finger.kind == "aim":
            draw_line(finger.from, finger.at, Color(TEAM[finger.side], 0.7), 4.0, true)
            draw_circle(finger.at, 12.0, Color(TEAM[finger.side], 0.5))
    if resting:
        var home := Vector2(150.0, size.y - 140.0)
        _pad(home, home, TEAM[0], 0.5)
        draw_string(_font, home + Vector2(-60.0, REACH + 32.0), "移動", HORIZONTAL_ALIGNMENT_CENTER, 120.0, 16, Color(INK, 0.7))


func _pad(base: Vector2, knob: Vector2, tint: Color, strength: float) -> void:
    draw_circle(base, REACH, Color(0.03, 0.08, 0.16, 0.45 * strength))
    draw_arc(base, REACH, 0.0, TAU, 48, Color(tint, 0.7 * strength), 3.0, true)
    draw_circle(knob, 30.0, Color(tint, 0.55 * strength))
