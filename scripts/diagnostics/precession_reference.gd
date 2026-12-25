class_name PrecessionReference
extends RefCounted
# Reference precession rate for the B2-P / B3-P cases (M1.0-6).
#
# The top is dropped onto a frictionless floor, so it does not precess
# steadily: the landing impulse starts a nutation (tilt 2.7..6.4 deg in
# B2-P1) and the mean precession rate differs from the steady-precession
# root by about 2 %. At 480 Hz both engines damp most of that nutation
# numerically, which is why the steady root once matched to 0.1 %; as the
# rate rises both engines converge on this reference instead.
#
# Exact equations of motion: with no horizontal force the centre of mass
# moves only vertically; the normal force acts through the tip contact, so
# the vertical angular momentum p_phi and the spin p_psi = I3 w3 are
# conserved. With the Routh reduction the tilt th obeys
#   (I1 + m l^2 sin^2 th) th'' = -m l^2 sin th cos th th'^2 - dU/dth
#   U(th) = (p_phi - p_psi cos th)^2 / (2 I1 sin^2 th) + m g l cos th
#   phi'  = (p_phi - p_psi cos th) / (I1 sin^2 th)
# integrated with RK4. The landing is a perfectly inelastic vertical
# impulse at the tip contact. Air drag is left out (it slows the spin by
# about 0.1 % over 12 s). The same model in Python at half the step agrees
# to 1e-6 (scratch check, M1.0-6).

const STEP_S: float = 0.00004


# Mean precession rate (rad/s) between t_from and t_end, as the least-squares
# slope of the precession angle (as the collector measures it), or -1 if the case
# is not a free top on a frictionless floor.
static func mean_rate(test: PhysicsTestCase, i1: float, i3: float, m: float,
        g: float, rt: float) -> float:
    if PhysicsStateReset.effective_friction(test) > 0.0 or g <= 0.0:
        return -1.0
    var l: float = test.com_height_m - rt
    var th0: float = deg_to_rad(test.launch_tilt_deg)
    var w3: float = test.launch_rpm * TAU / 60.0
    var t_end: float = test.max_duration_s
    var t_from: float = test.precession_from_s
    if th0 <= 0.0 or t_end <= t_from:
        return -1.0

    # Fall: torque free; omega stays along the symmetry axis.
    var up := Vector3.UP
    var axis := Vector3(0.0, cos(th0), sin(th0))
    var tip_low: float = test.start_height_m + rt * (cos(th0) - 1.0)
    var t: float = sqrt(2.0 * maxf(tip_low, 0.0) / g)
    var v: Vector3 = -g * t * up
    var w: Vector3 = w3 * axis

    # Inelastic landing impulse j * up at the tip contact.
    var node := up.cross(axis).normalized()
    var rot := Basis(node, axis, node.cross(axis))
    var inv_i: Basis = rot * Basis.from_scale(Vector3(1.0 / i1, 1.0 / i3, 1.0 / i1)) * rot.transposed()
    var r: Vector3 = -l * axis - rt * up
    var vn: float = (v + w.cross(r)).dot(up)
    var k: float = 1.0 / m + up.dot((inv_i * r.cross(up)).cross(r))
    var j: float = -vn / k
    w += inv_i * r.cross(up * j)

    # Conserved momenta and the initial tilt rate.
    var l_com: Vector3 = inv_i.inverse() * w
    var p_phi: float = l_com.dot(up)
    var p_psi: float = l_com.dot(axis)
    var th: float = th0
    var thd: float = -(w.cross(axis).dot(up)) / sin(th0)
    var phi := 0.0
    var n := 0
    var st := 0.0
    var sa := 0.0
    var stt := 0.0
    var sta := 0.0

    var h: float = STEP_S
    while t < t_end:
        # Plain floats (64-bit); Vector3 would round to 32 bits.
        var k1: Array = _deriv(th, thd, p_phi, p_psi, i1, m, g, l)
        var k2: Array = _deriv(th + 0.5 * h * k1[0], thd + 0.5 * h * k1[1], p_phi, p_psi, i1, m, g, l)
        var k3: Array = _deriv(th + 0.5 * h * k2[0], thd + 0.5 * h * k2[1], p_phi, p_psi, i1, m, g, l)
        var k4: Array = _deriv(th + h * k3[0], thd + h * k3[1], p_phi, p_psi, i1, m, g, l)
        th += (k1[0] + 2.0 * k2[0] + 2.0 * k3[0] + k4[0]) * (h / 6.0)
        thd += (k1[1] + 2.0 * k2[1] + 2.0 * k3[1] + k4[1]) * (h / 6.0)
        phi += (k1[2] + 2.0 * k2[2] + 2.0 * k3[2] + k4[2]) * (h / 6.0)
        t += h
        if t >= t_from:
            var x: float = t - t_from
            n += 1
            st += x
            sa += phi
            stt += x * x
            sta += x * phi
    var den: float = n * stt - st * st
    if n < 3 or den <= 0.0:
        return -1.0
    return absf((n * sta - st * sa) / den)


# (th', th'', phi') for the reduced equations above.
static func _deriv(th: float, thd: float, p_phi: float, p_psi: float,
        i1: float, m: float, g: float, l: float) -> Array:
    var s: float = sin(th)
    var c: float = cos(th)
    var a: float = p_phi - p_psi * c
    var du: float = -a * a * c / (i1 * s * s * s) + a * p_psi / (i1 * s) - m * g * l * s
    var thdd: float = (-m * l * l * s * c * thd * thd - du) / (i1 + m * l * l * s * s)
    return [thd, thdd, a / (i1 * s * s)]
