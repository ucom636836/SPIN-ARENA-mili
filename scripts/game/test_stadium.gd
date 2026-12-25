extends SceneTree

func _initialize() -> void:
    change_scene_to_file.call_deferred("res://scenes/game/battle.tscn")
    scene_changed.connect(run, CONNECT_ONE_SHOT)

func run() -> void:
    var game = current_scene
    var stadium = game.get_node("Stadium")
    assert(stadium.get_child_count() == 9)
    for band in stadium.get_children():
        assert(band is MeshInstance3D and band.mesh.get_surface_count() == 1)
        assert(band.mesh.get_aabb().end.y < 0.0)
    var orbit = game.menu.get_child(0).get_child(0)
    await create_timer(0.55, true).timeout
    assert(paused and orbit.elapsed > 0.4)
    game.menu.start.pressed.emit()
    var elapsed = orbit.elapsed
    for i in 4:
        await process_frame
    assert(orbit.elapsed == elapsed)
    game._new_battle()
    assert(game.get_node("Stadium") == stadium)
    print("STADIUM PASS")
    quit()
