extends SceneTree

# M8.0: how a spinning top is shown (blur, no strobing) and the finish effects.
# Visual only: none of this touches the physics.

const Assembly := preload("res://scripts/game/assembly.gd")
const Workshop := preload("res://scripts/game/workshop.gd")
const BattleFX := preload("res://scripts/game/battle_fx.gd")

func _initialize():
    call_deferred("run")

func run():
    var holder := Node3D.new()
    root.add_child(holder)
    for x in 8:
        var model := Assembly.new()
        holder.add_child(model)
        model.build(Vector3i(x, 0, 0), 0.008, Workshop.SPOKES[x], 3, Color.WHITE, Color.RED)
        assert(model.blur != null and not model.blur.visible)
        assert(model.spinning.size() >= Workshop.SPOKES[x] * 2)
        # Wing cover: nothing inside the cap rim, some at the wings, never over 1.
        var cover := Assembly.coverage(Assembly.widen(Assembly.wing_outline(Assembly.CAP_FAMILY[x]),
            Workshop.SPOKES[x], Assembly.CAP_FILL[Assembly.CAP_FAMILY[x]]), PackedVector2Array(), Workshop.SPOKES[x], 25)
        assert(cover[5] == 0.0)
        var most := 0.0
        for c in cover:
            assert(c >= 0.0 and c <= 1.0)
            most = maxf(most, c)
        assert(most > 0.2)   # the thin diamonds of A07 cover about a third
        # Slow: the model turns with the body (no offset), wings shown, no blur.
        var gap: float = TAU / Workshop.SPOKES[x]
        model.spin_view(0.1 * gap, 300.0)
        assert(is_zero_approx(model.view_turn) and model.spinning[0].visible and not model.blur.visible)
        # Fast: at most STROBE_LIMIT of a wing gap per frame, in the true direction.
        for sign in [1.0, -1.0]:
            model.rest()
            var body: float = sign * 1.7 * gap
            model.spin_view(body, sign * 2400.0)
            var shown: float = body + model.view_turn   # the view turn wraps, so compare angles
            assert(absf(angle_difference(shown, sign * Assembly.STROBE_LIMIT * gap)) < 1e-4)
            assert(model.blur.visible and not model.spinning[0].visible)
            assert(is_equal_approx(model.blur_ink.albedo_color.a, Assembly.BLUR_ALPHA))
        model.rest()
        assert(model.view_turn == 0.0 and model.rotation.y == 0.0 and not model.blur.visible)
        model.free()
    # In a battle the visual turns, the body does not; autoplay leaves it alone.
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    await process_frame
    var gauge: PanelContainer = game._gauges[game.player].panel
    var aim_height := gauge.size.y
    game.spin_rpm = 2400
    game.charge = 0.1
    game._launch()
    for i in 30:
        await process_frame
    # M8.3: without its picker the panel shrinks and stays in its corner, so
    # at 960×540 it no longer covers the result panel.
    assert(gauge.size.y < aim_height - 60)
    assert(absf(gauge.get_global_rect().end.y - (540 - 16)) < 1.0 and gauge.position.x == 16)
    var model = game.workshops[game.player].preview
    assert(game.phase == game.Phase.BATTLE)
    assert(model.blur.visible and not model.spinning[0].visible)
    var turns := 0
    for i in 10:
        var before: float = model.view_turn
        await process_frame
        if model.view_turn != before:
            turns += 1
    assert(turns > 0)
    game._new_battle()
    await process_frame
    await process_frame
    assert(model.view_turn == 0.0 and not model.blur.visible)
    await process_frame
    assert(absf(gauge.size.y - aim_height) < 1.0)
    # Finish effects: dust for a fall, waves and sparks for a burst, trails on exits.
    var fx := BattleFX.new()
    root.add_child(fx)
    fx.finish("fall", Vector3(0.05, 0.01, 0), 0)
    assert(fx.dust.size() == 1 and fx.sparks.size() == 14)
    fx.finish("burst", Vector3(0, 0.02, 0), 1)
    assert(fx.waves.size() == 2 and fx.sparks.size() == 38)
    fx.finish("time_limit", Vector3.ZERO, 0)
    assert(fx.dust.size() == 1 and fx.sparks.size() == 38)
    fx.trail(1, Transform3D.IDENTITY)
    assert(fx.echoes.size() == 1)
    for i in 80:
        fx.advance(1.0 / 60.0)
    assert(fx.dust.is_empty() and fx.sparks.is_empty() and fx.waves.is_empty() and fx.echoes.is_empty())
    print("SPIN VIEW PASS")
    quit()
