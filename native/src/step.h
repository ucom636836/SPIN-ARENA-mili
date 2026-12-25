#pragma once

#include "contacts.h"
#include <godot_cpp/variant/transform3d.hpp>

namespace spin {

// One top's part of a whole step: DiagnosticTop.prepare_step, _solve_edge,
// finish_step and the hand-overs, line for line. GDScript keeps the
// reference and uses this only in games: gyroscopic tops in a round arena,
// with a pair and without a collector.
struct StepTop {
	// Set at launch (DiagnosticTop._start_native).
	Vector3 inertia, offset, gravity;
	double air_drag = 0, residual_torque = 0, weight_y = 0, touch = 0;
	double mu = 0, bounce = 0, floor_mu = 0, floor_bounce = 0;
	bool inertia_valid = true, weight = false;

	// DiagnosticTop's _momentum, _true_omega, ...
	Vector3 momentum, true_omega, given_omega, lin_fix;
	Basis prev_basis;

	// This step.
	Basis rot;
	Vector3 v, given;
	godot::Transform3D xf;
	double impact_tau = -1;
	Vector3 impact_v_pre, impact_v_post, impact_l_pre;
	std::vector<Contact> contacts;
};

struct StepSettings {
	double mass = 0, radius = 0, height = 0, body_y = 0, tip_radius = 0, shaft_radius = 0;
	double weight_radius = 0, weight_height = 0;
	double gap = 0, threshold = 0, arena_slop = 0, edge_margin = 0;
	int edge_iterations = 0;
	double pair_margin = 0, pair_friction = 0, pair_bounce = 0;
	int pair_iterations = 0;
};

} // namespace spin
