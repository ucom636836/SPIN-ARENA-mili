extends RefCounted

const NAMES := ["星環回旋", "翠晶壁壘", "赤焰突擊", "紫電續轉"]
const CUES := ["orbit", "guard", "strike", "recharge"]
const COLORS := ["ffd779", "44efbd", "ff6546", "c09aff"]
var energy := [50.0, 50.0]
var armed := [false, false]
var used := [false, false]
var last_hit := -1.0
var fired := [-1.0, -1.0]

func toggle(i: int) -> void:
    if not used[i]:
        armed[i] = not armed[i]

func status(i: int, role: int, key: String) -> String:
    var state := "已施放" if used[i] else ("已預約" if armed[i] else key)
    return "%s  %d%%  %s" % [NAMES[role], int(energy[i]), state]

func tick(game, t: float, dt: float, contact: bool) -> void:
    var bump := contact and t - last_hit >= 0.08
    if bump:
        last_hit = t
    for i in 2:
        if used[i]:
            continue
        energy[i] = minf(100.0, energy[i] + 50.0 * dt + (25.0 if bump else 0.0))
        if energy[i] < 99.99999:
            continue
        if not armed[i] and not game.skill_auto(i, t):   # M7.0: CPU tactics decide when
            continue
        used[i] = true
        energy[i] = 0.0
        fired[i] = t
        var top: DiagnosticTop = game.player if i == 0 else game.cpu
        var other: DiagnosticTop = game.cpu if i == 0 else game.player
        var role: int = game.player_type if i == 0 else game.cpu_type
        var direction := other.global_position - top.global_position
        direction.y = 0
        direction = direction.normalized()
        var v := top.linear_velocity
        v.y = 0
        var target := v
        match role:
            0:
                var center := -top.global_position
                center.y = 0
                target = v * 0.45 + center.normalized() * 0.55
            1:
                target = v * 0.25
                game.burst.damage[i] = maxf(0, game.burst.damage[i] - 0.3)
            2:
                target = (v + direction * 0.85).limit_length(2.35)
            3:
                var axis := top.global_basis.y.normalized()
                var spin := top._true_omega.dot(axis)
                var gain := clampf(3000.0 - absf(spin) * 60.0 / TAU, 0, 450)
                top.apply_torque_impulse(axis * top.inertia.y * signf(spin) * gain * TAU / 60.0)
        top.apply_central_impulse((target - v) * top.mass)
        if game.audio:
            game.audio.special(i, CUES[role])
        if game.fx:
            var overlay := preload("res://scripts/game/skill_screen.gd").new()
            game.battle_ui.add_child(overlay)
            game.battle_ui.move_child(overlay, 0)
            var caster: String = game.first_name if i == 0 else game.second_name
            overlay.setup(i, role, Color(COLORS[role]), caster + "  ·  " + NAMES[role])
            game.skill_screen.append(overlay)
            var effect := SkillArt.new()
            game.add_child(effect)
            effect.begin(top, role, direction, Color(COLORS[role]))
            game.skill_art.append(effect)

class SkillArt extends Node3D:
    var target: Node3D
    var kind: int
    var age := 0.0
    var ink := StandardMaterial3D.new()

    func begin(top: Node3D, role: int, direction: Vector3, tint: Color) -> void:
        target = top
        kind = role
        global_position = target.global_position
        rotation.y = atan2(-direction.z, direction.x)
        ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        ink.albedo_color = tint
        var count: int = [3, 8, 5, 4][kind]
        for j in count:
            var node := MeshInstance3D.new()
            node.material_override = ink
            node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            add_child(node)
            var angle := TAU * j / count
            if kind == 0 or kind == 3:
                var ring := TorusMesh.new()
                ring.inner_radius = 0.027
                ring.outer_radius = 0.029
                node.mesh = ring
                if kind == 0:
                    node.rotation = Vector3(0.55, angle, 0)
            else:
                var bar := BoxMesh.new()
                node.mesh = bar
                if kind == 1:
                    bar.size = Vector3(0.002, 0.031, 0.021)
                    node.rotation.y = angle
                    node.position = node.basis.x * 0.033
                else:
                    bar.size = Vector3(0.052 - 0.01 * absf(j - 2), 0.003, 0.003)
                    node.position = Vector3(-0.028, 0, (j - 2) * 0.011)
        _process(0.0)

    func _process(delta: float) -> void:
        age += delta
        var u := minf(age / 0.82, 1.0)
        global_position = target.global_position + Vector3.UP * 0.021
        var bloom := 1.0 - pow(1.0 - minf(u * 3.0, 1.0), 3)
        ink.albedo_color.a = 0.84 * (1.0 - smoothstep(0.32, 1.0, u))
        match kind:
            0:
                rotate_y(delta * (15.0 - 9.0 * u))
                scale = Vector3.ONE * (0.5 + bloom * 0.78 + 0.15 * sin(u * TAU))
                for j in 3:
                    get_child(j).rotation.x = 0.6 + 0.42 * sin(TAU * u + j * TAU / 3)
            1:
                for j in 8:
                    var panel := get_child(j) as Node3D
                    var rise := smoothstep(0, 0.28, u - 0.025 * j)
                    panel.scale.y = 0.05 + rise * (1.2 - 0.65 * u)
                    panel.position = panel.basis.x * (0.046 - 0.013 * rise)
                    panel.position.y = -0.012 * (1.0 - rise)
            2:
                for j in 5:
                    var trail := get_child(j) as Node3D
                    var length := (0.12 + bloom * 1.6) * (1.0 - 0.6 * u)
                    trail.scale.x = length
                    trail.position.x = -0.017 - (0.026 - 0.005 * absf(j-2)) * length
                    trail.position.z = (j - 2) * (0.011 - 0.007 * u)
            3:
                for j in 4:
                    var ring := get_child(j) as Node3D
                    var phase := fmod(u * 1.5 + j * 0.25, 1.0)
                    ring.position.y = -0.016 + phase * 0.052
                    ring.scale = Vector3.ONE * (1.2 - phase * 0.75)
                    ring.rotation.x = 0.18 * sin(phase * TAU)
        if u >= 1:
            queue_free()
