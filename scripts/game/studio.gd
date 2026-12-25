extends ColorRect

signal closed(apply: bool, parts: Vector3i)

const Burst := preload("res://scripts/game/burst.gd")
const Workshop := preload("res://scripts/game/workshop.gd")
const DESIGN := Vector2(920, 510)
const INK := Color("101d30")
const MUTED := Color("acc0d9")
const AXES := ["轉動慣量", "抓地", "低重心", "抗傾慣量", "滑行"]
var accent := Color("63e9da")
var page := Control.new()
var model := DiagnosticTop.new()
var camera := Camera3D.new()
var editor: Workshop
var caption: Label
var message: Label
var radar := Control.new()
var scores := PackedFloat32Array()
var spin := true
var yaw := 0.0
var pitch := 0.66
var rng := RandomNumberGenerator.new()
var save_path := "user://spin_player.cfg"
var profile: RefCounted
var cpu := false
var local_duel := false
var initial := Vector3i.ZERO


func _ready() -> void:
    color = Color("081322")
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    if cpu:
        accent = Color("ffac80")
    add_child(page)
    page.size = DESIGN
    resized.connect(_fit)
    _fit()
    _label("SPIN ARENA  /  M" + preload("res://scripts/game/version.gd").VERSION + "     組裝工坊", 24, 15, 23, accent)
    var owner := "電腦配置" if cpu else "玩家配置"
    if local_duel:
        owner = "P2 配置" if cpu else "P1 配置"
    _label(owner, 778, 19, 18, MUTED)
    _card(24, 64, 408, 376)
    _card(446, 64, 450, 376)
    _preview()
    caption = _label("", 46, 80, 21, Color.WHITE)
    _label("拖曳旋轉視角", 46, 394, 15, MUTED)
    var toggle := _button("暫停旋轉", 292, 385, 118, _toggle)
    toggle.name = "Spin"
    var box := VBoxContainer.new()
    page.add_child(box)
    box.position = Vector2(468, 78)
    box.size.x = 406
    editor = Workshop.new(model, box, _choose)
    radar.position = Vector2(468, 187)
    radar.size = Vector2(406, 205)
    page.add_child(radar)
    radar.draw.connect(_draw_radar)
    _label("相對指標  /  非勝率", 611, 405, 13, MUTED)
    _button("取消", 24, 455, 86, _finish.bind(false))
    _button("隨機組裝", 120, 455, 112, _shuffle)
    _button("儲存", 242, 455, 88, _save)
    _button("讀取", 340, 455, 88, _load_slot)
    message = _label("", 446, 465, 14, MUTED)
    _button("套用並返回", 734, 455, 162, _finish.bind(true), true)
    _refresh(initial)


func _fit() -> void:
    var k := minf(size.x / DESIGN.x, size.y / DESIGN.y)
    page.scale = Vector2.ONE * k
    page.position = (size - DESIGN * k) * 0.5


func _card(x: int, y: int, w: int, h: int) -> void:
    var panel := Panel.new()
    var style := StyleBoxFlat.new()
    style.bg_color = INK
    style.set_corner_radius_all(18)
    panel.add_theme_stylebox_override("panel", style)
    panel.position = Vector2(x, y)
    panel.size = Vector2(w, h)
    page.add_child(panel)


func _label(value: String, x: int, y: int, font_size: int, tint: Color) -> Label:
    var label := Label.new()
    label.text = value
    label.position = Vector2(x, y)
    label.add_theme_font_size_override("font_size", font_size)
    label.modulate = tint
    page.add_child(label)
    return label


func _button(title: String, x: int, y: int, width: int, action: Callable, primary := false) -> Button:
    var button := Button.new()
    button.text = title
    button.position = Vector2(x, y)
    button.size = Vector2(width, 40)
    for state in ["normal", "hover", "pressed"]:
        var style := StyleBoxFlat.new()
        style.set_corner_radius_all(9)
        var base := accent if primary else Color("243955")
        style.bg_color = base.lightened(0.14) if state == "hover" else base
        if state == "pressed":
            style.bg_color = base.darkened(0.18)
        button.add_theme_stylebox_override(state, style)
        var key: String = "font_color" if state == "normal" else "font_" + state + "_color"
        button.add_theme_color_override(key, INK if primary else Color.WHITE)
    button.pressed.connect(action)
    page.add_child(button)
    return button


func _preview() -> void:
    var viewport := SubViewport.new()
    viewport.own_world_3d = true
    viewport.transparent_bg = true
    viewport.size = Vector2i(760, 540)
    viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
    add_child(viewport)
    var image := TextureRect.new()
    image.texture = viewport.get_texture()
    image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    image.position = Vector2(38, 111)
    image.size = Vector2(380, 270)
    image.mouse_default_cursor_shape = Control.CURSOR_DRAG
    image.gui_input.connect(_drag)
    page.add_child(image)
    viewport.add_child(model)
    var patterns := Node3D.new()
    patterns.name = "Patterns"
    model.add_child(patterns)
    for node in model.get_children():
        if node is MeshInstance3D and is_equal_approx(node.mesh.top_radius, DiagnosticTop.RADIUS):
            node.material_override.albedo_color = accent.darkened(0.28)
    for angle in [Vector3(-55, -30, 0), Vector3(25, 140, 0)]:
        var light := DirectionalLight3D.new()
        light.rotation_degrees = angle
        light.light_energy = 1.4
        viewport.add_child(light)
    viewport.add_child(camera)
    camera.near = 0.001
    camera.far = 1.0
    camera.fov = 38
    _orbit()


func _orbit() -> void:
    var target := Vector3.UP * 0.014
    var direction := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
    camera.look_at_from_position(target + direction * 0.098, target, Vector3.UP)


func _process(delta: float) -> void:
    if spin:
        yaw = fposmod(yaw + delta * 0.65, TAU)
        _orbit()


func _toggle() -> void:
    spin = not spin
    page.get_node("Spin").text = "暫停旋轉" if spin else "自動旋轉"


func _drag(event: InputEvent) -> void:
    if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
        if spin:
            _toggle()
        yaw -= event.relative.x * 0.012
        pitch = clampf(pitch + event.relative.y * 0.012, -1.35, 1.5)
        _orbit()


func _choose(item: int, slot: int) -> void:
    var parts := editor.parts
    parts[slot] = item
    _refresh(parts)


func _refresh(parts: Vector3i) -> void:
    editor.apply(model, parts)
    editor.preview.assemble()
    editor.stats.text += "   固鎖 %.2f m/s" % Burst.threshold(Workshop.BLADES[parts.y])
    caption.text = "%s  /  %s  /  %s" % [Workshop.CAPS[parts.x], Workshop.LOCKS[parts.y], Workshop.TIPS[parts.z]]
    message.text = "50 g   ·   重心 %.2f mm" % (model.center_of_mass.y * 1000)
    var mu := model.arena_floor_friction
    scores = PackedFloat32Array([model.inertia.y / 0.000016, mu / 0.54,
        (0.025 - model.center_of_mass.y) / 0.012, model.inertia.x / 0.000011,
        0.33 / mu])
    radar.queue_redraw()


func _draw_radar() -> void:
    var centre := radar.size * 0.5
    var polygon := PackedVector2Array()
    var radius := 71.0
    for level in range(1, 5):
        var ring := PackedVector2Array()
        for i in AXES.size():
            var axis := Vector2.UP.rotated(TAU * i / AXES.size())
            ring.append(centre + axis * radius * level / 4.0)
            if level == 4:
                radar.draw_line(centre, ring[-1], Color("38526b"), 1.0, true)
                polygon.append(centre + axis * radius * clampf(scores[i], 0, 1))
                var anchor := centre + axis * Vector2(133, 91) - Vector2(62, -5)
                radar.draw_string(ThemeDB.fallback_font, anchor, AXES[i], HORIZONTAL_ALIGNMENT_CENTER, 124, 14, MUTED)
        ring.append(ring[0])
        radar.draw_polyline(ring, Color("38526b"), 1.0, true)
    radar.draw_colored_polygon(polygon, Color(accent, 0.24))
    for point in polygon:
        radar.draw_circle(point, 3.5, accent)
    polygon.append(polygon[0])
    radar.draw_polyline(polygon, accent, 2.0, true)


func _shuffle() -> void:
    var parts := editor.parts
    while parts == editor.parts:
        for i in 3:
            parts[i] = rng.randi_range(0, Workshop.CATALOG[i].size() - 1)
    _refresh(parts)


func _save() -> void:
    var cfg := ConfigFile.new()
    var ids := editor.parts + Vector3i.ONE
    cfg.set_value("v1", "parts", "%d,%d,%d" % [ids.x, ids.y, ids.z])
    message.text = "已儲存本機配置" if cfg.save(save_path) == OK else "儲存失敗，請檢查寫入權限"


func _load_slot() -> void:
    var cfg := ConfigFile.new()
    if cfg.load(save_path) != OK:
        message.text = "找不到可讀取的存檔"
        return
    var selection := Workshop.parse(str(cfg.get_value("v1", "parts", "")))
    if selection.x < 0:
        message.text = "存檔零件編號無效"
        return
    _refresh(selection)
    message.text = "已讀取，套用後參戰"


func _finish(apply: bool) -> void:
    if apply and profile and not profile.allowed(editor.parts):
        for i in 3:
            if not profile.unlocked(i, editor.parts[i]):
                message.text = "請先解鎖 " + Workshop.CATALOG[i][editor.parts[i]]
                return
    closed.emit(apply, editor.parts)
    queue_free()
