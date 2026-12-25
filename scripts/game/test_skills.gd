extends SceneTree

func _initialize() -> void:
    run.call_deferred()

func press(game, code: Key) -> void:
    var event := InputEventKey.new()
    event.keycode = code
    event.pressed = true
    game._unhandled_input(event)

func run() -> void:
    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    game.local_duel = true
    for role in 4:
        game._new_battle()
        assert(game.skill_art.is_empty() and game.skills.energy == [50.0, 50.0])
        assert(game.skill_screen.is_empty())
        for channel in game.audio.skill_voices:
            assert(not channel.playing)
        game._select_type(game.player, role)
        game._select_type(game.cpu, (role + 1) % 4)
        press(game, KEY_Z)
        press(game, KEY_O)
        press(game, KEY_O)
        assert(game.skills.armed == [true, false])
        game.skills.tick(game, 0.1, 0.1, true)
        game.skills.tick(game, 0.11, 0.01, true)
        assert(game.skills.energy[0] < 81)
        press(game, KEY_O)
        game._launch()
        game.skills.energy.fill(100.0)
        for frame in 4:
            await process_frame
        assert(game.skills.used == [true, true])
        assert(game.skill_art.size() == 2 and game.skill_art[0].kind == role)
        assert(game.audio.clips.has(game.skills.CUES[role]))
        assert(game.player.linear_velocity.is_finite())
        assert(game.skill_screen.size() == 2)
        for hit in 10:
            game.audio.cue("hit")
        for side in 2:
            var kind := (role + side) % 4
            var overlay = game.skill_screen[side]
            assert(overlay.side == side and overlay.role == kind)
            assert(overlay.title.contains(game.skills.NAMES[kind]))
            assert(overlay.size == game.get_viewport().get_visible_rect().size)
            var channel = game.audio.skill_voices[side]
            assert(channel.playing and channel.stream == game.audio.clips[game.skills.CUES[kind]])
            overlay._process(1.0)
            assert(not overlay.visible)
        press(game, KEY_M)
        game.audio.special(0, "orbit")
        assert(not game.audio.skill_voices[0].playing and not game.audio.skill_voices[1].playing)
        press(game, KEY_M)
        press(game, KEY_Z)
        assert(game.skills.energy[0] == 0)
    game._new_battle()
    game.local_duel = false
    game.tactics = false   # legacy timing: cast at 1 s; M7.0 tactics are in test_tactics.gd
    game.skills.tick(game, 1.0, 1.0, false)
    assert(game.skills.used == [false, true])
    game._new_battle()
    var saved_fx = game.fx
    game.fx = null
    game.skills.tick(game, 1.0, 1.0, false)
    assert(game.skill_screen.is_empty() and game.skill_art.is_empty())
    assert(game.skills.used[1] and game.audio.skill_voices[1].playing)
    game.fx = saved_fx
    print("SKILLS PASS")
    quit()
