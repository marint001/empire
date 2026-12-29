// OpenCosts: how long it takes to march across a cell, and where a country's
// units may not go (RouteCosts.gd holds the same tables).
//
// All countries share one table for each kind of unit; `holder` and `allowed` say
// whose land it is and who may be there. So nothing big has to be copied or
// updated for every country when land changes hands.
#pragma once

#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <algorithm>
#include <limits>

namespace empire {

class OpenCosts {
	// (Keeps the arrays alive while a search on another thread reads them.)
	godot::PackedFloat32Array pace_table;
	godot::PackedByteArray holder_table, allowed_table;
	godot::PackedInt32Array port_list;
	const float *pace = nullptr;
	const uint8_t *holder = nullptr, *allowed = nullptr;
	const int32_t *ports = nullptr, *ports_end = nullptr;
	float port_pace = 0.0f;

public:
	// `limits`: empty (everyone may go wherever `open` is not INF), or [holder of each
	// cell, 1 for each country that may be entered, cells that are open in any
	// case (sorted), what those cost].
	bool set(const godot::PackedFloat32Array &open, const godot::Array &limits) {
		pace_table = open;
		pace = pace_table.ptr();
		if (limits.size() == 4) {
			holder_table = limits[0];
			allowed_table = limits[1];
			port_list = limits[2];
			port_pace = (float)(double)limits[3];
			ERR_FAIL_COND_V(holder_table.size() != open.size() || allowed_table.size() == 0, false);
			holder = holder_table.ptr();
			allowed = allowed_table.ptr();
			ports = port_list.ptr();
			ports_end = ports + port_list.size();
		}
		return true;
	}

	float operator[](int c) const {
		if (holder == nullptr) {
			return pace[c];
		}
		if (holder[c] < allowed_table.size() && allowed[holder[c]] && pace[c] != std::numeric_limits<float>::infinity()) {
			return pace[c];
		}
		return std::binary_search(ports, ports_end, c) ? port_pace : std::numeric_limits<float>::infinity();
	}
};

} // namespace empire
