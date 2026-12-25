class_name BattleJudge
extends RefCounted

# M1.5: battle state and result for two tops, from measured physical state
# only (no hit points, no damage). Each physics step, once both tops'
# samples of that step are in, a top has lost when
#   - fall: its body has touched the floor for fall_hold_s without a break
#     (a wobbling rim grazing the floor for a step or two is not a fall),
#   - spin_out: its spin is below stop_rpm.
# The first step at which a top has lost ends the battle: the other top
# wins, or it is a draw if both lost at that same step. Reaching the time
# limit with both still in is a draw. The arena has a vertical wall, so a
# top cannot leave it and there is no ring-out.

enum State { READY, RUNNING, FINISHED }

const WINNER_NONE: int = -1
const DRAW: int = 0

var time_limit_s: float = 60.0
var stop_rpm: float = 60.0
var fall_hold_s: float = 0.1

var state: int = State.READY
var winner: int = WINNER_NONE     # 0 draw, 1 or 2
var reason: String = ""           # fall, spin_out, both_fall, ..., time_limit
var end_time: float = -1.0
var end_step: int = -1
# Per top: [loss reason, or ""] and the time its body went onto the floor.
var losses: Array[String] = ["", ""]
var _floor_since: Array[float] = [-1.0, -1.0]
var _pending := {}   # step -> [sample of top 1 or null, sample of top 2 or null]


func _init(test: PhysicsTestCase) -> void:
    time_limit_s = test.battle_time_limit_s
    stop_rpm = test.battle_stop_rpm
    fall_hold_s = test.battle_fall_hold_s


# One top's sample: which (1 or 2), step, time, |RPM|, body on the floor.
func add(which: int, step: int, time: float, rpm: float, body_on_floor: bool) -> void:
    if state == State.FINISHED:
        return
    state = State.RUNNING
    var pair: Array = _pending.get(step, [null, null])
    pair[which - 1] = {"time": time, "rpm": rpm, "floor": body_on_floor}
    _pending[step] = pair
    if pair[0] == null or pair[1] == null:
        return
    _pending.erase(step)
    _judge(step, pair)


func _judge(step: int, pair: Array) -> void:
    var t: float = pair[0].time
    for i in 2:
        var s: Dictionary = pair[i]
        if s.floor:
            if _floor_since[i] < 0.0:
                _floor_since[i] = s.time
        else:
            _floor_since[i] = -1.0
        losses[i] = ""
        if _floor_since[i] >= 0.0 and s.time - _floor_since[i] >= fall_hold_s - 1e-9:
            losses[i] = "fall"
        elif s.rpm < stop_rpm:
            losses[i] = "spin_out"
    var lost1: bool = not losses[0].is_empty()
    var lost2: bool = not losses[1].is_empty()
    if lost1 and lost2:
        _finish(DRAW, "both_" + losses[0] if losses[0] == losses[1]
            else losses[0] + "_and_" + losses[1], t, step)
    elif lost1:
        _finish(2, losses[0], t, step)
    elif lost2:
        _finish(1, losses[1], t, step)
    elif t >= time_limit_s:
        _finish(DRAW, "time_limit", t, step)


func _finish(who: int, why: String, t: float, step: int) -> void:
    state = State.FINISHED
    winner = who
    reason = why
    end_time = t
    end_step = step


func finished() -> bool:
    return state == State.FINISHED


func summary() -> String:
    if not finished():
        return "battle not decided"
    var who: String = "draw" if winner == DRAW else "top %d wins" % winner
    return "%s (%s) at %.6f s, step %d" % [who, reason, end_time, end_step]
