// Unpacks the land of the Earth (data/earth, made by tools/import_earth.py),
// and asks 25 million pixels what is in each of 2.8 million hexes: too much
// for a script. Used by scripts/map/earth.gd.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>

namespace empire {

class EarthLand : public godot::RefCounted {
	GDCLASS(EarthLand, godot::RefCounted)

protected:
	static void _bind_methods();

public:
	// Heights as the game counts them (see WorldMap.metres), from the packed metres.
	static godot::PackedFloat32Array heights(const godot::PackedByteArray &packed, int wide, int high);
	// What `pixels` says at the middle of each hex. `hexes`: width, row, cols, rows.
	static godot::PackedByteArray at_hexes(const godot::PackedByteArray &pixels, int wide, int high, double pixels_per_km, const godot::Dictionary &hexes);
	// The same bytes, each looked up in a table.
	static godot::PackedByteArray translate(const godot::PackedByteArray &bytes, const godot::PackedByteArray &table);
};

} // namespace empire
