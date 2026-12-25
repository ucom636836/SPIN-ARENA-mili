extends SceneTree

const Profile := preload("res://scripts/game/career.gd")

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    var p := Profile.new()
    p.prefix = "user://shop_test_%d_" % Time.get_ticks_usec()
    var file := FileAccess.open(p.path(1), FileAccess.WRITE)
    file.store_string('{"version":1,"xp":160,"games":4,"wins":4,"coins":80}')
    file.close()
    p.restore()
    assert(p.coins == 80 and p.games == 4)
    for parts in Profile.Parts.PRESETS:
        assert(p.allowed(parts))
    var menu = game.menu
    menu.profile = p
    game._open_menu(false)
    menu.shop_button.pressed.emit()
    assert(menu.shop.visible and menu.stock.get_child_count() == 8)
    menu.stock.get_child(1).pressed.emit()
    assert(p.coins == 60 and p.unlocked(0, 1))
    p.purchase(0, 1)
    p.purchase(0, 7)
    assert(p.coins == 60 and not p.unlocked(0, 7))
    menu.tabs[1].pressed.emit()
    assert(menu.stock.get_child_count() == 6)
    menu.stock.get_child(1).pressed.emit()
    var q := Profile.new()
    q.prefix = p.prefix
    q.restore()
    assert(q.coins == 40 and q.unlocked(0, 1) and q.unlocked(1, 1) and q.xp == 160)
    q.blocked = true
    q.purchase(2, 0)
    assert(q.coins == 40 and not q.unlocked(2, 0))
    menu._shop(false)
    menu.opponents[3].pressed.emit()
    menu.start.pressed.emit()
    var w = game.workshops[game.player]
    assert(w.selectors[0].is_item_disabled(7))
    game._choose_part(7, 0, game.player)
    assert(w.parts.x != 7)
    game._choose_part(1, 0, game.player)
    assert(w.parts.x == 1)
    game._open_studio(game.player)
    game.studio._refresh(Vector3i(7, 5, 6))
    game.studio._finish(true)
    assert(game.studio != null)
    game.studio._finish(false)
    game._open_menu()
    menu.opponents[0].pressed.emit()
    menu.start.pressed.emit()
    assert(not w.selectors[0].is_item_disabled(7))
    for i in 2:
        DirAccess.remove_absolute(p.path(i))
    print("SHOP PASS")
    quit()
