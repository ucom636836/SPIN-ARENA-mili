extends SceneTree

const Art := preload("res://scripts/game/arena_art.gd")

func _initialize() -> void:
    run.call_deferred()

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    var inertia: Vector3 = game.player.inertia
    for mode in [true, false]:
        game.league = mode
        for i in 3:
            game.field = i
            game._build_arena_mesh()
            var floor_mesh = game.get_node("ArenaMesh")
            var texture = floor_mesh.material_override.albedo_texture
            assert(texture != null and texture == Art.cache[i] and texture.get_width() == 1024)
            var arrays = floor_mesh.mesh.surface_get_arrays(0)
            assert(arrays[Mesh.ARRAY_TEX_UV].size() == arrays[Mesh.ARRAY_VERTEX].size())
            assert(game.player.inertia == inertia)
    assert(Art.cache.size() == 3 and Art.cache[0] != Art.cache[1])
    var fx = game.fx
    fx.impact(Vector3.ZERO, 0.1, 0)
    assert(fx.waves.is_empty())
    for i in 12:
        fx.impact(Vector3.ZERO, 3.0, 0.05 * (i + 1))
    assert(fx.waves.size() == 6)
    fx.advance(0.02)
    assert(fx.surface.get_surface_count() == 1)
    fx.advance(0.25)
    assert(fx.waves.is_empty() and fx.surface.get_surface_count() == 0)
    fx.impact(Vector3.ZERO, 1.0, 2.0)
    game._new_battle()
    assert(fx.waves.is_empty())
    print("VISUALS PASS")
    quit()
