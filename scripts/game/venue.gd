extends Node3D

const NAMES := ["星環", "冰川", "熔岩"]
const GRIP := [1.0, 0.8, 1.2]
const FLOOR := ["818fa9", "619cb6", "995c52"]
const LIGHT := ["67eee6", "77caff", "ff903c"]
var lens: Camera3D
var lamps: Array[OmniLight3D] = []
var tracking := true
var flash := 0.0
var clock := 0.0
var home: Transform3D
var base := Vector3.ZERO       # lens position before the shake
var base_fov := 50.0

func setup(camera: Camera3D) -> void:
    lens = camera
    home = camera.transform
    base = home.origin
    for i in 2:
        var lamp := OmniLight3D.new()
        lamp.omni_range = 0.24
        lamp.omni_attenuation = 1.4
        lamp.light_specular = 0.55
        add_child(lamp)
        lamps.append(lamp)

func reset(index: int) -> void:
    lens.transform = home
    lens.fov = 50
    base = home.origin
    base_fov = 50.0
    clock = 0
    flash = 0
    for i in 2:
        lamps[i].light_color = Color(LIGHT[index])
        lamps[i].position = Vector3(0.13 if i == 0 else -0.13, 0.095, 0)
        lamps[i].light_energy = 0.36

# shake: lens offset; kick: degrees taken off the field of view (M6.4).
func update_view(delta: float, a: Vector3, b: Vector3, fighting: bool, shake := Vector3.ZERO, kick := 0.0) -> void:
    clock += delta * 0.72
    flash = move_toward(flash, 0.0, delta * 4.5)
    for i in 2:
        var angle := clock + PI * i
        lamps[i].position = Vector3(cos(angle) * 0.13, 0.095, sin(angle) * 0.13)
        lamps[i].light_energy = 0.36 + flash * 0.85 + 0.12 * sin(angle * 3)
    var focus := Vector3.ZERO
    var zoom := 0.0
    if tracking and fighting:
        var midpoint := (a + b) * 0.5
        focus = Vector3(midpoint.x, 0, midpoint.z).limit_length(0.032)
        zoom = 6.0 * clampf(1.0 - a.distance_to(b) / 0.18, 0, 1)
    var blend := 1.0 - exp(-delta * 8.0)
    base = base.lerp(home.origin + focus, blend)
    base_fov = lerpf(base_fov, 50.0 - zoom, blend)
    lens.position = base + shake
    lens.fov = base_fov - kick
