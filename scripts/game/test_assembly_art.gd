extends SceneTree

# M7.4: part models drawn after the design sheets. Visual only: the checks
# below cover the shapes, their placement and that presets keep their physics.

const Assembly := preload("res://scripts/game/assembly.gd")
const Workshop := preload("res://scripts/game/workshop.gd")

func _initialize():
    call_deferred("run")

# Extent of a part from its mesh vertices: x = largest radius, y = lowest point.
func bounds(group: Node3D) -> Vector2:
    var reach := 0.0
    var low := INF
    for node in group.find_children("*", "MeshInstance3D", true, false):
        if node.name == "SpinBlur":   # M8.0: a square picture, clear beyond the wings
            continue
        var to_group: Transform3D = group.global_transform.affine_inverse() * node.global_transform
        for v in node.mesh.get_faces():
            var p: Vector3 = to_group * v
            reach = maxf(reach, Vector2(p.x, p.z).length())
            low = minf(low, p.y)
    return Vector2(reach, low)

func run():
    for i in 8:
        var picture := load(Assembly.EMBLEM % (i + 1)) as Texture2D
        assert(picture != null and picture.get_width() == 128)
        for family in Assembly.CAP_FAMILY:
            assert(Assembly.wing_outline(family).size() >= 4)
    var holder := Node3D.new()
    root.add_child(holder)
    var wings := {}
    for x in 8:
        for y in 6:
            for z in 8:
                if (x + y + z) % 5 != 0 and not (y == 0 and z == x):
                    continue
                var model := Assembly.new()
                holder.add_child(model)
                model.build(Vector3i(x, y, z), Workshop.HEIGHT_MM[y] * 0.001, Workshop.SPOKES[x],
                    Workshop.BLADES[y], Color.WHITE, Color.RED)
                assert(model.pieces.size() == 3)
                var cap := bounds(model.pieces[0])
                var lock := bounds(model.pieces[1])
                var tip := bounds(model.pieces[2])
                # Wings stay within the 25 mm body radius used by the physics.
                assert(cap.x <= 0.0250 and cap.x > 0.0235)
                assert(lock.x <= 0.0205)
                # The tip's lowest point is 5 mm below its group, i.e. on the floor.
                assert(absf(tip.y + 0.005) < 0.0002 and tip.x < 0.0090)
                # The cap is always the top part and the lock sits under it.
                assert(is_equal_approx(model.pieces[0].position.y, Assembly.CAP_Y))
                assert(model.pieces[1].position.y < Assembly.CAP_Y)
                # Wing meshes are shared, one per family and wing count.
                var key := "%s/%d" % [Assembly.CAP_FAMILY[x], Workshop.SPOKES[x]]
                var wing: Mesh = model.pieces[0].get_child(4).mesh
                if wings.has(key):
                    assert(wings[key] == wing)
                wings[key] = wing
                model.free()
    assert(wings.size() == 8)
    # A preset is drawn as its parts but keeps the preset's physics.
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    await process_frame
    for i in 4:
        game._select_type(game.player, i)
        var shop = game.workshops[game.player]
        var mass: float = game.player.mass
        var inertia: Vector3 = game.player.inertia
        var com: float = game.player.center_of_mass.y
        shop.preset(i)
        assert(game.player.mass == mass and game.player.inertia == inertia and game.player.center_of_mass.y == com)
        assert(not shop.active and shop.parts == Workshop.PRESETS[i])
        assert(shop.preview.visible and not shop.body.visible and not game.player._weight_visual.visible)
        var emblem: MeshInstance3D = shop.preview.pieces[0].get_child(shop.preview.pieces[0].get_child_count() - 1)
        assert(emblem.material_override.albedo_texture.resource_path == Assembly.EMBLEM % (Workshop.PRESETS[i].x + 1))
    print("ASSEMBLY ART PASS")
    quit()
