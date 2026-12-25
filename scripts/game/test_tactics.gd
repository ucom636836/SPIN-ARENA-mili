extends SceneTree
# M7.0 CPU tactics: launch envelopes by top type and skill timing conditions.
# godot --headless --fixed-fps 60 --script res://scripts/game/test_tactics.gd -- native_contact=off

const CpuTactics := preload("res://scripts/game/cpu_tactics.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)
        print("FAIL ", label)


func place(top: DiagnosticTop, x: float, z: float, velocity := Vector3.ZERO) -> void:
    top.global_position = Vector3(x, top.global_position.y, z)
    top.linear_velocity = velocity


func _initialize() -> void:
    run.call_deferred()


func run() -> void:
    # Launch envelopes reuse the seed's three draws.
    var limits := PackedFloat64Array([0.5, 1.2, 1400.0, 2200.0])
    var rpm_limits := Vector2(600.0, 3000.0)
    var pick := PackedFloat64Array([20.0, 0.85, 1800.0])
    check(CpuTactics.launch(0, pick, limits, 35.0, rpm_limits) == pick, "balance keeps the legacy launch")
    var defense := CpuTactics.launch(1, pick, limits, 35.0, rpm_limits)
    check(is_equal_approx(defense[1], 0.575) and defense[2] == 2100.0 and defense[0] == 20.0, "defense: slow, more spin")
    var attack := CpuTactics.launch(2, pick, limits, 35.0, rpm_limits)
    check(is_equal_approx(attack[0], 12.0) and is_equal_approx(attack[1], 1.1) and attack[2] == 1800.0, "attack: accurate and fast")
    var stamina := CpuTactics.launch(3, pick, limits, 35.0, rpm_limits)
    check(stamina[0] > 20.0 and stamina[0] < 35.0 and stamina[1] < 0.55 and stamina[2] == 2200.0, "stamina: slow, angled away, more spin")
    var left := CpuTactics.launch(3, PackedFloat64Array([-35.0, 0.5, 2900.0]), limits, 35.0, rpm_limits)
    check(is_equal_approx(left[0], -35.0) and is_equal_approx(left[1], 0.35) and left[2] == 3000.0, "stamina keeps the side; spin capped")
    var fast := CpuTactics.launch(2, PackedFloat64Array([0.0, 1.2, 2000.0]), limits, 35.0, rpm_limits)
    check(is_equal_approx(fast[1], 1.3), "attack speed tops out at 1.3 m/s")

    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame

    # The game applies the plan for the CPU's type; the easy level still scales it.
    game.league = true
    game.cpu_type = 2
    game._new_battle()
    var planned: float = game.cpu_speed
    game.tactics = false
    game._new_battle()
    var legacy: float = game.cpu_speed
    check(planned >= 0.9 and planned <= 1.3 and not is_equal_approx(planned, legacy), "attack plan used in a battle")
    game.tactics = true
    game.cpu_type = 0
    game._new_battle()
    var balance_speed: float = game.cpu_speed
    game.tactics = false
    game._new_battle()
    check(is_equal_approx(balance_speed, game.cpu_speed), "balance launch unchanged")
    game.tactics = true
    game.difficulty = 0
    game.cpu_type = 2
    game._new_battle()
    check(is_equal_approx(game.cpu_speed, planned * 0.8), "easy level scales the plan")
    game.difficulty = 1

    # Who decides when to cast.
    check(not game.skill_auto(1, 0.5), "never before 1 s")
    game.local_duel = true
    check(not game.skill_auto(1, 5.0), "two players cast by key only")
    game.local_duel = false
    game.difficulty = 0
    check(game.skill_auto(1, 1.0), "easy CPU keeps the legacy timing")
    game.difficulty = 1
    game.tactics = false
    check(game.skill_auto(1, 1.0), "legacy_cpu keeps the legacy timing")
    game.tactics = true
    check(not game.skill_auto(0, 5.0), "the player casts by key outside autoplay")

    # Skill timing conditions, four-point arena (pockets from 0.125 m).
    game._new_battle()
    game._launch()
    var cpu: DiagnosticTop = game.cpu
    var player: DiagnosticTop = game.player
    game.cpu_type = 0
    place(player, -0.05, 0.05)
    place(cpu, 0.09, 0.0, Vector3(0.3, 0, 0))
    check(CpuTactics.should_cast(game, 2.0), "balance: orbit as soon as charged")
    game.cpu_type = 2
    place(player, 0.0, 0.1)
    place(cpu, 0.0, 0.0)
    check(not CpuTactics.should_cast(game, 2.0), "other types wait for their moment")
    check(CpuTactics.should_cast(game, CpuTactics.FALLBACK_S), "fallback after 10 s")
    game.cpu_type = 1
    place(cpu, 0.0, 0.0)
    place(player, 0.05, 0.0, Vector3(-0.8, 0, 0))
    check(CpuTactics.should_cast(game, 2.0), "defense: guard against a fast approach")
    place(player, 0.05, 0.0, Vector3(0.8, 0, 0))
    check(not CpuTactics.should_cast(game, 2.0), "defense: no guard when the rival leaves")
    place(player, 0.06, 0.0)
    place(cpu, 0.1, -0.02, Vector3(0.4, 0, 0))
    check(CpuTactics.should_cast(game, 2.0), "defense: guard when about to leave")
    game.cpu_type = 2
    place(cpu, 0.0, 0.0)
    place(player, 0.08, 0.0)
    check(CpuTactics.should_cast(game, 2.0), "attack: strike a rival near the edge")
    place(player, 0.0, 0.1)
    check(not CpuTactics.should_cast(game, 2.0), "attack: wait when far")
    place(cpu, -0.03, 0.0)
    place(player, 0.03, 0.0)
    check(not CpuTactics.should_cast(game, 2.0), "attack: wait when the rival is central")
    game.cpu_type = 3
    var launch_rpm: float = game.cpu_rpm
    game.cpu_rpm = cpu.current_rpm()
    check(not CpuTactics.should_cast(game, 2.0) or cpu.current_rpm() < 1100.0, "stamina: hold while spinning fast")
    game.cpu_rpm = cpu.current_rpm() * 2.0
    check(CpuTactics.should_cast(game, 2.0), "stamina: recharge after losing spin")
    game.cpu_rpm = launch_rpm

    # M8.4: the challenge CPU starts charged and may cast from the launch,
    # except the balance type; other levels and the player keep the 1 s wait.
    game.difficulty = 2
    game.cpu_type = 2
    game._new_battle()
    check(game.skills.energy[1] == 100.0 and game.skills.energy[0] == 50.0, "challenge CPU starts charged")
    game._launch()
    place(game.cpu, 0.0, 0.0)
    place(game.player, 0.04, 0.0)
    check(game.skill_auto(1, 0.3), "challenge attack CPU strikes before 1 s")
    game.cpu_type = 0
    check(not game.skill_auto(1, 0.3), "challenge balance CPU still waits 1 s")
    game.cpu_type = 2
    game.difficulty = 1
    check(not game.skill_auto(1, 0.3), "standard CPU waits 1 s")
    game.difficulty = 2
    game.challenge_skill = false
    game._new_battle()
    check(game.skills.energy[1] == 50.0 and not game.skill_auto(1, 0.3), "no_skill_edge turns it off")
    game.challenge_skill = true
    game.local_duel = true
    game._new_battle()
    check(game.skills.energy[1] == 50.0, "two players: no edge")
    game.local_duel = false
    game.difficulty = 1

    print("Tactics failures: %d" % failures)
    if failures == 0:
        print("TACTICS PASS")
    quit(1 if failures else 0)
