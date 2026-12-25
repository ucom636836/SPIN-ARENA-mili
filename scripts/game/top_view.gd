extends TextureRect

var stage := SubViewport.new()
var model := Node3D.new()
var camera := Camera3D.new()
var signature := ""
var pitch := 0.65
var dragging := false

func _ready() -> void:
    stage.size = Vector2i(360, 284)
    stage.own_world_3d = true
    stage.transparent_bg = true
    stage.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
    add_child(stage)
    stage.add_child(model)
    stage.add_child(camera)
    camera.near = 0.001
    camera.far = 1
    camera.fov = 38
    _orbit()
    for rotation_deg in [Vector3(-48, -25, 0), Vector3(36, 155, 0)]:
        var lamp := DirectionalLight3D.new()
        stage.add_child(lamp)
        lamp.rotation_degrees = rotation_deg
        lamp.light_energy = 1.6
    texture = stage.get_texture()
    expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    mouse_default_cursor_shape = Control.CURSOR_DRAG
    tooltip_text = "拖曳旋轉與調整視角"
    visibility_changed.connect(_reset_drag)

func _reset_drag() -> void:
    dragging = false

func _orbit() -> void:
    var target := Vector3.UP * 0.015
    camera.look_at_from_position(target + Vector3(0, sin(pitch), cos(pitch)) * 0.099, target, Vector3.UP)

func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
        dragging = event.pressed
    elif event is InputEventMouseMotion and dragging:
        model.rotate_y(event.relative.x * 0.015)
        pitch = clampf(pitch + event.relative.y * 0.012, -1.2, 1.45)
        _orbit()

func _process(delta: float) -> void:
    if is_visible_in_tree() and not dragging:
        model.rotate_y(delta * 0.94)

func refresh(top: Node3D, key: String) -> void:
    if key == signature:
        return
    signature = key
    for child in model.get_children():
        child.free()
    _copy_meshes(top, Transform3D.IDENTITY)

func _copy_meshes(node: Node3D, pose: Transform3D) -> void:
    for child in node.get_children():
        if not child is Node3D or not child.visible or child.name == "SpinLight":
            continue
        var local: Transform3D = pose * child.transform
        if child is MeshInstance3D:
            var item := MeshInstance3D.new()
            item.mesh = child.mesh
            item.material_override = child.material_override
            item.transform = local
            model.add_child(item)
        _copy_meshes(child, local)
