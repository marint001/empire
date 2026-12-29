// UnitPainter: works out, for every frame, which pictures of units there are
// on the map and where, and what they are made of. UnitLayer owns it and hands
// the result to the graphics card in one go.
//
// layout(): units of one country in one hex are one picture (a Stack). A stack
// that stands still is drawn on its hex, one on the march where it really is.
// When several stacks share a hex, each has its own place in it. All of this is
// measured on the map, not on the screen: no picture ever leaves its hex, and
// zooming moves nothing.
//
// How much there is to see depends on the zoom: close by, the picture is as
// large as its hex, with a label under it (flag, and a bar for each unit);
// further out it shrinks with the map until only a plate with the flag is left,
// thicker when more units stand there.
//
// paint(): everything is made of "pieces": a part of the sheet (see
// scripts/map/unit_sheet.gd: one big picture with all unit pictures, flags and
// shapes on it), at a place on the map, in a colour. A stack is 3 to 20
// pieces, and the graphics card draws them all with one command.
#pragma once

#include "squares.h"

#include "war_field.h"

#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/rect2.hpp>

#include <string>
#include <unordered_map>

namespace empire {

class UnitPainter : public godot::RefCounted {
	GDCLASS(UnitPainter, godot::RefCounted)

	// --- how it looks
	// From PICTURE_ZOOM on (screen pixels per km) there are pictures, from
	// LABEL_ZOOM on they have a label instead of a plate.
	static constexpr double PICTURE_ZOOM = 1.5, LABEL_ZOOM = 2.4;
	// Km per picture pixel: a picture and its label fill a hex of 10 km. Where
	// they are in it: km below its middle.
	static constexpr double PICTURE_KM = 0.2, PICTURE_Y = 1.2, LABEL_Y = 4.0;
	// The size of the plates: from the smallest, zoomed far out, to the largest.
	static constexpr double PLATE_SMALL = 0.5, PLATE_LARGE = 0.95;
	// Units that were drawn together stay together until they are this far
	// apart (km), so a stack on the march does not fall apart at every hex.
	static constexpr double TOGETHER_KM = 7.0;
	// A stack shows a strength bar for each unit; one with more units than this
	// their number and one bar, the average.
	static constexpr int MAX_BARS = 6;
	// With more units on the march, only the routes of selected ones are drawn.
	static constexpr int MOST_ROUTES = 100, MOST_CHOSEN_ROUTES = 1000;
	static constexpr int MOST_PIECES = 200000;
	static constexpr double LIFT = 9.0; // of an aircraft over its shadow (picture pixels)
	static constexpr int PIECE = 16; // numbers per piece

	// What stands on the same footing, for stacks.
	enum How : uint8_t { ON_LAND, FLYING, AT_AIRFIELD, AT_SEA };

	struct Stack {
		godot::Vector2 at; // where it really is (km)
		godot::Vector2 nudge; // from there to where it is drawn (km)
		godot::Vector2 drawn; // where it is drawn (km)
		const UnitData *lead = nullptr; // the first unit
		const UnitData *front = nullptr; // the one whose picture is shown
		int first = -1, last = -1, count = 0; // its units: see `next`
		int before = -1; // where its first unit was in the last frame
		int64_t side = 0;
		float alpha = 1.0f;
		float size = 1.0f; // smaller when it shares its hex
		How how = ON_LAND;
		bool mobile = true, on_screen = true;
		bool standing = false; // it has a place in a hex
		bool chosen = false; // one of its units is selected
		int circling = 0; // aircraft: see UnitData.circling
		int turned = 0; // then: 1 flies to the right, -1 to the left
	};

	// A part of the sheet: where it is on it (0 to 1), and its box around the
	// middle of a picture.
	struct Cell {
		float u = 0, v = 0, w = 0, h = 0;
		double x = 0, y = 0, across = 0, down = 0;
	};
	enum Shape { WHITE, DISC, RING, STOP, OVAL, SHADOW, FIRE, PLATE, SHAPES };

	godot::Ref<WarField> field;
	int64_t version = -1;
	WarField::Units units; // the list at the last layout
	std::vector<int> next; // the next unit of the same stack, or -1
	std::vector<Stack> stacks, old;
	std::unordered_map<uint64_t, int> by_key;
	uint32_t frame = 0, last_frame = 0, choice = 0;
	WarField::Units chosen;

	std::unordered_map<int, godot::Vector2> buildings; // by hex
	Cell shapes[SHAPES], digits[10];
	std::vector<Cell> flags;
	std::unordered_map<std::string, Cell> pictures;
	std::vector<Cell> picture_of; // [picture code * 2 + bloc]
	std::vector<godot::Color> country_colour, side_colour;
	std::vector<uint8_t> eastern;

	// The view (see layout).
	struct View {
		godot::Vector2 middle, wrapped, half, origin;
		double zoom = 1.0, delta = 0.0, turned = 0.0, share = 1.0, now = 0.0, stretch = 1.0, pulse = 0.0;
		int64_t player = 0;
	} view;

	std::vector<float> pieces;
	struct Label {
		int stack;
		double bottom; // of the picture and its label (screen pixels)
		bool chosen;
	};
	std::vector<Label> labels;

	static How how_of(const UnitData *u) {
		return u->flying ? FLYING : u->is_air ? AT_AIRFIELD : u->at_sea() ? AT_SEA : ON_LAND;
	}
	static int rank(const UnitData *u) { return u->line_code; }
	godot::Vector2 fly_round(Stack &s) const;
	void paint_racetrack(const Stack &s);
	godot::Vector2 position_of(const UnitData *u) const;
	godot::Vector2 place_of(const UnitData *u) const;
	bool is_chosen(const UnitData *u) const { return choice > 0 && u->chosen_in == choice; }
	bool see_on_screen(const godot::Vector2 &p, double margin = 80.0) const;
	void add_to(Stack &s, int index);
	void group();
	void place_in_hexes();

	void piece(const Cell &cell, const godot::Vector2 &o, double px, const godot::Color &colour, bool mirrored = false);
	void box(const godot::Vector2 &o, double px, double x, double y, double w, double h, const godot::Color &colour);
	void circle(Shape shape, const godot::Vector2 &o, double px, double x, double y, double radius, const godot::Color &colour);
	void line(const godot::Vector2 &a, const godot::Vector2 &b, double width, const godot::Color &colour, double dash = 0.0);
	void number(int value, const godot::Vector2 &o, double px, double x, double y, const godot::Color &colour);
	const Cell *picture_cell(int code, int bloc);
	godot::Color country(int64_t side) const { return (uint64_t)side < country_colour.size() ? country_colour[side] : godot::Color(1, 1, 1); }
	godot::Color side_of(int64_t side) const { return (uint64_t)side < side_colour.size() ? side_colour[side] : godot::Color(1, 1, 1); }
	bool under_fire(const Stack &s) const;
	bool any_chosen(const Stack &s) const;
	void paint_routes();
	void paint_route(const UnitData *u);
	void paint_picture(const Stack &s);
	void paint_frame(const godot::Vector2 &o, double px, double x, double y, double w, double h, double line, const godot::Color &colour);
	void paint_label(int index);
	double paint_plate(const Stack &s, bool selected);
	double paint_bars(const Stack &s, bool selected);
	void paint_effects(const godot::Array &effects);
	godot::Vector2 shift_of(const godot::Variant &u) const;
	int nearest(const godot::Vector2 &p, double km) const;

protected:
	static void _bind_methods();

public:
	void setup(const godot::Ref<WarField> &p_field);
	// Name -> [where it is on the sheet (0 to 1), its box in picture pixels].
	void set_sheet(const godot::Dictionary &cells);
	// For every country: its colour, that of its ovals, and its bloc (1: east).
	void set_countries(const godot::PackedColorArray &colours, const godot::PackedColorArray &sides, const godot::PackedByteArray &blocs);
	void set_buildings(const godot::PackedVector2Array &at);
	void set_chosen(const godot::Array &list);

	void layout(const godot::Dictionary &look);
	// All pieces, 16 numbers each, as RenderingServer.multimesh_set_buffer wants
	// them; there is some room at the end. used() of them are to be drawn.
	godot::PackedFloat32Array paint(const godot::Dictionary &look, const godot::Array &effects);
	int used() const { return (int)pieces.size() / PIECE; }
	// The names to write under pictures, `most` at most (then only those of
	// selected units): [unit, how many, where, how far below it, selected, ...]
	godot::Array names(bool all, int most) const;
	// Combat effects get older; those that are over are taken out of the list.
	static void age_effects(godot::Array effects, double delta);

	int stack_count() const { return (int)stacks.size(); }
	// Where a unit is drawn (when it has no picture: where it is).
	godot::Vector2 drawn_at(const godot::Ref<UnitData> &u) const;
	bool is_drawn(const godot::Ref<UnitData> &u) const { return u.is_valid() && u->drawn_frame == frame; }
	// The units of the picture nearest to a point, within some km, and the one
	// whose picture is shown.
	godot::Array stack_near(const godot::Vector2 &p, double km) const;
	godot::Ref<UnitData> front_near(const godot::Vector2 &p, double km) const;
	// The field units of a country drawn inside a rectangle.
	godot::Array units_in(const godot::Rect2 &area, int64_t side) const;
};

} // namespace empire
