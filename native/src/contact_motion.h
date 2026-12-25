#pragma once
#include <godot_cpp/variant/basis.hpp>
#include <godot_cpp/variant/quaternion.hpp>
#include <cmath>

namespace spin {
using godot::Basis;
using godot::Vector3;
using godot::Quaternion;
struct Motion {
	Vector3 inertia;
	double h;

	Basis inverse(const Basis &rot) const {
		return rot * Basis::from_scale(Vector3(1, 1, 1) / inertia) * rot.transposed();
	}

	Basis turn(const Basis &rot, const Vector3 &l, double dt) const {
		double len = l.length();
		if (len < 1e-12 || dt <= 0) return Basis();
		Vector3 axis = rot.get_column(1);
		Basis precession(l / real_t(len), real_t(len / inertia.x * dt));
		Basis roll(axis, real_t((1.0 / inertia.y - 1.0 / inertia.x) * l.dot(axis) * dt));
		return precession * roll;
	}

	Vector3 omega(const Basis &rot, const Vector3 &l) const {
		if (l.length() < 1e-12) return {};
		Quaternion q = turn(rot, l, h).get_rotation_quaternion();
		double angle = q.get_angle();
		if (angle < 1e-12) return {};
		Vector3 axis = q.get_axis().normalized();
		double expected = inverse(rot).xform(l).dot(axis) * h;
		constexpr double tau = 6.28318530717958647692;
		angle += tau * std::round((expected - angle) / tau);
		return axis * real_t(angle / h);
	}
};

} // namespace spin
