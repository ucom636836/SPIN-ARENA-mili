#include "spin_native.h"
#include "contact_motion.h"
#include <godot_cpp/variant/array.hpp>
#include <algorithm>
#include <vector>

using namespace godot;

namespace {
// Mirrors TopContact. Keep scalar expressions in double and vector operations
// in real_t, particularly the sum of distances in the convergence test.
struct Part {
	Vector3 center, axis;
	double radius, half, sweep;
	String name;

	explicit Part(const Dictionary &p) :
			center(p["center"]), axis(p["axis"]), radius(p["core_radius"]),
			half(p.get("core_half", 0.0)), sweep(p["sweep"]), name(p.get("part", "")) {}

	Vector3 project(Vector3 p) const {
		double height = (p - center).dot(axis);
		if (radius <= 0) {
			if (half <= 0) return center;
			return center + axis * real_t(std::clamp(height, -half, half));
		}
		Vector3 q = p - axis * real_t(height);
		Vector3 d = q - center;
		return d.length() > radius ? center + d.normalized() * real_t(radius) : q;
	}
};

struct Pair {
	Vector3 a, b;
	double distance() const { return a.distance_to(b); }
};

// Nearly parallel discs can converge slowly. Sample both rims and refine
// the best interval by golden section, retaining the original tie order.
Pair rim_to_disc(const Part &rim, const Part &disc) {
	constexpr int samples = 32;
	constexpr double step = 6.28318530717958647692 / samples;
	Vector3 u = rim.axis.cross(std::fabs(double(rim.axis.x)) < 0.9 ?
			Vector3(1, 0, 0) : Vector3(0, 1, 0)).normalized();
	Vector3 v = rim.axis.cross(u);
	auto sample = [&](double phi) -> Pair {
		Vector3 p = rim.center + (u * real_t(std::cos(phi)) + v * real_t(std::sin(phi))) * real_t(rim.radius);
		return {p, disc.project(p)};
	};
	double phi = 0;
	Pair best = sample(0);
	for (int i = 1; i < samples; ++i) {
		Pair candidate = sample(i * step);
		if (candidate.distance() < best.distance()) {
			best = candidate;
			phi = i * step;
		}
	}
	double lo = phi - step, hi = phi + step;
	const double g = 0.5 * (std::sqrt(5.0) - 1.0);
	double x1 = hi - g * (hi - lo), x2 = lo + g * (hi - lo);
	double f1 = sample(x1).distance(), f2 = sample(x2).distance();
	for (int i = 0; i < 40; ++i) {
		if (f1 <= f2) {
			hi = x2;
			x2 = x1;
			f2 = f1;
			x1 = hi - g * (hi - lo);
			f1 = sample(x1).distance();
		} else {
			lo = x1;
			x1 = x2;
			f1 = f2;
			x2 = lo + g * (hi - lo);
			f2 = sample(x2).distance();
		}
	}
	Pair q = sample(0.5 * (lo + hi));
	return best.distance() < q.distance() ? best : q;
}

spin::Hit closest(const Part &a, const Part &b) {
	Pair q{a.center, b.center};
	double last = INFINITY;
	for (int k = 0; k < 1000; ++k) {
		if (k == 60 && a.radius > 0 && b.radius > 0) {
			Pair ab = rim_to_disc(a, b), ba = rim_to_disc(b, a);
			q = ab.distance() <= ba.distance() ? ab : Pair{ba.b, ba.a};
			break;
		}
		Pair next{a.project(q.b), b.project(q.a)};
		double moved = double(next.a.distance_to(q.a)) + next.b.distance_to(q.b);
		q = next;
		if (moved < 1e-10 || (moved < 1e-7 && moved >= last)) break;
		last = moved;
	}
	double dist = q.distance();
	if (dist < 1e-9) return {};
	spin::Hit hit;
	hit.valid = true;
	hit.normal = (q.a - q.b) / real_t(dist);
	hit.depth = a.sweep + b.sweep - dist;
	Vector3 sa = q.a - hit.normal * real_t(a.sweep);
	Vector3 sb = q.b + hit.normal * real_t(b.sweep);
	hit.point = (sa + sb) * 0.5f;
	return hit;
}

struct Body {
	spin::Motion motion;
	Basis rot, inv;
	Vector3 com, v, momentum, initial_w, dl, w;
	bool gyro;
	String name;
	std::vector<Part> parts;

	Body(const Dictionary &d, double h) :
			motion{d["inertia"], h}, rot(d["rot"]), inv(motion.inverse(rot)),
			com(d["com"]), v(d["v"]), momentum(d["l"]), initial_w(d["w"]),
			gyro(d["gyro"]), name(d["name"]) {
		update();
		Array input = d["parts"];
		parts.reserve(input.size());
		for (int i = 0; i < input.size(); ++i) parts.emplace_back(Dictionary(input[i]));
	}

	void update() {
		w = gyro ? motion.omega(rot, momentum + dl) : initial_w + inv.xform(dl);
	}
};

struct Constraint {
	String pa, pb;
	Vector3 p, n, ra, rb, v0;
	double depth, target, kn, jn = 0;
	Vector3 jt;

	Dictionary contact(bool first, const String &other) const {
		Dictionary d;
		Vector3 impulse = n * real_t(jn) + jt;
		d["part"] = first ? pa : pb;
		d["other"] = other;
		d["position"] = p;
		d["collider_position"] = p;
		d["normal"] = first ? n : -n;
		d["velocity"] = first ? v0 : -v0;
		d["separation"] = -depth;
		d["impulse"] = first ? impulse : -impulse;
		return d;
	}
};
} // namespace

Dictionary SpinNative::closest_pair(const Dictionary &a, const Dictionary &b) const {
	auto hit = closest(Part(a), Part(b));
	Dictionary d;
	if (hit.valid) {
		d["depth"] = hit.depth;
		d["normal"] = hit.normal;
		d["point"] = hit.point;
	}
	return d;
}

Dictionary SpinNative::solve_pair(const Dictionary &da, const Dictionary &db, const Dictionary &cfg) const {
	const double h = cfg["h"], mass = cfg["mass"], radius = cfg["radius"];
	const double bounce = cfg["bounce"], friction = cfg["friction"];
	const double gap = cfg["gap"], threshold = cfg["threshold"];
	Body a(da, h), b(db, h);
	double reach = ((a.v - b.v).length() + a.w.length() * radius +
			b.w.length() * radius) * h + double(cfg["margin"]);
	std::vector<Constraint> rows;
	auto relative = [&](const Constraint &c) {
		return (a.v + a.w.cross(c.ra)) - (b.v + b.w.cross(c.rb));
	};
	auto effective = [&](const Constraint &c, Vector3 n) {
		return 2.0 / mass + n.dot(a.inv.xform(c.ra.cross(n)).cross(c.ra))
				+ n.dot(b.inv.xform(c.rb.cross(n)).cross(c.rb));
	};
	for (const Part &pa : a.parts) {
		for (const Part &pb : b.parts) {
			double bound = std::max(pa.radius, pa.half) + pa.sweep + std::max(pb.radius, pb.half) + pb.sweep;
			if (pa.center.distance_to(pb.center) > bound + reach) continue;
			auto hit = closest(pa, pb);
			if (!hit.valid) continue;
			Constraint c{};
			c.pa = pa.name;
			c.pb = pb.name;
			c.p = hit.point;
			c.n = hit.normal;
			c.depth = hit.depth;
			c.ra = c.p - a.com;
			c.rb = c.p - b.com;
			c.v0 = relative(c);
			double vn = c.v0.dot(c.n), sep = -c.depth;
			if (sep > gap) {
				c.target = -sep / h;
				if (bounce > 0 && vn < -threshold && vn * h < -sep)
					c.target = std::max(c.target, -bounce * vn);
				if (vn >= c.target) continue;
			} else if (vn < -threshold) {
				c.target = -bounce * vn;
			}
			c.kn = effective(c, c.n);
			rows.push_back(c);
		}
	}
	if (rows.empty()) return {};
	auto apply = [&](const Constraint &c, Vector3 j) {
		a.v += j / real_t(mass);
		b.v -= j / real_t(mass);
		a.dl += c.ra.cross(j);
		b.dl -= c.rb.cross(j);
		a.update();
		b.update();
	};
	const int iterations = cfg["iterations"];
	for (int i = 0; i < iterations; ++i) {
		bool changed = false;
		for (Constraint &c : rows) {
			double vn = relative(c).dot(c.n);
			double jn = std::max(0.0, c.jn + (c.target - vn) / c.kn);
			if (jn != c.jn) {
				changed = true;
				apply(c, c.n * real_t(jn - c.jn));
				c.jn = jn;
			}
			if (friction <= 0) continue;
			Vector3 v = relative(c);
			Vector3 vt = v - c.n * v.dot(c.n);
			double len = vt.length();
			if (len < 1e-12) continue;
			Vector3 t = vt / real_t(len);
			Vector3 jt = c.jt - t * real_t(len / effective(c, t));
			double limit = friction * c.jn;
			if (jt.length() > limit) jt = jt.normalized() * real_t(limit);
			if (jt == c.jt) continue;
			changed = true;
			apply(c, jt - c.jt);
			c.jt = jt;
		}
		if (!changed) break;
	}

	Vector3 shift;
	Array mine, theirs;
	const double slop = cfg["slop"], touch = cfg["touch"];
	for (const Constraint &c : rows) {
		double depth = c.depth - shift.dot(c.n);
		if (depth > slop) shift += c.n * real_t(depth - slop);
		if (-c.depth > touch && c.jn <= 0) continue;
		mine.append(c.contact(true, b.name));
		theirs.append(c.contact(false, a.name));
	}
	Dictionary out;
	out["shift"] = shift;
	out["va"] = a.v;
	out["vb"] = b.v;
	out["dla"] = a.dl;
	out["dlb"] = b.dl;
	out["mine"] = mine;
	out["theirs"] = theirs;
	return out;
}
