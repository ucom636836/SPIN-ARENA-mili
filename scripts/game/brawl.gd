extends RefCounted

# M9.0 real-time brawl (即時格鬥): both tops are steered during the battle and
# fight with dashes, three skills on cooldowns, an ultimate and two items.
# The first top without armour (hp) or spin loses; at the time limit the
# larger share of armour wins.
#
# The tops are still the physical ones: steering, dashes and knockback are
# impulses, and the engine and contact solver decide every collision. Two
# assists exist only in this mode: hold_up() keeps the axis near upright and
# the RPM on the spin gauge, and steer() bounces a top back at FENCE before
# its rim can climb the wall. The other modes never create this object.

const Workshop := preload("res://scripts/game/workshop.gd")
const TIME_LIMIT := 60.0
const RPM_EMPTY := 500.0
const RPM_FULL := 2600.0
const FENCE := 0.114
const TOP_SPEED := 1.7
const CRUISE := 0.40
const ACCEL := 10.0             # m/s2; the tip's friction takes about 4 of it
const DASH_SPEED := 1.05
const DASH_S := 0.20
const DASH_CD := 1.4
const DASH_SPIN := 2.0
const HIT_GAP := 0.12
const GRAZE := 0.06            # m/s closing speed; slower contacts only rub
const ZONE_REACH := 0.070      # a field's centre stays on the flat floor

# Order: balance, defence, attack, stamina.
const HP := [11700.0, 12300.0, 10900.0, 11300.0]
const ATTACK := [1.10, 0.88, 1.10, 1.06]
const SPEED := [1.0, 0.92, 1.10, 1.0]
const DRAIN := [0.80, 0.80, 0.95, 0.50]      # spin % per second

# kind: bolt, pull, shield, blast, charge, zone, spin. Damage is before
# attack and guard factors; zone damage is per second.
const SKILLS := [
    [{"name": "星矢", "kind": "bolt", "cd": 5.0, "damage": 420.0},
        {"name": "引力環", "kind": "pull", "cd": 9.0, "damage": 260.0},
        {"name": "星塵領域", "kind": "zone", "cd": 12.0, "damage": 150.0, "slow": 0.5},
        {"name": "星環新星", "kind": "blast", "cd": 0.0, "damage": 1250.0, "reach": 0.115}],
    [{"name": "翠晶護盾", "kind": "shield", "cd": 10.0, "time": 2.6},
        {"name": "震地", "kind": "blast", "cd": 7.0, "damage": 480.0, "reach": 0.075},
        {"name": "癒合領域", "kind": "zone", "cd": 14.0, "damage": 60.0, "heal": 130.0},
        {"name": "翠晶堡壘", "kind": "blast", "cd": 0.0, "damage": 950.0, "reach": 0.105, "time": 3.0}],
    [{"name": "赤焰突擊", "kind": "charge", "cd": 6.0, "damage": 430.0},
        {"name": "火矢", "kind": "bolt", "cd": 5.5, "damage": 400.0},
        {"name": "熔岩領域", "kind": "zone", "cd": 12.0, "damage": 230.0},
        {"name": "焚天烈衝", "kind": "charge", "cd": 0.0, "damage": 1250.0}],
    [{"name": "紫電", "kind": "bolt", "cd": 5.0, "damage": 330.0, "steal": 5.0},
        {"name": "續轉", "kind": "spin", "cd": 12.0, "gain": 14.0},
        {"name": "雷域", "kind": "zone", "cd": 12.0, "damage": 140.0, "drain": 3.0},
        {"name": "雷暴", "kind": "blast", "cd": 0.0, "damage": 1050.0, "reach": 0.115, "steal": 12.0}],
]
const ULTIMATE := 3
const ZONE_R := 0.052
const ZONE_S := 4.0
const BOLT_SPEED := 0.62
const BOLT_S := 1.1
const MEND := 0.18              # item 0: share of full hp
const RESPIN := 28.0            # item 1: spin %

# Each side's keys: left, right, up, down.
const MOVE := [[KEY_A, KEY_D, KEY_W, KEY_S], [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]]
const ACTIONS := [
    {KEY_SPACE: "dash", KEY_1: "skill0", KEY_2: "skill1", KEY_3: "skill2", KEY_R: "skill3", KEY_SHIFT: "skill3", KEY_Q: "item0", KEY_E: "item1"},
    {KEY_ENTER: "dash", KEY_KP_ENTER: "dash", KEY_J: "skill0", KEY_K: "skill1", KEY_L: "skill2", KEY_I: "skill3", KEY_U: "item0", KEY_O: "item1"},
]

# The CPU by level: seconds between decisions, chance to use a ready skill,
# damage it deals, share of incoming bolts it dodges.
const THINK := [0.55, 0.30, 0.16]
const CAST := [0.18, 0.40, 0.70]
const PUNCH := [0.70, 0.95, 1.08]
const DODGE := [0.0, 0.35, 0.75]

class Fighter:
    var top: DiagnosticTop
    var role := 0
    var max_hp := 1.0
    var hp := 1.0
    var spin := 100.0
    var energy := 0.0
    var attack := 1.0
    var guard := 1.0
    var pace := 1.0
    var drain := 1.0
    var cooldown := [0.0, 0.0, 0.0, 0.0]
    var dash_cd := 0.0
    var dash := 0.0
    var heading := Vector3.ZERO
    var charge := 0.0          # bonus damage of a charge skill's next hit
    var stagger := 0.0
    var shield := 0.0
    var slow := 1.0
    var items := [1, 1]
    var wish := Vector3.ZERO   # steering, length 0 to 1
    var before := Vector3.ZERO # velocity ahead of the last physics step
    var dealt := 0.0
    var brain := 0.0
    var plan := Vector3.ZERO
    var bot := false

var sides: Array[Fighter] = [Fighter.new(), Fighter.new()]
var zones: Array[Dictionary] = []
var bolts: Array[Dictionary] = []
var numbers: Array[Dictionary] = []   # damage text for the HUD
var time := 0.0
var level := 1
var art                               # brawl_fx.gd, or null without a view
var rng := RandomNumberGenerator.new()
var _next_hit := 0.0
var _touching := false


func setup(game, starts: Vector2) -> void:
    level = game.difficulty
    rng.seed = game.seed_value * 7919 + 17
    for i in 2:
        var s := sides[i]
        s.top = game.player if i == 0 else game.cpu
        s.role = game.player_type if i == 0 else game.cpu_type
        s.bot = game.autoplay or (i == 1 and not game.local_duel)
        var parts: Vector3i = game.workshops[s.top].parts
        # Parts lean the preset's numbers a little; locks guard, tips trade
        # speed for spin.
        var grip := inverse_lerp(0.33, 0.54, Workshop.MU[parts.z])
        s.max_hp = HP[s.role]
        s.hp = s.max_hp
        s.spin = starts[i]
        s.attack = ATTACK[s.role]
        if s.bot and not game.autoplay:
            s.attack *= PUNCH[level]
        s.guard = 1.0 + 0.02 * (Workshop.BLADES[parts.y] - 5)
        s.pace = SPEED[s.role] * lerpf(0.95, 1.05, grip)
        s.drain = DRAIN[s.role] * lerpf(0.85, 1.15, grip)


static func rpm_for(spin: float) -> float:
    return lerpf(RPM_EMPTY, RPM_FULL, spin / 100.0)


func flat(v: Vector3) -> Vector3:
    return Vector3(v.x, 0.0, v.z)


func toward(i: int) -> Vector3:
    return flat(sides[1 - i].top.global_position - sides[i].top.global_position)


# "" or the reason the battle ended; the loser(s) as a bit mask in `lost`.
var lost := 0

func tick(game, dt: float) -> String:
    time += dt
    for i in 2:
        var s := sides[i]
        s.spin = maxf(0.0, s.spin - s.drain * dt)
        s.energy = minf(100.0, s.energy + 4.0 * dt)
        s.dash_cd = maxf(0.0, s.dash_cd - dt)
        s.stagger = maxf(0.0, s.stagger - dt)
        s.shield = maxf(0.0, s.shield - dt)
        for k in 3:
            s.cooldown[k] = maxf(0.0, s.cooldown[k] - dt)
        if s.dash > 0.0:
            s.dash -= dt
            if s.dash <= 0.0:
                s.charge = 0.0
        if s.bot:
            _think(game, i, dt)
    _collide(game)
    _run_zones(dt)
    _run_bolts(game, dt)
    for i in 2:
        steer(i, dt)
        hold_up(sides[i], dt)
    for n in numbers:
        n.age += dt
    while not numbers.is_empty() and numbers[0].age > 0.9:
        numbers.pop_front()
    return _verdict()


func _verdict() -> String:
    lost = 0
    var dead := 0
    for i in 2:
        if sides[i].hp <= 0.0:
            dead |= 1 << i
        if sides[i].hp <= 0.0 or sides[i].spin <= 0.0:
            lost |= 1 << i
    if lost != 0:
        if lost == 3:
            return "both_ko" if dead == 3 else "both_spin_out"
        return "ko" if dead == lost else "spin_out"
    if time >= TIME_LIMIT:
        var gap := sides[0].hp / sides[0].max_hp - sides[1].hp / sides[1].max_hp
        lost = 3 if absf(gap) < 0.0001 else (2 if gap > 0.0 else 1)
        return "time_limit"
    return ""


# ---- movement ----

func steer(i: int, dt: float) -> void:
    var s := sides[i]
    var full := s.top.linear_velocity
    var v := flat(full)
    var goal := v
    if s.dash > 0.0:
        goal = v.move_toward(s.heading * DASH_SPEED * (1.25 if s.charge > 0.0 else 1.0), 40.0 * dt)
    else:
        var grip := ACCEL * (0.25 if s.stagger > 0.0 else 1.0)
        goal = v.move_toward(s.wish.limit_length(1.0) * CRUISE * s.pace * s.slow, grip * dt)
    var out := flat(s.top.global_position)
    if out.length() > FENCE:
        var n := out.normalized()
        var speed := goal.dot(n)
        if speed > 0.0:
            goal -= n * speed * 1.55
            if speed > 0.35:
                s.dash = 0.0
                s.charge = 0.0
                s.stagger = maxf(s.stagger, 0.12)
                if art:
                    art.bounce(s.top.global_position + n * DiagnosticTop.RADIUS, speed)
    goal = goal.limit_length(TOP_SPEED)
    goal.y = minf(full.y, 0.1)
    s.top.apply_central_impulse((goal - full) * s.top.mass)
    s.before = flat(goal)


# Set the angular momentum of a top whose axis turns towards `up` (leaning a
# little into its motion) at the gauge's RPM. Tuned so hard steering and
# impacts stay under about 7 degrees of tilt.
func hold_up(s: Fighter, dt: float) -> void:
    var axis := s.top.global_basis.orthonormalized().y
    var up := (Vector3.UP + flat(s.top.linear_velocity) * 0.12).normalized()
    var turn := -1.0 if s.top._true_omega.dot(axis) < 0.0 else 1.0
    var target := axis * (turn * s.top.inertia.y * rpm_for(s.spin) * TAU / 60.0) \
        + axis.cross(up) * (s.top.inertia.x * 30.0)
    s.top.apply_torque_impulse((target - s.top._momentum) * minf(1.0, 480.0 * dt))


func push(i: int, impulse: Vector3) -> void:
    sides[i].top.apply_central_impulse(impulse * sides[i].top.mass)
    sides[i].stagger = maxf(sides[i].stagger, 0.22)


# ---- damage ----

func hurt(i: int, amount: float, by: int, small := false) -> void:
    var s := sides[i]
    if s.hp <= 0.0 or amount <= 0.0:
        return
    amount *= sides[by].attack / s.guard * (0.3 if s.shield > 0.0 else 1.0)
    s.hp = maxf(0.0, s.hp - amount)
    sides[by].dealt += amount
    sides[by].energy = minf(100.0, sides[by].energy + amount * 0.012)
    s.energy = minf(100.0, s.energy + amount * 0.008)
    _number(i, amount, small, Color("ffd34d") if i == 1 else Color("ff7466"))


func mend(i: int, amount: float, small := false) -> void:
    var s := sides[i]
    var gain := minf(amount, s.max_hp - s.hp)
    s.hp += gain
    if gain > 0.0:
        _number(i, gain, small, Color("67f58c"))


# Ticks of the same zone add up in one number instead of a stream of them.
func _number(i: int, amount: float, small: bool, tint: Color) -> void:
    if small:
        for n in numbers:
            if n.small and n.side == i and n.tint == tint and n.age < 0.45:
                n.amount += amount
                return
    numbers.append({"side": i, "at": sides[i].top.global_position + Vector3.UP * 0.035,
        "amount": amount, "small": small, "tint": tint, "age": 0.0})
    if numbers.size() > 16:
        numbers.pop_front()


# A new contact hurts both, each by how fast the other was closing in.
func _collide(game) -> void:
    var touching: bool = sides[0].top.touching_other_top()
    var fresh := touching and not _touching and time >= _next_hit
    _touching = touching
    if not fresh:
        return
    _next_hit = time + HIT_GAP
    var line := toward(0).normalized()
    if maxf(sides[0].before.dot(line), -sides[1].before.dot(line)) < GRAZE:
        return
    for i in 2:
        var s := sides[i]
        var into := line if i == 0 else -line
        var closing := maxf(0.0, s.before.dot(into))
        var damage := 60.0 + 330.0 * closing * lerpf(0.75, 1.1, s.spin / 100.0)
        if s.charge > 0.0:
            damage += s.charge
            s.charge = 0.0
            if art:
                art.blast(s.top.global_position, 0.07, s.role)
        hurt(1 - i, damage, i)
        sides[1 - i].spin = maxf(0.0, sides[1 - i].spin - 1.6 * closing)
        push(1 - i, into * (0.12 + 0.45 * closing))
        s.dash = minf(s.dash, 0.03)


# ---- actions ----

func act(game, i: int, action: String) -> bool:
    var s := sides[i]
    if action == "dash":
        if s.dash_cd > 0.0 or s.spin <= DASH_SPIN + 1.0:
            return false
        _start_dash(i, s.wish.normalized() if s.wish.length() > 0.1 else toward(i).normalized())
        s.dash_cd = DASH_CD
        s.spin -= DASH_SPIN
        if game.audio:
            game.audio.cue("rail", -19.0, 1.35 if i == 0 else 1.15)
        return true
    if action.begins_with("item"):
        var k := int(action.right(1))
        if s.items[k] <= 0 or (k == 0 and s.hp >= s.max_hp) or (k == 1 and s.spin >= 99.0):
            return false
        s.items[k] -= 1
        if k == 0:
            mend(i, s.max_hp * MEND)
        else:
            s.spin = minf(100.0, s.spin + RESPIN)
        if art:
            art.pulse(s.top, Color("67f58c") if k == 0 else Color("ffd34d"))
        if game.audio:
            game.audio.cue("recharge", -14.0, 1.3)
        return true
    return _cast(game, i, int(action.right(1)))


func _start_dash(i: int, direction: Vector3) -> void:
    var s := sides[i]
    s.heading = direction if direction.length() > 0.5 else Vector3.RIGHT
    s.dash = DASH_S
    s.stagger = 0.0


func ready(i: int, slot: int) -> bool:
    return sides[i].energy >= 99.999 if slot == ULTIMATE else sides[i].cooldown[slot] <= 0.0


func _cast(game, i: int, slot: int) -> bool:
    if not ready(i, slot):
        return false
    var s := sides[i]
    var skill: Dictionary = SKILLS[s.role][slot]
    if slot == ULTIMATE:
        s.energy = 0.0
    else:
        s.cooldown[slot] = skill.cd
    var here := flat(s.top.global_position)
    var gap := toward(i)
    var aim := gap.normalized() if gap.length() > 0.001 else Vector3.RIGHT
    if skill.has("time"):
        s.shield = skill.time
    match skill.kind:
        "bolt":
            bolts.append({"owner": i, "at": here + aim * 0.03, "v": aim * BOLT_SPEED, "left": BOLT_S, "skill": skill})
            if art:
                art.add_bolt(bolts[-1], s.role)
        "zone":
            zones.append({"owner": i, "at": here.limit_length(ZONE_REACH), "left": ZONE_S, "skill": skill})
            if art:
                art.add_zone(zones[-1], s.role)
        "blast":
            if art:
                art.blast(here, skill.reach, s.role)
            if gap.length() <= skill.reach:
                hurt(1 - i, skill.damage, i)
                push(1 - i, aim * 0.75)
                _steal(i, skill)
        "pull":
            if art:
                art.blast(here, 0.11, s.role, true)
            if gap.length() <= 0.16:
                hurt(1 - i, skill.damage, i)
                push(1 - i, -aim * 0.9)
        "charge":
            s.charge = skill.damage
            _start_dash(i, aim)
            s.dash = 0.32
        "spin":
            s.spin = minf(100.0, s.spin + skill.gain)
            if art:
                art.pulse(s.top, Color("c09aff"))
    game.brawl_cast(i, s.role, slot, skill.name)
    return true


func _steal(i: int, skill: Dictionary) -> void:
    if skill.has("steal"):
        var amount := minf(skill.steal, sides[1 - i].spin)
        sides[1 - i].spin -= amount
        sides[i].spin = minf(100.0, sides[i].spin + amount)


func _run_zones(dt: float) -> void:
    for s in sides:
        s.slow = 1.0
    for z in zones.duplicate():
        z.left -= dt
        if z.left <= 0.0:
            zones.erase(z)
            continue
        var foe: int = 1 - z.owner
        if flat(sides[foe].top.global_position).distance_to(z.at) <= ZONE_R:
            hurt(foe, z.skill.damage * dt, z.owner, true)
            sides[foe].slow = minf(sides[foe].slow, z.skill.get("slow", 1.0))
            sides[foe].spin = maxf(0.0, sides[foe].spin - z.skill.get("drain", 0.0) * dt)
        if z.skill.has("heal") and flat(sides[z.owner].top.global_position).distance_to(z.at) <= ZONE_R:
            mend(z.owner, z.skill.heal * dt, true)


func _run_bolts(game, dt: float) -> void:
    for b in bolts.duplicate():
        b.left -= dt
        var foe: int = 1 - b.owner
        var gap := flat(sides[foe].top.global_position) - b.at as Vector3
        # Bends slightly towards the target, so a sidestep or dash dodges it.
        b.v = (b.v as Vector3).slerp(gap.normalized() * BOLT_SPEED, minf(1.0, 1.6 * dt)) \
            if gap.length() > 0.001 and (b.v as Vector3).normalized().dot(gap.normalized()) > -0.9 else b.v
        b.at += b.v * dt
        if gap.length() <= DiagnosticTop.RADIUS + 0.007:
            hurt(foe, b.skill.damage, b.owner)
            push(foe, (b.v as Vector3).normalized() * 0.35)
            _steal(b.owner, b.skill)
            if art:
                art.blast(b.at, 0.04, sides[b.owner].role)
            if game.audio:
                game.audio.hit(time, 1.2)
            b.left = 0.0
        if b.left <= 0.0 or (b.at as Vector3).length() > 0.142:
            b.left = 0.0
            bolts.erase(b)


# ---- CPU ----

func _think(game, i: int, dt: float) -> void:
    var s := sides[i]
    s.brain -= dt
    if s.brain > 0.0:
        return
    s.brain = THINK[level] * rng.randf_range(0.8, 1.25)
    var gap := toward(i)
    var near := gap.length()
    var aim := gap.normalized()
    var side := aim.cross(Vector3.UP) * (1.0 if rng.randf() < 0.5 else -1.0)
    var here := flat(s.top.global_position)
    var hurting := s.hp / s.max_hp
    # Press on, circle, or back off to let the cooldowns return.
    var roll := rng.randf()
    var eager: float = [0.62, 0.52, 0.70, 0.58][s.role]
    s.wish = aim if roll < eager else (side * 0.8 + aim * 0.3 if roll < 0.88 else side - aim * 0.7)
    for z in zones:
        if z.owner != i and here.distance_to(z.at) < ZONE_R + 0.01 and rng.randf() < 0.4 + DODGE[level]:
            s.wish = here - z.at as Vector3 if here.distance_to(z.at) > 0.005 else side
    for b in bolts:
        if b.owner != i and here.distance_to(b.at) < 0.09 and rng.randf() < DODGE[level]:
            s.wish = (b.v as Vector3).normalized().cross(Vector3.UP)
            act(game, i, "dash")
    if here.length() > 0.095:
        s.wish -= here.normalized() * 0.8
    s.wish = s.wish.normalized()
    if hurting < 0.5 and rng.randf() < CAST[level]:
        act(game, i, "item0")
    if s.spin < 45.0 and rng.randf() < CAST[level]:
        act(game, i, "item1")
    for slot in [3, 0, 1, 2]:
        if ready(i, slot) and rng.randf() < CAST[level] and _useful(s, SKILLS[s.role][slot], near):
            act(game, i, "skill%d" % slot)
            return
    if near < 0.10 and s.wish.dot(aim) > 0.7 and rng.randf() < CAST[level] + 0.15:
        act(game, i, "dash")


func _useful(s: Fighter, skill: Dictionary, near: float) -> bool:
    match skill.kind:
        "blast":
            return near < skill.reach * 0.9
        "zone":
            return near < ZONE_R or skill.has("heal")
        "shield":
            return near < 0.08
        "charge":
            return near < 0.15
        "spin":
            return s.spin < 80.0
        "pull":
            return near > 0.06
    return true
