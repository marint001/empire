// Questions about the whole map at once: which hexes belong to whom, where the
// borders are, what is an island. Each looks at every hex (2.8 million on the
// Earth), which takes a script a second and this library a few milliseconds.
//
// All functions are static and only read what they are given, so they can be
// used on any thread. `size` is always Vector2i(columns, rows) of the hexes.
// Lists of hexes are in the order of their numbers.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/vector2i.hpp>

namespace empire {

class MapTables : public godot::RefCounted {
	GDCLASS(MapTables, godot::RefCounted)

protected:
	static void _bind_methods();

public:
	// The hexes of one country.
	static godot::PackedInt32Array of_owner(const godot::PackedByteArray &owner, int side);
	// A colour (RGBA8) for each hex of land by its value: steps go up, with a colour each, and between two they blend.
	static godot::PackedByteArray shades(const godot::PackedByteArray &owner, const godot::PackedFloat32Array &values, const godot::PackedFloat32Array &steps, const godot::PackedColorArray &colours);
	// For each zone: how many of its hexes `mine` holds; -1 if none of `sides` holds any.
	static godot::PackedInt32Array zones_held(const godot::PackedByteArray &owner, const godot::PackedInt32Array &zone_of_hex, int zones, const godot::PackedByteArray &sides, int mine);
	// For the shader of theaters: red and green the zone + 1, blue the theater (RGB8).
	static godot::PackedByteArray zone_picture(const godot::PackedInt32Array &zone_of_hex, const godot::PackedInt32Array &theater_of_zone);
	// The hexes a country holds that belong to another (home: whose each hex is).
	static godot::PackedInt32Array abroad(const godot::PackedByteArray &owner, const godot::PackedByteArray &home, int side);
	// The hexes of every country: Array (0 to count - 1) of PackedInt32Array. Number 0 stays empty.
	static godot::Array by_owner(const godot::PackedByteArray &owner, int count);
	// The hexes of a country next to one whose entry in `beside` is not 0.
	static godot::PackedInt32Array border(const godot::PackedByteArray &owner, int side, const godot::PackedByteArray &beside, const godot::Vector2i &size);
	// Which countries touch: [a, b, a, b...], each pair once.
	static godot::PackedInt32Array neighbours(const godot::PackedByteArray &owner, const godot::Vector2i &size);
	// The middle of each of these hexes, in km.
	static godot::PackedVector2Array middles(const godot::PackedInt32Array &hexes, int cols, double hex_km, double row_km);
	// `values` of these places.
	static godot::PackedInt32Array taken(const godot::PackedInt32Array &values, const godot::PackedInt32Array &places);
	// The hexes that have the same label together (`labels`: one for each): Array of PackedInt32Array, in the
	// order in which the labels first come.
	static godot::Array grouped(const godot::PackedInt32Array &hexes, const godot::PackedInt32Array &labels);
	// [number of its island for each hex (-1: sea), size of each island, middle of each island]. Given the
	// owner of each hex instead of land: the pieces of land that belong to one country and hang together.
	static godot::Array islands(const godot::PackedByteArray &land, const godot::Vector2i &size, double hex_km, double row_km);
	// See PoliticalMap.find_pockets.
	static godot::Array pockets(const godot::PackedByteArray &owner, const godot::PackedByteArray &war_table, const godot::Dictionary &sources, const godot::Vector2i &size);
	// The hex of a country nearest to a place (-1: it has none).
	static int nearest(const godot::PackedByteArray &owner, int side, const godot::Vector2 &at, const godot::Vector2i &size, double hex_km, double row_km);
	// The sum of the values of each country's hexes.
	// The numbers of the points inside a part of the map (the world goes round).
	static godot::PackedInt32Array inside(const godot::PackedVector2Array &points, const godot::Rect2 &area, double width_km);
	// For each country its big pieces of land, the biggest first: the hex nearest
	// the middle, and how many hexes it has. (At least one piece, if it has land.)
	static godot::Array land_parts(const godot::PackedByteArray &owner, const godot::Vector2i &size, int countries, int least);
	// The land of each country, when a hex of each row has another size.
	static godot::PackedFloat64Array areas(const godot::PackedByteArray &owner, const godot::Vector2i &size, const godot::PackedFloat32Array &of_row, int count);
	static godot::PackedFloat64Array add_up(const godot::PackedByteArray &owner, const godot::PackedFloat32Array &values, int count);
	// Each value times the factor of the country that holds the hex.
	static godot::PackedFloat32Array times(const godot::PackedFloat32Array &values, const godot::PackedByteArray &owner, const godot::PackedFloat64Array &factors);
	// People in each hex between two moments (the first and the second half of `bytes`): 0, or 10 x 1.05^byte.
	static godot::PackedFloat32Array people(const godot::PackedByteArray &bytes, double share);
	// The sea (see Waters). `coast`: for each hex the nearest land, or -1. Which band each lies in: 1 up to
	// `near_km` from its coast, 2 further out, 0 without a coast.
	static godot::PackedByteArray sea_bands(const godot::PackedInt32Array &coast, const godot::Vector2i &size, double hex_km, double row_km, double near_km);
	// The hexes whose coast is this one, at most so many rows and columns away.
	static godot::PackedInt32Array before_coast(const godot::PackedInt32Array &coast, int hex, const godot::Vector2i &size, int reach);
	// Where somebody else holds the sea (`held`: hex -> country), which shipping lanes run through it (`lanes`: name ->
	// points, the first and last of them on land), and which of these places? Gives [name -> who, number of the place -> who].
	static godot::Array cut_off(const godot::Dictionary &held, const godot::Dictionary &lanes, const godot::PackedInt32Array &places,
			const godot::Vector2i &size, double hex_km, double row_km, const godot::Vector2i &cells, double cell_km);
	// Two bytes for each hex: who holds its coast, and its band.
	static godot::PackedByteArray sea_holders(const godot::PackedInt32Array &coast, const godot::PackedByteArray &owner, const godot::PackedByteArray &bands);
	// What it costs to build a road through each cell held by a country in `allowed`: from the table by terrain,
	// or `reuse_cost` where `ways` has one of the bits of `reuse`. Elsewhere it is closed.
	static godot::PackedFloat32Array building_costs(const godot::PackedByteArray &land, const godot::PackedByteArray &owner, const godot::PackedByteArray &terrain, const godot::PackedInt32Array &ways,
			const godot::PackedByteArray &allowed, const godot::PackedFloat32Array &by_terrain, int reuse, double reuse_cost);
	// `cost` in every cell at sea, closed on land.
	static godot::PackedFloat32Array sea_costs(const godot::PackedByteArray &land, double cost);
	// The hex nearest to `anchor` where a country can put a building (-1: nowhere), see Economy._seed. `where`:
	// owner (bytes), side, reach (km), least (km from the anchor), taken (points nothing may stand close to), crowd (km),
	// full (hexes with a settlement), and what the building needs, each only if it matters:
	//   deposits (bytes) and bits: one of these bits; cities (points) and city_km: closer than that to one of them;
	//   open_sea (bytes): beside it; cell_land (bytes), cells (Vector2i), cell_km: its movement cell is land;
	//   island (int32 per hex) and islands (list): on one of these.
	static int building_place(const godot::Vector2 &anchor, const godot::Dictionary &where, const godot::Vector2i &size, double hex_km, double row_km);
	// The sea that joins the sea at `start` (1), so without the lakes.
	static godot::PackedByteArray open_sea(const godot::PackedByteArray &land, int start, const godot::Vector2i &size);
	// How many pairs of bytes in such a list are these two.
	static int count_pairs(const godot::PackedByteArray &bytes, int first, int second);
	// For each movement cell: [land, terrain] at its middle. `picture`: columns and rows of `heights` and `terrain`.
	static godot::Array cells(const godot::PackedFloat32Array &heights, const godot::PackedByteArray &terrain, const godot::Vector2i &picture, double pixels_per_km, double sea_level,
			const godot::Vector2i &cells, double cell_km);
	// Who holds each cell: the holder of its hex (0 without one).
	static godot::PackedByteArray holders(const godot::PackedInt32Array &hex_of_cell, const godot::PackedByteArray &owner);
	// Hours per km across each cell of land, by its kind (INF in the sea).
	static godot::PackedFloat32Array paces(const godot::PackedByteArray &land, const godot::PackedByteArray &terrain, const godot::PackedFloat32Array &by_terrain);
	// The places in a list whose value has any of these bits.
	static godot::PackedInt32Array with_bits(const godot::PackedInt32Array &values, int bits);
	static godot::PackedFloat32Array road_paces(const godot::PackedFloat64Array &bonus, const godot::PackedByteArray &terrain,
			const godot::PackedFloat64Array &by_terrain, double speed);
	static godot::Array boxed(const godot::PackedFloat32Array &hours, const godot::PackedInt32Array &towards, int cols);
	static godot::PackedFloat32Array divided(const godot::PackedFloat32Array &values, double by);
};

} // namespace empire
