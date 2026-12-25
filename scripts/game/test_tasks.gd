extends SceneTree

const Profile := preload("res://scripts/game/career.gd")

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var menu := preload("res://scripts/game/arena_menu.gd").new()
    root.add_child(menu)
    await process_frame
    var p := Profile.new()
    p.prefix = "user://tasks_test_%d_" % Time.get_ticks_usec()
    var file := FileAccess.open(p.path(0), FileAccess.WRITE)
    file.store_string('{"version":2,"revision":12,"games":10,"wins":7,"owned":2,"coins":5,"xp":410}')
    file.close()
    p.restore()
    menu.profile = p
    menu._open_tasks()
    assert(menu.stock.get_child_count() == 6 and menu.stock.get_child(0).disabled)
    for i in [3, 4, 5]:
        assert(not menu.stock.get_child(i).disabled)
        menu.stock.get_child(i).pressed.emit()
    assert(p.coins == 100 and p.claimed == 56)
    p.claim(0)
    p.claim(3)
    assert(p.coins == 100)
    p.reward(false, Vector2i(1, 4))
    p.blocked = true
    p.claim(0)
    assert(p.coins == 105 and p.ready_to_claim(0) and not p.ready_to_claim(1))
    p.blocked = false
    p.reward(true, Vector2i(4, 2))
    p.reward(false, Vector2i(1, 4))
    var before := p.coins
    for i in 3:
        p.claim(i)
    var q := Profile.new()
    q.prefix = p.prefix
    q.restore()
    q.claim(1)
    assert(q.coins == before + 30 and q.claimed == 63 and q.owned == 2)
    q.refresh_day(q.day - 1)
    assert(q.claimed == 63)
    q.refresh_day(q.day + 1)
    assert(q.claimed == 56 and q.daily_games == 0 and q.daily_wins == 0)
    for i in 2:
        DirAccess.remove_absolute(p.path(i))
    print("TASKS PASS")
    quit()
