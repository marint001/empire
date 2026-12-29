#include "earth_land.h"

#include "parallel.h"

#include <godot_cpp/core/class_db.hpp>

#include <cmath>
#include <vector>

using namespace godot;

namespace empire {

PackedFloat32Array EarthLand::heights(const PackedByteArray &packed, int wide, int high) {
	PackedFloat32Array out;
	const int64_t count = (int64_t)wide * high;
	ERR_FAIL_COND_V(wide < 1 || high < 1 || packed.size() != count * 2, out);
	const uint8_t *low = packed.ptr(), *top = packed.ptr() + count;
	const auto step = [&](int64_t i) { return (uint16_t)(low[i] | (top[i] << 8)); };
	// The first pixel of each row is the difference to the row above it.
	std::vector<uint16_t> first(high);
	uint16_t value = 0;
	for (int row = 0; row < high; row++) {
		value = (uint16_t)(value + step((int64_t)row * wide));
		first[row] = value;
	}
	// The scale of WorldMap.metres(), the other way round. Water stays a little
	// under the coast, so that the coast line runs in the middle between the pixels.
	std::vector<float> scale(65536);
	for (int i = 0; i < 65536; i++) {
		const int m = (int16_t)i;
		scale[i] = m > 0 ? (float)(0.3 + 0.6 * std::pow(m / 5000.0, 1.0 / 1.8)) : (float)std::min(0.3 + m / 12000.0, 0.293);
	}
	out.resize(count);
	float *to = out.ptrw();
	in_parallel(high, 64, [&](int begin, int end, int) {
		for (int row = begin; row < end; row++) {
			const int64_t at = (int64_t)row * wide;
			uint16_t here = first[row];
			to[at] = scale[here];
			for (int x = 1; x < wide; x++) {
				here = (uint16_t)(here + step(at + x));
				to[at + x] = scale[here];
			}
		}
	});
	return out;
}

PackedByteArray EarthLand::at_hexes(const PackedByteArray &pixels, int wide, int high, double pixels_per_km, const Dictionary &hexes) {
	PackedByteArray out;
	ERR_FAIL_COND_V(pixels.size() != (int64_t)wide * high, out);
	const double width = hexes["width"], row_km = hexes["row"];
	const int cols = hexes["cols"], rows = hexes["rows"];
	out.resize((int64_t)cols * rows);
	uint8_t *to = out.ptrw();
	const uint8_t *from = pixels.ptr();
	in_parallel(rows, 32, [&](int begin, int end, int) {
		for (int row = begin; row < end; row++) {
			// (32 bits, like the Vector2 of HexGrid.center.)
			const float y = (float)(row_km * row);
			const int py = (int)std::floor(y * pixels_per_km + 0.5);
			for (int col = 0; col < cols; col++) {
				const float x = (float)(width * (col + 0.5 * (row & 1)));
				const int px = (int)std::floor(x * pixels_per_km + 0.5) % wide;
				to[(int64_t)row * cols + col] = py < high ? from[(int64_t)py * wide + px] : 0;
			}
		}
	});
	return out;
}

PackedByteArray EarthLand::translate(const PackedByteArray &bytes, const PackedByteArray &table) {
	PackedByteArray out;
	ERR_FAIL_COND_V(table.size() != 256, out);
	out.resize(bytes.size());
	uint8_t *to = out.ptrw();
	const uint8_t *from = bytes.ptr(), *look = table.ptr();
	for (int64_t i = 0; i < bytes.size(); i++) {
		to[i] = look[from[i]];
	}
	return out;
}

void EarthLand::_bind_methods() {
	ClassDB::bind_static_method("EarthLand", D_METHOD("heights", "packed", "wide", "high"), &EarthLand::heights);
	ClassDB::bind_static_method("EarthLand", D_METHOD("at_hexes", "pixels", "wide", "high", "pixels_per_km", "hexes"), &EarthLand::at_hexes);
	ClassDB::bind_static_method("EarthLand", D_METHOD("translate", "bytes", "table"), &EarthLand::translate);
}

} // namespace empire
