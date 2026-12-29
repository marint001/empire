// RouteSearch: the route searches of the game, in C++ because they are its
// heaviest work. It is an exact copy of MovementGrid.spread(), a_star() and
// Pathfinder.find() in GDScript, which stay in use where this library is
// missing: change both together (tests/test_native.gd compares them).
//
// Threads: every thread has working memory of its own ("Page"). The cost tables
// are shared, and only read. So any number of searches can run at the same
// time without waiting for each other.
#pragma once

#include "open_costs.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>

namespace empire {

class RouteSearch : public godot::RefCounted {
	GDCLASS(RouteSearch, godot::RefCounted)

protected:
	static void _bind_methods();

public:
	// `limits`: see OpenCosts. `size`: columns, rows. `ways` may be empty (no roads at all).
	static godot::Array spread(const godot::Dictionary &starts, const godot::PackedFloat32Array &open, const godot::Array &limits,
			const godot::PackedFloat32Array &road, const godot::PackedFloat32Array &rail,
			const godot::PackedInt32Array &ways, const godot::Vector2i &size, double cell_km,
			int around, int radius, bool only_ways, const godot::Dictionary &lanes);

	// Hours from one cell to each of a few others (INF: no way), as spread() has it.
	static godot::PackedFloat32Array hours_to(int start, const godot::PackedInt32Array &goals, const godot::PackedFloat32Array &open, const godot::Array &limits,
			const godot::PackedFloat32Array &road, const godot::PackedFloat32Array &rail,
			const godot::PackedInt32Array &ways, const godot::Vector2i &size, double cell_km, int radius, bool only_ways);

	static godot::PackedInt32Array a_star(int start, int goal, const godot::PackedFloat32Array &cost,
			const godot::Vector2i &size, double cell_km, double min_cost, double goal_cost);

	static godot::Array find(int start, int goal, const godot::PackedFloat32Array &open, const godot::Array &limits,
			const godot::PackedFloat32Array &road, const godot::PackedFloat32Array &rail,
			const godot::PackedInt32Array &ways, const godot::Vector2i &size, double cell_km,
			int local_radius, const godot::Dictionary &lanes);
};

} // namespace empire
