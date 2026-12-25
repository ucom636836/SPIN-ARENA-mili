extends SceneTree

# Touch play through the real menu, match and physics: aim by dragging, hold
# to charge, steer with one finger while another taps, then the result.

var failures := 0
var game

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)

func _initialize() -> void:
    change_scene_to_file.call_deferred("res://scenes/game/battle.tscn")
    scene_changed.connect(run, CONNECT_ONE_SHOT)

func frames(n: int) -> void:
    for i in n:
        await process_frame

func finger(index: int, at: Vector2, down: bool) -> void:
    var event := InputEventScreenTouch.new()
    event.index = index
    event.position = at
    event.pressed = down
    root.push_input(event)
    Input.flush_buffered_events()

func drag(index: int, at: Vector2) -> void:
    var event := InputEventScreenDrag.new()
    event.index = index
    event.position = at
    root.push_input(event)

func at_of(key: Key) -> Vector2:
    for item in game.touch._items:
        if item.key == key:
            return item.at
    return Vector2.INF

func hud_at(key: Key) -> Vector2:
    for hit in game.brawl_hud.hits:
        if hit.key == key:
            return hit.at
    return Vector2.INF

func tap(at: Vector2) -> void:
    finger(0, at, true)
    await frames(2)
    finger(0, at, false)
    await frames(2)

func launch() -> void:
    var spot := at_of(KEY_SPACE)
    check(spot != Vector2.INF, "a launch button while aiming")
    finger(0, spot, true)
    await frames(20)
    check(game.charging, "holding charges")
    var bar: Rect2 = game.charge_gauge.box(0)
    check(bar.size.y > bar.size.x * 4.0 and game.charge_gauge.power(0) == game.charge and game.charge > 0.0, "the upright bar shows the power")
    check(absf(bar.get_center().x - 576.0) < 1.0 and bar.end.y < 370.0, "it stands between the tops, clear of the buttons")
    finger(0, spot + Vector2(300, -200), false)
    await frames(2)
    check(game.phase == game.Phase.BATTLE, "letting go launches, also off the button")

func run() -> void:
    root.size = Vector2i(1152, 648)   # headless windows start at 64 x 64
    game = current_scene
    await frames(5)
    check(game.touch != null and not game.touch.on, "hidden until the first touch")
    game.menu.started.emit(false, 0)
    game.brawling = true
    game._new_battle()
    if game.menu.visible:
        game._resume_match()
        game.menu.hide()
        paused = false
    await frames(3)
    finger(0, Vector2(300, 200), true)
    await frames(2)
    check(game.touch.on and game.touching(), "the first touch shows the controls")
    drag(0, Vector2(300, 120))
    check(absf(game.aim_deg - 270.0) < 0.5, "dragging up aims away from the camera")
    drag(0, Vector2(400, 200))
    check(absf(game.aim_deg - 180.0) < 0.5, "dragging right aims right")
    finger(0, Vector2(400, 200), false)
    var lens: Camera3D = game.camera
    check(lens.unproject_position(game.player.global_position).x < lens.unproject_position(game.cpu.global_position).x,
        "the player stands on the left, like their panel")
    var from := lens.unproject_position(Vector3.ZERO)
    check(lens.unproject_position(Vector3(cos(deg_to_rad(game.aim_deg)), 0.0, -sin(deg_to_rad(game.aim_deg))) * 0.05).x > from.x + 5.0,
        "a drag to the right points right on screen")
    check(not game.hud.text.contains("空白鍵"), "no key names on a touch screen")
    await launch()
    for i in 600:
        if not game.pending_launch and game.brawl_hud and not game.brawl_hud.hits.is_empty():
            break
        await process_frame
    await frames(30)
    finger(1, Vector2(150, 400), true)
    drag(1, Vector2(220, 400))
    await frames(3)
    check(game.brawl.sides[0].wish.x < -0.95, "the stick steers right")
    var dash := hud_at(KEY_SPACE)
    if dash == Vector2.INF:   # headless runs do not draw
        game.brawl_hud.hits.append({"at": Vector2(1050, 550), "r": 36.0, "key": KEY_SPACE})
        dash = Vector2(1050, 550)
    finger(2, dash, true)
    await frames(2)
    check(game.brawl.sides[0].dash_cd > 0.0, "a second finger dashes")
    check(game.brawl.sides[0].wish.x < -0.95, "the stick holds meanwhile")
    finger(2, dash, false)
    drag(1, Vector2(150, 300))
    await frames(2)
    check(game.brawl.sides[0].wish.z > 0.7, "the stick steers up")
    finger(1, Vector2(150, 300), false)
    await frames(2)
    check(game.brawl.sides[0].wish == Vector3.ZERO, "letting go stops steering")
    game.brawl.sides[1].hp = 0.0
    for i in 1200:
        if game.phase == game.Phase.RESULT:
            break
        await process_frame
    await frames(5)
    check(game.phase == game.Phase.RESULT and at_of(KEY_R) != Vector2.INF, "the result offers the next round")
    check(not game.result_detail.text.contains("按 R"), "the result names no keys")
    await tap(at_of(KEY_P))
    check(game.touch._replay() != null, "the replay opens")
    await tap(at_of(KEY_SPACE))
    check(game.touch._replay().stopped, "and pauses")
    await tap(at_of(KEY_ESCAPE))
    await frames(3)
    check(game.touch._replay() == null, "and closes")
    await tap(at_of(KEY_R))
    check(game.phase == game.Phase.AIM, "the next round starts")
    await tap(at_of(KEY_ESCAPE))
    check(game.menu.visible and game.touch._items.is_empty(), "the menu opens and hides the controls")
    game.menu.resumed.emit()
    game.menu.hide()
    paused = false
    # Two players on one screen, each with a finger.
    game.brawling = false
    game.local_duel = true
    game._new_battle()
    await frames(3)
    finger(0, Vector2(200, 200), true)
    finger(1, Vector2(900, 200), true)
    drag(0, Vector2(200, 100))
    drag(1, Vector2(800, 200))
    check(absf(game.aim_deg - 270.0) < 0.5 and absf(game.cpu_aim_deg) < 0.5, "two players aim at once")
    finger(0, Vector2(200, 100), false)
    finger(1, Vector2(800, 200), false)
    var rpm: float = game.spin_rpm
    await tap(at_of(KEY_S))
    check(game.spin_rpm < rpm, "the spin buttons work")
    await tap(at_of(KEY_Z))
    check(game.skills.armed[0], "a skill can be booked")
    var one := at_of(KEY_SPACE)
    var two := at_of(KEY_ENTER)
    finger(0, one, true)
    finger(1, two, true)
    await frames(10)
    finger(0, one, false)
    finger(1, two, false)
    await frames(3)
    check(game.phase == game.Phase.BATTLE, "both charge and launch together")
    var key := InputEventKey.new()
    key.keycode = KEY_F1
    key.pressed = true
    root.push_input(key)
    check(not game.touch.on, "a real key hides the controls")
    print("touch failures: ", failures)
    quit(failures)
