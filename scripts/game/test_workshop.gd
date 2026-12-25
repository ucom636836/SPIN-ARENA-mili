extends SceneTree

const Workshop := preload("res://scripts/game/workshop.gd")


func _initialize() -> void:
    call_deferred("run")


func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    for frame in 4:
        await process_frame
    var a: Workshop = game.workshops[game.player]
    var b: Workshop = game.workshops[game.cpu]
    assert(a.panel.get_global_rect().end.x < b.panel.global_position.x)
    assert(b.panel.get_global_rect().end.x <= 960 and b.panel.get_global_rect().end.y <= 540)
    for invalid in ["0,1,1", "9,1,1", "1,7,1", "1,1,9", "1,,1", "1,1", "1,1,1,1"]:
        assert(Workshop.parse(invalid).x == -1)
    for slot in 3:
        a.selectors[slot].item_selected.emit(1)
    assert(a.parts == Vector3i.ONE and not b.active)
    game._new_battle()
    assert(a.active and a.parts == Vector3i.ONE)
    game.charging = true
    a.selectors[0].item_selected.emit(0)
    assert(a.parts == Vector3i.ONE)
    game.charging = false
    game._select_type(game.player, 0)
    assert(not a.active and game.player.mass_model == "uniform")
    assert(game.player.arena_floor_friction == game.cpu.arena_floor_friction)
    var seen := {}
    for i in 192:
        game._new_battle()
        for top in [game.player, game.cpu]:
            var n := i if top == game.player else 383 - i
            var parts := Vector3i(floori(n / 48.0), floori(n / 8.0) % 6, n % 8)
            game._assemble(top, parts)
            var signature := Vector3(top.inertia.y, top.center_of_mass.y, top.arena_floor_friction)
            assert(not seen.has(signature) and top.inertia_valid and signature.is_finite())
            seen[signature] = true
        game.charge = 1.0
        game.spin_rpm = 600
        game.cpu_rpm = 600
        game.cpu_speed = 2.0
        game.cpu_aim_deg = 0.0
        game.aim_deg = 180.0
        game._launch()
        while game.phase != game.Phase.RESULT:
            await process_frame
        assert(game._finite)
        game.seed_value += 1
    print("WORKSHOP PASS ", seen.size())
    quit()
