extends SceneTree

const Jukebox := preload("res://scripts/game/jukebox.gd")

# M6.3: background music, interface sounds and the volume settings.
#   godot --headless --fixed-fps 60 --script res://scripts/game/test_jukebox.gd -- native_contact=off

var failures := 0
var game

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)
        print("FAIL ", label)

func frames(n: int) -> void:
    for i in n:
        await process_frame

func settle(seconds: float) -> void:
    await frames(int(seconds * 60.0) + 2)

func run() -> void:
    var temp := "user://jukebox_test_%d.cfg" % Time.get_ticks_usec()

    # --- synthesis: fixed length, deterministic, normalized, all four tracks
    var box: Node = Jukebox.new()
    box.settings_path = temp
    for track in Jukebox.TRACKS:
        var spec: Array = Jukebox.score(track)
        var a: PackedByteArray = box.render(track)
        var samples := a.size() / 2
        var expect := int(round(spec[1] * 60.0 / spec[0] * Jukebox.RATE))
        check(samples == expect, "%s length %d" % [track, samples])
        check(a == box.render(track), "%s deterministic" % track)
        var peak := 0
        for i in samples:
            peak = maxi(peak, absi(a.decode_s16(i * 2)))
        check(abs(peak - 25600) <= 1, "%s peak %d" % [track, peak])
        check(spec[2].size() >= 20, "%s has notes" % track)
    check(Jukebox.score("battle")[0] > Jukebox.score("menu")[0], "battle faster than menu")
    box.free()

    # --- settings: saved, reloaded, clamped, corrupt file falls back
    Jukebox.ensure_buses()
    var music := AudioServer.get_bus_index("Music")
    var sfx := AudioServer.get_bus_index("SFX")
    check(music > 0 and sfx > 0 and AudioServer.get_bus_send(music) == "Master", "buses")
    box = Jukebox.new()
    box.settings_path = temp
    root.add_child(box)
    check(box.volume["Music"] == 0.6 and box.volume["SFX"] == 0.9, "defaults")
    box.set_volume("Music", 0.3)
    box.set_volume("SFX", 0.0)
    check(is_equal_approx(AudioServer.get_bus_volume_db(music), linear_to_db(0.3)), "music bus level")
    check(AudioServer.is_bus_mute(sfx) and not AudioServer.is_bus_mute(music), "zero mutes the bus")
    box.set_volume("Music", 7.0)
    check(box.volume["Music"] == 1.0, "clamped")
    box.set_volume("Music", 0.3)
    box.queue_free()
    await process_frame
    box = Jukebox.new()
    box.settings_path = temp
    root.add_child(box)
    check(is_equal_approx(box.volume["Music"], 0.3) and box.volume["SFX"] == 0.0, "reloaded")
    box.set_volume("SFX", 0.9)
    box.queue_free()
    var bad := FileAccess.open(temp, FileAccess.WRITE)
    bad.store_string("[audio]\nmusic=\"loud\"\nsfx=")
    bad.close()
    await process_frame
    box = Jukebox.new()
    box.settings_path = temp
    root.add_child(box)
    check(box.volume["Music"] == 0.6 and box.volume["SFX"] == 0.9, "corrupt file uses defaults")
    check(box.ready_tracks() == 0 and box.finished_rendering(), "headless skips synthesis")
    box.queue_free()
    DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
    await process_frame

    # --- in the game: tracks follow the menu and the phases
    Jukebox.render_headless = true
    change_scene_to_file("res://scenes/game/battle.tscn")
    await process_frame
    await process_frame
    game = current_scene
    var jb: Node = game.jukebox
    var menu = game.menu
    check(jb != null and menu.jukebox == jb, "jukebox wired")
    jb.settings_path = temp
    var waited := 0
    while not jb.finished_rendering() and waited < 6000:
        await process_frame
        waited += 1
    await frames(3)
    print("tracks ready after %d frames" % waited)
    check(jb.ready_tracks() == 4, "four tracks")
    for track in Jukebox.TRACKS:
        var wav: AudioStreamWAV = jb.tracks[track]
        check(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_end == wav.data.size() / 2, "%s loops" % track)
    check(menu.visible and jb.current == "menu", "menu music")
    await settle(Jukebox.FADE_S)
    var front: AudioStreamPlayer = jb.decks[jb.front]
    check(front.playing and front.bus == "Music" and front.stream == jb.tracks["menu"], "menu deck")
    check(absf(front.volume_db) < 0.01, "faded in")
    for child in game.audio.get_children():
        check(child.bus == "SFX", "battle sound on SFX: " + child.name)
    check(jb.ui.bus == "SFX", "ui on SFX")

    # interface sounds
    menu.help.grab_focus()
    check(jb.ui.playing and jb.ui.stream == jb.ui_clips["move"], "focus sound")
    jb._last_ui = -1000
    menu.levels[2].pressed.emit()
    check(jb.ui.stream == jb.ui_clips["press"], "press sound")
    var before: int = jb._last_ui
    menu.help.grab_focus()
    check(jb._last_ui == before, "move sounds are spaced")
    check(menu.sliders.size() == 2 and menu.sliders[0].value == jb.volume["Music"] * 100.0, "sliders show volumes")
    menu.sliders[0].value = 40
    check(is_equal_approx(jb.volume["Music"], 0.4) and FileAccess.file_exists(temp), "slider saves")

    # phases
    menu.modes[1].pressed.emit()
    menu.start.pressed.emit()
    await process_frame
    check(not menu.visible and jb.wanted == "aim", "aim music")
    await settle(Jukebox.FADE_S)
    var back: AudioStreamPlayer = jb.decks[1 - jb.front]
    check(jb.current == "aim" and not back.playing, "crossfade done")
    game.aim_deg = -45
    game.charge = 0.42
    game.spin_rpm = 2000
    game._launch()
    await process_frame
    check(jb.current == "battle", "battle music")
    game._open_menu()
    await process_frame
    check(jb.current == "menu", "menu while paused")
    game._resume_match()
    await process_frame
    check(jb.current == "battle", "resume returns to the phase")
    game.judge._finish(1, "spin_out", 0.5, 480)
    game._end_battle()
    await process_frame
    check(jb.current == "result", "result music")

    # mute with M
    var key := InputEventKey.new()
    key.keycode = KEY_M
    key.pressed = true
    root.push_input(key)
    await process_frame
    check(game.audio.muted and jb.muted and jb.decks[jb.front].stream_paused, "M pauses the music")
    jb._last_ui = -1000
    jb.ui.stop()
    jb.play_ui("press")
    check(not jb.ui.playing, "muted ui")
    root.push_input(key)
    await process_frame
    check(not jb.muted and not jb.decks[jb.front].stream_paused, "M resumes the music")

    DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
    print("Jukebox failures: ", failures)
    if failures == 0:
        print("JUKEBOX PASS")
    quit(int(failures > 0))
