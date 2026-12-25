extends RefCounted

# M6.2: the round's presentation. Visual and sound only: nothing here
# changes a launch, the physics, the score or the saves. Every entrance ends
# exactly at the pose its top is held in, and a launch or the workshop ends
# it at once (Entrance.finish).

const TEAM := [Color("64dfff"), Color("ff9775")]


# The pre-battle card: both players slide in from their edges, VS pops in
# the middle. Drawn at viewport resolution behind the HUD.
class VsScreen extends Control:
    const LIFE := 1.75
    const POP := 0.18           # share of LIFE when VS lands
    const ROW := 0.36           # card height on screen: above the tops, below the HUD
    var names := ["", ""]
    var types := ["", ""]
    var skills := ["", ""]
    var roles := [0, 0]
    var tints := [Color.WHITE, Color.WHITE]
    var pictures := [null, null]   # M7.3: assembly or cap art; the skill emblem when null
    var elapsed := 0.0
    var on_pop := Callable()
    var popped := false

    func setup(p_names: Array, p_types: Array, p_skills: Array, p_roles: Array,
            p_tints: Array, pop_cue := Callable()) -> void:
        names = p_names
        types = p_types
        skills = p_skills
        roles = p_roles
        tints = p_tints
        on_pop = pop_cue
        mouse_filter = Control.MOUSE_FILTER_IGNORE
        set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    func _process(delta: float) -> void:
        elapsed += delta
        if not popped and elapsed >= LIFE * POP:
            popped = true
            if on_pop.is_valid():
                on_pop.call()
        if elapsed >= LIFE:
            hide()
            set_process(false)
        else:
            queue_redraw()

    func _draw() -> void:
        var u := clampf(elapsed / LIFE, 0, 1)
        var fade := 1.0 - smoothstep(0.74, 1.0, u)
        var k := minf(size.x / 960.0, size.y / 540.0)
        if k <= 0 or fade <= 0:
            return
        var w := size.x / k
        var h := size.y / k
        var font := get_theme_default_font()
        draw_set_transform(Vector2.ZERO, 0, Vector2(k, k))
        var open := smoothstep(0.0, 0.12, u)
        draw_rect(Rect2(0, h * ROW - 82 * open, w, 164 * open), Color(0.01, 0.02, 0.05, 0.55 * fade))
        for side in 2:
            var slide := 1.0 - pow(1.0 - smoothstep(0.0, 0.24, u - 0.06 * side), 3)
            var dir := -1.0 if side == 0 else 1.0
            var cx := w * 0.5 + dir * (w * 0.235 + (1.0 - slide) * w * 0.5)
            var cy := h * ROW
            var tint: Color = tints[side]
            var plate := PackedVector2Array([Vector2(cx - 175, cy - 62), Vector2(cx + 195, cy - 62),
                Vector2(cx + 175, cy + 62), Vector2(cx - 195, cy + 62)])
            draw_colored_polygon(plate, Color(0.03, 0.06, 0.13, 0.93 * fade))
            draw_line(plate[0], plate[1], Color(tint, fade), 3)
            draw_line(plate[3], plate[2], Color(tint, 0.55 * fade), 2)
            var mark := Vector2(cx - dir * 125, cy)
            var accent := Color(Color(skills[side][1]), fade)
            var picture: Texture2D = pictures[side]
            if picture:
                var frame := Rect2(mark - Vector2(50, 50), Vector2(100, 100))
                draw_texture_rect(picture, frame, false, Color(1, 1, 1, fade))
                draw_rect(frame, accent, false, 2)
            else:
                _emblem(roles[side], mark, 34.0 + 4.0 * sin(u * TAU * 2), u * 4.0 * -dir, accent)
            var text_x := cx + dir * 10 - 140
            draw_string(font, Vector2(text_x, cy - 14), names[side], HORIZONTAL_ALIGNMENT_CENTER,
                280, 34, Color(tint, fade))
            draw_string(font, Vector2(text_x, cy + 18), types[side], HORIZONTAL_ALIGNMENT_CENTER,
                280, 18, Color(0.88, 0.92, 1.0, fade))
            draw_string(font, Vector2(text_x, cy + 44), skills[side][0], HORIZONTAL_ALIGNMENT_CENTER,
                280, 17, accent)
        var pop := smoothstep(POP - 0.08, POP, u)
        if pop > 0:
            var ring := smoothstep(POP, POP + 0.3, u)
            if ring > 0 and ring < 1:
                draw_arc(Vector2(w * 0.5, h * ROW), 40 + 150 * ring, 0, TAU, 48,
                    Color(1, 0.86, 0.5, (1.0 - ring) * 0.8 * fade), 4, true)
            var grow := 1.0 + 1.4 * (1.0 - pop)
            draw_set_transform(Vector2(size.x * 0.5, size.y * ROW), 0, Vector2.ONE * k * grow)
            draw_string(font, Vector2(-80, 24), "VS", HORIZONTAL_ALIGNMENT_CENTER, 160, 72,
                Color(1, 0.84, 0.42, pop * fade))

    # The skill's mark: rings, hexagon, chevron or bolt (as skill_screen.gd).
    func _emblem(role: int, c: Vector2, r: float, turn: float, ink: Color) -> void:
        match role:
            0:
                for j in 3:
                    var a := turn + j * TAU / 3
                    draw_arc(c, r * (0.55 + 0.2 * j), a, a + 2.2, 20, ink, 3, true)
            1:
                var hexagon := PackedVector2Array()
                for j in 7:
                    hexagon.append(c + Vector2.from_angle(turn * 0.3 + j * TAU / 6) * r)
                draw_polyline(hexagon, ink, 3, true)
                draw_circle(c, r * 0.28, Color(ink, ink.a * 0.6))
            2:
                for j in 2:
                    var o := Vector2(-r * 0.45 + j * r * 0.55, 0)
                    draw_polyline(PackedVector2Array([c + o + Vector2(-r * 0.3, -r * 0.8),
                        c + o + Vector2(r * 0.45, 0), c + o + Vector2(-r * 0.3, r * 0.8)]), ink, 4, true)
            3:
                draw_polyline(PackedVector2Array([c + Vector2(r * 0.25, -r), c + Vector2(-r * 0.35, r * 0.05),
                    c + Vector2(r * 0.2, r * 0.05), c + Vector2(-r * 0.25, r)]), ink, 4, true)
                draw_arc(c, r, turn, turn + 4.5, 24, Color(ink, ink.a * 0.5), 2, true)


# One top's entrance, by type. Moves the held (frozen) top and ends on the
# exact pose it was held in.
class Entrance extends Node3D:
    const LENGTH := 0.95
    var top: Node3D
    var kind := 0
    var held := Transform3D.IDENTITY
    var delay := 0.0
    var age := 0.0
    var done := false
    var started := false
    var on_start := Callable()
    var outward := Vector3.RIGHT
    var ink := StandardMaterial3D.new()

    func begin(target: Node3D, role: int, wait: float, tint: Color, start_cue := Callable()) -> void:
        top = target
        kind = role
        delay = wait
        on_start = start_cue
        held = target.global_transform
        var flat := Vector3(held.origin.x, 0, held.origin.z)
        if flat.length() > 1e-6:
            outward = flat.normalized()
        ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
        ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
        ink.albedo_color = Color(tint, 0)
        var count: int = [3, 6, 5, 4][kind]
        for j in count:
            var node := MeshInstance3D.new()
            node.material_override = ink
            node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            add_child(node)
            if kind == 0 or kind == 3:
                var ring := TorusMesh.new()
                ring.inner_radius = 0.028
                ring.outer_radius = 0.030
                node.mesh = ring
            else:
                var bar := BoxMesh.new()
                bar.size = Vector3(0.024, 0.002, 0.004) if kind == 1 else Vector3(0.05, 0.003, 0.003)
                node.mesh = bar
        _pose(0.0)

    func _process(delta: float) -> void:
        if done:
            return
        age += delta
        var u := (age - delay) / LENGTH
        if u >= 0 and not started:
            started = true
            if on_start.is_valid():
                on_start.call()
        _pose(u)

    # Put the top back on its held pose; frees itself unless told not to.
    func finish(release := true) -> void:
        if done:
            return
        done = true
        if is_instance_valid(top):
            top.global_transform = held
            top.visible = true
        if release:
            queue_free()

    func _pose(u: float) -> void:
        if u >= 1.0:
            finish()
            return
        var v := clampf(u, 0, 1)
        var e := 1.0 - pow(1.0 - v, 3)
        var offset := Vector3.ZERO
        var spin := 0.0
        var lean := Basis.IDENTITY
        match kind:
            0:  # spiral down on a shrinking orbit
                var a := (1.0 - e) * TAU * 1.5
                offset = Vector3(cos(a), 0, sin(a)) * 0.10 * (1.0 - e) + Vector3.UP * 0.07 * (1.0 - e)
                spin = TAU * 3 * e
            1:  # heavy drop, then a small settle
                if v < 0.72:
                    offset = Vector3.UP * 0.13 * (1.0 - pow(v / 0.72, 2))
                else:
                    offset = Vector3.UP * 0.006 * sin(PI * (v - 0.72) / 0.28)
                spin = TAU * 2 * e
            2:  # dash in from outside, leaning into the run
                offset = outward * 0.17 * (1.0 - e)
                lean = Basis(outward.cross(Vector3.UP).normalized(), -0.35 * (1.0 - e))
                spin = TAU * 4 * e
            3:  # flicker in and float down
                offset = Vector3.UP * 0.05 * (1.0 - e)
                spin = TAU * 2 * e
        if is_instance_valid(top):
            top.global_transform = Transform3D(Basis(Vector3.UP, spin) * lean * held.basis,
                held.origin + offset)
            if kind == 3:
                top.visible = v > 0.45 or fmod(v * 14.0, 1.0) < 0.5
        var shown := 0.0 if u < 0 else 0.85 * (1.0 - smoothstep(0.55, 1.0, v))
        ink.albedo_color.a = shown
        var at := held.origin + offset + Vector3.UP * 0.02
        for j in get_child_count():
            var node := get_child(j) as Node3D
            match kind:
                0:
                    node.global_position = at
                    node.rotation = Vector3(0.6 + 0.3 * sin(v * TAU + j), v * 9.0 + j * TAU / 3, 0)
                    node.scale = Vector3.ONE * (1.7 - 0.7 * e)
                1:
                    var wave := smoothstep(0.7, 1.0, v)
                    var angle := j * TAU / 6
                    var radius := 0.03 + 0.07 * wave
                    node.global_position = held.origin + Vector3(cos(angle), 0, sin(angle)) * radius \
                        + Vector3.UP * 0.002
                    node.rotation = Vector3(0, -angle + PI * 0.5, 0)
                    node.scale = Vector3(1.0 + 2.0 * wave, 1, 1)
                    node.visible = v >= 0.7
                2:
                    var length := 0.4 + 2.2 * (1.0 - e)
                    node.global_position = at + outward * (0.03 + 0.025 * length) \
                        + outward.cross(Vector3.UP) * (j - 2) * 0.009
                    node.rotation = Vector3(0, atan2(-outward.z, outward.x), 0)
                    node.scale = Vector3(length, 1, 1)
                3:
                    var phase := fmod(v * 1.6 + j * 0.25, 1.0)
                    node.global_position = held.origin + Vector3.UP * (phase * 0.07)
                    node.rotation = Vector3(0.15 * sin(phase * TAU), 0, 0)
                    node.scale = Vector3.ONE * (1.3 - 0.6 * phase)


# The winner's celebration around its top: a light pillar, rising rings and
# confetti. Its own RandomNumberGenerator: the game's draws are untouched.
class Crown extends Node3D:
    const LIFE := 2.6
    var target: Node3D
    var age := 0.0
    var glow := StandardMaterial3D.new()
    var ring_ink := StandardMaterial3D.new()
    var paper: Array[StandardMaterial3D] = []
    var pillar := MeshInstance3D.new()
    var rings: Array[MeshInstance3D] = []
    var confetti: Array[Dictionary] = []    # {"node", "p", "v", "w"}

    func begin(top: Node3D, team: Color, accent: Color, salt: int) -> void:
        target = top
        for m in [glow, ring_ink]:
            m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
            m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
            m.cull_mode = BaseMaterial3D.CULL_DISABLED
        glow.albedo_color = Color(team, 0)
        ring_ink.albedo_color = Color(accent, 0)
        var beam := CylinderMesh.new()
        beam.top_radius = 0.018
        beam.bottom_radius = 0.034
        beam.height = 0.22
        pillar.mesh = beam
        pillar.material_override = glow
        pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
        add_child(pillar)
        for j in 3:
            var ring := MeshInstance3D.new()
            var torus := TorusMesh.new()
            torus.inner_radius = 0.030
            torus.outer_radius = 0.032
            ring.mesh = torus
            ring.material_override = ring_ink
            ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            add_child(ring)
            rings.append(ring)
        for c in [team, accent, Color(1, 0.95, 0.8)]:
            var m := StandardMaterial3D.new()
            m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
            m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
            m.cull_mode = BaseMaterial3D.CULL_DISABLED
            m.albedo_color = c
            paper.append(m)
        var rng := RandomNumberGenerator.new()
        rng.seed = 6200 + salt
        var flake := BoxMesh.new()
        flake.size = Vector3(0.006, 0.0012, 0.004)
        var base := top.global_position
        for j in 36:
            var node := MeshInstance3D.new()
            node.mesh = flake
            node.material_override = paper[j % paper.size()]
            node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
            add_child(node)
            var a := rng.randf_range(0, TAU)
            var out := rng.randf_range(0.05, 0.22)
            confetti.append({"node": node, "p": base + Vector3.UP * 0.03,
                "v": Vector3(cos(a) * out, rng.randf_range(0.45, 0.8), sin(a) * out),
                "w": Vector3(rng.randf_range(-9, 9), rng.randf_range(-9, 9), rng.randf_range(-9, 9))})
        _process(0.0)

    func _process(delta: float) -> void:
        age += delta
        var u := minf(age / LIFE, 1.0)
        var fade := smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.6, 1.0, u))
        var at := target.global_position if is_instance_valid(target) else global_position
        pillar.global_position = at + Vector3.UP * 0.11
        pillar.scale = Vector3(1.0 + 0.3 * sin(u * TAU * 3), smoothstep(0.0, 0.2, u), 1.0 + 0.3 * sin(u * TAU * 3))
        glow.albedo_color.a = 0.32 * fade
        ring_ink.albedo_color.a = 0.85 * fade
        for j in 3:
            var phase := fmod(u * 1.8 + j / 3.0, 1.0)
            rings[j].global_position = at + Vector3.UP * (0.01 + phase * 0.16)
            rings[j].scale = Vector3.ONE * (1.4 - phase * 0.8)
            rings[j].rotation = Vector3(0.25 * sin(phase * TAU + j), u * 6.0, 0)
        for m in paper:
            m.albedo_color.a = fade
        for piece in confetti:
            var v: Vector3 = piece.v
            v.y -= 1.1 * delta
            v *= 1.0 - minf(1.0, 1.6 * delta)
            piece.v = v
            piece.p += v * delta
            var node: MeshInstance3D = piece.node
            node.global_position = piece.p
            node.rotation += piece.w * delta
        if u >= 1.0:
            queue_free()


# The winner's banner, from the winner's side: below the result panel and
# above the players' panels.
class CelebrationScreen extends Control:
    const LIFE := 2.6
    var side := 0
    var title := ""
    var line := ""
    var tint := Color.WHITE
    var accent := Color.WHITE
    var elapsed := 0.0

    func setup(winner_side: int, p_title: String, p_line: String, team: Color, skill: Color) -> void:
        side = winner_side
        title = p_title
        line = p_line
        tint = team
        accent = skill
        mouse_filter = Control.MOUSE_FILTER_IGNORE
        set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

    func _process(delta: float) -> void:
        elapsed += delta
        if elapsed >= LIFE:
            hide()
            set_process(false)
        else:
            queue_redraw()

    func _draw() -> void:
        var u := clampf(elapsed / LIFE, 0, 1)
        var fade := smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.62, 1.0, u))
        var k := minf(size.x / 960.0, size.y / 540.0)
        if k <= 0 or fade <= 0:
            return
        var w := size.x / k
        var h := size.y / k
        var font := get_theme_default_font()
        draw_set_transform(Vector2.ZERO, 0, Vector2(k, k))
        var origin := Vector2(0.0 if side == 0 else w, h * 0.5)
        for j in 9:
            var a := (j - 4) * 0.12 + (0.0 if side == 0 else PI) + 0.05 * sin(u * 6 + j)
            var tip := origin + Vector2.from_angle(a) * w * (0.35 + 0.5 * smoothstep(0, 0.3, u))
            draw_colored_polygon(PackedVector2Array([origin, tip + Vector2(0, -14), tip + Vector2(0, 14)]),
                Color(accent, 0.09 * fade))
        var sweep := 1.0 - pow(1.0 - smoothstep(0.0, 0.22, u), 3)
        var band_w := w * 0.62 * sweep
        var x0 := 0.0 if side == 0 else w - band_w
        var y0 := h * 0.5
        draw_colored_polygon(PackedVector2Array([Vector2(x0, y0 - 46), Vector2(x0 + band_w + 30, y0 - 46),
            Vector2(x0 + band_w, y0 + 46), Vector2(x0 - 30, y0 + 46)]), Color(0.03, 0.05, 0.11, 0.9 * fade))
        draw_line(Vector2(x0, y0 + 46), Vector2(x0 + band_w, y0 + 46), Color(tint, fade), 3)
        var cx := w * 0.36 if side == 0 else w * 0.64
        draw_string(font, Vector2(cx - 220, y0 + 4), title, HORIZONTAL_ALIGNMENT_CENTER, 440, 46,
            Color(1, 0.86, 0.45, fade * smoothstep(0.08, 0.2, u)))
        draw_string(font, Vector2(cx - 220, y0 + 34), line, HORIZONTAL_ALIGNMENT_CENTER, 440, 19,
            Color(tint, fade * smoothstep(0.12, 0.26, u)))
        for j in 48:
            var seed_x := fmod(j * 0.61803, 1.0)
            var fall := fmod(u * (0.7 + fmod(j * 0.377, 0.6)) + fmod(j * 0.271, 1.0), 1.0)
            var p := Vector2((seed_x * 0.55 + (0.0 if side == 0 else 0.45)) * w, fall * h)
            var ink := tint if j % 3 == 0 else (accent if j % 3 == 1 else Color(1, 0.95, 0.8))
            draw_set_transform(Vector2(p.x * k, p.y * k), u * 9.0 + j, Vector2(k, k))
            draw_rect(Rect2(-4, -2, 8, 4), Color(ink, 0.9 * fade))
