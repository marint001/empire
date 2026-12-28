// Distances and places on the map, exactly like Globe, HexGrid and
// MovementGrid in GDScript (change both together: a unit must be in the same
// hex for the scripts and for this library).
#pragma once

#include <godot_cpp/variant/vector2.hpp>

#include <cmath>
#include <cstdint>

namespace empire {

struct MapMath {
	double width = 5120.0; // km around the world
	double hex_width = 10.0, hex_radius = 1.0, hex_row = 1.0;
	int hex_cols = 1, hex_rows = 1;
	double cell_km = 20.0;
	int cell_cols = 1, cell_rows = 1;

	static int posmod(int a, int b) {
		const int m = a % b;
		return m < 0 ? m + b : m;
	}

	godot::Vector2 wrap(const godot::Vector2 &p) const {
		if (p.x >= 0.0 && p.x < width) {
			return p;
		}
		double x = std::fmod((double)p.x, width);
		if (x < 0.0) {
			x += width;
		}
		return godot::Vector2((float)x, p.y);
	}

	// The shortest step from a to b, over the join of the map if that is shorter.
	godot::Vector2 delta(const godot::Vector2 &a, const godot::Vector2 &b) const {
		godot::Vector2 d = b - a;
		if (d.x > width / 2.0) {
			d.x = (float)(d.x - width);
		} else if (d.x < -width / 2.0) {
			d.x = (float)(d.x + width);
		}
		return d;
	}
	double distance(const godot::Vector2 &a, const godot::Vector2 &b) const { return delta(a, b).length(); }
	double distance_squared(const godot::Vector2 &a, const godot::Vector2 &b) const { return delta(a, b).length_squared(); }
	double gap_x(double a, double b) const {
		const double d = std::fabs(b - a);
		return d > width / 2.0 ? width - d : d;
	}

	int hex_at(const godot::Vector2 &p) const {
		const double x = p.x, y = p.y;
		const double q = (std::sqrt(3.0) / 3.0 * x - y / 3.0) / hex_radius;
		const double r = (2.0 / 3.0 * y) / hex_radius;
		const double s = -q - r;
		double rq = std::round(q), rr = std::round(r);
		const double rs = std::round(s);
		const double dq = std::fabs(rq - q), dr = std::fabs(rr - r), ds = std::fabs(rs - s);
		if (dq > dr && dq > ds) {
			rq = -rr - rs;
		} else if (dr > ds) {
			rr = -rq - rs;
		}
		const int row = (int)rr;
		const int col = (int)rq + (row - (row & 1)) / 2;
		if (row < 0 || row >= hex_rows) {
			return -1;
		}
		return row * hex_cols + posmod(col, hex_cols);
	}
	godot::Vector2 hex_center(int id) const {
		const int row = id / hex_cols, col = id % hex_cols;
		return godot::Vector2((float)(hex_width * (col + 0.5 * (row & 1))), (float)(hex_row * row));
	}

	int cell_at(const godot::Vector2 &p) const {
		const int i = (int)std::floor(p.x / cell_km), j = (int)std::floor(p.y / cell_km);
		if (j < 0 || j >= cell_rows) {
			return -1;
		}
		return j * cell_cols + posmod(i, cell_cols);
	}
};

} // namespace empire
