extends RefCounted

# M4.2. Component positions in the catalogue are stable replay IDs (1-based
# on the command line). The contact solvers require equal 50 g tops.
const CAPS := ["烈牙", "雷角", "鐵壁", "玄龜", "流雲", "月輪", "星輝", "赤鬼"]
const LOCKS := ["三刃低", "三刃高", "四刃中", "五刃中", "七刃低", "九刃高"]
const TIPS := ["平頭", "齒輪平頭", "寬平頭", "跳刺頭", "錐頭", "球頭", "圓盤頭", "尖頭"]
const CATALOG := [CAPS, LOCKS, TIPS]
const LABELS := ["上蓋", "固鎖", "軸心"]
const PRESETS := [Vector3i(6, 2, 4), Vector3i(2, 4, 5), Vector3i(0, 0, 1), Vector3i(4, 3, 7)]
const ROLES := [2, 2, 1, 1, 3, 3, 0, 0]
const SPOKES := [3, 2, 6, 8, 5, 9, 4, 7]
const BLADES := [3, 3, 4, 5, 7, 9]
# Effective RMS radius / body radius. Uniform disc has RMS radius R/sqrt(2).
const RMS := [0.66, 0.64, 0.74, 0.73, 0.79, 0.78, 0.71, 0.70]
# Keep the 3 mm disc clear of the tip and of the main body (14..22 mm).
const HEIGHT_MM := [8.0, 25.0, 11.0, 12.0, 9.0, 26.0]
const MU := [0.48, 0.51, 0.54, 0.46, 0.42, 0.39, 0.36, 0.33]
const COLORS := ["ff8059", "ffe16b", "79f7ce", "53cee9", "e6edff", "c39dff", "fff3a1", "ff96ab"]

var parts: Vector3i
var active := false
var panel := VBoxContainer.new()
var selectors: Array[OptionButton] = []
const Assembly := preload("res://scripts/game/assembly.gd")
var preview := Assembly.new()
var body: MeshInstance3D
var team := Color("47aacb")
var stats := Label.new()


# M7.3: part art (A caps, B locks, C tips) and the four preset assemblies (S).
const ART := "res://art/parts/%s%02d.png"


static func part_art(slot: int, item: int) -> Texture2D:
    return load(ART % [["A", "B", "C"][slot], item + 1]) as Texture2D


static func preset_art(index: int) -> Texture2D:
    return load(ART % ["S", index + 1]) as Texture2D


static func parse(value: String) -> Vector3i:
    var fields := value.split(",")
    var result := Vector3i.ZERO
    for i in 3:
        if fields.size() != 3 or not fields[i].is_valid_int():
            return -Vector3i.ONE
        var n := fields[i].to_int()
        if n < 1 or n > CATALOG[i].size():
            return -Vector3i.ONE
        result[i] = n - 1
    return result


func _init(top: DiagnosticTop, box: VBoxContainer, callback: Callable) -> void:
    top.add_child(preview)
    for child in top.get_children():
        if child is MeshInstance3D and child.mesh is CylinderMesh and is_equal_approx(child.mesh.top_radius, DiagnosticTop.RADIUS):
            body = child
            team = body.material_override.albedo_color
    box.add_child(panel)
    var row := HBoxContainer.new()
    panel.add_child(row)
    for i in 3:
        var column := VBoxContainer.new()
        column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        row.add_child(column)
        var label := Label.new()
        label.text = LABELS[i]
        label.add_theme_font_size_override("font_size", 13)
        label.modulate = Color("b2c4dc")
        column.add_child(label)
        var menu := OptionButton.new()
        menu.allow_reselect = true
        menu.focus_mode = Control.FOCUS_NONE
        menu.custom_minimum_size.y = 34
        menu.add_theme_font_size_override("font_size", 14)
        menu.add_theme_constant_override("icon_max_width", 26)
        menu.get_popup().add_theme_constant_override("icon_max_width", 40)
        for j in CATALOG[i].size():
            menu.add_icon_item(part_art(i, j), CATALOG[i][j])
        menu.item_selected.connect(callback.bind(i))
        column.add_child(menu)
        selectors.append(menu)
    stats.add_theme_font_size_override("font_size", 14)
    panel.add_child(stats)


# M7.4: a preset is drawn as its own assembly too; only apply() changes the physics.
func preset(index: int) -> void:
    active = false
    parts = PRESETS[index]
    _show_model()
    stats.text = "點選任一零件套用自訂組合"
    for i in 3:
        selectors[i].select(parts[i])


func apply(top: DiagnosticTop, selection: Vector3i) -> void:
    active = true
    parts = selection
    for i in 3:
        selectors[i].select(parts[i])
    top.get_node("Patterns").hide()
    var height: float = HEIGHT_MM[parts.y] * 0.001
    top.configure_mass("parts", DiagnosticTop.parts_com_y(height))
    # Redistribute the 28 g body radially, preserving axial symmetry.
    var delta_iy: float = DiagnosticTop.PART_BODY_MASS * DiagnosticTop.RADIUS ** 2 * (RMS[parts.x] ** 2 - 0.5)
    top.inertia += Vector3(0.5, 1.0, 0.5) * delta_iy
    top.inertia_valid = top._check_inertia()
    top.arena_floor_friction = MU[parts.z]
    stats.text = "軸慣量 %.2f g·cm²   地面摩擦 %.2f" % [top.inertia.y * 1e7, top.arena_floor_friction]
    top._weight_visual.hide()
    _show_model()


func _show_model() -> void:
    body.hide()
    preview.build(parts, HEIGHT_MM[parts.y] * 0.001, SPOKES[parts.x], BLADES[parts.y], Color(COLORS[parts.x]), team)
