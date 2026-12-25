extends SceneTree

const Director := preload("res://scripts/game/director.gd")

# M6.4: impact shake, field-of-view kick and slow motion.
# Run without --fixed-fps: Godot ignores the step cap under a fixed frame rate,
# so each frame here sleeps 16 ms to stand in for 60 frames per second.
#   godot --headless --script res://scripts/game/test_director.gd -- native_contact=off

var failures := 0
var game

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)
        print("FAIL ", label)

func frame() -> void:
    await process_frame
    OS.delay_msec(16)

func wait_ms(ms: int) -> void:
    var end := Time.get_ticks_msec() + ms
    while Time.get_ticks_msec() < end:
        await frame()

func fight(slow: bool) -> Array:
    game.seed_value = 5
    game._new_battle()
    await process_frame
    game.aim_deg = -45
    game.charge = 0.42
    game.spin_rpm = 2000
    game.cpu_aim_deg = 40
    game.cpu_speed = 1.25
    game.cpu_rpm = 2000
    game._launch()
    var frames := 0
    var lowest := 1.0
    while game.phase != game.Phase.RESULT and frames < 20000:
        if slow:
            game.director._slow(0.3, 200)
        else:
            game.director.stop()
        lowest = minf(lowest, float(Engine.max_physics_steps_per_frame))
        await frame()
        frames += 1
    return [game.judge.winner, game.judge.reason, game.judge.end_time,
        var_to_bytes(game.player.global_transform), var_to_bytes(game.cpu.global_transform),
        frames, lowest, Engine.max_physics_steps_per_frame]

func run() -> void:
    game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    var dir: Node = game.director
    var cap := Engine.max_physics_steps_per_frame
    print("physics %d Hz, step cap %d" % [Engine.physics_ticks_per_second, cap])
    check(dir != null, "director with fx")

    # --- shake and kick
    dir.stop()
    dir.impact(0.4)
    check(dir.shake > 0.0 and dir.kick > 0.0 and not dir.slowed(), "light hit: shake only")
    dir.impact(50.0)
    check(dir.shake == Director.MAX_SHAKE and dir.kick == Director.MAX_KICK, "capped")
    check(is_equal_approx(dir.speed, Director.HIT_SLOW), "hard hit slows")
    await process_frame
    var bound := Director.MAX_SHAKE * sqrt(3.0) + 1e-9
    check(dir.offset.length() <= bound and dir.offset.length() > 0.0, "offset bounded")
    var lens: Camera3D = game.camera
    check(lens.position.is_equal_approx(game.venue.base + dir.offset), "lens follows the shake")
    await wait_ms(Director.HIT_SLOW_MS + int(Director.RECOVER_S * 1000) + 200)
    check((dir.speed == 1.0 and Engine.max_physics_steps_per_frame == cap), "recovers in real time")
    await wait_ms(900)
    check(dir.shake == 0.0 and dir.offset == Vector3.ZERO and dir.kick < 0.1, "shake fades")

    # skill, then overlapping slowdowns keep the slower one
    dir.skill()
    check(is_equal_approx(dir.speed, Director.SKILL_SLOW) and dir.kick >= 5.0, "skill slows")
    dir.impact(2.0)
    check(is_equal_approx(dir.speed, Director.HIT_SLOW), "slowest wins")
    dir.skill()
    check(is_equal_approx(dir.speed, Director.HIT_SLOW), "a milder slowdown does not speed up")

    # menu, new round and result all restore normal speed
    game._open_menu()
    check((dir.speed == 1.0 and Engine.max_physics_steps_per_frame == cap) and dir.shake == 0.0, "menu restores speed")
    game._resume_match()
    dir.impact(2.0)
    game._new_battle()
    check((dir.speed == 1.0 and Engine.max_physics_steps_per_frame == cap), "new round restores speed")

    # --- the result does not depend on slow motion
    var normal := await fight(false)
    var slowed := await fight(true)
    print("normal %s %s %.4f s in %d frames | slowed %s %s %.4f s in %d frames, lowest cap %d" % [
        normal[0], normal[1], normal[2], normal[5], slowed[0], slowed[1], slowed[2], slowed[5], slowed[6]])
    check(normal[2] > 0.0 and normal[5] < 20000, "battle finished")
    check(slowed[6] <= 5 and slowed[5] > normal[5] * 2, "slow motion took effect")
    check(normal.slice(0, 5) == slowed.slice(0, 5), "same winner, reason, time and final poses")
    check(slowed[7] == cap, "result restores the step cap")

    # --- skills trigger the director
    game._new_battle()
    await process_frame
    game.skills.energy[0] = 100.0
    game.skills.armed[0] = true
    game._launch()
    var seen := false
    for i in 240:
        await frame()
        if game.skills.used[0]:
            seen = dir.slowed() and Engine.max_physics_steps_per_frame < cap
            break
    check(seen, "skill cast slows the game")
    dir.stop()

    # --- leaving mid-slowdown restores speed
    dir.impact(3.0)
    check(Engine.max_physics_steps_per_frame < cap, "slowed before leaving")
    game.queue_free()
    await process_frame
    check(Engine.max_physics_steps_per_frame == cap, "step cap restored after the game leaves")

    print("Director failures: ", failures)
    if failures == 0:
        print("DIRECTOR PASS")
    quit(int(failures > 0))
