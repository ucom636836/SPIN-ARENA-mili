extends RefCounted
# M7.0 CPU tactics by top type. They only choose the CPU's launch and when it
# casts its skill; the physics, the skills themselves and the judge are unchanged.
#   0 balance  - legacy launch and timing (orbit as soon as it is charged)
#   1 defense  - slow launch to hold the centre; guard against hard hits and exits
#   2 attack   - fast, accurate launch; strike when close and the rival is near the edge
#   3 stamina  - slow launch angled off the first clash; recharge when spin drops

const LABELS := ["均衡", "守中", "強攻", "閃避"]
const FALLBACK_S := 10.0      # cast anyway after this long
const POCKET_R := 0.125       # four-point arena: pockets start here (circuit.gd)

# Launch envelopes. Speeds scale with the CPU speed range (min, max); with the
# default 0.5-1.2 m/s they are attack 0.9-1.3, defense 0.45-0.7, stamina 0.35-0.55.
const ATTACK_AIM := 0.6
const ATTACK_SPEED := Vector2(0.75, 1.3 / 1.2)      # x range max
const DEFENSE_SPEED := Vector2(0.9, 1.4)            # x range min
const DEFENSE_RPM := 300.0
const STAMINA_ANGLE := Vector2(20.0, 35.0)
const STAMINA_SPEED := Vector2(0.7, 1.1)            # x range min
const SPEED_FLOOR := 0.3                            # battle_game SPEED_MIN
const STAMINA_RPM := 400.0


# pick = [aim deg, speed m/s, rpm] from the CPU's legacy draws; limits = the
# speed and spin range those draws came from. The same three random draws are
# reused, so a seed stays a seed.
static func launch(role: int, pick: PackedFloat64Array, limits: PackedFloat64Array,
        spread: float, rpm_limits: Vector2) -> PackedFloat64Array:
    var aim := pick[0]
    var speed := pick[1]
    var rpm := pick[2]
    var u := clampf(inverse_lerp(limits[0], limits[1], speed), 0.0, 1.0) if limits[1] > limits[0] else 0.5
    match role:
        1:
            speed = lerpf(DEFENSE_SPEED.x, DEFENSE_SPEED.y, u) * limits[0]
            rpm += DEFENSE_RPM
        2:
            aim *= ATTACK_AIM
            speed = lerpf(ATTACK_SPEED.x, ATTACK_SPEED.y, u) * limits[1]
        3:
            var side := -1.0 if aim < 0.0 else 1.0
            aim = side * lerpf(STAMINA_ANGLE.x, STAMINA_ANGLE.y, absf(pick[0]) / spread)
            speed = lerpf(STAMINA_SPEED.x, STAMINA_SPEED.y, u) * limits[0]
            rpm += STAMINA_RPM
    speed = maxf(speed, SPEED_FLOOR)
    rpm = clampf(roundf(rpm / 100.0) * 100.0, rpm_limits.x, rpm_limits.y)
    return PackedFloat64Array([aim, speed, rpm])


# Called once per physics step while the CPU's skill is charged.
static func should_cast(game, t: float) -> bool:
    if t >= FALLBACK_S:
        return true
    var me: DiagnosticTop = game.cpu
    var foe: DiagnosticTop = game.player
    var edge: float = POCKET_R if game.league else game.arena.radius
    var p := Vector3(me.global_position.x, 0.0, me.global_position.z)
    var v := Vector3(me.linear_velocity.x, 0.0, me.linear_velocity.z)
    var r := p.length()
    var outward := v.dot(p / r) if r > 1e-4 else 0.0
    var gap := Vector3(foe.global_position.x - p.x, 0.0, foe.global_position.z - p.z)
    var dist := gap.length()
    var rel := Vector3(foe.linear_velocity.x - v.x, 0.0, foe.linear_velocity.z - v.z)
    var closing := -rel.dot(gap / dist) if dist > 1e-4 else 0.0
    var foe_r := Vector2(foe.global_position.x, foe.global_position.z).length()
    match game.cpu_type:
        0:
            return true   # casting as soon as it is charged measured best (M7.0 sweep)
        1:
            return (dist < 0.07 and closing > 0.5) or (r > 0.7 * edge and outward > 0.2) \
                or game.burst.damage[1] >= 0.6
        2:
            return dist < 0.055 or (dist < 0.09 and foe_r > 0.45 * edge)
        3:
            return me.current_rpm() < maxf(1100.0, 0.7 * game.cpu_rpm)
    return true
