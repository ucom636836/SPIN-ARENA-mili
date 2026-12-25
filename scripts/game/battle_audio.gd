extends Node

# Generate mono PCM once per scene. No files, global RNG or bus changes.
const RATE := 22050
const CUES := {
    "orbit": [0.46, 380, 970, 0.04],
    "guard": [0.38, 255, 78, 0.18],
    "strike": [0.25, 1800, 96, 0.55],
    "recharge": [0.62, 220, 1320, 0.01],
    "launch": [0.24, 1040, 115, 0.45],
    "hit": [0.13, 920, 710, 0.38],
    "rail": [0.29, 210, 1590, 0.12],
    "burst": [0.39, 1250, 90, 0.72],
    "out": [0.32, 720, 100, 0.15],
    "pocket": [0.22, 310, 65, 0.08],
    "dash": [0.35, 1450, 220, 0.31],
    "win": [0.42, 523, 784, 0.0],
    "loss": [0.42, 392, 262, 0.0],
    "draw": [0.36, 330, 330, 0.0],
    "champion": [0.69, 523, 1046, 0.0],
    "charge": [0.2, 160, 160, 0.0],
    "spin": [0.2, 95, 95, 0.0],
    "vs": [0.62, 150, 70, 0.22],
    "entry": [0.42, 260, 880, 0.5],
}
var clips := {}
var skill_voices: Array[AudioStreamPlayer] = []
# M6.2: the round's presentation (entrance P1, entrance P2, VS).
var stage_voices: Array[AudioStreamPlayer] = []
var voices: Array[AudioStreamPlayer] = []
var loop: AudioStreamPlayer
var muted := false
const Jukebox := preload("res://scripts/game/jukebox.gd")
var cursor := 0
var last_hit := -1.0

func _ready() -> void:
    Jukebox.ensure_buses()
    for key in CUES:
        clips[key] = _synthesize(key)
    for i in 7:
        var voice := AudioStreamPlayer.new()
        add_child(voice)
        voices.append(voice)
    loop = voices.pop_back()
    for side in 2:
        var channel := AudioStreamPlayer.new()
        add_child(channel)
        skill_voices.append(channel)
    for slot in 3:
        var channel := AudioStreamPlayer.new()
        add_child(channel)
        stage_voices.append(channel)
    for child in get_children():
        child.bus = "SFX"

func special(side: int, key: String) -> void:
    if muted:
        return
    var channel := skill_voices[side]
    channel.stream = clips[key]
    channel.volume_db = -12.0
    channel.pitch_scale = 1.0 if side == 0 else 0.96
    channel.play()

func stage(slot: int, key: String, gain := -15.0, pitch := 1.0) -> void:
    if muted:
        return
    var channel := stage_voices[slot]
    channel.stream = clips[key]
    channel.volume_db = gain
    channel.pitch_scale = pitch
    channel.play()

func _synthesize(key: String) -> AudioStreamWAV:
    var spec: Array = CUES[key]
    var count := int(RATE * float(spec[0]))
    var repeating := key in ["charge", "spin"]
    var melody := key in ["win", "loss", "draw", "champion"]
    var rng := RandomNumberGenerator.new()
    rng.seed = 46
    var pcm := PackedByteArray()
    pcm.resize(count * 2)
    var skill := key in ["orbit", "guard", "strike", "recharge"]
    var phase := 0.0
    for i in count:
        var u := float(i) / count
        var progress := u
        var envelope := minf(1, i / 65.0) * pow(1 - u, 2)
        if repeating:
            envelope = 0.8 + 0.2 * sin(TAU * u)
        elif melody:
            var notes := 3 if key == "champion" else 2
            progress = floorf(u * notes) / (notes - 1)
            envelope = pow(sin(PI * fmod(u * notes, 1.0)), 0.6)
        var hz := lerpf(spec[1], spec[2], progress)
        var tone := 0.7 * sin(phase) + 0.3 * sin(phase * (2.0 if repeating else 2.71))
        var sample := lerpf(tone, rng.randf_range(-1, 1), spec[3])
        if skill:
            var time := i / float(RATE)
            envelope = minf(1, i / 80.0) * (1.0 - smoothstep(0.42, 1.0, u))
            match key:
                "orbit":
                    sample = 0.52 * sample + 0.28 * sin(phase * 1.5) + 0.16 * sin(phase * 2)
                "guard":
                    var bell := sin(TAU * 1175 * time) * exp(-time * 10)
                    sample = 0.36 * sample + 0.40 * sin(phase * 0.5) + 0.22 * bell
                "strike":
                    var thump := sin(TAU * 85 * time) * exp(-12 * absf(time - 0.065))
                    sample = 0.56 * sample + 0.40 * thump
                "recharge":
                    var pulse := 0.5 + 0.5 * sin(TAU * u * 4)
                    sample = sample * (0.38 + 0.3 * pulse) + 0.26 * sin(phase * 0.5)
        if key == "vs":
            # A low thump under a struck metal ring.
            var time := i / float(RATE)
            var ring := sin(TAU * 660 * time) * exp(-time * 6) + 0.5 * sin(TAU * 1490 * time) * exp(-time * 9)
            var thump := sin(TAU * 58 * time) * exp(-time * 8)
            sample = 0.3 * sample + 0.38 * ring + 0.42 * thump
            envelope = minf(1, i / 40.0) * (1.0 - smoothstep(0.55, 1.0, u))
        elif key == "entry":
            # A swelling whoosh.
            envelope = pow(sin(PI * u), 1.5)
        pcm.encode_s16(i * 2, roundi(sample * envelope * 30000))
        phase += TAU * hz / RATE
    var wav := AudioStreamWAV.new()
    wav.format = AudioStreamWAV.FORMAT_16_BITS
    wav.mix_rate = RATE
    wav.data = pcm
    if repeating:
        wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
        wav.loop_end = count
    return wav

func clear() -> void:
    loop.stop()
    for voice in skill_voices:
        voice.stop()
    for voice in stage_voices:
        voice.stop()
    for voice in voices:
        voice.stop()
    last_hit = -1.0
    cursor = 0

func toggle() -> void:
    muted = not muted
    clear()

func cue(key: String, gain := -14.0, pitch := 1.0) -> void:
    if muted:
        return
    var voice := voices[cursor]
    cursor = (cursor + 1) % voices.size()
    voice.stream = clips[key]
    voice.volume_db = gain
    voice.pitch_scale = pitch
    voice.play()

func sustain(key: String, pitch: float) -> void:
    if muted or key == "":
        loop.stop()
        return
    loop.pitch_scale = clampf(pitch, 0.45, 2.5)
    if loop.stream != clips[key] or not loop.playing:
        loop.stream = clips[key]
        loop.volume_db = -29 if key == "spin" else -23
        loop.play()

func hit(t: float, strength: float) -> void:
    if t - last_hit >= 0.045:
        last_hit = t
        var weight := clampf(strength / 2.0, 0, 1)
        cue("hit", lerpf(-23, -10, weight), lerpf(1.25, 0.74, weight))

func finish(reason: String, winner: int, complete: bool) -> void:
    loop.stop()
    if reason in ["burst", "out", "pocket", "dash"]:
        cue(reason)
    elif reason in ["both_exit", "both_burst"]:
        cue("out" if reason == "both_exit" else "burst")
    if winner == 1:
        cue("champion" if complete else "win")
    else:
        cue("loss" if winner == 2 else "draw")
