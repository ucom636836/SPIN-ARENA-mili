extends SceneTree

var failures := 0
var game

func _initialize() -> void:
    run.call_deferred()

func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)

func press(key: Key, down := true) -> void:
    var event := InputEventKey.new()
    event.keycode = key
    event.pressed = down
    game._unhandled_input(event)

func run() -> void:
    game = load("res://scenes/game/battle.tscn").instantiate()
    root.add_child(game)
    await process_frame
    var audio = game.audio
    for key in audio.clips:
        var wav: AudioStreamWAV = audio.clips[key]
        var data := wav.data
        var peak := 0
        for i in range(0, data.size(), 2):
            peak = maxi(peak, absi(data.decode_s16(i)))
        check(peak > 1000 and peak < 32767, key)
    audio.hit(0.0, 1.0)
    audio.hit(0.01, 1.0)
    check(audio.cursor == 1, "hit cooldown")
    press(KEY_M)
    audio.cue("burst")
    check(audio.muted and audio.cursor == 0, "mute")
    press(KEY_N)
    check(audio.muted, "mute persists")
    press(KEY_M)
    for i in 2:
        press(KEY_SPACE)
        await process_frame
        await process_frame
        check(audio.loop.playing and audio.loop.stream == audio.clips.charge, "charge")
        game.aim_deg = -45
        game.charge = 0.42
        game.spin_rpm = 2000
        game.cpu_aim_deg = 40
        game.cpu_speed = 1.25
        game.cpu_rpm = 2000
        press(KEY_SPACE, false)
        check(audio.voices[0].playing and audio.voices[0].stream == audio.clips.launch, "launch")
        for frame in 120:
            await process_frame
            if game.phase == game.Phase.RESULT:
                break
        check(game.judge.reason == "dash" and not audio.loop.playing, "finish")
        var last = audio.voices[(audio.cursor + audio.voices.size() - 1) % audio.voices.size()]
        check(last.stream == audio.clips["win" if i == 0 else "champion"], "victory")
        press(KEY_R)
        for voice in audio.voices:
            check(not voice.playing, "reset")
    print("Audio failures: ", failures)
    quit(int(failures > 0))
