extends SceneTree

const Profile := preload("res://scripts/game/career.gd")

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var p := Profile.new()
    p.prefix = "user://records_test_%d_" % Time.get_ticks_usec()
    var file := FileAccess.open(p.path(0), FileAccess.WRITE)
    file.store_string('{"version":3,"games":4,"wins":3,"xp":130,"coins":65,"owned":2,"revision":5,"day":20260101,"daily_games":1,"daily_wins":1,"claimed":8}')
    file.close()
    p.restore()
    assert(p.history.is_empty() and p.rate(p.wins, p.games) == "75.0%")
    assert(p.recent() == "0/0  —")
    for i in 21:
        var won := i % 2 == 0
        p.reward(won, Vector2i(6, 3) if won else Vector2i(0, 4))
        assert(p.warning.is_empty())
    var q := Profile.new()
    q.prefix = p.prefix
    q.restore()
    assert(q.history.size() == 20 and q.games == 25 and q.wins == 14)
    assert(q.history[0][1] == 13 and q.history[19][2] == 0 and q.claimed == 8)
    assert(q.recent() == "10/20  50.0%" and q.recent(1) == "4/8  50.0%")
    var menu := preload("res://scripts/game/arena_menu.gd").new()
    root.add_child(menu)
    await process_frame
    menu.profile = q
    menu.stats_button.pressed.emit()
    assert(menu.records.visible and menu.records.get_child(4).text.begins_with("#25 "))
    for page in 3:
        menu.records.get_child(-1).get_child(2).pressed.emit()
    assert(menu.records.get_child(4).text.begins_with("#10 "))
    assert(menu.records.get_child(-1).get_child(2).disabled)
    menu._close_records()
    assert(menu.settings.visible)
    var data := q.read_slot(q.last_slot)
    data.history[0][2] = 0
    file = FileAccess.open(q.path(q.last_slot), FileAccess.WRITE)
    file.store_string(JSON.stringify(data))
    file.close()
    var backup := Profile.new()
    backup.prefix = p.prefix
    backup.restore()
    assert(backup.games == 24 and backup.history.size() == 20 and not backup.warning.is_empty())
    for i in 2:
        DirAccess.remove_absolute(p.path(i))
    print("RECORDS PASS")
    quit()
