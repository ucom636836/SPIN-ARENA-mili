#pragma once

#include "arena_contact.h"
#include "contact_motion.h"
#include <vector>

// The contact solvers on plain structs. SpinNative wraps them for GDScript
// (solve_edge, solve_pair) and runs whole steps on them (step_pair).
namespace spin {

enum PartName { PART_TIP, PART_SHAFT, PART_BODY, PART_OTHER };
enum Other { OTHER_FLOOR, OTHER_EDGE, OTHER_TOP };

struct Contact {
	int part = PART_OTHER; // or, from the dictionaries, an index into their names
	int other = OTHER_TOP;
	Vector3 position, collider_position, normal, velocity, impulse;
	double separation = 0;
};

struct EdgePart {
	int name = PART_OTHER;
	Vector3 center;
	double radius = 0, half = 0;
	bool sphere = false;
	double height = 0;
};

struct EdgeInput {
	double h = 0, mass = 0, gap = 0, margin = 0, threshold = 0, slop = 0, touch = 0;
	double mu = 0, bounce = 0, floor_mu = 0, floor_bounce = 0;
	int iterations = 0;
	bool gyro = true, round_arena = true;
	Vector3 gravity, offset, inertia, origin, l, w, v;
	Basis rot;
	std::vector<EdgePart> parts;
};

struct EdgeResult {
	bool valid = false;
	Vector3 v, dl, w, shift;
	double tau = -1, depth = 0;
	std::vector<Contact> contacts;
};

void solve_edge(const Arena &arena, const Edge &edge, const EdgeInput &in, EdgeResult &out);

struct PairPart {
	int name = PART_OTHER;
	Vector3 center, axis;
	double radius = 0, half = 0, sweep = 0;

	Vector3 project(Vector3 p) const;
};

struct PairBody {
	Motion motion;
	Basis rot, inv;
	Vector3 com, v, momentum, initial_w, dl, w;
	bool gyro = true;
	std::vector<PairPart> parts;

	void begin() {
		inv = motion.inverse(rot);
		dl = Vector3();
		update();
	}
	void update() {
		w = gyro ? motion.omega(rot, momentum + dl) : initial_w + inv.xform(dl);
	}
};

struct PairSettings {
	double h = 0, mass = 0, radius = 0, gap = 0, threshold = 0, margin = 0;
	double slop = 0, touch = 0, friction = 0, bounce = 0;
	int iterations = 0;
};

Hit closest(const PairPart &a, const PairPart &b);

// a and b keep the velocities and momentum changes. False without contacts.
bool solve_pair(PairBody &a, PairBody &b, const PairSettings &cfg, Vector3 &shift,
		std::vector<Contact> &mine, std::vector<Contact> &theirs);

} // namespace spin
