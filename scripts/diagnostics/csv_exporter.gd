class_name CSVExporter
extends RefCounted

# Writes test output under one results folder:
#   run_info.csv                               engine and solver settings
#   test_summary.csv                           one row per test case
#   runs_summary.csv                           one row per run
#   <test_id>/run_NN_physics_diagnostics.csv   one row per physics step
#   <test_id>/run_NN_collision_events.csv      contact events

var root_dir: String = ""
var errors := PackedStringArray()


func _init(dir: String) -> void:
    root_dir = dir
    DirAccess.make_dir_recursive_absolute(root_dir)


func absolute_root() -> String:
    return ProjectSettings.globalize_path(root_dir)


func write_lines(relative_path: String, lines: Array) -> bool:
    var path := root_dir.path_join(relative_path)
    DirAccess.make_dir_recursive_absolute(path.get_base_dir())
    var file := FileAccess.open(path, FileAccess.WRITE)
    if file == null:
        errors.append("%s: %s" % [path, error_string(FileAccess.get_open_error())])
        return false
    for line in lines:
        file.store_line(str(line))
    file.close()
    return true


func write_run(collector: DiagnosticCollector) -> void:
    var folder := collector.test.test_id
    write_lines(folder.path_join("run_%02d_physics_diagnostics.csv" % collector.run_index),
        collector.step_lines)
    write_lines(folder.path_join("run_%02d_collision_events.csv" % collector.run_index),
        collector.event_lines)


# Quote a free-text CSV field.
static func quote(text: String) -> String:
    return "\"" + text.replace("\"", "\"\"") + "\""
