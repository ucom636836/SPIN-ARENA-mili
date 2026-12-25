#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>

#include "arena_contact.h"

namespace godot {

// M3: native versions of the analytic contact code. GDScript keeps the
// reference implementation and uses this class only if it is loaded.
class SpinNative : public RefCounted {
	GDCLASS(SpinNative, RefCounted)

	spin::Arena arena;
	spin::Edge edge;

protected:
	static void _bind_methods();

public:
	String version() const;
	Dictionary solve_edge(const Dictionary &input) const;
	Dictionary solve_pair(const Dictionary &a, const Dictionary &b, const Dictionary &settings) const;
	Dictionary closest_pair(const Dictionary &a, const Dictionary &b) const;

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