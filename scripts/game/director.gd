extends Node

# M6.4: battle camera direction. Impacts shake the lens and punch the field
# of view in; hard impacts and signature skills briefly slow the game.
#
# Slow motion caps Engine.max_physics_steps_per_frame, so fewer physics steps
# run per real second. Each step is still the full 1/960 s step, so the battle
# reaches the same result, only later in real time. (Engine.time_scale would
# shrink the step itself in Godot 4 and change the simulation.) The shake has
# its own RNG and never touches the game's. Real time drives the recovery, so
# a slowdown always ends.

const HARD_HIT_DV := 1.2         # m/s velocity change that earns a slowdown
const HIT_SLOW := 0.35
const HIT_SLOW_MS := 380
const SKILL_SLOW := 0.5
const SKILL_SLOW_MS := 520
const RECOVER_S := 0.25          # real seconds from slow back to normal
const MAX_SHAKE := 0.006         # m
const MAX_KICK := 7.0            # degrees of field of view

enum Mode { FULL, SOFT, OFF }
const SOFT_SCALE := 0.35
var mode := Mode.FULL
var shake := 0.0

func set_mode(value: int) -> void:
    stop()
    mode = value if value in [Mode.FULL, Mode.SOFT, Mode.OFF] else Mode.FULL

var kick := 0.0
var slow_scale := 1.0
var speed := 1.0               # share of real time the physics keeps up with
var normal_cap := 0            # step cap to restore; 0 when not slowed
var _frame_s := 1.0 / 60.0
var slow_until := 0
var offset := Vector3.ZERO
var rng := RandomNumberGenerator.new()
var _last_ms := 0


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    process_priority = -10        # update the shake before the game moves the lens
    rng.seed = 6400
    _last_ms = Time.get_ticks_msec()


func impact(dv: float) -> void:
    if mode == Mode.OFF:
        return
    var scale := SOFT_SCALE if mode == Mode.SOFT else 1.0
    shake = maxf(shake, clampf(dv * 0.0025, 0.0, MAX_SHAKE) * scale)
    kick = maxf(kick, clampf(dv * 2.5, 0.0, MAX_KICK) * scale)
    if mode == Mode.FULL and dv >= HARD_HIT_DV:
        _slow(HIT_SLOW, HIT_SLOW_MS)


func skill() -> void:
    if mode == Mode.OFF:
        return
    kick = maxf(kick, 5.0 * (SOFT_SCALE if mode == Mode.SOFT else 1.0))
    if mode == Mode.FULL:
        _slow(SKILL_SLOW, SKILL_SLOW_MS)


func _slow(scale: float, ms: int) -> void:
    var now := Time.get_ticks_msec()
    slow_scale = scale if now >= slow_until else minf(slow_scale, scale)
    slow_until = maxi(slow_until, now + ms)
    speed = minf(speed, slow_scale)
    _apply()


func slowed() -> bool:
    return speed < 0.999


# Steps per frame that keep pace with speed at the current frame rate.
func _apply() -> void:
    if speed >= 0.999:
        if normal_cap > 0:
            Engine.max_physics_steps_per_frame = normal_cap
            normal_cap = 0
        return
    if normal_cap == 0:
        normal_cap = Engine.max_physics_steps_per_frame
    Engine.max_physics_steps_per_frame = clampi(roundi(speed * Engine.physics_ticks_per_second * _frame_s), 1, normal_cap)


# Back to normal at once: new round, result, menu, replay, workshop.
func stop() -> void:
    shake = 0.0
    kick = 0.0
    slow_until = 0
    slow_scale = 1.0
    offset = Vector3.ZERO
    speed = 1.0
    _apply()


func _exit_tree() -> void:
    speed = 1.0
    _apply()


func _process(delta: float) -> void:
    var now := Time.get_ticks_msec()
    var real := clampf((now - _last_ms) / 1000.0, 0.0, 0.1)
    _last_ms = now
    if get_tree().paused:
        return
    if delta > 0.0:                # the frame time physics catches up on
        _frame_s = lerpf(_frame_s, delta, 0.2)
    if now < slow_until:
        speed = slow_scale
    elif speed < 1.0:
        speed = move_toward(speed, 1.0, real / RECOVER_S * (1.0 - slow_scale))
        if speed > 0.999:
            speed = 1.0
    _apply()
    shake *= exp(-real * 9.0)
    kick *= exp(-real * 5.0)
    if shake < 0.00005:
        shake = 0.0
    offset = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * shake if shake > 0.0 else Vector3.ZERO
