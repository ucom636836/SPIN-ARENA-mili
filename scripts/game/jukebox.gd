extends Node

# M6.3: background music and interface sounds. Each track is synthesized
# once from fixed note lists, in worker threads, so the menu never waits:
# no files, no global RNG. Music and sound effects play on their own buses
# ("Music", "SFX") with volumes saved in settings_path.

const RATE := 22050
const BUSES := ["Music", "SFX"]
const TRACKS := ["menu", "aim", "battle", "result"]
const FADE_S := 0.7
const UI_GAP_MS := 45

# Headless runs (tests, packaged smoke tests) skip the synthesis unless a
# test asks for it.
static var render_headless := false

var settings_path := "user://spin_settings.cfg"
var volume := {"Music": 0.6, "SFX": 0.9}
var muted := false
var tracks := {}                 # name -> AudioStreamWAV
var wanted := ""
var source := Callable()      # returns the wanted track each frame, if set
var current := ""
var decks: Array[AudioStreamPlayer] = []
var front := 0
var fade := 1.0
var ui: AudioStreamPlayer
var ui_clips := {}
var _last_ui := -1000
var _task := -1
var _abort := false
var _mutex := Mutex.new()
var _rendered := {}              # name -> PackedByteArray, from the workers


static func ensure_buses() -> void:
    for bus in BUSES:
        if AudioServer.get_bus_index(bus) < 0:
            AudioServer.add_bus()
            var i := AudioServer.bus_count - 1
            AudioServer.set_bus_name(i, bus)
            AudioServer.set_bus_send(i, "Master")


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    ensure_buses()
    load_settings()
    for i in 2:
        var player := AudioStreamPlayer.new()
        player.bus = "Music"
        player.volume_db = -80.0
        add_child(player)
        decks.append(player)
    ui = AudioStreamPlayer.new()
    ui.bus = "SFX"
    add_child(ui)
    ui_clips = {"move": _blip(1480.0, 1320.0, 0.035, 0.28),
        "press": _blip(880.0, 1320.0, 0.07, 0.5),
        "slide": _blip(1100.0, 1100.0, 0.03, 0.22)}
    if OS.has_feature("web"):   # no worker threads there: the tracks are rendered beforehand (tools/bake_music.gd)
        for track in TRACKS:
            tracks[track] = load("res://art/music/%s.res" % track)
    elif DisplayServer.get_name() != "headless" or render_headless:
        _task = WorkerThreadPool.add_group_task(_render_one, TRACKS.size())


func _exit_tree() -> void:
    if _task >= 0:
        _abort = true
        WorkerThreadPool.wait_for_group_task_completion(_task)
        _task = -1


# Which track should play: "menu", "aim", "battle", "result" or "".
func play(track: String) -> void:
    wanted = track


func ready_tracks() -> int:
    return tracks.size()


func finished_rendering() -> bool:
    return _task < 0 or WorkerThreadPool.is_group_task_completed(_task)


func set_muted(state: bool) -> void:
    muted = state
    for player in decks:
        player.stream_paused = muted


func set_volume(bus: String, value: float, store := true) -> void:
    volume[bus] = clampf(value, 0.0, 1.0)
    var i := AudioServer.get_bus_index(bus)
    if i >= 0:
        AudioServer.set_bus_volume_db(i, linear_to_db(maxf(volume[bus], 0.0001)))
        AudioServer.set_bus_mute(i, volume[bus] <= 0.001)
    if store:
        save_settings()


func load_settings() -> void:
    var config := ConfigFile.new()
    if config.load(settings_path) == OK:
        for bus in BUSES:
            var value = config.get_value("audio", bus.to_lower(), volume[bus])
            if typeof(value) in [TYPE_FLOAT, TYPE_INT]:
                volume[bus] = clampf(float(value), 0.0, 1.0)
    for bus in BUSES:
        set_volume(bus, volume[bus], false)


func save_settings() -> void:
    var config := ConfigFile.new()
    for bus in BUSES:
        config.set_value("audio", bus.to_lower(), volume[bus])
    config.save(settings_path)


# Interface sound: "move" (focus or hover), "press" or "slide".
func play_ui(kind: String) -> void:
    var now := Time.get_ticks_msec()
    if muted or not ui_clips.has(kind) or (kind != "press" and now - _last_ui < UI_GAP_MS):
        return
    _last_ui = now
    ui.stream = ui_clips[kind]
    ui.volume_db = -16.0 if kind == "press" else -21.0
    ui.play()


func _process(delta: float) -> void:
    if source.is_valid():
        wanted = source.call()
    if not _rendered.is_empty():
        _mutex.lock()
        var done := _rendered.duplicate()
        _rendered.clear()
        _mutex.unlock()
        for track in done:
            tracks[track] = _wav(done[track], true)
    if wanted != current and (wanted == "" or tracks.has(wanted)):
        front = 1 - front
        current = wanted
        fade = 0.0
        if current != "":
            decks[front].stream = tracks[current]
            decks[front].volume_db = -60.0
            decks[front].play()
            decks[front].stream_paused = muted
    if fade < 1.0:
        fade = minf(1.0, fade + delta / FADE_S)
        if current != "":
            decks[front].volume_db = linear_to_db(maxf(fade, 0.001))
        var back := decks[1 - front]
        back.volume_db = linear_to_db(maxf(1.0 - fade, 0.001))
        if fade >= 1.0:
            back.stop()


# ----------------------------------------
# Synthesis
# ----------------------------------------

func _wav(pcm: PackedByteArray, looping: bool) -> AudioStreamWAV:
    var wav := AudioStreamWAV.new()
    wav.format = AudioStreamWAV.FORMAT_16_BITS
    wav.mix_rate = RATE
    wav.data = pcm
    if looping:
        wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
        wav.loop_end = pcm.size() / 2
    return wav


func _blip(from_hz: float, to_hz: float, seconds: float, level: float) -> AudioStreamWAV:
    var count := int(RATE * seconds)
    var pcm := PackedByteArray()
    pcm.resize(count * 2)
    var phase := 0.0
    for i in count:
        var u := float(i) / count
        var env := minf(1.0, i / 30.0) * pow(1.0 - u, 2)
        var s := sin(phase) + 0.25 * sin(phase * 2.0)
        pcm.encode_s16(i * 2, roundi(s * env * level * 26000))
        phase += TAU * lerpf(from_hz, to_hz, u) / RATE
    return _wav(pcm, false)


static func _hz(note: int) -> float:
    return 440.0 * pow(2.0, (note - 69) / 12.0)


# [bpm, beats, events]; an event is [instrument, beat, beats long, note, level].
static func score(track: String) -> Array:
    var ev: Array = []
    match track:
        "menu":     # calm: Am F C G pads, a slow arpeggio
            var chords := [[57, 60, 64], [53, 57, 60], [52, 55, 60], [55, 59, 62]]
            for c in 4:
                for n in chords[c]:
                    ev.append(["pad", c * 4, 4, n, 0.16])
                ev.append(["bass", c * 4, 4, chords[c][0] - 12, 0.16])
                for k in 8:
                    ev.append(["pluck", c * 4 + k * 0.5, 0.5, chords[c][[0, 1, 2, 1][k % 4]] + 12, 0.10])
            return [96.0, 16, ev]
        "aim":      # waiting to launch: a low pulse, ticking hats, one held chord
            for k in 16:
                ev.append(["bass", k * 0.5, 0.45, 33, 0.24])
                ev.append(["hat", k * 0.5 + 0.25, 0.1, 0, 0.10])
            for n in [57, 59, 64]:
                ev.append(["pad", 0, 8, n, 0.09])
            for k in 4:
                ev.append(["pluck", k * 2 + 1.5, 0.5, [69, 72, 71, 67][k], 0.09])
            return [110.0, 8, ev]
        "battle":   # driving: kick, snare, hats, bass line, arpeggio
            var roots := [45, 41, 43, 40]
            var chords := [[57, 60, 64], [53, 57, 60], [55, 59, 62], [52, 56, 59]]
            for b in 16:
                ev.append(["kick", b, 0.5, 0, 0.9])
                if b % 2 == 1:
                    ev.append(["snare", b, 0.5, 0, 0.5])
                for h in 2:
                    ev.append(["hat", b + h * 0.5, 0.1, 0, 0.12 if h == 1 else 0.07])
            for c in 4:
                for k in 8:
                    ev.append(["bass", c * 4 + k * 0.5, 0.42, roots[c] + (12 if k % 4 == 3 else 0), 0.28])
                    ev.append(["pluck", c * 4 + k * 0.5, 0.5, chords[c][[0, 1, 2, 1, 2, 0, 1, 2][k]] + 12, 0.09])
                for n in chords[c]:
                    ev.append(["pad", c * 4, 4, n, 0.06])
            return [140.0, 16, ev]
        "result":   # resolved: C F Am G, bells
            var chords := [[60, 64, 67], [53, 57, 60], [57, 60, 64], [55, 59, 62]]
            for c in 4:
                for n in chords[c]:
                    ev.append(["pad", c * 2, 2, n, 0.15])
                ev.append(["bass", c * 2, 2, chords[c][0] - 12, 0.16])
                ev.append(["pluck", c * 2, 1, chords[c][2] + 12, 0.13])
                ev.append(["pluck", c * 2 + 1, 1, chords[c][1] + 12, 0.10])
            return [90.0, 8, ev]
    return [120.0, 4, ev]


# Worker: one track. Tails past the loop's end wrap round to its start, so
# the loop is seamless.
func _render_one(index: int) -> void:
    var pcm := render(TRACKS[index])
    if _abort:
        return
    _mutex.lock()
    _rendered[TRACKS[index]] = pcm
    _mutex.unlock()


func render(track: String) -> PackedByteArray:
    var spec := score(track)
    var spb: float = 60.0 / spec[0]
    var length := int(round(spec[1] * spb * RATE))
    var buf := PackedFloat32Array()
    buf.resize(length)
    var rng := RandomNumberGenerator.new()
    rng.seed = 6300 + TRACKS.find(track)
    for e in spec[2]:
        if _abort:
            return PackedByteArray()
        _voice(buf, e, spb, rng)
    var peak := 0.0001
    for x in buf:
        peak = maxf(peak, absf(x))
    var gain := 0.8 / peak
    var pcm := PackedByteArray()
    pcm.resize(length * 2)
    for i in length:
        pcm.encode_s16(i * 2, roundi(clampf(buf[i] * gain, -1.0, 1.0) * 32000))
    return pcm


func _voice(buf: PackedFloat32Array, e: Array, spb: float, rng: RandomNumberGenerator) -> void:
    var length := buf.size()
    var start := int(float(e[1]) * spb * RATE)
    var held: float = float(e[2]) * spb
    var f := _hz(int(e[3]))
    var level: float = e[4]
    var seconds := 0.0
    match e[0]:
        "pad": seconds = held + 0.45
        "pluck": seconds = 0.7
        "bass": seconds = held
        "kick": seconds = 0.25
        "snare": seconds = 0.22
        "hat": seconds = 0.06
    var count := int(seconds * RATE)
    var w := TAU * f / RATE
    var phase := 0.0
    var last := 0.0
    for j in count:
        var t := float(j) / RATE
        var s := 0.0
        match e[0]:
            "pad":
                var env := minf(1.0, t / 0.25) * (1.0 - smoothstep(held, held + 0.45, t))
                s = env * 0.5 * (sin(w * j) + 0.5 * sin(w * 1.004 * j) + 0.25 * sin(w * 2.0 * j))
            "pluck":
                var env := minf(1.0, t / 0.004) * exp(-6.0 * t)
                s = env * (sin(w * j) + 0.35 * sin(w * 2.0 * j) + 0.12 * sin(w * 3.0 * j))
            "bass":
                var env := minf(1.0, t / 0.01) * exp(-3.0 * t) * (1.0 - smoothstep(held - 0.03, held, t))
                s = env * tanh(1.8 * sin(w * j))
            "kick":
                phase += TAU * (45.0 + 80.0 * exp(-25.0 * t)) / RATE
                s = exp(-9.0 * t) * sin(phase)
            "snare":
                s = rng.randf_range(-1.0, 1.0) * exp(-16.0 * t) * 0.7 + sin(TAU * 190.0 * t) * exp(-25.0 * t) * 0.5
            "hat":
                var noise := rng.randf_range(-1.0, 1.0)
                s = (noise - last) * 0.5 * exp(-55.0 * t)
                last = noise
        var i := (start + j) % length
        buf[i] += s * level
