#pragma once

// M3.1: the arena and straight-edge shape code of DiagnosticTop and
// ArenaProfile, line for line. GDScript keeps `float` in double and
// Vector2/Vector3 in real_t (float in this build); every conversion below
// happens where GDScript does it, so the results match bit for bit:
//   - reading a vector component gives a double;
//   - Vector3 * float and Vector3(a, b, c) round the double to real_t;
//   - length(), dot() and cross() compute in real_t and return a double.

#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

namespace spin {

using ::real_t;
using godot::Vector2;
using godot::Vector3;

enum Piece {
	PIECE_NONE = -1,
	PIECE_FLOOR = 0,
	PIECE_EDGE = 1,
};

// A contact query result: the dictionary {depth, normal, piece, point}.
struct Hit {
	bool valid = false;
	double depth = 0.0;
	Vector3 normal;
	int piece = PIECE_NONE;
	Vector3 point;
};

// DiagnosticTop.EDGE_SEARCH_STARTS
constexpr int EDGE_SEARCH_STARTS = 7;

// ArenaProfile.
struct Arena {
	double radius = 0.0;
	double fillet = 0.0;
	double dish_radius = 0.0;
	double cx = 0.0;
	double cy = 0.0;
	Vector2 t = Vector2(0.0f, -1.0f);

	void init(double p_radius, double p_fillet, double p_dish_radius);
	Hit surface(const Vector3 &p) const;
	double cylinder_gap_bound(const Vector3 &c, const Vector3 &a, double r, double hh) const;
	// DiagnosticTop._arena_deepest
	Hit deepest(const Vector3 &center, const Vector3 &axis, double radius_part,
			double half_h, bool sphere) const;
};

// DiagnosticTop's straight edge (edge_analytic).
struct Edge {
	double x = 0.06;
	double r = 0.03;

	Hit surface(const Vector3 &p) const;
	// DiagnosticTop._edge_deepest
	Hit deepest(const Vector3 &center, const Vector3 &axis, double radius_part,
			double half_h, bool sphere) const;
};

// DiagnosticTop._support
Vector3 support(const Vector3 &center, const Vector3 &axis, double radius, double half_h,
		bool sphere, const Vector3 &d);

} // namespace spin