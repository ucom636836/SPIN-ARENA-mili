class_name ArenaProfile
extends RefCounted

# M1.1: a round arena given by its equation, used for contact instead of
# collision shapes (see DiagnosticTop._solve_edge). In a vertical plane
# through the centre, at radius rho and height y, the surface is
#   - the floor: flat at y = 0 (dish_radius = 0) or a spherical dish of
#     radius dish_radius, lowest (y = 0) at the centre;
#   - a fillet: a circle of radius fillet, tangent to the floor and to
#   - the wall: vertical at rho = radius.
# Revolved about the y axis this gives a bowl. The free region (where the
# top lives) is convex, so the point of a surface of revolution nearest
# to p lies in p's own vertical plane: depths and normals come from the
# 2D profile.
#
# surface(p) returns depth (> 0 inside the solid, < 0 in the free region),
# the normal pointing into the free region and the piece: "floor" for the
# floor, "edge" for fillet and wall.

var radius: float
var fillet: float
var dish_radius: float
var _cx: float          # fillet centre (rho, y)
var _cy: float
# From the fillet centre to where it meets the floor. Profile vectors are
# (rho, y) with y up, so Vector2.UP / DOWN (y down) are not used.
var _t := Vector2(0.0, -1.0)


func _init(radius_m: float, fillet_m: float, dish_radius_m: float) -> void:
    radius = radius_m
    fillet = fillet_m
    dish_radius = dish_radius_m
    _cx = radius - fillet
    if dish_radius > 0.0:
        _cy = dish_radius - sqrt(pow(dish_radius - fillet, 2.0) - _cx * _cx)
        _t = (Vector2(_cx, _cy) - Vector2(0.0, dish_radius)).normalized()
    else:
        _cy = fillet


static func from_test(test: PhysicsTestCase) -> ArenaProfile:
    return ArenaProfile.new(test.arena_radius_m, test.arena_fillet_m,
        test.arena_dish_radius_m)


# Height of the floor at radius rho (inside the fillet).
func floor_height(rho: float) -> float:
    if dish_radius > 0.0:
        return dish_radius - sqrt(maxf(0.0, dish_radius * dish_radius - rho * rho))
    return 0.0


func surface(p: Vector3) -> Dictionary:
    var rho: float = Vector2(p.x, p.z).length()
    var out_dir := Vector3.RIGHT
    if rho > 1e-12:
        out_dir = Vector3(p.x / rho, 0.0, p.z / rho)
    var q := Vector2(rho, p.y)

    # Fillet: points whose direction from its centre lies between the
    # floor's tangent point and horizontal.
    var v: Vector2 = q - Vector2(_cx, _cy)
    if v.length() > 1e-12 and v.y <= 0.0 and v.normalized().cross(_t) <= 0.0:
        var u: Vector2 = v.normalized()
        return _pack(v.length() - fillet, -u, out_dir, "edge", p)

    # Elsewhere the deeper of floor and wall: exact behind either and
    # close enough in front (the free region is their rounded
    # intersection).
    var wall_depth: float = rho - radius
    var floor_depth: float
    var floor_n: Vector2
    if dish_radius > 0.0:
        var d: Vector2 = Vector2(0.0, dish_radius) - q
        floor_depth = d.length() - dish_radius
        floor_n = d.normalized() if d.length() > 1e-12 else Vector2(0.0, 1.0)
    else:
        floor_depth = -p.y
        floor_n = Vector2(0.0, 1.0)
    if wall_depth > floor_depth and q.y > _cy:
        return _pack(wall_depth, Vector2.LEFT, out_dir, "edge", p)
    return _pack(floor_depth, floor_n, out_dir, "floor", p)


# A lower bound on the gap between a flat cylinder (centre c, unit axis a,
# radius r, half height hh) lying in the free region and the surface
# (performance, M1.5 follow-up). The floor term is exact for the floor's
# whole plane or sphere: the cylinder's lowest point (flat floor) or its
# point furthest from the dish centre, a corner of its rim. Every point of
# the fillet and wall lies at a radius of at least where the fillet meets
# the floor, so the horizontal distance to that radius bounds the rest.
func cylinder_gap_bound(c: Vector3, a: Vector3, r: float, hh: float) -> float:
    var floor_gap: float
    if dish_radius > 0.0:
        var d: Vector3 = c - Vector3(0.0, dish_radius, 0.0)
        var d_par: float = d.dot(a)
        var d_perp: float = (d - a * d_par).length()
        floor_gap = dish_radius - sqrt(pow(d_perp + r, 2.0) + pow(absf(d_par) + hh, 2.0))
    else:
        floor_gap = c.y - (r * sqrt(maxf(0.0, 1.0 - a.y * a.y)) + hh * absf(a.y))
    var rho_start: float = _cx + fillet * _t.x
    var edge_gap: float = rho_start - (Vector2(c.x, c.z).length() + sqrt(r * r + hh * hh))
    return minf(floor_gap, edge_gap)

# Normal of the surface nearest to p (into the free region).
func normal(p: Vector3) -> Vector3:
    return surface(p).normal


func _pack(depth: float, n2: Vector2, out_dir: Vector3, piece: String,
        p: Vector3) -> Dictionary:
    return {"depth": depth, "normal": (out_dir * n2.x + Vector3.UP * n2.y).normalized(),
        "piece": piece, "point": p}
