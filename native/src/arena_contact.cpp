#include "arena_contact.h"

#include <cmath>

namespace spin {

namespace {

// GDScript's pow(x, 2.0). The engine's pow returns the correctly rounded
// square, which is x * x; the UCRT pow this DLL links to can be one unit in
// the last place off (M3.1: x = 0.3388468244075775).
double sq(double x) {
	return x * x;
}

// GDScript's signf.
double sign_d(double v) {
	return v > 0.0 ? 1.0 : (v < 0.0 ? -1.0 : 0.0);
}

double rd(real_t v) {
	return static_cast<double>(v);
}

real_t rf(double v) {
	return static_cast<real_t>(v);
}

// ArenaProfile._pack
Hit pack(double depth, const Vector2 &n2, const Vector3 &out_dir, int piece, const Vector3 &p) {
	Hit h;
	h.valid = true;
	h.depth = depth;
	h.normal = (out_dir * n2.x + Vector3(0.0f, 1.0f, 0.0f) * n2.y).normalized();
	h.piece = piece;
	h.point = p;
	return h;
}

// PI * 0.5 * float(k) / (EDGE_SEARCH_STARTS - 1)
double start_phi(int k) {
	return 3.1415926535897932384626433833 * 0.5 * static_cast<double>(k) / static_cast<double>(EDGE_SEARCH_STARTS - 1);
}

} // namespace

void Arena::init(double p_radius, double p_fillet, double p_dish_radius) {
	radius = p_radius;
	fillet = p_fillet;
	dish_radius = p_dish_radius;
	t = Vector2(0.0f, -1.0f);
	cx = radius - fillet;
	if (dish_radius > 0.0) {
		cy = dish_radius - std::sqrt(sq(dish_radius - fillet) - cx * cx);
		t = (Vector2(rf(cx), rf(cy)) - Vector2(0.0f, rf(dish_radius))).normalized();
	} else {
		cy = fillet;
	}
}

Hit Arena::surface(const Vector3 &p) const {
	double rho = rd(Vector2(p.x, p.z).length());
	Vector3 out_dir(1.0f, 0.0f, 0.0f);
	if (rho > 1e-12) {
		out_dir = Vector3(rf(rd(p.x) / rho), 0.0f, rf(rd(p.z) / rho));
	}
	Vector2 q(rf(rho), p.y);

	Vector2 v = q - Vector2(rf(cx), rf(cy));
	if (rd(v.length()) > 1e-12 && rd(v.y) <= 0.0 && rd(v.normalized().cross(t)) <= 0.0) {
		Vector2 u = v.normalized();
		return pack(rd(v.length()) - fillet, -u, out_dir, PIECE_EDGE, p);
	}

	double wall_depth = rho - radius;
	double floor_depth;
	Vector2 floor_n;
	if (dish_radius > 0.0) {
		Vector2 d = Vector2(0.0f, rf(dish_radius)) - q;
		floor_depth = rd(d.length()) - dish_radius;
		floor_n = rd(d.length()) > 1e-12 ? d.normalized() : Vector2(0.0f, 1.0f);
	} else {
		floor_depth = -rd(p.y);
		floor_n = Vector2(0.0f, 1.0f);
	}
	if (wall_depth > floor_depth && rd(q.y) > cy) {
		return pack(wall_depth, Vector2(-1.0f, 0.0f), out_dir, PIECE_EDGE, p);
	}
	return pack(floor_depth, floor_n, out_dir, PIECE_FLOOR, p);
}

double Arena::cylinder_gap_bound(const Vector3 &c, const Vector3 &a, double r, double hh) const {
	double floor_gap;
	if (dish_radius > 0.0) {
		Vector3 d = c - Vector3(0.0f, rf(dish_radius), 0.0f);
		double d_par = rd(d.dot(a));
		double d_perp = rd((d - a * rf(d_par)).length());
		floor_gap = dish_radius - std::sqrt(sq(d_perp + r) + sq(std::fabs(d_par) + hh));
	} else {
		double ay = rd(a.y);
		floor_gap = rd(c.y) - (r * std::sqrt(std::fmax(0.0, 1.0 - ay * ay)) + hh * std::fabs(ay));
	}
	double rho_start = cx + fillet * rd(t.x);
	double edge_gap = rho_start - (rd(Vector2(c.x, c.z).length()) + std::sqrt(r * r + hh * hh));
	return floor_gap < edge_gap ? floor_gap : edge_gap;
}

Vector3 support(const Vector3 &center, const Vector3 &axis, double radius, double half_h,
		bool sphere, const Vector3 &d) {
	if (sphere) {
		return center + d * rf(radius);
	}
	double ad = rd(axis.dot(d));
	Vector3 out = center + axis * rf(half_h * sign_d(ad));
	Vector3 radial = d - axis * rf(ad);
	if (rd(radial.length()) > 1e-9) {
		out = out + radial.normalized() * rf(radius);
	}
	return out;
}

Hit Arena::deepest(const Vector3 &center, const Vector3 &axis, double radius_part,
		double half_h, bool sphere) const {
	if (sphere) {
		Hit c = surface(center);
		c.depth = c.depth + radius_part;
		c.point = center - c.normal * rf(radius_part);
		return c;
	}
	if (dish_radius <= 0.0) {
		double rho_max = rd(Vector2(center.x, center.z).length()) + std::sqrt(radius_part * radius_part + half_h * half_h);
		if (rho_max < cx) {
			Vector3 low = support(center, axis, radius_part, half_h, false, Vector3(0.0f, -1.0f, 0.0f));
			Hit low_hit = surface(low);
			if (low_hit.depth > -fillet) {
				return low_hit;
			}
		}
	}
	Vector3 out_dir(center.x, 0.0f, center.z);
	out_dir = rd(out_dir.length()) > 1e-9 ? out_dir.normalized() : Vector3(1.0f, 0.0f, 0.0f);
	Hit best;
	for (int k0 = 0; k0 < EDGE_SEARCH_STARTS; k0++) {
		double phi = start_phi(k0);
		Vector3 u = out_dir * rf(std::sin(phi)) + Vector3(0.0f, -1.0f, 0.0f) * rf(std::cos(phi));
		Vector3 s = support(center, axis, radius_part, half_h, sphere, u);
		Hit hit = surface(s);
		for (int k = 0; k < 8; k++) {
			Vector3 nu = -hit.normal;
			if (rd(nu.distance_to(u)) < 1e-10) {
				break;
			}
			u = nu;
			s = support(center, axis, radius_part, half_h, sphere, u);
			hit = surface(s);
		}
		if (!best.valid || hit.depth > best.depth) {
			best = hit;
		}
	}
	return best;
}

Hit Edge::surface(const Vector3 &p) const {
	Hit h;
	if (rd(p.y) >= r) {
		h.valid = true;
		h.depth = rd(p.x) - (x + r);
		h.normal = Vector3(-1.0f, 0.0f, 0.0f);
		h.point = p;
		return h;
	}
	if (rd(p.x) <= x) {
		return h;
	}
	Vector2 d(rf(rd(p.x) - x), rf(rd(p.y) - r));
	h.valid = true;
	h.normal = Vector3(-d.x, -d.y, 0.0f).normalized();
	h.depth = rd(d.length()) - r;
	h.point = p;
	return h;
}

Hit Edge::deepest(const Vector3 &center, const Vector3 &axis, double radius_part,
		double half_h, bool sphere) const {
	Vector3 starts[2 + EDGE_SEARCH_STARTS];
	int n = 0;
	const Vector3 right(1.0f, 0.0f, 0.0f);
	starts[n++] = right;
	Vector3 radial0(rf(rd(center.x) - x), rf(rd(center.y) - r), 0.0f);
	if (rd(radial0.length()) > 1e-9) {
		starts[n++] = radial0.normalized();
	}
	for (int k = 0; k < EDGE_SEARCH_STARTS; k++) {
		double phi = start_phi(k);
		starts[n++] = Vector3(rf(std::sin(phi)), rf(-std::cos(phi)), 0.0f);
	}
	Hit best;
	for (int i = 0; i < n; i++) {
		const Vector3 u0 = starts[i];
		Vector3 u = u0;
		Vector3 s = support(center, axis, radius_part, half_h, sphere, u);
		if (u0 != right) {
			for (int k = 0; k < 8; k++) {
				Vector3 radial(rf(rd(s.x) - x), rf(rd(s.y) - r), 0.0f);
				if (rd(radial.length()) < 1e-9) {
					break;
				}
				Vector3 nu = radial.normalized();
				bool done = rd(nu.distance_to(u)) < 1e-10;
				u = nu;
				if (done) {
					break;
				}
				s = support(center, axis, radius_part, half_h, sphere, u);
			}
		}
		Hit hit = surface(s);
		if (hit.valid && (!best.valid || hit.depth > best.depth)) {
			best = hit;
		}
	}
	return best;
}

} // namespace spin