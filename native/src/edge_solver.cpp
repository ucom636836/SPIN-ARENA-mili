#include "contacts.h"
#include "spin_native.h"
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <cmath>
#include <vector>

namespace spin {

namespace {
struct Row {
	int index;
	Hit hit;
	Vector3 r, velocity;
	double target, kn, mu;
	double jn = 0;
	Vector3 jt;
};
} // namespace

void solve_edge(const Arena &arena, const Edge &edge, const EdgeInput &in, EdgeResult &out) {
	const double h = in.h, mass = in.mass, gap = in.gap;
	const bool gyro = in.gyro, round_arena = in.round_arena;
	const Vector3 gravity = in.gravity, offset = in.offset, l = in.l;
	const Motion motion{in.inertia, h};
	Basis rot = in.rot;
	Vector3 axis = rot.get_column(1), origin = in.origin;
	Vector3 com = origin + rot.xform(offset), v = in.v, dl;
	Vector3 w = gyro ? motion.omega(rot, l) : in.w;
	const std::vector<EdgePart> &parts = in.parts;
	auto deepest = [&](const EdgePart &part, Vector3 center) {
		return round_arena ? arena.deepest(center, axis, part.radius, part.half, part.sphere)
						   : edge.deepest(center, axis, part.radius, part.half, part.sphere);
	};
	out.valid = false;
	out.contacts.clear();

	// Cull only at the start. Keep the same parts when advancing to impact.
	double tau = -1;
	std::vector<Row> rows;
	rows.reserve(parts.size());
	for (int i = 0; i < int(parts.size()); ++i) {
		const EdgePart &part = parts[i];
		Vector3 center = part.center;
		if (round_arena && !part.sphere) {
			double radius = part.radius, hh = part.half;
			double bound = std::sqrt(radius * radius + hh * hh);
			Vector3 perp = w - axis * w.dot(axis);
			double speed = v.length() + perp.length() * ((center - com).length() + bound);
			double reach = speed * h + gravity.length() * h * h;
			if (arena.cylinder_gap_bound(center, axis, radius, hh) > 2 * reach + in.margin) continue;
		}
		Row row{};
		row.hit = deepest(part, center);
		if (gyro && row.hit.valid && -row.hit.depth > gap) {
			double vn = (v + w.cross(row.hit.point - com)).dot(row.hit.normal);
			if (vn < 0 && vn * h < row.hit.depth) {
				double t = -row.hit.depth / -vn;
				if (tau < 0 || t < tau) tau = t;
			}
		}
		rows.push_back(row);
		rows.back().index = i;
	}
	if (tau >= 0) {
		rot = (motion.turn(rot, l, tau) * rot).orthonormalized();
		axis = rot.get_column(1);
		com += v * real_t(tau);
		origin = com - rot.xform(offset);
		w = motion.omega(rot, l);
		for (Row &c : rows) {
			const EdgePart &part = parts[c.index];
			c.hit = deepest(part, origin + axis * real_t(part.height));
		}
	}
	const Basis inv = motion.inverse(rot);
	const double threshold = in.threshold;
	for (Row &c : rows) {
		if (!c.hit.valid) continue;
		bool floor = c.hit.piece == PIECE_FLOOR;
		c.mu = floor ? in.floor_mu : in.mu;
		double bounce = floor ? in.floor_bounce : in.bounce;
		Vector3 n = c.hit.normal;
		c.r = c.hit.point - com;
		c.velocity = v + w.cross(c.r);
		double vn = c.velocity.dot(n), sep = -c.hit.depth;
		if (sep > gap) {
			c.target = -sep / h;
			if (bounce > 0 && vn < -threshold && vn * h < -sep)
				c.target = std::fmax(c.target, -bounce * vn);
		} else if (vn < -threshold) {
			c.target = -bounce * vn;
		}
		c.target -= gravity.dot(n) * h;
		c.kn = 1.0 / mass + n.dot(inv.xform(c.r.cross(n)).cross(c.r));
	}

	auto apply = [&](Vector3 r, Vector3 j) {
		v += j / real_t(mass);
		dl += r.cross(j);
		w = gyro ? motion.omega(rot, l + dl) : w + inv.xform(r.cross(j));
	};
	const int iterations = in.iterations;
	for (int i = 0; i < iterations; ++i) {
		bool changed = false;
		for (Row &c : rows) {
			if (!c.hit.valid) continue;
			Vector3 n = c.hit.normal, r = c.r;
			double vn = (v + w.cross(r)).dot(n);
			double jn = std::fmax(0.0, c.jn + (c.target - vn) / c.kn);
			if (jn != c.jn) {
				changed = true;
				apply(r, n * real_t(jn - c.jn));
				c.jn = jn;
			}
			if (c.mu <= 0) continue;
			Vector3 vp = v + w.cross(r);
			Vector3 vt = vp - n * vp.dot(n);
			double len = vt.length();
			if (len < 1e-12) continue;
			Vector3 tangent = vt / real_t(len);
			double kt = 1.0 / mass + tangent.dot(inv.xform(r.cross(tangent)).cross(r));
			Vector3 jt = c.jt - tangent * real_t(len / kt);
			double limit = c.mu * c.jn;
			if (jt.length() > limit) jt = jt.normalized() * real_t(limit);
			if (jt == c.jt) continue;
			changed = true;
			apply(r, jt - c.jt);
			c.jt = jt;
		}
		if (!changed) break;
	}

	Vector3 shift;
	bool impact = false, valid = false;
	double slop = in.slop;
	for (const Row &c : rows) {
		if (!c.hit.valid) continue;
		valid = true;
		if (c.jn > 0 || c.jt != Vector3()) impact = true;
		double depth = c.hit.depth - shift.dot(c.hit.normal);
		if (depth > slop) shift += c.hit.normal * real_t(depth - slop);
	}
	if (!valid) return;
	double max_depth = -INFINITY;
	for (const Row &c : rows) {
		if (!c.hit.valid) continue;
		Vector3 n = c.hit.normal;
		double depth = c.hit.depth - shift.dot(n);
		max_depth = std::fmax(max_depth, depth);
		if (-c.hit.depth > in.touch && c.jn <= 0) continue;
		Contact contact;
		contact.part = parts[c.index].name;
		contact.other = c.hit.piece == PIECE_FLOOR ? OTHER_FLOOR : OTHER_EDGE;
		contact.position = c.hit.point + shift;
		contact.collider_position = c.hit.point + shift + n * real_t(depth);
		contact.normal = n;
		contact.velocity = c.velocity;
		contact.separation = -c.hit.depth;
		contact.impulse = n * real_t(c.jn) + c.jt;
		out.contacts.push_back(contact);
	}
	out.valid = true;
	out.v = v;
	out.dl = dl;
	out.w = w;
	out.tau = impact ? tau : -1.0;
	out.shift = shift;
	out.depth = max_depth;
}

} // namespace spin

using namespace godot;

Dictionary SpinNative::solve_edge(const Dictionary &in) const {
	spin::EdgeInput e;
	e.h = in["h"], e.mass = in["mass"], e.gap = in["gap"], e.margin = in["margin"];
	e.threshold = in["threshold"], e.slop = in["slop"], e.touch = in["touch"];
	e.mu = in["mu"], e.bounce = in["bounce"];
	e.floor_mu = in["floor_mu"], e.floor_bounce = in["floor_bounce"];
	e.iterations = in["iterations"];
	e.gyro = in["gyro"], e.round_arena = in["arena"];
	e.gravity = in["gravity"], e.offset = in["offset"], e.inertia = in["inertia"];
	e.origin = in["origin"], e.l = in["l"], e.w = in["w"], e.v = in["v"];
	e.rot = in["rot"];
	const Array parts = in["parts"];
	for (int i = 0; i < parts.size(); ++i) {
		const Array p = parts[i];
		e.parts.push_back({i, p[1], p[2], p[3], p[4], p[5]});
	}
	spin::EdgeResult out;
	spin::solve_edge(arena, edge, e, out);
	Dictionary result;
	if (!out.valid) return result;
	Array contacts;
	for (const spin::Contact &c : out.contacts) {
		Dictionary contact;
		contact["part"] = Array(parts[c.part])[0];
		contact["other"] = String(c.other == spin::OTHER_FLOOR ? "floor" : "edge");
		contact["position"] = c.position;
		contact["collider_position"] = c.collider_position;
		contact["normal"] = c.normal;
		contact["velocity"] = c.velocity;
		contact["separation"] = c.separation;
		contact["impulse"] = c.impulse;
		contacts.append(contact);
	}
	result["v"] = out.v;
	result["dl"] = out.dl;
	result["w"] = out.w;
	result["tau"] = out.tau;
	result["shift"] = out.shift;
	result["depth"] = out.depth;
	result["contacts"] = contacts;
	return result;
}
