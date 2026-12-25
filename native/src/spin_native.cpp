#include "spin_native.h"

using namespace godot;

namespace {

// The dictionary GDScript builds for the same query.
Dictionary hit_to_dict(const spin::Hit &h, bool with_piece) {
	Dictionary d;
	if (!h.valid) {
		return d;
	}
	d["depth"] = h.depth;
	d["normal"] = h.normal;
	if (with_piece) {
		d["piece"] = h.piece == spin::PIECE_FLOOR ? String("floor") : String("edge");
	}
	d["point"] = h.point;
	return d;
}

} // namespace

void SpinNative::_bind_methods() {
	ClassDB::bind_method(D_METHOD("version"), &SpinNative::version);
	ClassDB::bind_method(D_METHOD("solve_edge", "input"), &SpinNative::solve_edge);
	ClassDB::bind_method(D_METHOD("solve_pair", "a", "b", "settings"), &SpinNative::solve_pair);
	ClassDB::bind_method(D_METHOD("step_setup", "settings"), &SpinNative::step_setup);
	ClassDB::bind_method(D_METHOD("step_top", "i", "top"), &SpinNative::step_top);
	ClassDB::bind_method(D_METHOD("step_pair", "a", "b", "h"), &SpinNative::step_pair);
	ClassDB::bind_method(D_METHOD("step_state", "i"), &SpinNative::step_state);
	ClassDB::bind_method(D_METHOD("step_momentum", "i"), &SpinNative::step_momentum);
	ClassDB::bind_method(D_METHOD("step_omega", "i"), &SpinNative::step_omega);
	ClassDB::bind_method(D_METHOD("step_overlaps", "i"), &SpinNative::step_overlaps);
	ClassDB::bind_method(D_METHOD("step_impulse", "i"), &SpinNative::step_impulse);
	ClassDB::bind_method(D_METHOD("closest_pair", "a", "b"), &SpinNative::closest_pair);
	ClassDB::bind_method(D_METHOD("set_arena", "radius", "fillet", "dish_radius"), &SpinNative::set_arena);
	ClassDB::bind_method(D_METHOD("set_edge", "x", "r"), &SpinNative::set_edge);
	ClassDB::bind_method(D_METHOD("arena_surface", "p"), &SpinNative::arena_surface);
	ClassDB::bind_method(D_METHOD("arena_gap_bound", "c", "a", "r", "hh"), &SpinNative::arena_gap_bound);
	ClassDB::bind_method(D_METHOD("arena_deepest", "center", "axis", "radius", "half_h", "sphere"), &SpinNative::arena_deepest);
	ClassDB::bind_method(D_METHOD("edge_deepest", "center", "axis", "radius", "half_h", "sphere"), &SpinNative::edge_deepest);
}

String SpinNative::version() const {
	return "spin_native 0.5";
}

void SpinNative::set_arena(double p_radius, double p_fillet, double p_dish_radius) {
	arena.init(p_radius, p_fillet, p_dish_radius);
}

void SpinNative::set_edge(double p_x, double p_r) {
	edge.x = p_x;
	edge.r = p_r;
}

Dictionary SpinNative::arena_surface(const Vector3 &p) const {
	return hit_to_dict(arena.surface(p), true);
}

double SpinNative::arena_gap_bound(const Vector3 &c, const Vector3 &a, double r, double hh) const {
	return arena.cylinder_gap_bound(c, a, r, hh);
}

Dictionary SpinNative::arena_deepest(const Vector3 &center, const Vector3 &axis, double radius,
		double half_h, bool sphere) const {
	return hit_to_dict(arena.deepest(center, axis, radius, half_h, sphere), true);
}

Dictionary SpinNative::edge_deepest(const Vector3 &center, const Vector3 &axis, double radius,
		double half_h, bool sphere) const {
	return hit_to_dict(edge.deepest(center, axis, radius, half_h, sphere), false);
}