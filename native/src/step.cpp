#include "spin_native.h"

#include <godot_cpp/classes/physics_direct_body_state3d.hpp>
#include <cmath>

using namespace godot;
using spin::Contact;
using spin::Motion;
using spin::StepTop;

namespace {

constexpr double TAU_D = 6.28318530717958647692;

Basis tensor(const StepTop &s, const Basis &rot) {
	return rot * Basis::from_scale(s.inertia) * rot.transposed();
}

// DiagnosticTop.finish_step, for two tops.
void finish(StepTop &s, double h) {
	const Motion motion{ s.inertia, h };
	const Basis &rot = s.rot;
	const Vector3 axis = rot.get_column(1);
	const double spin = s.true_omega.dot(axis);
	Vector3 drag;
	if (std::fabs(spin) > 0.001 && s.inertia_valid) {
		double torque = std::fmax(0.0, s.residual_torque) + std::fmax(0.0, s.air_drag) * spin * spin;
		double limit = std::fabs(spin) * s.inertia.y / h;
		drag = axis * real_t(-(spin > 0 ? 1.0 : -1.0) * std::fmin(torque, limit));
	}
	s.momentum += drag * real_t(h);
	s.true_omega = motion.inverse(rot).xform(s.momentum);
	if (s.impact_tau < 0) {
		s.given_omega = motion.omega(rot, s.momentum);
		return;
	}
	// _hand_over_impact
	const double tau = std::clamp(s.impact_tau, 0.0, h);
	const Vector3 v_post = s.v;
	s.v = v_post + (s.impact_v_pre - s.impact_v_post) * real_t(tau / h);
	s.lin_fix = v_post - s.v;
	const Basis r_mid = (motion.turn(rot, s.impact_l_pre, tau) * rot).orthonormalized();
	const Basis r_end = (motion.turn(r_mid, s.momentum, h - tau) * r_mid).orthonormalized();
	const Quaternion q = (r_end * rot.transposed()).get_rotation_quaternion();
	double angle = q.get_angle();
	if (angle < 1e-12) {
		s.given_omega = Vector3();
		return;
	}
	const Vector3 rot_axis = q.get_axis().normalized();
	const double expected = (motion.inverse(rot).xform(s.impact_l_pre) * real_t(tau) + motion.inverse(r_mid).xform(s.momentum) * real_t(h - tau)).dot(rot_axis);
	angle += TAU_D * std::round((expected - angle) / TAU_D);
	s.given_omega = rot_axis * real_t(angle / h);
}

} // namespace

void SpinNative::step_setup(const Dictionary &c) {
	settings.mass = c["mass"], settings.radius = c["radius"], settings.height = c["height"];
	settings.body_y = c["body_y"], settings.tip_radius = c["tip_radius"];
	settings.shaft_radius = c["shaft_radius"], settings.weight_radius = c["weight_radius"];
	settings.weight_height = c["weight_height"], settings.gap = c["gap"];
	settings.threshold = c["threshold"], settings.arena_slop = c["slop"];
	settings.edge_margin = c["edge_margin"], settings.edge_iterations = c["edge_iterations"];
	settings.pair_margin = c["pair_margin"], settings.pair_iterations = c["pair_iterations"];
	settings.pair_friction = c["pair_friction"], settings.pair_bounce = c["pair_bounce"];
}

void SpinNative::step_top(int i, const Dictionary &c) {
	ERR_FAIL_INDEX(i, 2);
	StepTop &s = tops[i];
	s = StepTop();
	s.inertia = c["inertia"], s.offset = c["offset"], s.gravity = c["gravity"];
	s.inertia_valid = c["inertia_valid"], s.weight = c["weight"], s.weight_y = c["weight_y"];
	s.air_drag = c["air_drag"], s.residual_torque = c["residual_torque"], s.touch = c["touch"];
	s.mu = c["mu"], s.bounce = c["bounce"];
	s.floor_mu = c["floor_mu"], s.floor_bounce = c["floor_bounce"];
	s.momentum = c["momentum"], s.true_omega = c["true_omega"];
	s.given_omega = c["given_omega"], s.lin_fix = c["lin_fix"], s.prev_basis = c["prev_basis"];
}

void SpinNative::prepare(StepTop &s, PhysicsDirectBodyState3D *state, double h) {
	s.v = state->get_linear_velocity();
	if (s.lin_fix != Vector3()) {
		s.v += s.lin_fix;
		s.lin_fix = Vector3();
	}
	s.impact_tau = -1;
	s.xf = state->get_transform();
	s.rot = s.xf.basis.orthonormalized();
	const Basis &rot = s.rot;
	const Basis inverse = Motion{ s.inertia, h }.inverse(rot);
	s.momentum += tensor(s, s.prev_basis).xform(state->get_angular_velocity() - s.given_omega);
	s.true_omega = inverse.xform(s.momentum);
	s.prev_basis = rot;
	s.contacts.clear();

	// _solve_edge
	const Vector3 axis = rot.get_column(1), origin = s.xf.origin;
	spin::EdgeInput &e = edge_in;
	e.h = h, e.mass = settings.mass, e.gap = settings.gap, e.margin = settings.edge_margin;
	e.threshold = settings.threshold, e.slop = settings.arena_slop, e.touch = s.touch;
	e.mu = s.mu, e.bounce = s.bounce, e.floor_mu = s.floor_mu, e.floor_bounce = s.floor_bounce;
	e.iterations = settings.edge_iterations;
	e.gravity = s.gravity, e.offset = s.offset, e.inertia = s.inertia, e.origin = origin;
	e.l = s.momentum, e.w = s.true_omega, e.v = s.v, e.rot = rot;
	e.parts.clear();
	e.parts.push_back({ spin::PART_TIP, origin + axis * real_t(settings.tip_radius), settings.tip_radius, 0.0, true, settings.tip_radius });
	e.parts.push_back({ spin::PART_BODY, origin + axis * real_t(settings.body_y), settings.radius, settings.height * 0.5, false, settings.body_y });
	if (s.weight) {
		e.parts.push_back({ spin::PART_BODY, origin + axis * real_t(s.weight_y), settings.weight_radius, settings.weight_height * 0.5, false, s.weight_y });
	}
	spin::solve_edge(arena, edge, e, edge_out);
	if (!edge_out.valid) {
		return;
	}
	if (edge_out.tau >= 0) {
		s.impact_tau = edge_out.tau;
		s.impact_v_pre = s.v;
		s.impact_v_post = edge_out.v;
		s.impact_l_pre = s.momentum;
	}
	s.v = edge_out.v;
	s.momentum += edge_out.dl;
	s.true_omega = inverse.xform(s.momentum);
	if (edge_out.shift != Vector3()) {
		move(s, state, edge_out.shift);
	}
	s.contacts = edge_out.contacts;
}

// The engine's copy of the basis can come back different in the last bits,
// so the transform is read again, as the reference does.
void SpinNative::move(StepTop &s, PhysicsDirectBodyState3D *state, const Vector3 &shift) {
	s.xf.origin += shift;
	state->set_transform(s.xf);
	s.xf = state->get_transform();
}

void SpinNative::pair_body(const StepTop &s, double h, spin::PairBody &b) const {
	b.motion = Motion{ s.inertia, h };
	b.rot = s.xf.basis.orthonormalized();
	const Vector3 origin = s.xf.origin, axis = b.rot.get_column(1);
	b.com = origin + b.rot.xform(s.offset);
	b.v = s.v;
	b.momentum = s.momentum;
	b.initial_w = s.true_omega;
	const double lo = 2.0 * settings.tip_radius + settings.shaft_radius;
	const double hi = settings.body_y - settings.height * 0.5;
	b.parts.clear();
	b.parts.push_back({ spin::PART_TIP, origin + axis * real_t(settings.tip_radius), axis, 0.0, 0.0, settings.tip_radius });
	b.parts.push_back({ spin::PART_SHAFT, origin + axis * real_t(0.5 * (lo + hi)), axis, 0.0, 0.5 * (hi - lo), settings.shaft_radius });
	b.parts.push_back({ spin::PART_BODY, origin + axis * real_t(settings.body_y), axis, settings.radius - settings.height * 0.5, 0.0, settings.height * 0.5 });
	if (s.weight) {
		b.parts.push_back({ spin::PART_BODY, origin + axis * real_t(s.weight_y), axis, settings.weight_radius - settings.weight_height * 0.5, 0.0, settings.weight_height * 0.5 });
	}
}

int SpinNative::step_pair(PhysicsDirectBodyState3D *sa, PhysicsDirectBodyState3D *sb, double h) {
	ERR_FAIL_COND_V(sa == nullptr || sb == nullptr, 0);
	PhysicsDirectBodyState3D *states[2] = { sa, sb };
	for (int i = 0; i < 2; ++i) {
		prepare(tops[i], states[i], h);
		pair_body(tops[i], h, bodies[i]);
	}
	spin::PairSettings cfg;
	cfg.h = h, cfg.mass = settings.mass, cfg.radius = settings.radius, cfg.gap = settings.gap;
	cfg.threshold = settings.threshold, cfg.margin = settings.pair_margin;
	cfg.slop = settings.arena_slop, cfg.touch = tops[0].touch;
	cfg.friction = settings.pair_friction, cfg.bounce = settings.pair_bounce;
	cfg.iterations = settings.pair_iterations;
	Vector3 shift;
	if (spin::solve_pair(bodies[0], bodies[1], cfg, shift, pair_contacts[0], pair_contacts[1])) {
		for (int i = 0; i < 2; ++i) {
			StepTop &s = tops[i];
			if (shift != Vector3()) {
				move(s, states[i], i == 0 ? shift * real_t(0.5) : -(shift * real_t(0.5)));
			}
			s.v += bodies[i].v - s.v;
			s.momentum += bodies[i].dl;
			s.true_omega = Motion{ s.inertia, h }.inverse(s.xf.basis.orthonormalized()).xform(s.momentum);
			s.contacts.insert(s.contacts.end(), pair_contacts[i].begin(), pair_contacts[i].end());
		}
	}
	int flags = 0;
	for (int i = 0; i < 2; ++i) {
		StepTop &s = tops[i];
		finish(s, h);
		states[i]->set_linear_velocity(s.v);
		states[i]->set_angular_velocity(s.given_omega);
		for (const Contact &c : s.contacts) {
			if (c.other == spin::OTHER_TOP) {
				flags |= 1 << (2 * i);
			} else if (c.other == spin::OTHER_FLOOR && c.part == spin::PART_BODY) {
				flags |= 2 << (2 * i);
			}
		}
	}
	return flags;
}

// What the reference needs to carry on from here.
Dictionary SpinNative::step_state(int i) const {
	const StepTop &s = tops[i & 1];
	Dictionary d;
	d["given_omega"] = s.given_omega;
	d["lin_fix"] = s.lin_fix;
	d["prev_basis"] = s.prev_basis;
	return d;
}

Vector3 SpinNative::step_momentum(int i) const {
	return tops[i & 1].momentum;
}

Vector3 SpinNative::step_omega(int i) const {
	return tops[i & 1].true_omega;
}

// DiagnosticTop.last_overlaps
Vector2 SpinNative::step_overlaps(int i) const {
	Vector2 out;
	for (const Contact &c : tops[i & 1].contacts) {
		real_t &o = c.other == spin::OTHER_TOP ? out.y : out.x;
		o = real_t(std::fmax(double(o), std::fmax(0.0, -c.separation)));
	}
	return out;
}

// DiagnosticTop.other_top_impulse
Dictionary SpinNative::step_impulse(int i) const {
	Vector3 j, p;
	int n = 0;
	for (const Contact &c : tops[i & 1].contacts) {
		if (c.other == spin::OTHER_TOP) {
			j += c.impulse;
			p += c.position;
			++n;
		}
	}
	Dictionary d;
	if (n > 0) {
		d["impulse"] = j;
		d["point"] = p / real_t(n);
	}
	return d;
}
