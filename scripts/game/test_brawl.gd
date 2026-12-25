extends SceneTree

# M9.0: the real-time brawl through the real menu, keys and physics.

var failures := 0
var game

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)

func _initialize() -> void:
    change_scene_to_file.call_deferred("res://scenes/game/battle.tscn")
    scene_changed.connect(run, CONNECT_ONE_SHOT)

func key(code: Key, down: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = down
    root.push_input(event)

func tap(code: Key) -> void:
    key(code, true)
    key(code, false)

func hold(code: Key, down: bool) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = down
    Input.parse_input_event(event)
    Input.flush_buffered_events()

func frames(n: int) -> void:
    for i in n:
        await process_frame

# From the aim phase into a running battle whose CPU stands still.
func fight() -> void:
    tap(KEY_SPACE)
    if game.local_duel:
        tap(KEY_ENTER)
    for i in 10:
        await process_frame
        if not game.pending_launch:
            break
    for s in game.brawl.sides:
        s.bot = false
    for frame in 40:
        await process_frame

func run() -> void:
    game = current_scene
    var menu = game.menu
    await frames(4)
    for size in [Vector2i(960, 540), Vector2i(1152, 648), Vector2i(1920, 1080)]:
        root.size = size
        await frames(2)
        check(menu.resume.get_parent().get_global_rect().end.y <= size.y, "menu fits %s" % size)
    root.size = Vector2i(960, 540)
    check(menu.mode == 2 and menu.modes[2].button_pressed and menu.modes[2].get_index() == 0, "opens on the brawl")
    menu.help.pressed.emit()
    await frames(2)
    check(menu.back.get_global_rect().end.y <= 520, "guide fits without scrolling")
    menu.back.pressed.emit()
    # The cup and the career keep the four-point rules.
    menu.opponents[2].pressed.emit()
    check(menu.mode == 0 and menu.modes[2].disabled, "cup keeps its rules")
    menu.opponents[0].pressed.emit()
    menu.modes[2].pressed.emit()
    menu.start.pressed.emit()
    await process_frame
    check(game.brawling and not game.league and game.brawl == null and game.hud.visible, "aim phase")

    await fight()
    var b = game.brawl
    check(b != null and game.brawl_hud.visible and not game.hud.visible, "battle display")
    check(not game._gauges[game.player].panel.visible, "aim panels hidden")
    var me = b.sides[0]
    var foe = b.sides[1]

    # Steering: each key moves the top its way on screen.
    # The rival waits at the far edge, out of the way.
    foe.wish = Vector3(-0.7, 0, 0.7)
    await frames(40)
    for entry in [[KEY_S, Vector2.DOWN], [KEY_D, Vector2.RIGHT], [KEY_A, Vector2.LEFT], [KEY_W, Vector2.UP], [KEY_RIGHT, Vector2.RIGHT]]:
        hold(entry[0], true)
        await frames(10)
        var v: Vector3 = game.camera.global_basis.inverse() * game.player.linear_velocity   # y up, x right on screen
        check(Vector2(v.x, -v.y / sin(atan2(0.30, 0.26))).dot(entry[1]) > 0.25, "steer %s" % entry[1])
        hold(entry[0], false)
    await frames(20)
    check(b.flat(game.player.linear_velocity).length() < 0.15, "stops without keys")

    # Dash: faster than cruising, costs spin, then cools down.
    var spin: float = me.spin
    tap(KEY_SPACE)
    await frames(6)
    check(b.flat(me.before).length() > b.CRUISE * 1.3 or me.stagger > 0.0, "dash speed")
    check(me.spin < spin - b.DASH_SPIN and me.dash_cd > 0.0, "dash cost")
    check(not b.act(game, 0, "dash"), "dash cooldown")

    # Items: one each, never wasted on a full gauge.
    me.hp = me.max_hp
    tap(KEY_Q)
    check(me.items[0] == 1, "full armour keeps the item")
    me.hp = me.max_hp * 0.5
    tap(KEY_Q)
    tap(KEY_Q)
    check(me.items[0] == 0 and is_equal_approx(me.hp, me.max_hp * (0.5 + b.MEND)), "repair once")
    me.spin = 40.0
    tap(KEY_E)
    check(me.items[1] == 0 and me.spin > 60.0, "respin")

    # R and N cannot restart a live fight; the ultimate needs full energy.
    me.energy = 10.0
    tap(KEY_R)
    tap(KEY_N)
    tap(KEY_G)
    check(game.brawl == b and game.phase == game.Phase.BATTLE and game.studio == null and me.energy >= 10.0, "no accidental restart")

    # Pausing stops the clock.
    tap(KEY_ESCAPE)
    var clock: float = b.time
    await frames(20)
    check(paused and b.time == clock, "paused")
    tap(KEY_ESCAPE)
    await frames(2)
    check(not paused and b.time > clock, "resumed")

    # Every skill of every type goes off, respects its cooldown and is drawn.
    for role in 4:
        me.role = role
        for slot in 4:
            me.cooldown[slot] = 0.0
            me.energy = 100.0
            foe.hp = foe.max_hp
            var action := [KEY_1, KEY_2, KEY_3, KEY_R][slot] as Key
            var drawn: int = game.brawl_art.zones.size() + game.brawl_art.bolts.size() + game.brawl_art.flashes.size()
            tap(action)
            var skill: Dictionary = b.SKILLS[role][slot]
            check(not b.ready(0, slot), "%s used" % skill.name)
            if skill.kind in ["bolt", "zone", "blast", "pull", "spin"]:
                check(game.brawl_art.zones.size() + game.brawl_art.bolts.size() + game.brawl_art.flashes.size() > drawn, "%s drawn" % skill.name)
            await frames(3)
    check(not game.skill_screen.is_empty(), "ultimate screen art")
    b.zones.clear()
    b.bolts.clear()

    # Armour, shield and the numbers over the tops.
    foe.shield = 0.0
    foe.hp = foe.max_hp
    b.hurt(1, 1000.0, 0)
    var plain: float = foe.max_hp - foe.hp
    foe.shield = 1.0
    foe.hp = foe.max_hp
    b.hurt(1, 1000.0, 0)
    check(plain > 0.0 and is_equal_approx((foe.max_hp - foe.hp) / plain, 0.3), "shield")
    check(not b.numbers.is_empty(), "damage numbers")
    foe.shield = 0.0

    # Knockout: the top comes apart, the result says so, R starts afresh.
    foe.hp = 1.0
    b.hurt(1, 5000.0, 0)
    await frames(2)
    check(game.phase == game.Phase.RESULT and game.judge.reason == "ko" and game.judge.winner == 1, "knockout")
    check("擊破" in game.result_label.text and "造成傷害" in game.result_detail.text and game.debris.size() == 1, "knockout result")
    await frames(5)
    tap(KEY_R)
    check(game.phase == game.Phase.AIM and game.brawl == null and game.brawl_art == null and game.brawl_hud == null, "next battle is clean")

    # Out of spin, and the clock: the larger armour share wins.
    await fight()
    game.brawl.sides[0].spin = 0.0
    await frames(2)
    check(game.judge.reason == "spin_out" and game.judge.winner == 2, "spin out")
    tap(KEY_R)
    await fight()
    game.brawl.sides[1].hp *= 0.5
    game.brawl.time = game.brawl.TIME_LIMIT
    await frames(2)
    check(game.judge.reason == "time_limit" and game.judge.winner == 1, "time limit")

    # Two players on one keyboard.
    tap(KEY_ESCAPE)
    menu.opponents[1].pressed.emit()
    menu.start.pressed.emit()
    await process_frame
    await fight()
    check(game.local_duel and game.brawling, "duel brawl")
    hold(KEY_UP, true)
    await frames(12)
    check(game.cpu.linear_velocity.z > 0.1 and absf(game.brawl.sides[0].wish.z) < 0.01, "P2 steers only P2")
    hold(KEY_UP, false)
    tap(KEY_ENTER)
    tap(KEY_J)
    check(game.brawl.sides[1].dash_cd > 0.0 and game.brawl.sides[1].cooldown[0] > 0.0 and game.brawl.sides[0].cooldown[0] == 0.0, "P2 actions")

    # The old rules are untouched: no brawl state in a four-point match.
    tap(KEY_ESCAPE)
    menu.opponents[0].pressed.emit()
    menu.modes[0].pressed.emit()
    menu.start.pressed.emit()
    tap(KEY_SPACE)
    await frames(4)
    check(game.league and game.brawl == null and game.hud.visible, "four-point match")
    print("Brawl failures: ", failures)
    quit(int(failures > 0))
