#include "unit_painter.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <tuple>

using namespace godot;

namespace empire {

static const Color OUTLINE(0.06, 0.06, 0.07, 0.9);
static const Color SELECT(1, 1, 1, 0.95);
static const Color ENEMY(1.0, 0.25, 0.2);
static const Color ROUTE(0.5, 0.85, 1.0, 0.85);
static const Color SEA_ROUTE(0.95, 0.97, 1.0, 0.9);
// Below this much ammunition (percent) a unit is short of it: Supply.LOW.
static constexpr double LOW = 25.0;

static Color faded(const Color &c, double alpha) { return Color(c.r, c.g, c.b, (float)alpha); }

// ---------------------------------------------------------------- what it has to know

void UnitPainter::setup(const Ref<WarField> &p_field) {
	field = p_field;
	version = -1;
}

void UnitPainter::set_sheet(const Dictionary &cells) {
	static const char *SHAPE_NAMES[SHAPES] = { "white", "disc", "ring", "stop", "oval", "shadow", "fire", "plate" };
	pictures.clear();
	picture_of.clear();
	flags.clear();
	const Array names = cells.keys();
	for (int64_t i = 0; i < names.size(); i++) {
		const String name = names[i];
		const Array entry = cells[name];
		const Rect2 on_sheet = entry[0], around = entry[1];
		Cell cell;
		cell.u = on_sheet.position.x;
		cell.v = on_sheet.position.y;
		cell.w = on_sheet.size.x;
		cell.h = on_sheet.size.y;
		cell.x = around.position.x;
		cell.y = around.position.y;
		cell.across = around.size.x;
		cell.down = around.size.y;
		if (name.length() == 1) {
			digits[std::clamp(name.to_int(), (int64_t)0, (int64_t)9)] = cell;
		} else if (name.begins_with("flag ")) {
			const size_t id = name.substr(5).to_int();
			flags.resize(std::max(flags.size(), id + 1));
			flags[id] = cell;
		} else {
			bool is_shape = false;
			for (int k = 0; k < SHAPES; k++) {
				if (name == SHAPE_NAMES[k]) {
					shapes[k] = cell;
					is_shape = true;
				}
			}
			if (!is_shape) {
				pictures[name.utf8().get_data()] = cell;
			}
		}
	}
}

void UnitPainter::set_countries(const PackedColorArray &colours, const PackedColorArray &sides, const PackedByteArray &blocs) {
	country_colour.assign(colours.ptr(), colours.ptr() + colours.size());
	side_colour.assign(sides.ptr(), sides.ptr() + sides.size());
	eastern.assign(blocs.ptr(), blocs.ptr() + blocs.size());
}

void UnitPainter::set_buildings(const PackedVector2Array &at) {
	buildings.clear();
	for (int64_t i = 0; i < at.size(); i++) {
		buildings[field->map_math().hex_at(at[i])] = at[i];
	}
}

void UnitPainter::set_chosen(const Array &list) {
	static uint32_t choices = 0;
	choice = ++choices;
	chosen.clear();
	for (int64_t i = 0; i < list.size(); i++) {
		Ref<UnitData> u = list[i];
		if (u.is_valid()) {
			u->chosen_in = choice;
			chosen.push_back(u);
		}
	}
}

// ---------------------------------------------------------------- what is drawn as one picture

// Between two marching ticks a unit is drawn on its way (Army.shown_position).
Vector2 UnitPainter::position_of(const UnitData *u) const {
	if (!u->mobile || u->previous_position == u->position) {
		return u->position;
	}
	const MapMath &map = field->map_math();
	const Vector2 step = map.delta(u->previous_position, u->position);
	if (step.length_squared() > (u->is_air ? 4900.0 : 100.0)) {
		return u->position; // it was put somewhere else, not marched there
	}
	return map.wrap(u->position - step * (float)(1.0 - view.share));
}

Vector2 UnitPainter::place_of(const UnitData *u) const {
	return u->drawn_frame == frame ? stacks[u->drawn_stack].drawn : position_of(u);
}

bool UnitPainter::see_on_screen(const Vector2 &p, double margin) const {
	const Vector2 off = field->map_math().delta(view.wrapped, p).abs();
	return off.x < (view.half.x + margin) / view.zoom && off.y < (view.half.y + margin) / view.zoom;
}

void UnitPainter::add_to(Stack &s, int index) {
	const UnitData *u = units[index].ptr();
	if (s.last < 0) {
		s.first = index;
		s.lead = s.front = u;
	} else {
		next[s.last] = index;
		if (rank(u) < rank(s.front)) {
			s.front = u;
		}
	}
	s.last = index;
	s.count++;
}

void UnitPainter::group() {
	const MapMath &map = field->map_math();
	by_key.clear();
	// Units outside the screen need no picture. (A little more room than the
	// screen has, so that stacks at the edge stay whole.)
	const double reach_x = (view.half.x + 80.0) / view.zoom + 60.0, reach_y = (view.half.y + 80.0) / view.zoom + 60.0;
	for (int i = 0; i < (int)units.size(); i++) {
		UnitData *u = units[i].ptr();
		const bool known = u->side == view.player || !u->mobile || u->visible;
		if (!known && (!u->seen || u->is_air)) {
			continue; // (an aircraft is long gone from where it was seen)
		}
		const Vector2 rough = known ? u->position : u->last_seen;
		if (std::fabs(rough.y - view.wrapped.y) > reach_y + 80.0 || map.gap_x(rough.x, view.wrapped.x) > reach_x + 80.0) {
			continue;
		}
		const Vector2 at = known ? position_of(u) : u->last_seen;
		const float alpha = known ? 1.0f : 0.45f;
		const How how = how_of(u);
		// (By where it is, not by its orders: units that halt to fight stand too.)
		const bool standing = !known || (how != FLYING && u->previous_position == u->position);
		const int before = last_frame > 0 && u->drawn_frame == last_frame ? u->drawn_stack : -1;
		int found = -1;
		uint64_t key = 0;
		if (u->mobile) {
			// With the units it was drawn with a moment ago, or those in its hex.
			if (!standing && before >= 0 && old[before].lead != u && old[before].lead->drawn_frame == frame) {
				const int with = old[before].lead->drawn_stack;
				const Stack &s = stacks[with];
				if (s.side == u->side && s.alpha == alpha && s.how == how && !s.standing && s.circling == u->circling && map.distance(s.at, at) < TOGETHER_KM) {
					found = with;
				}
			}
			key = ((uint64_t)u->side << 44) | ((uint64_t)u->circling << 40) | ((uint64_t)(uint32_t)map.hex_at(at) << 4) | (standing ? 8 : 0) | (known ? 0 : 4) | how;
			if (found < 0) {
				const auto place = by_key.find(key);
				if (place != by_key.end()) {
					found = place->second;
				}
			}
		}
		if (found < 0) {
			found = (int)stacks.size();
			Stack s;
			s.at = at;
			s.alpha = alpha;
			s.mobile = u->mobile;
			s.side = u->side;
			s.how = how;
			s.standing = standing;
			s.before = before;
			s.circling = (int)u->circling;
			stacks.push_back(s);
			if (u->mobile) {
				by_key[key] = found;
			}
		}
		add_to(stacks[found], i);
		u->drawn_stack = found;
		u->drawn_frame = frame;
	}
}

// ---------------------------------------------------------------- aircraft that fly round

// A racetrack: two straight legs with half a circle at each end (km), and the
// circle of a dogfight. Seconds for one lap.
static const double PI = 3.14159265358979;
static const double LEG = 26.0, BEND = 6.0, LAP = 11.0;
static const double FIGHT_ACROSS = 7.0, FIGHT_DOWN = 4.5, FIGHT_LAP = 5.0;

// Where on the racetrack one is after `part` (0 to 1) of a lap: to the right
// along the top, round, and back along the bottom.
static Vector2 on_racetrack(double part) {
	const double bend = PI * BEND;
	double km = (part - std::floor(part)) * 2.0 * (LEG + bend);
	const double way = km < LEG + bend ? 1.0 : -1.0;
	if (way < 0.0) {
		km -= LEG + bend;
	}
	Vector2 at;
	if (km < LEG) {
		at = Vector2((float)(km - LEG / 2.0), (float)-BEND);
	} else {
		const double angle = (km - LEG) / BEND;
		at = Vector2((float)(LEG / 2.0 + BEND * std::sin(angle)), (float)(-BEND * std::cos(angle)));
	}
	return at * (float)way;
}

// In the simulation such aircraft stay where they are; here they fly. Returns
// where, seen from there, and says which way the picture looks.
Vector2 UnitPainter::fly_round(Stack &s) const {
	const UnitData *u = s.lead;
	if (s.circling == 1) {
		// (Not all at the same place of the track, so that it looks natural.)
		const double part = view.turned / LAP + u->id * 0.618;
		const Vector2 at = on_racetrack(part);
		s.turned = on_racetrack(part + 0.01).x > at.x ? 1 : -1;
		return at;
	}
	// Two that fight each other fly round the middle between them, on opposite
	// sides; any other flies round its enemy.
	const MapMath &map = field->map_math();
	double angle = view.turned / FIGHT_LAP * (2.0 * PI);
	Vector2 middle;
	const UnitData *foe = u->target.ptr();
	if (foe != nullptr && foe->flying && foe->alive) {
		middle = map.delta(s.at, position_of(foe));
		if (foe->circling == 2 && foe->target.ptr() == u) {
			middle *= 0.5f;
			angle += u->id < foe->id ? 0.0 : PI;
		} else {
			angle += u->id * 2.4;
		}
	}
	s.turned = std::sin(angle) < 0.0 ? 1 : -1;
	return middle + Vector2((float)(std::cos(angle) * FIGHT_ACROSS), (float)(std::sin(angle) * FIGHT_DOWN));
}

// The course of the selected aircraft that hold somewhere.
void UnitPainter::paint_racetrack(const Stack &s) {
	const int PIECES = 40;
	const double px = 1.0 / view.zoom;
	for (int i = 0; i < PIECES; i++) {
		line(s.at + on_racetrack((double)i / PIECES), s.at + on_racetrack((i + 1.0) / PIECES), 1.3 * px, faded(ROUTE, 0.55), 0.0);
	}
}

// ---------------------------------------------------------------- places in the hexes

// A stack that stands still is drawn in the middle of its hex. When several
// share one (enemies in contact, aircraft on their airfield with a garrison)
// they stand in rows, smaller, in the order they stand in from west to east.
// On a hex with a building they stand along its lower edge, so that both can be
// seen and clicked. The pictures glide to their places.
void UnitPainter::place_in_hexes() {
	const MapMath &map = field->map_math();
	std::vector<std::pair<int, int>> list; // hex, stack
	for (int k = 0; k < (int)stacks.size(); k++) {
		const int hex = stacks[k].standing ? map.hex_at(stacks[k].at) : -1;
		stacks[k].standing = hex >= 0;
		if (hex >= 0) {
			list.push_back({ hex, k });
		}
	}
	std::sort(list.begin(), list.end(), [&](const std::pair<int, int> &a, const std::pair<int, int> &b) {
		const Stack &s = stacks[a.second], &t = stacks[b.second];
		return std::tuple(a.first, map.delta(map.hex_center(a.first), s.at).x, s.mobile, s.side, s.how, a.second) <
				std::tuple(b.first, map.delta(map.hex_center(b.first), t.at).x, t.mobile, t.side, t.how, b.second);
	});
	std::vector<Vector2> wanted(stacks.size());
	for (size_t from = 0, to = 0; from < list.size(); from = to) {
		const int hex = list[from].first;
		while (to < list.size() && list[to].first == hex) {
			to++;
		}
		const int count = (int)(to - from);
		const int columns = (int)std::ceil(std::sqrt((double)count)), rows = (count + columns - 1) / columns;
		const bool building = buildings.count(hex) > 0;
		const double high = building ? map.hex_row * 0.5 : map.hex_row;
		const double size = std::min(1.0, 1.15 / columns) * (building ? 0.7 : 1.0);
		const Vector2 middle = map.hex_center(hex) + Vector2(0, building ? (float)(map.hex_row * 0.2) : 0.0f);
		for (int i = 0; i < count; i++) {
			const int row = i / columns, in_row = std::min(columns, count - row * columns);
			const double x = ((i % columns + 0.5) / in_row - 0.5) * map.hex_width * 0.95;
			const double y = ((row + 0.5) / rows - 0.5) * high * 0.9;
			Stack &s = stacks[list[from + i].second];
			s.size = (float)size;
			wanted[list[from + i].second] = map.delta(s.at, middle + Vector2((float)x, (float)y));
		}
	}
	const float share = (float)(1.0 - std::exp(-view.delta * 9.0));
	for (int k = 0; k < (int)stacks.size(); k++) {
		Stack &s = stacks[k];
		if (s.how == FLYING && s.circling != 0) {
			wanted[k] = fly_round(s);
		}
		s.nudge = wanted[k];
		if (s.before >= 0) {
			const Stack &was = old[s.before];
			// (On the march it keeps up with where the units are.)
			const bool same = was.lead == s.lead && was.standing == s.standing && !s.standing;
			const Vector2 from = same ? was.nudge : map.delta(s.at, was.drawn);
			if (from.length() < map.hex_width * 2.0) {
				s.nudge = from.lerp(wanted[k], share);
				s.size = was.size + (s.size - was.size) * share;
			}
		}
		s.drawn = s.at + s.nudge;
		s.on_screen = see_on_screen(s.drawn);
	}
}

void UnitPainter::layout(const Dictionary &look) {
	ERR_FAIL_COND(field.is_null());
	view.middle = look["middle"];
	view.wrapped = field->map_math().wrap(view.middle);
	view.half = look["half"];
	view.zoom = look["zoom"];
	view.delta = look["delta"];
	view.share = look["share"];
	view.turned += (double)look.get("turning", 0.0);
	view.now = look["now"];
	view.player = look["player"];
	// (Frames count on through all painters, so that a unit never seems to have
	// been drawn by this one when it was another.)
	static uint32_t frames = 0;
	last_frame = frame;
	frame = ++frames;
	WarField::Units before; // the old stacks point at these units
	if (version != field->version) {
		version = field->version;
		before = field->all_units();
		units.swap(before);
	}
	old.swap(stacks);
	stacks.clear();
	next.assign(units.size(), -1);
	group();
	place_in_hexes();
	old.clear();
}

// ---------------------------------------------------------------- pieces

// `o`: where the middle of the picture is on the map; `px`: km per picture pixel.
void UnitPainter::piece(const Cell &cell, const Vector2 &o, double px, const Color &colour, bool mirrored) {
	const double x = mirrored ? -cell.x - cell.across : cell.x;
	const float one[PIECE] = {
		(float)(cell.across * px), 0, 0, (float)(o.x + x * px),
		0, (float)(cell.down * px), 0, (float)(o.y + cell.y * px),
		colour.r, colour.g, colour.b, colour.a,
		mirrored ? cell.u + cell.w : cell.u, cell.v, mirrored ? -cell.w : cell.w, cell.h
	};
	pieces.insert(pieces.end(), one, one + PIECE);
}

void UnitPainter::box(const Vector2 &o, double px, double x, double y, double w, double h, const Color &colour) {
	Cell cell = shapes[WHITE];
	cell.x = x;
	cell.y = y;
	cell.across = w;
	cell.down = h;
	piece(cell, o, px, colour);
}

// The shapes that are circles have a radius of 1 on the sheet's list.
void UnitPainter::circle(Shape shape, const Vector2 &o, double px, double x, double y, double radius, const Color &colour) {
	Cell cell = shapes[shape];
	cell.x = x + cell.x * radius;
	cell.y = y + cell.y * radius;
	cell.across *= radius;
	cell.down *= radius;
	piece(cell, o, px, colour);
}

// `width` and `dash` in km. A dashed line is one piece: the shader leaves the
// gaps out (it knows such pieces by the 9).
void UnitPainter::line(const Vector2 &a, const Vector2 &b, double width, const Color &colour, double dash) {
	const Vector2 way = b - a;
	const double length = way.length();
	if (length <= 0.0) {
		return;
	}
	const Vector2 across = Vector2(-way.y, way.x) * (float)(width / length);
	const Vector2 from = a - across * 0.5f;
	const double steps = dash > 0.0 ? std::floor(length / (dash * 2.0)) + 0.5 : 0.0;
	const Cell &white = shapes[WHITE];
	const float one[PIECE] = {
		way.x, across.x, 0, from.x,
		way.y, across.y, 0, from.y,
		colour.r, colour.g, colour.b, colour.a,
		white.u, white.v, (float)steps, steps > 0.0 ? 9.0f : 0.0f
	};
	pieces.insert(pieces.end(), one, one + PIECE);
}

// A number with its middle at (x, y).
void UnitPainter::number(int value, const Vector2 &o, double px, double x, double y, const Color &colour) {
	const std::string text = std::to_string(value);
	const double wide = digits[0].across;
	double left = x - wide * text.size() / 2.0;
	for (const char c : text) {
		Cell cell = digits[c - '0'];
		cell.x = left;
		cell.y = y - cell.down / 2.0;
		piece(cell, o, px, colour);
		left += wide;
	}
}

const UnitPainter::Cell *UnitPainter::picture_cell(int code, int bloc) {
	if (code < 0) {
		return nullptr;
	}
	const size_t place = (size_t)code * 2 + bloc;
	if (place >= picture_of.size()) {
		picture_of.resize(UnitData::picture_count() * 2);
		for (int k = 0; k < (int)picture_of.size(); k++) {
			const std::string name = std::string(UnitData::picture_name(k / 2).utf8().get_data()) + (k % 2 ? " east" : " west");
			const auto found = pictures.find(name);
			picture_of[k] = found != pictures.end() ? found->second : Cell();
		}
	}
	return &picture_of[place];
}

bool UnitPainter::under_fire(const Stack &s) const {
	for (int i = s.first; i >= 0; i = next[i]) {
		const UnitData *u = units[i].ptr();
		if (view.now - u->last_hit < 3.0 && (u->side == view.player || u->visible)) {
			return true;
		}
	}
	return false;
}

bool UnitPainter::any_chosen(const Stack &s) const {
	if (chosen.empty()) {
		return false;
	}
	for (int i = s.first; i >= 0; i = next[i]) {
		if (is_chosen(units[i].ptr())) {
			return true;
		}
	}
	return false;
}

// ---------------------------------------------------------------- routes

void UnitPainter::paint_routes() {
	std::vector<const UnitData *> marching;
	for (const Ref<UnitData> &u : units) {
		if (u->side == view.player && (u->target.is_valid() || !u->path.is_empty())) {
			marching.push_back(u.ptr());
			if ((int)marching.size() > MOST_ROUTES) {
				break;
			}
		}
	}
	if ((int)marching.size() > MOST_ROUTES) {
		marching.clear();
		for (const Ref<UnitData> &u : chosen) {
			if (u->side == view.player && u->alive) {
				marching.push_back(u.ptr());
			}
		}
	}
	// Of thousands of routes nobody can follow each: draw every second, third...
	const size_t step = marching.size() / MOST_CHOSEN_ROUTES + 1;
	for (size_t i = 0; i < marching.size(); i += step) {
		paint_route(marching[i]);
	}
}

void UnitPainter::paint_route(const UnitData *u) {
	const MapMath &map = field->map_math();
	const double px = 1.0 / view.zoom;
	const double reach_x = view.half.x * px + 10.0, reach_y = view.half.y * px + 10.0;
	auto leg = [&](const Vector2 &a, const Vector2 &b, double width, const Color &colour, double dash) {
		const Vector2 middle = (a + b) * 0.5f, half = (b - a).abs() * 0.5f;
		if (std::fabs(middle.y - view.wrapped.y) < reach_y + half.y &&
				(half.x > map.width / 4.0 || map.gap_x(map.wrap(middle).x, view.wrapped.x) < reach_x + half.x)) {
			line(a, b, width * px, colour, dash * px);
		}
	};
	const Vector2 from = place_of(u);
	if (u->target.is_valid()) {
		const Vector2 aim = u->target->visible ? place_of(u->target.ptr()) : u->target->last_seen;
		leg(from, from + map.delta(from, aim), 1.5, Color(1.0, 0.4, 0.3, 0.7), 0.0);
	}
	if (u->path.is_empty()) {
		return;
	}
	// (Over the join of the map a route runs on past the edge.)
	Vector2 last = from;
	const Vector2 *points = u->path.ptr();
	const uint8_t *sea = u->path_sea.ptr();
	for (int64_t i = 0; i < u->path.size(); i++) {
		const Vector2 to = last + map.delta(last, points[i]);
		const bool by_sea = i < u->path_sea.size() && sea[i] == 1;
		leg(last, to, 1.5, by_sea ? SEA_ROUTE : ROUTE, by_sea ? 8.0 : 4.0);
		last = to;
	}
	circle(STOP, last, px, 0, 0, 4.0, ROUTE);
	// The places it goes to afterwards, numbered.
	const PackedVector2Array orders = u->get("orders");
	for (int64_t i = 0; i < orders.size(); i++) {
		const Vector2 to = last + map.delta(last, orders[i]);
		leg(last, to, 1.2, faded(ROUTE, 0.45), 3.0);
		circle(DISC, to, px, 0, 0, 7.5, Color(0.05, 0.1, 0.14, 0.85));
		circle(RING, to, px, 0, 0, 7.5, ROUTE);
		number((int)i + 2, to, px, 0, 0, Color(0.95, 0.95, 0.92));
		last = to;
	}
}

// ---------------------------------------------------------------- units

// The picture, as large as its hex. (Zoomed far out there is none.)
void UnitPainter::paint_picture(const Stack &s) {
	const UnitData *u = s.front;
	const double px = PICTURE_KM * s.size;
	const Vector2 at = s.drawn + Vector2(0, (float)(PICTURE_Y * s.size));
	if (under_fire(s)) {
		// A pulsing red ring around units under fire.
		Cell ring = shapes[FIRE];
		const double grow = 1.0 + 0.15 * view.pulse;
		ring.x *= grow;
		ring.y = 6.0 + (ring.y - 6.0) * grow;
		ring.across *= grow;
		ring.down *= grow;
		piece(ring, at, px, Color(1.0, 0.25, 0.2, (float)(0.5 + 0.4 * view.pulse)));
	}
	// The oval it stands on (or flies over): whose side it is on.
	piece(shapes[OVAL], at, px, faded(side_of(s.side), s.alpha));
	Vector2 body = at;
	if (s.how == FLYING) {
		piece(shapes[SHADOW], at, px, Color(0, 0, 0, 0.45f * s.alpha));
		body.y -= (float)(LIFT * px);
	}
	static const int SHIP = UnitData::picture_number("troop_ship");
	const bool at_sea = s.how == AT_SEA, left = (s.turned != 0 ? s.turned : u->facing) < 0;
	const Cell *picture = picture_cell(at_sea ? SHIP : u->picture_code, (uint64_t)s.side < eastern.size() ? eastern[s.side] : 0);
	if (picture != nullptr) {
		piece(*picture, body, px, Color(1, 1, 1, s.alpha), left);
	}
	// The parts in the colour of the country (see UnitArt).
	if (at_sea) {
		box(body, px, left ? 0 : -4, -16, 4, 8, faded(country(s.side), s.alpha));
	} else if (u->is_balloon) {
		box(body, px, left ? -16.5 : 3.5, -21, 13, 2.5, faded(country(s.side), s.alpha));
	}
}

// Four lines around a box.
void UnitPainter::paint_frame(const Vector2 &o, double px, double x, double y, double w, double h, double line, const Color &colour) {
	box(o, px, x - line, y - line, w + line * 2, line, colour);
	box(o, px, x - line, y + h, w + line * 2, line, colour);
	box(o, px, x - line, y, line, h, colour);
	box(o, px, x + w, y, line, h, colour);
}

void UnitPainter::paint_label(int index) {
	const Stack &s = stacks[index];
	const double bottom = view.zoom >= LABEL_ZOOM ? paint_bars(s, s.chosen) : paint_plate(s, s.chosen);
	if (see_on_screen(s.drawn, 20.0) && (s.chosen || s.size > 0.65f)) { // (no room for names in a shared hex)
		labels.push_back({ index, bottom, s.chosen });
	}
}

// Zoomed out: a plate with the flag, in a frame that says whose side it is on.
// The more units, the thicker the pile. All in screen pixels. Returns how far
// down it reaches.
double UnitPainter::paint_plate(const Stack &s, bool selected) {
	const double zoom_share = std::clamp((view.zoom - 0.35) / (PICTURE_ZOOM - 0.35), 0.0, 1.0);
	const double size = PLATE_SMALL + (PLATE_LARGE - PLATE_SMALL) * zoom_share * zoom_share;
	const double px = size / view.zoom;
	// Below the picture, if there is one, so that this looks out above it.
	Vector2 at = s.drawn;
	if (view.zoom >= PICTURE_ZOOM) {
		at.y += (float)(LABEL_Y * 0.9 * s.size);
	}
	const Color side = side_of(s.side);
	if (under_fire(s)) {
		const double grow = 2.0 + 2.5 * view.pulse;
		box(at, px, -12.5 - grow, -9.5 - grow, 25 + grow * 2, 19 + grow * 2, faded(ENEMY, 0.55));
	}
	for (int i = std::min(s.count, 4) - 1; i > 0; i--) {
		Cell under = shapes[PLATE];
		under.x += 2.2 * i;
		under.y += 2.2 * i;
		piece(under, at, px, faded(side.darkened(0.35), s.alpha));
	}
	if (selected) {
		paint_frame(at, px, -12.5, -9.5, 25, 19, 2.0 / size, SELECT);
	}
	piece(shapes[PLATE], at, px, faded(side, s.alpha));
	if ((uint64_t)s.side < flags.size()) {
		piece(flags[s.side], at, px, Color(1, 1, 1, s.alpha));
	}
	if (s.count > 4 && view.zoom > 0.7) {
		// More than the pile can show: how many.
		const double wide = digits[0].across * std::to_string(s.count).size() + 3.0;
		box(at, px, 12.5 - wide, 0.5, wide, 9, Color(0.04, 0.05, 0.06, 0.85f * s.alpha));
		number(s.count, at, px, 12.5 - wide / 2, 5, Color(0.95, 0.95, 0.92, s.alpha));
	}
	return (at.y - s.drawn.y) * view.zoom + 12.0 * size;
}

// Close by: a label with the flag and, for every unit, an upright bar: its
// strength. A unit alone also shows its ammunition in blue (aircraft in the
// air: their fuel, in orange). In a stack, a red mark over a bar means that unit
// is short of ammunition; a white one under it, that it is one of those
// selected. A big crowd has its number and one bar, the average.
//
// Everything is measured in whole pixels of the real screen: at fractions of a
// pixel some bars and gaps would come out thicker than others. Returns how far
// down it reaches, in screen pixels.
double UnitPainter::paint_bars(const Stack &s, bool selected) {
	const double real = view.stretch * view.zoom; // real pixels per km
	Vector2 middle = s.drawn + Vector2(0, (float)(LABEL_Y * s.size));
	// (Of the map drawn side by side, look at the copy that is on the screen.)
	const Vector2 near = view.middle + field->map_math().delta(view.wrapped, middle);
	const double sx = (near.x * view.zoom + view.origin.x) * view.stretch, sy = (near.y * view.zoom + view.origin.y) * view.stretch;
	const Vector2 o = middle + Vector2((float)((std::round(sx) - sx) / real), (float)((std::round(sy) - sy) / real));
	const double px = 1.0 / real;
	const auto pixels = [&](double n) { return std::max(1, (int)std::lround(n * view.stretch)); };
	const int gap = pixels(1), high = pixels(10), wide = pixels(3), flag_wide = pixels(15);
	const UnitData *first = s.lead;
	const bool known = s.side == view.player || s.front->visible || !s.mobile;
	const bool crowd = s.count > MAX_BARS;
	const double low = first->flying ? first->fuel : first->ammo_days > 0.0 ? first->ammo : 100.0;
	const bool show_ammo = known && s.count == 1 && first->side == view.player && low < 99.0;
	const int bars = known ? (crowd ? 1 : s.count) + show_ammo : 0;
	double strength = 0.0;
	int picked = 0;
	for (int i = s.first; i >= 0; i = next[i]) {
		const UnitData *u = units[i].ptr();
		strength += u->strength;
		picked += is_chosen(u);
	}
	const int number_wide = s.count > MAX_BARS ? (int)std::lround(digits[0].across * std::to_string(s.count).size() * view.stretch) + gap * 4 : 0;
	const int inside = flag_wide + number_wide + bars * (wide + gap) + (bars > 0 ? gap : 0);
	const int left = -inside / 2, top = -high / 2;
	const int rim = pixels(1.4);
	// A dark edge, a frame that says whose side it is on, a dark plate.
	if (selected) {
		paint_frame(o, px, left - gap - rim, top - gap - rim, inside + (gap + rim) * 2, high + (gap + rim) * 2, pixels(1.6), SELECT);
	}
	box(o, px, left - gap - rim, top - gap - rim, inside + (gap + rim) * 2, high + (gap + rim) * 2, faded(side_of(s.side).darkened(0.1), s.alpha));
	box(o, px, left - gap, top - gap, inside + gap * 2, high + gap * 2, Color(0.04, 0.05, 0.06, s.alpha));
	if ((uint64_t)s.side < flags.size()) {
		Cell flag = flags[s.side];
		flag.x = left;
		flag.y = top;
		flag.across = flag_wide;
		flag.down = high;
		piece(flag, o, px, Color(1, 1, 1, s.alpha));
	}
	int x = left + flag_wide + gap;
	if (number_wide > 0) {
		number(s.count, o, 1.0 / view.zoom, (x + number_wide / 2.0) / view.stretch, 0, Color(0.95, 0.95, 0.92, s.alpha));
		x += number_wide;
	}
	auto bar = [&](double value, const Color &colour) {
		const int full = std::max(1, (int)std::lround(high * std::clamp(value, 0.0, 100.0) / 100.0));
		box(o, px, x, top, wide, high - full, Color(0.3, 0.33, 0.36, s.alpha));
		box(o, px, x, top + high - full, wide, full, faded(colour, s.alpha));
	};
	for (int row = 0, i = s.first; row < bars - show_ammo; row++, i = next[i]) {
		const UnitData *u = units[i].ptr();
		const double value = crowd ? strength / s.count : u->strength;
		bar(value, value > 60 ? Color(0.49, 0.86, 0.42) : value > 30 ? Color(1, 0.77, 0.3) : Color(1, 0.35, 0.29));
		if (s.count > 1 && !crowd) {
			if (u->side == view.player && u->ammo_days > 0.0 && u->ammo < LOW) {
				box(o, px, x, top - gap - rim - wide, wide, wide, ENEMY);
			}
			if (is_chosen(u) && picked < s.count) {
				box(o, px, x, top + high + gap, wide, wide, SELECT);
			}
		}
		x += wide + gap;
	}
	if (show_ammo) {
		bar(low, low <= LOW ? Color(1.0, 0.35, 0.29) : first->flying ? Color(1.0, 0.62, 0.25) : Color(0.55, 0.75, 1.0));
	}
	return (middle.y - s.drawn.y) * view.zoom + (top + high + gap + rim) / view.stretch;
}

// ---------------------------------------------------------------- effects of combat

// Effects tied to units move with their pictures when these are moved aside.
Vector2 UnitPainter::shift_of(const Variant &u) const {
	const Ref<UnitData> unit = u;
	return unit.is_valid() && unit->drawn_frame == frame ? field->map_math().delta(unit->position, stacks[unit->drawn_stack].drawn) : Vector2();
}

void UnitPainter::age_effects(Array effects, double delta) {
	int64_t left = 0;
	for (int64_t i = 0; i < effects.size(); i++) {
		Dictionary e = effects[i];
		const double age = (double)e["age"] + delta;
		if (age < (double)e["life"]) {
			e["age"] = age;
			if (left != i) {
				effects[left] = e;
			}
			left++;
		}
	}
	effects.resize(left);
}

// Rifle fire, shells in flight, muzzle flashes and explosions. Sizes are in
// screen pixels so they show at any zoom.
void UnitPainter::paint_effects(const Array &effects) {
	const MapMath &map = field->map_math();
	const double px = 1.0 / view.zoom;
	for (int64_t i = 0; i < effects.size(); i++) {
		const Dictionary e = effects[i];
		const String kind = e["kind"];
		const double p = (double)e["age"] / (double)e["life"];
		const float fade = (float)(1.0 - p);
		const Vector2 a = shift_of(e.get("a", Variant())), b = shift_of(e.get("b", Variant()));
		if (kind == "tracer") {
			const Vector2 from = e["from"], to = from + map.delta(from, e["to"]);
			line(from + a, to + b, 2.5 * px, (bool)e["own"] ? Color(1.0, 0.91, 0.59, 0.9f * fade) : Color(1.0, 0.63, 0.47, 0.9f * fade), 4.0 * px);
			circle(DISC, from + a, px, 0, 0, 3.0 * fade, Color(1.0, 0.9, 0.5, fade)); // muzzle flash
		} else if (kind == "missile") {
			// Two missiles side by side with their smoke, and the explosion.
			const Vector2 from = (Vector2)e["from"] + a, way = map.delta((Vector2)e["from"], e["to"]) + b - a;
			const double flown = p / 0.75;
			if (flown < 1.0) {
				const Vector2 across = Vector2(-way.y, way.x).normalized() * (float)(5.0 * px);
				for (const double side : { -1.0, 1.0 }) {
					Vector2 last;
					for (int k = 0; k <= 6; k++) {
						const double part = std::max(0.0, flown - 0.35 + 0.35 * k / 6.0);
						const Vector2 at = from + way * (float)part + across * (float)(side * std::sin(part * PI));
						if (k > 0) {
							line(last, at, 1.8 * px, Color(0.92, 0.92, 0.9, 0.12f * k), 0.0);
						}
						last = at;
					}
					circle(DISC, last, px, 0, 0, 2.4, (bool)e["own"] ? Color(1.0, 0.95, 0.65) : Color(1.0, 0.6, 0.45));
				}
			} else {
				const float left = (float)((1.0 - p) / 0.25);
				circle(DISC, from + way, px, 0, 0, 5.0 + 11.0 * (1.0 - left), Color(1.0, 0.6, 0.25, 0.6f * left));
				circle(DISC, from + way, px, 0, 0, 4.0 + 4.0 * (1.0 - left), Color(1.0, 0.95, 0.7, 0.8f * left));
			}
		} else if (kind == "puff") {
			circle(DISC, (Vector2)e["at"] + b, px, 0, 0, 3.0 + 6.0 * p, Color(0.85, 0.85, 0.8, 0.7f * fade));
		} else if (kind == "flash") {
			circle(DISC, (Vector2)e["at"] + a, px, 0, 0, 5.0, Color(1.0, 0.85, 0.4, fade));
		} else if (kind == "shell") {
			// A dot flying along an arc, higher in the middle.
			const Vector2 from = e["from"], to = from + map.delta(from, e["to"]) + b;
			const Vector2 at = (from + a).lerp(to, (float)p) - Vector2(0, (float)(30.0 * px * 4.0 * p * (1.0 - p)));
			circle(DISC, at, px, 0, 0, 2.0, Color(0.15, 0.15, 0.15, 0.95));
		} else if (kind == "boom") {
			const double r = std::max((double)e["radius"], 6.0 * px) * (0.4 + 0.8 * p);
			circle(DISC, e["at"], 1.0, 0, 0, r, Color(1.0, 0.55f + 0.3f * fade, 0.2, 0.55f * fade));
			circle(DISC, e["at"], 1.0, 0, 0, r * 0.5, Color(1.0, 0.95, 0.7, 0.7f * fade));
		}
	}
}

// ---------------------------------------------------------------- all of it

PackedFloat32Array UnitPainter::paint(const Dictionary &look, const Array &effects) {
	pieces.clear();
	labels.clear();
	if (field.is_valid()) {
		view.origin = look["origin"];
		view.stretch = look["stretch"];
		view.pulse = look["pulse"];
		paint_routes();
		// From north to south, those on the march over those that stand, and all
		// labels over all pictures: a label is never covered by a picture.
		std::vector<int> list;
		for (int k = 0; k < (int)stacks.size(); k++) {
			if (stacks[k].on_screen) {
				stacks[k].chosen = any_chosen(stacks[k]);
				list.push_back(k);
			}
		}
		std::sort(list.begin(), list.end(), [&](int a, int b) {
			const Stack &s = stacks[a], &t = stacks[b];
			return std::tuple(!s.standing, s.drawn.y, s.drawn.x, a) < std::tuple(!t.standing, t.drawn.y, t.drawn.x, b);
		});
		for (const Stack &s : stacks) {
			if (s.how == FLYING && s.circling == 1 && s.side == view.player && any_chosen(s)) {
				paint_racetrack(s);
			}
		}
		if (view.zoom >= PICTURE_ZOOM) {
			for (const int k : list) {
				paint_picture(stacks[k]);
			}
		}
		for (const bool selected : { false, true }) {
			for (const int k : list) {
				if (stacks[k].chosen == selected && used() < MOST_PIECES) {
					paint_label(k);
				}
			}
		}
		paint_effects(effects);
	}
	int64_t room = 1024;
	while (room < used()) {
		room *= 2;
	}
	PackedFloat32Array out;
	out.resize(room * PIECE);
	std::copy(pieces.begin(), pieces.end(), out.ptrw());
	return out;
}

Array UnitPainter::names(bool all, int most) const {
	Array out;
	int count = 0;
	if (all && (int)labels.size() > most) {
		all = false;
	}
	for (const Label &l : labels) {
		if ((all || l.chosen) && count < most) {
			const Stack &s = stacks[l.stack];
			out.push_back(Ref<UnitData>(const_cast<UnitData *>(s.front)));
			out.push_back(s.count);
			out.push_back(s.drawn);
			out.push_back(l.bottom);
			out.push_back(l.chosen);
			count++;
		}
	}
	return out;
}

// ---------------------------------------------------------------- questions

Vector2 UnitPainter::drawn_at(const Ref<UnitData> &u) const {
	ERR_FAIL_COND_V(u.is_null() || field.is_null(), Vector2());
	return place_of(u.ptr());
}

int UnitPainter::nearest(const Vector2 &p, double km) const {
	int best = -1;
	for (int k = 0; k < (int)stacks.size(); k++) {
		// Field units win over installations underneath them.
		const double d = field->map_math().distance(stacks[k].drawn, p) - (stacks[k].mobile ? 3.0 / view.zoom : 0.0);
		if (d < km) {
			km = d;
			best = k;
		}
	}
	return best;
}

Array UnitPainter::stack_near(const Vector2 &p, double km) const {
	Array out;
	const int k = nearest(p, km);
	for (int i = k >= 0 ? stacks[k].first : -1; i >= 0; i = next[i]) {
		out.push_back(units[i]);
	}
	return out;
}

Ref<UnitData> UnitPainter::front_near(const Vector2 &p, double km) const {
	const int k = nearest(p, km);
	return k >= 0 ? Ref<UnitData>(const_cast<UnitData *>(stacks[k].front)) : Ref<UnitData>();
}

Array UnitPainter::units_in(const Rect2 &area, int64_t side) const {
	Array out;
	const Vector2 middle = area.get_center();
	for (const Ref<UnitData> &u : units) {
		if (u->side == side && u->mobile && u->drawn_frame == frame) {
			const Vector2 off = field->map_math().delta(middle, stacks[u->drawn_stack].drawn).abs();
			if (off.x <= area.size.x / 2.0 && off.y <= area.size.y / 2.0) {
				out.push_back(u);
			}
		}
	}
	return out;
}

void UnitPainter::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "field"), &UnitPainter::setup);
	ClassDB::bind_method(D_METHOD("set_sheet", "cells"), &UnitPainter::set_sheet);
	ClassDB::bind_method(D_METHOD("set_countries", "colours", "sides", "blocs"), &UnitPainter::set_countries);
	ClassDB::bind_method(D_METHOD("set_buildings", "at"), &UnitPainter::set_buildings);
	ClassDB::bind_method(D_METHOD("set_chosen", "list"), &UnitPainter::set_chosen);
	ClassDB::bind_method(D_METHOD("layout", "look"), &UnitPainter::layout);
	ClassDB::bind_method(D_METHOD("paint", "look", "effects"), &UnitPainter::paint);
	ClassDB::bind_method(D_METHOD("used"), &UnitPainter::used);
	ClassDB::bind_method(D_METHOD("names", "all", "most"), &UnitPainter::names);
	ClassDB::bind_static_method("UnitPainter", D_METHOD("age_effects", "effects", "delta"), &UnitPainter::age_effects);
	ClassDB::bind_method(D_METHOD("stack_count"), &UnitPainter::stack_count);
	ClassDB::bind_method(D_METHOD("drawn_at", "u"), &UnitPainter::drawn_at);
	ClassDB::bind_method(D_METHOD("is_drawn", "u"), &UnitPainter::is_drawn);
	ClassDB::bind_method(D_METHOD("stack_near", "p", "km"), &UnitPainter::stack_near);
	ClassDB::bind_method(D_METHOD("front_near", "p", "km"), &UnitPainter::front_near);
	ClassDB::bind_method(D_METHOD("units_in", "area", "side"), &UnitPainter::units_in);
}

} // namespace empire
