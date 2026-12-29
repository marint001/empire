// The part of WarField that turns a found route into the way a unit marches
// (see Army._set_path), and how long it takes.
#include "war_field.h"

#include <algorithm>
#include <cmath>

using namespace godot;

namespace empire {

// Game hours to march in a straight line (INF if it leaves the open land).
// `ends`: cells that may be closed, because the way starts or ends there.
double WarField::line_hours(const Vector2 &a, const Vector2 &b, const OpenCosts &cost, int from_cell, int to_cell) const {
	const Vector2 way = map.delta(a, b);
	const double km = way.length();
	const int pieces = std::max(1, (int)std::ceil(km / 4.0));
	double hours = 0.0;
	for (int k = 0; k < pieces; k++) {
		const int c = map.cell_at(map.wrap(a + way * (float)((k + 0.5) / pieces)));
		if (c < 0) {
			return INFINITY;
		}
		const float pace = cost[c];
		hours += std::isinf(pace) ? (c == from_cell || c == to_cell ? 0.2 : INFINITY) : (double)pace;
	}
	return hours * km / pieces;
}

double WarField::straight_hours(const Vector2 &a, const Vector2 &b, const PackedFloat32Array &open, const Array &limits) const {
	OpenCosts cost;
	cost.set(open, limits);
	return line_hours(a, b, cost, map.cell_at(a), map.cell_at(b));
}

// Routes go from the middle of one cell to the next, in zigzags. Across open
// country nobody marches like that: leave out the points that only make the
// march longer. Points on roads and railways stay, so units follow them.
template <typename Hours>
static void straighten(std::vector<WarField::WayPoint> &way, const Vector2 &start, const Hours &hours_of) {
	std::vector<WarField::WayPoint> kept;
	Vector2 from = start;
	size_t i = 0;
	while (i < way.size()) {
		// Look ahead for as long as going straight there is no slower.
		double hours = hours_of(from, way[i].at);
		size_t ahead = i;
		while (ahead + 1 < way.size() && !way[ahead].sea && !way[ahead + 1].sea && way[ahead].speed == 0.0f && way[ahead + 1].speed == 0.0f) {
			hours += hours_of(way[ahead].at, way[ahead + 1].at);
			if (hours_of(from, way[ahead + 1].at) > hours + 0.01) {
				break;
			}
			ahead++;
		}
		kept.push_back(way[ahead]);
		from = way[ahead].at;
		i = ahead + 1;
	}
	way = std::move(kept);
}

// Where lines meet, a route can run a little way up one of them and straight
// back again. Nobody marches like that: leave out the piece covered twice.
static void cut_spurs(std::vector<WarField::WayPoint> &way, const Vector2 &start, double spur_km, const MapMath &map) {
	int i = 0;
	while (i < (int)way.size() - 1) {
		const Vector2 before = i > 0 ? way[i - 1].at : start;
		const Vector2 came = map.delta(before, way[i].at);
		const Vector2 goes = map.delta(way[i].at, way[i + 1].at);
		if (way[i].sea || way[i + 1].sea || (double)came.length_squared() < 1.0e-6 ||
				(double)came.normalized().dot(goes.normalized()) > -0.3) {
			i++;
			continue;
		}
		// It turns back here. How far do the ways in and out run side by side?
		int a = i, b = i;
		const int last = (int)way.size() - 1;
		while (true) {
			if (a > 0 && b < last && !way[a].sea && !way[b + 1].sea && map.distance(way[a - 1].at, way[b + 1].at) < spur_km) {
				a--;
				b++;
			} else if (b < last && !way[b + 1].sea && map.distance(way[a].at, way[b + 1].at) < spur_km) {
				b++;
			} else if (a > 0 && !way[a].sea && map.distance(way[a - 1].at, way[b].at) < spur_km) {
				a--;
			} else {
				break;
			}
		}
		if (a == b) {
			i++; // a real turn
			continue;
		}
		// Go from point a straight to point b (never leave out the last point).
		way.erase(way.begin() + a + 1, way.begin() + std::max(a + 1, b));
		if (b == a + 1 && b < (int)way.size() - 1) {
			// Two points almost on the same spot: one of them will do.
			way.erase(way.begin() + a);
		} else if (b == a + 1) {
			i++;
			continue;
		}
		i = std::max(0, a - 1);
	}
}

void WarField::shape_route(const Ref<UnitData> &u, const PackedVector2Array &points, const PackedByteArray &sea,
		const PackedFloat32Array &speeds, const PackedFloat32Array &open, const Array &limits, double spur_km) const {
	ERR_FAIL_COND(u.is_null() || points.is_empty() || points.size() != sea.size() || points.size() != speeds.size());
	std::vector<WayPoint> way;
	way.reserve(points.size());
	for (int64_t i = 0; i < points.size(); i++) {
		way.push_back({ points[i], speeds[i], sea[i] });
	}
	const int from_cell = map.cell_at(u->position), to_cell = map.cell_at(points[points.size() - 1]);
	OpenCosts costs;
	costs.set(open, limits);
	straighten(way, u->position, [&](const Vector2 &a, const Vector2 &b) { return line_hours(a, b, costs, from_cell, to_cell); });
	cut_spurs(way, u->position, spur_km, map);
	PackedVector2Array path;
	PackedByteArray path_sea;
	PackedFloat32Array path_speed;
	path.resize(way.size());
	path_sea.resize(way.size());
	path_speed.resize(way.size());
	for (size_t i = 0; i < way.size(); i++) {
		path.set(i, way[i].at);
		path_sea.set(i, way[i].sea);
		path_speed.set(i, way[i].speed);
	}
	u->set_route(path, path_sea, path_speed);
}

// Game hours until a moving unit is at its destination.
double WarField::hours_left(const Ref<UnitData> &u) const {
	ERR_FAIL_COND_V(u.is_null(), 0.0);
	double hours = std::max(u->wait_hours, 0.0);
	Vector2 p = u->position;
	bool was_at_sea = false;
	for (int64_t i = 0; i < u->path.size(); i++) {
		const Vector2 q = u->path[i];
		const double km = map.distance(p, q);
		const bool by_sea = u->path_sea[i] == 1;
		if (by_sea) {
			if (!was_at_sea && i > 0) {
				hours += rules.loading_hours;
			}
			hours += km / rules.ship_kmh;
		} else if (u->path_speed[i] > 0.0f) {
			hours += km / u->path_speed[i];
		} else {
			// Look at the land every few km along the way.
			const int pieces = std::max(1, (int)std::ceil(km / 5.0));
			for (int k = 0; k < pieces; k++) {
				const int c = map.cell_at(map.wrap(p + map.delta(p, q) * (float)((k + 0.5) / pieces)));
				const double kmh = u->is_air || c < 0 ? u->speed_kmh : u->speed_kmh * terrain_speed[terrain[c]];
				hours += km / pieces / kmh;
			}
		}
		was_at_sea = by_sea;
		p = q;
	}
	return hours;
}

// ---------------------------------------------------------------- what an army costs

int WarField::count_units(int side) const {
	int count = 0;
	for (const Ref<UnitData> &u : units) {
		count += u->side == side && u->alive;
	}
	return count;
}

double WarField::men_under_arms(int side) const {
	double men = 0.0;
	for (const Ref<UnitData> &u : units) {
		if (u->side == side && u->alive) {
			men += u->men * u->strength / 100.0;
		}
	}
	return men;
}

double WarField::army_upkeep(int side, const Dictionary &by_kind, double land, double air_level, double sea) const {
	std::vector<double> costs(UnitData::kind_count(), 0.0);
	const Array kinds = by_kind.keys();
	for (int64_t i = 0; i < kinds.size(); i++) {
		const int code = UnitData::kind_number(kinds[i]);
		if (code >= (int)costs.size()) {
			costs.resize(code + 1, 0.0);
		}
		costs[code] = by_kind[kinds[i]];
	}
	double sum = 0.0;
	for (const Ref<UnitData> &u : units) {
		if (u->side == side && u->alive) {
			sum += costs[u->kind_code] * (!u->mobile ? 1.0 : u->is_air ? air_level : u->is_sea ? sea : land);
		}
	}
	return sum;
}

} // namespace empire
