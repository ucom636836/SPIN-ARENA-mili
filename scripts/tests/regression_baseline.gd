class_name RegressionBaseline
extends RefCounted

# Regression check: compares this run's test_summary rows with a stored
# baseline summary, metric by metric, each within its own tolerance.
#
# A change to physics settings, the top or the framework that moves a
# result outside its tolerance is reported as a regression, even when
# the case itself still passes its own limits.
#
# The tolerances cover the known run-to-run spread (two bit-identical
# outcomes per wall case from simultaneous-contact solve order, at most
# 0.56 RPM and 0.06 deg) with room to spare, and stay well below the
# effects the cases measure.

const DEFAULT_PATH := "res://resources/baseline/test_summary_baseline.csv"
const JOLT_PATH := "res://resources/baseline/test_summary_baseline_jolt.csv"


# Each engine keeps its own baseline: numbers from one engine are never a
# reference for another (M1.0 review).
static func default_path() -> String:
    var engine := str(ProjectSettings.get_setting("physics/3d/physics_engine", ""))
    return JOLT_PATH if engine == "Jolt Physics" else DEFAULT_PATH
# metric -> [absolute tolerance, relative tolerance]; a value passes if
# |current - baseline| <= abs + rel * |baseline|. -1 in a time column
# means "never happened": both sides must agree on that.
const TOLERANCES := {
    "max_tilt": [0.5, 0.0],
    "fall_time": [0.05, 0.0],
    "stable_spin_duration": [0.1, 0.0],
    "energy_change": [0.0002, 0.0],
    "energy_rebound_ratio": [0.00001, 0.2],
    "max_penetration_mm": [0.05, 0.0],
    "repeat_rpm_diff": [0.5, 0.0],
    "initial_rpm": [0.1, 0.0],
    "mean_restitution": [0.005, 0.0],
    "max_wall_penetration_mm": [0.05, 0.0],
    "max_tilt_after_wall": [0.5, 0.0],
    "precession_rate": [0.0, 0.002],
}
const NEVER_COLUMNS := ["fall_time"]

# Rows of the last compare(): [test_id, metric, baseline, current, allowed, result]
var rows: Array = []
var regressions: int = 0
var new_cases := PackedStringArray()
var missing := false


static func parse(lines: Array) -> Dictionary:
    # test_id -> {column: text}. Only the last column (notes) may hold
    # commas, so split the rest and keep the remainder whole.
    var out := {}
    if lines.is_empty():
        return out
    var header: PackedStringArray = str(lines[0]).split(",")
    for i in range(1, lines.size()):
        var line := str(lines[i]).strip_edges()
        if line.is_empty():
            continue
        var cells := line.split(",", true, header.size() - 1)
        var row := {}
        for c in range(mini(cells.size(), header.size())):
            row[header[c]] = cells[c]
        out[row.get("test_id", "")] = row
    return out


static func read_file(path: String) -> Array:
    var lines: Array = []
    if not FileAccess.file_exists(path):
        return lines
    var file := FileAccess.open(path, FileAccess.READ)
    if file == null:
        return lines
    while not file.eof_reached():
        var line := file.get_line()
        if not line.is_empty():
            lines.append(line)
    return lines


static func write_file(path: String, lines: Array) -> bool:
    DirAccess.make_dir_recursive_absolute(path.get_base_dir())
    var file := FileAccess.open(path, FileAccess.WRITE)
    if file == null:
        return false
    for line in lines:
        file.store_line(str(line))
    file.close()
    return true


# status_only: ids whose metrics are not reproducible between processes;
# only their PASS/FAIL is compared.
func compare(baseline_lines: Array, current_lines: Array,
        status_only: Array = []) -> void:
    rows = []
    regressions = 0
    new_cases = PackedStringArray()
    missing = baseline_lines.is_empty()
    if missing:
        return
    var base := parse(baseline_lines)
    var now := parse(current_lines)
    var ids: Array = now.keys()
    ids.sort()
    for id in ids:
        if not base.has(id):
            new_cases.append(id)
            continue
        var b: Dictionary = base[id]
        var c: Dictionary = now[id]
        var same_status: bool = b.get("status", "") == c.get("status", "")
        _add(id, "status", b.get("status", ""), c.get("status", ""), "same", same_status)
        if status_only.has(id):
            continue
        for metric in TOLERANCES:
            if not b.has(metric) or not c.has(metric):
                continue
            var bt: String = b[metric]
            var ct: String = c[metric]
            if bt.is_empty() and ct.is_empty():
                continue
            var bv: float = bt.to_float()
            var cv: float = ct.to_float()
            # Not measured on either side (-1 or empty).
            if not NEVER_COLUMNS.has(metric) and bv < 0.0 and cv < 0.0 and metric != "energy_change":
                continue
            var tol: Array = TOLERANCES[metric]
            var allowed: float = tol[0] + tol[1] * absf(bv)
            var ok: bool
            if NEVER_COLUMNS.has(metric) and (bv < 0.0 or cv < 0.0):
                ok = (bv < 0.0) == (cv < 0.0)
            else:
                ok = absf(cv - bv) <= allowed
            _add(id, metric, bt, ct, "±%s" % _short(allowed), ok)


func _add(id: String, metric: String, base: String, now: String,
        allowed: String, ok: bool) -> void:
    if not ok:
        regressions += 1
    rows.append([id, metric, base, now, allowed, "ok" if ok else "REGRESSION"])


func csv_lines() -> Array:
    var lines: Array = ["test_id,metric,baseline,current,allowed,result"]
    for r in rows:
        lines.append(",".join(r))
    for id in new_cases:
        lines.append("%s,,,,,new (not in baseline)" % id)
    return lines


# Regressions grouped by case, for the report and the case notes.
func failures_by_case() -> Dictionary:
    var out := {}
    for r in rows:
        if r[5] == "REGRESSION":
            if not out.has(r[0]):
                out[r[0]] = PackedStringArray()
            out[r[0]].append("%s %s -> %s (allowed %s)" % [r[1], r[2], r[3], r[4]])
    return out


static func _short(x: float) -> String:
    if x == 0.0:
        return "0"
    if absf(x) >= 0.01:
        return "%.3f" % x
    var exponent := floori(log(absf(x)) / log(10.0))
    return "%.2fe%d" % [x / pow(10.0, exponent), exponent]
