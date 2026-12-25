extends PhysicsTestRunner

# Timing of the physics alone (M1.5 follow-up): runs each named case once,
# launches it, then times every physics step by the wall clock between
# consecutive physics callbacks, first with the diagnostics recording
# every step and then without (no collector), so the cost of the
# simulation itself shows apart from the cost of measuring it.
#
# Command line (after "--"):
#   cases=A5-01,A1-01   cases to time (default A5-01)
#   steps=2880          steps timed in each mode (default 3 s of the case)
#   out=<file>          CSV with one line per case and mode

var _bench: Array[PhysicsTestCase] = []
var _bench_index: int = -1
var _mode: int = 0           # 0 with diagnostics, 1 without
var _left: int = 0
var _warmup: int = 0
var _last_usec: int = 0
var _sum_usec: int = 0
var _max_usec: int = 0
var _counted: int = 0
var _steps_wanted: int = 0
var _lines: Array[String] = []
var _out: String = "user://benchmark.csv"


func _ready() -> void:
    _build_world()
    var args := _parse_args()
    _out = str(args.get("out", _out))
    _steps_wanted = int(args.get("steps", "0"))
    _bench = _load_cases(str(args.get("cases", "A5-01")))
    _lines.append("engine,test_id,physics_hz,mode,steps,mean_us,max_us,"
        + "realtime_factor")
    phase = "idle"
    _next_bench()


func _next_bench() -> void:
    _mode += 1
    if _bench_index < 0 or _mode > 1:
        _bench_index += 1
        _mode = 0
    if _bench_index >= _bench.size():
        var f := FileAccess.open(_out, FileAccess.WRITE)
        for line in _lines:
            f.store_line(line)
            print(line)
        f.close()
        get_tree().quit(0)
        return
    var test := _bench[_bench_index]
    cases = [test]
    case_index = 0
    test2 = PhysicsStateReset.second_top_case(test) if test.top2_enabled else null
    collector = DiagnosticCollector.new()
    collector.begin(test, 1)
    collector2 = null
    if test2 != null:
        collector2 = DiagnosticCollector.new()
        collector2.begin(test2, 1)
    top.collector = collector if _mode == 0 else null
    top2.collector = collector2 if _mode == 0 else null
    PhysicsStateReset.reset(test, top, floor_body, floor_shape,
        wall_body, wall_shape, edge_body, top2)
    hold_steps = 0
    _warmup = 0
    _sum_usec = 0
    _max_usec = 0
    _counted = 0
    _left = _steps_wanted if _steps_wanted > 0 else int(test.physics_hz * 3)
    phase = "hold"


func _physics_process(delta: float) -> void:
    var now := Time.get_ticks_usec()
    match phase:
        "hold":
            var want: float = 1.0 / _current().physics_hz
            if absf(delta - want) > want * 1e-6:
                hold_steps = 0
                return
            hold_steps += 1
            if hold_steps >= HOLD_STEPS:
                PhysicsStateReset.launch(_current(), top)
                if test2 != null:
                    PhysicsStateReset.launch_second(_current(), top2)
                phase = "bench"
                _last_usec = now
        "bench":
            # Skip the first steps (contacts settling, caches warming).
            _warmup += 1
            if _warmup > 10:
                var dt := now - _last_usec
                _sum_usec += dt
                _max_usec = maxi(_max_usec, dt)
                _counted += 1
                _left -= 1
            _last_usec = now
            if _left <= 0:
                var test := _current()
                var mean := float(_sum_usec) / maxf(1.0, _counted)
                _lines.append("%s,%s,%d,%s,%d,%.2f,%d,%.2f" % [
                    str(ProjectSettings.get_setting("physics/3d/physics_engine")),
                    test.test_id, test.physics_hz,
                    "diagnostics" if _mode == 0 else "physics_only",
                    _counted, mean, _max_usec,
                    (1e6 / test.physics_hz) / maxf(mean, 1e-3)])
                top.collector = null
                top2.collector = null
                top.hold(PhysicsStateReset.PARK)
                top2.hold(PhysicsStateReset.PARK2)
                phase = "idle"
                _next_bench()