extends RefCounted

const VERSION := 1
const LIMIT_BYTES := 262144
const WINDOW := 8.0
var path := "user://spin_highlight"


func _valid(data) -> bool:
    if not data is Dictionary or data.get("version") != VERSION:
        return false
    if typeof(data.get("serial")) != TYPE_INT or data.serial < 1 or data.serial > 0x7ffffffe:
        return false
    if typeof(data.get("field")) != TYPE_INT or data.field not in [0, 1, 2]:
        return false
    if typeof(data.get("hz")) != TYPE_FLOAT or not is_finite(data.hz) or data.hz < 30 or data.hz > 240:
        return false
    if not data.get("frames") is Array or data.frames.size() < 4 or data.frames.size() > 4000 or data.frames.size() % 2:
        return false
    if typeof(data.get("peak")) != TYPE_FLOAT or not is_finite(data.peak):
        return false
    if data.peak != -1.0 and (data.peak < 0 or data.peak > (data.frames.size() / 2.0 - 1) / data.hz):
        return false
    for frame in data.frames:
        if typeof(frame) != TYPE_TRANSFORM3D or not frame.is_finite() or frame.origin.length() > 4:
            return false
    return true


func _slot(index: int) -> String:
    return "%s_%d.bin" % [path, index]


func _read(index: int) -> Dictionary:
    var f := FileAccess.open(_slot(index), FileAccess.READ)
    if not f or f.get_length() < 8 or f.get_length() > LIMIT_BYTES:
        return {}
    if f.get_32() != f.get_length() - 4:
        return {}
    f.seek(0)
    var data = f.get_var(false)
    return data if _valid(data) else {}


func load_latest() -> Dictionary:
    var a := _read(0)
    var b := _read(1)
    return b if b.get("serial", 0) > a.get("serial", 0) else a


func save(tape: Array[Transform3D], source_hz: float, peak: float, field: int) -> bool:
    if tape.size() < 4 or tape.size() % 2 or not is_finite(source_hz) or source_hz < 30 or source_hz > 10000:
        return false
    var last := (tape.size() >> 1) - 1
    var duration := last / source_hz
    var stride := maxi(1, roundi(source_hz / 120.0))
    var hit := is_finite(peak) and peak >= 0 and peak <= duration
    var first := floori(clampf(peak - 3.0 if hit else duration - WINDOW, 0.0, maxf(0, duration - WINDOW)) * source_hz)
    var limit := mini(last, first + floori(WINDOW * source_hz))
    if limit - first < stride:
        stride = maxi(1, limit - first)
    var frames: Array[Transform3D] = []
    for i in range(first, limit + 1, stride):
        frames.append(tape[i * 2])
        frames.append(tape[i * 2 + 1])
    var hz := source_hz / stride
    var local_peak := clampf(peak - first / source_hz, 0.0, (frames.size() / 2.0 - 1) / hz) if hit else -1.0
    var seq: int = load_latest().get("serial", 0) + 1
    var data := {"version": VERSION, "serial": seq, "field": field, "frames": frames, "hz": hz, "peak": local_peak}
    if not _valid(data):
        return false
    var target := ProjectSettings.globalize_path(_slot(seq % 2))
    var temp := target + ".tmp"
    var f := FileAccess.open(temp, FileAccess.WRITE)
    if not f:
        return false
    f.store_var(data, false)
    f.flush()
    var ok := f.get_error() == OK and f.get_position() <= LIMIT_BYTES
    f.close()
    if ok:
        # Only the inactive slot is replaced; the last good clip survives an interrupted write.
        return DirAccess.rename_absolute(temp, target) == OK
    return false
