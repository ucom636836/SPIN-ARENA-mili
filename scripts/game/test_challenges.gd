extends SceneTree
# M7.2 career challenges, stars and season boosts.
# godot --headless --fixed-fps 60 --script res://scripts/game/test_challenges.gd -- native_contact=off

const Profile := preload("res://scripts/game/career.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)
        print("FAIL ", label)


func log_of(rounds: int, types: Array, finishes: Array, skill_wins := 0) -> Dictionary:
    return {"rounds": rounds, "types": types, "finishes": finishes, "skill_wins": skill_wins}


func _initialize() -> void:
    run.call_deferred()


func run() -> void:
    # Conditions.
    var won := Vector2i(4, 2)
    check(Profile.met(0, log_of(5, [0], ["out"]), won) and not Profile.met(0, log_of(5, [0], ["fall", "spin_out"]), won), "finish by out, pocket or burst")
    check(Profile.met(0, log_of(5, [0], ["dash"]), won), "a dash counts as a pocket finish")
    check(Profile.met(1, log_of(3, [0], ["fall"]), won) and not Profile.met(1, log_of(4, [0], ["fall"]), won), "within three rounds")
    check(Profile.met(2, log_of(6, [0], []), Vector2i(4, 1)) and not Profile.met(2, log_of(6, [0], []), won), "rival at most one point")
    check(Profile.met(3, log_of(6, [0], [], 1), won) and not Profile.met(3, log_of(6, [0], []), won), "win a round after a skill")
    check(Profile.met(4, log_of(6, [1, 1, 1], []), won) and not Profile.met(4, log_of(6, [1, 0, 1], []), won)
        and not Profile.met(4, log_of(6, [], []), won), "defense type all match")
    check(Profile.met(5, log_of(6, [0], ["dash"]), won) and not Profile.met(5, log_of(6, [0], ["pocket"]), won), "dash finish")
    check(Profile.met(6, log_of(6, [0], []), Vector2i(4, 0)) and not Profile.met(6, log_of(6, [0], []), Vector2i(5, 1)), "shutout")
    check(not Profile.met(6, log_of(1, [1], ["dash"], 1), Vector2i(0, 4)), "a lost match meets nothing")

    # Rewards and stars.
    var profile := Profile.new()
    profile.prefix = "user://test_challenges_%d_" % Time.get_ticks_usec()
    var line := profile.reward(true, Vector2i(4, 2), log_of(5, [0], ["out"]))
    check(profile.stars == 1 and profile.star_count() == 1 and line.contains("★ 挑戰達成"), "star for rival 1")
    check(profile.xp == 40 + Profile.STAR_XP and profile.coins == 20 + Profile.STAR_COINS, "star bonus paid")
    line = profile.reward(true, Vector2i(4, 2), log_of(5, [0], ["fall"]))
    check(profile.stars == 1 and line.contains("挑戰未達成") and profile.xp == 100 and profile.coins == 55, "rival 2 not met")
    line = profile.reward(false, Vector2i(2, 4), log_of(2, [0], ["out"]))
    check(profile.stars == 1 and not line.contains("挑戰") and profile.wins == 2, "a loss mentions no challenge")
    check(profile.challenge_text().contains(Profile.CHALLENGES[2]) and profile.challenge_text().contains("☆")
        and profile.challenge_text().contains("1/7"), "menu line")

    # Saves: version 5 keeps stars, version 4 reads as no stars, a bad value is refused.
    var loaded := Profile.new()
    loaded.prefix = profile.prefix
    loaded.restore()
    check(loaded.stars == 1 and loaded.wins == 2 and loaded.warning.is_empty(), "stars saved")
    var old := {"version": 4, "history": [], "revision": 3, "owned": 0, "games": 3, "wins": 1, "xp": 50, "coins": 25,
        "day": 0, "daily_games": 0, "daily_wins": 0, "claimed": 0}
    var legacy := Profile.new()
    legacy.prefix = "user://test_challenges_v4_%d_" % Time.get_ticks_usec()
    var file := FileAccess.open(legacy.path(0), FileAccess.WRITE)
    file.store_string(JSON.stringify(old))
    file.close()
    legacy.restore()
    check(legacy.last_slot == 0 and legacy.wins == 1 and legacy.stars == 0 and not legacy.blocked, "version 4 save upgrades")
    check(legacy.save() and legacy.read_slot(1).get("version") == 5.0, "next save writes version 5")
    var bad := legacy.read_slot(1)
    bad.stars = 200.0
    file = FileAccess.open(legacy.path(1), FileAccess.WRITE)
    file.store_string(JSON.stringify(bad))
    file.close()
    check(legacy.read_slot(1).is_empty(), "stars out of range refused")

    # Season boosts.
    var seasons := Profile.new()
    check(seasons.season_boost() == Vector2(1.0, 0.0), "season 1 unchanged")
    seasons.wins = 7
    check(seasons.season() == 2 and is_equal_approx(seasons.season_boost().x, 0.867) and seasons.season_boost().y == 100.0, "season 2")
    seasons.wins = 40
    check(is_equal_approx(seasons.season_boost().x, 0.601) and seasons.season_boost().y == 300.0, "capped from season 4")

    # In a battle: the match is recorded and the boost applied.
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    var player_profile := Profile.new()
    player_profile.prefix = "user://test_challenges_game_%d_" % Time.get_ticks_usec()
    game.menu.profile = player_profile
    game._open_menu(false)
    game.menu.opponents[3].pressed.emit()
    await process_frame
    await process_frame
    check(game.menu.rules.text.contains("挑戰：") and game.menu.help.get_global_rect().end.y <= 540, "career menu shows the challenge and fits")
    game.menu.start.pressed.emit()
    check(game.career and game.career_log.rounds == 0, "log starts empty")
    game._launch()
    game.skills.used[0] = true
    game.circuit.score = Vector2i(3, 0)
    game.judge._finish(1, "dash", 0.1, 96)
    game._end_battle()
    check(game.career_log.finishes == ["dash"] and game.career_log.skill_wins == 1
        and game.career_log.types == [game.player_type] and game.career_log.rounds == 1, "round recorded")
    check(player_profile.wins == 1 and player_profile.stars & 1, "star 1 from a dash finish")
    game._open_menu(false)
    game.menu.start.pressed.emit()
    check(game.career_log.rounds == 0 and game.career_log.finishes.is_empty(), "new match, new log")
    # Same rival (7), same level (challenge), same seed: only the season differs.
    player_profile.wins = 6
    game._new_battle()
    var first_rpm: float = game.cpu_rpm
    var first_aim: float = game.cpu_aim_deg
    player_profile.wins = 13
    game._new_battle()
    check(is_equal_approx(game.cpu_rpm, minf(first_rpm + 100.0, 3000.0)) and absf(first_aim) > 0.1
        and is_equal_approx(game.cpu_aim_deg, first_aim * 0.867), "season 2 rival sharper")

    for prefix in [profile.prefix, legacy.prefix, player_profile.prefix]:
        for slot in 2:
            DirAccess.remove_absolute(ProjectSettings.globalize_path(prefix + str(slot) + ".json"))
    print("Challenge failures: %d" % failures)
    if failures == 0:
        print("CHALLENGES PASS")
    quit(1 if failures else 0)
