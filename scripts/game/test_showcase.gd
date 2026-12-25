extends SceneTree

const Showcase := preload("res://scripts/game/showcase.gd")

# M6.2: VS card, the four entrances and the winner's celebration.
#   godot --headless --fixed-fps 60 --script res://scripts/game/test_showcase.gd -- native_contact=off

var failures := 0
var game

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)
        print("FAIL ", label)

func entries() -> Array:
    return game.showcase.filter(func(n): return is_instance_valid(n) and n is Showcase.Entrance)

func find(kind) -> Array:
    return game.showcase.filter(func(n): return is_instance_valid(n) and is_instance_of(n, kind))

func run() -> void:
    game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame
    var view: Vector2 = game.get_viewport().get_visible_rect().size
    game.local_duel = true
    game.first_name = "P1"
    game.second_name = "P2"
    for role in 4:
        var other := (role + 1) % 4
        game.player_type = role
        game.cpu_type = other
        game._new_battle()
        var held: Array[Transform3D] = [game.player.global_transform, game.cpu.global_transform]
        check(game.showcase.is_empty(), "presented before the deferred call")
        await process_frame
        var cards := find(Showcase.VsScreen)
        check(cards.size() == 1 and entries().size() == 2, "round %d: card and two entrances" % role)
        if cards.size() != 1 or entries().size() != 2:
            continue
        var card = cards[0]
        check(card.names == ["P1", "P2"] and card.roles == [role, other], "card sides")
        check(card.types[0].contains(game.TOP_NAMES[role]) and card.types[1].contains(game.TOP_NAMES[other]), "card types")
        check(card.skills[1][0] == game.skills.NAMES[other], "card skill")
        check(card.pictures[0] == game.Workshop.preset_art(role) and card.pictures[1] == game.Workshop.preset_art(other), "card pictures")
        check(card.size == view, "card covers the viewport")
        var e: Array = entries()
        check(e[0].kind == role and e[1].kind == other and e[0].top == game.player, "entrance kinds")
        # Halfway through, the top is off its pose; the start cue has played.
        e[0]._process(0.12 + 0.4)
        check(game.player.global_transform != held[0], "entrance moves the top")
        check(game.audio.stage_voices[0].playing and game.audio.stage_voices[0].stream == game.audio.clips.entry, "entry cue")
        # The other runs to its end and stops exactly on the held pose.
        e[1]._process(5.0)
        check(game.cpu.global_transform == held[1] and game.cpu.visible and e[1].done, "entrance ends on the held pose")
        card._process(0.5)
        check(card.popped and game.audio.stage_voices[2].stream == game.audio.clips.vs, "VS cue")
        card._process(5.0)
        check(not card.visible, "card ends")
        # A launch mid-entrance puts the top back first.
        var state: PackedByteArray = var_to_bytes(game.rng.state)
        game._launch()
        check(game.player.global_transform == held[0] and game.player.visible and e[0].done, "launch settles the entrance")
        # A winner, alternating sides; the game's random draws are untouched.
        var winner := 1 + role % 2
        game.judge._finish(winner, "fall", 0.5, 480)
        game._end_battle()
        check(var_to_bytes(game.rng.state) == state, "celebration leaves the game's RNG alone")
        var banners := find(Showcase.CelebrationScreen)
        var crowns := find(Showcase.Crown)
        check(banners.size() == 1 and banners[0].side == winner - 1, "banner on the winner's side")
        check(banners.size() == 1 and banners[0].title in ["VICTORY", "CHAMPION"], "banner title")
        check(crowns.size() == 1 and crowns[0].target == (game.player if winner == 1 else game.cpu), "crown on the winner")
        check(crowns.size() == 1 and crowns[0].confetti.size() == 36, "confetti")
        if crowns.size() == 1:
            crowns[0]._process(0.5)
            crowns[0]._process(3.0)
            check(crowns[0].is_queued_for_deletion(), "crown ends")
        if banners.size() == 1:
            banners[0]._process(3.0)
            check(not banners[0].visible, "banner ends")

    # A draw has no celebration.
    game._new_battle()
    await process_frame
    game._launch()
    game.judge._finish(0, "time_limit", 30.0, 28800)
    game._end_battle()
    check(find(Showcase.CelebrationScreen).is_empty() and find(Showcase.Crown).is_empty(), "no celebration on a draw")

    # A new round mid-entrance restores the pose and clears everything.
    game._new_battle()
    await process_frame
    var e2: Array = entries()
    if e2.size() == 2:
        e2[0]._process(0.5)
    game._new_battle()
    check(game.showcase.is_empty(), "new round clears the presentation")
    check(game.player.global_transform == game._start_xform(Vector2(game.START_RADIUS, 0.0), game.LAUNCH_TILT_DEG), "new round pose")

    # The workshop ends the entrances.
    await process_frame
    game._open_studio(game.player)
    check(entries().all(func(n): return n.done), "workshop settles the entrances")
    var opened = game.studio
    if opened:
        opened.closed.emit(false, game.workshops[game.player].parts)
        opened.queue_free()
    await process_frame

    # Behind a paused tree (the menu) nothing is presented.
    game._new_battle()
    paused = true
    await process_frame
    check(game.showcase.is_empty(), "nothing behind the menu")
    paused = false

    # no_fx: no presentation at all.
    game._no_fx = true
    game._new_battle()
    await process_frame
    check(game.showcase.is_empty() and game.fx == null and game.director == null, "no_fx")
    game._no_fx = false

    # Mute silences the presentation channels.
    game.audio.muted = true
    game._new_battle()
    await process_frame
    for n in entries():
        n._process(5.0)
    for channel in game.audio.stage_voices:
        check(not channel.playing, "muted stage voice")
    game.audio.muted = false

    print("Showcase failures: ", failures)
    if failures == 0:
        print("SHOWCASE PASS")
    quit(int(failures > 0))
