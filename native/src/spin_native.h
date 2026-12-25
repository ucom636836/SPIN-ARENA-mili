#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/classes/physics_direct_body_state3d.hpp>
#include <godot_cpp/variant/string.hpp>

#include "contacts.h"
#include "step.h"

namespace godot {

// M3: native versions of the analytic contact code. GDScript keeps the
// reference implementation and uses this class only if it is loaded.
class SpinNative : public RefCounted {
	GDCLASS(SpinNative, RefCounted)

	spin::Arena arena;
	spin::Edge edge;

	// Whole steps (step.cpp), with buffers kept between them.
	spin::StepSettings settings;
	spin::StepTop tops[2];
	spin::EdgeInput edge_in;
	spin::EdgeResult edge_out;
	spin::PairBody bodies[2];
	std::vector<spin::Contact> pair_contacts[2];
	void prepare(spin::StepTop &s, PhysicsDirectBodyState3D *state, double h);
	void move(spin::StepTop &s, PhysicsDirectBodyState3D *state, const Vector3 &shift);
	void pair_body(const spin::StepTop &s, double h, spin::PairBody &b) const;

protected:
	static void _bind_methods();

public:
	String version() const;
	Dictionary solve_edge(const Dictionary &input) const;
	Dictionary solve_pair(const Dictionary &a, const Dictionary &b, const Dictionary &settings) const;
	Dictionary closest_pair(const Dictionary &a, const Dictionary &b) const;

	// The whole step of both tops in one call. Returns two bits per top:
	// touches the other top, body on the floor.
	void step_setup(const Dictionary &c);
	void step_top(int i, const Dictionary &c);
	int step_pair(PhysicsDirectBodyState3D *sa, PhysicsDirectBodyState3D *sb, double h);
	Dictionary step_state(int i) const;
	Vector3 step_momentum(int i) const;
	Vector3 step_omega(int i) const;
	Vector2 step_overlaps(int i) const;
	Dictionary step_impulse(int i) const;

	// M3.1: shape queries, for the call-by-call comparison with GDScript.
	void set_arena(double p_radius, double p_fillet, double p_dish_radius);
	void set_edge(double p_x, double p_r);
	Dictionary arena_surface(const Vector3 &p) const;
	double arena_gap_bound(const Vector3 &c, const Vector3 &a, double r, double hh) const;
	Dictionary arena_deepest(const Vector3 &center, const Vector3 &axis, double radius,
			double half_h, bool sphere) const;
	Dictionary edge_deepest(const Vector3 &center, const Vector3 &axis, double radius,
			double half_h, bool sphere) const;
};

} // namespace godot