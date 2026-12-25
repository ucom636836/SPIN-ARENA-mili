class_name ReportWriter
extends RefCounted

# Turns the summary of one suite run into report.md: overall result,
# one table row per case, and the regression check against the
# baseline. The CSV files stay the full record; this is for reading.

static func build(summary_lines: Array, run_info: Dictionary,
        regression: RegressionBaseline, baseline_path: String,
        elapsed_s: float) -> Array:
    var rows := RegressionBaseline.parse(summary_lines)
    var ids: Array = rows.keys()
    ids.sort()
    var counts := {"PASS": 0, "FAIL": 0, "INVALID": 0}
    for id in ids:
        var st: String = rows[id].get("status", "")
        counts[st] = counts.get(st, 0) + 1

    var out: Array = []
    out.append("# SPIN ARENA M0.3-B physics test report")
    out.append("")
    out.append("- Godot: %s" % run_info.get("godot_version", "?"))
    out.append("- Physics engine: %s" % run_info.get("physics/3d/physics_engine", "?"))
    out.append("- Started: %s, took %.0f s of wall time" % [
        run_info.get("started_at", "?"), elapsed_s])
    var overall := "PASS" if counts.FAIL == 0 and counts.INVALID == 0 else "FAIL"
    var regression_text := "not checked (no baseline)"
    if not regression.missing:
        regression_text = "none" if regression.regressions == 0 else (
            "%d metric(s) outside tolerance" % regression.regressions)
    out.append("- **Result: %s** — %d case(s): %d PASS, %d FAIL, %d INVALID" % [
        overall, ids.size(), counts.PASS, counts.FAIL, counts.INVALID])
    out.append("- **Regressions against the baseline: %s**" % regression_text)
    out.append("")
    out.append("## Cases")
    out.append("")
    out.append("| Case | Status | RPM | Hz | Max tilt (°) | Body on floor (s) | Energy rise / launch | Penetration (mm) | Notes |")
    out.append("|---|---|---|---|---|---|---|---|---|")
    for id in ids:
        var r: Dictionary = rows[id]
        var fall: String = r.get("fall_time", "")
        if fall.to_float() < 0.0:
            fall = "never"
        out.append("| %s | %s | %s | %s | %s | %s | %s | %s | %s |" % [
            id, r.get("status", ""), r.get("launch_rpm", ""), r.get("physics_hz", ""),
            r.get("max_tilt", ""), fall, r.get("energy_rebound_ratio", ""),
            r.get("max_penetration_mm", ""), _notes(r.get("notes", ""))])
    out.append("")
    out.append("## Regression check")
    out.append("")
    if regression.missing:
        out.append("No baseline at `%s`. Run with `save_baseline` to create one." % baseline_path)
    else:
        out.append("Baseline: `%s`." % baseline_path)
        out.append("")
        var by_case := regression.failures_by_case()
        if by_case.is_empty():
            out.append("Every compared metric is within its tolerance.")
        else:
            out.append("| Case | Outside tolerance |")
            out.append("|---|---|")
            var keys: Array = by_case.keys()
            keys.sort()
            for id in keys:
                out.append("| %s | %s |" % [id, "; ".join(by_case[id])])
        if not regression.new_cases.is_empty():
            out.append("")
            out.append("Not in the baseline (not compared): %s." % ", ".join(regression.new_cases))
    out.append("")
    out.append("Full data: `test_summary.csv`, `runs_summary.csv`, `regression.csv`, and per-run step and event CSVs in one folder per case.")
    return out


static func _notes(text: String) -> String:
    var t := text
    if t.begins_with("\"") and t.ends_with("\"") and t.length() >= 2:
        t = t.substr(1, t.length() - 2).replace("\"\"", "\"")
    return t.replace("|", "/")
