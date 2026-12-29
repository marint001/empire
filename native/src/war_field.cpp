#include "war_field.h"

#include "parallel.h"

#include <godot_cpp/core/class_db.hpp>

#include <unordered_map>

using namespace godot;

namespace empire {

// ---------------------------------------------------------------- what it has to know

void WarField::set_map(double width_km, const Dictionary &hexes, const Dictionary &cells) {
	map.width = width_km;
	map.hex_width = hexes["width"];
	map.hex_radius = hexes["radius"];
	map.hex_row = hexes["row"];
	map.hex_cols = hexes["cols"];
	map.hex_rows = hexes["rows"];
	map.cell_km = cells["km"];
	map.cell_cols = cells["cols"];
	map.cell_rows = cells["rows"];
	square_cols = (int)std::round(width_km / SQUARE_KM);
}

void WarField::set_units(const Array &list) {
	const int64_t count = list.size();
	version++;
	units.clear();
	units.reserve(count);
	for (int64_t i = 0; i < count; i++) {
		Ref<UnitData> u = list[i];
		ERR_CONTINUE(u.is_null());
		units.push_back(u);
	}
}

void WarField::set_wars(const PackedByteArray &table, int p_countries) {
	countries = p_countries;
	war_table.assign(table.ptr(), table.ptr() + table.size());
	warring.assign(countries, 0);
	for (int a = 0; a < countries; a++) {
		for (int b = 0; b < countries; b++) {
			if (at_war(a, b)) {
				warring[a] = 1;
			}
		}
	}
	if ((int)sights.size() != countries) {
		sights.clear();
		sights.resize(countries);
		town_sights.clear();
		town_sights.resize(countries);
		men_lost.assign(countries, 0.0);
	}
}

void WarField::set_cheats(const PackedByteArray &p_unhurt, bool p_see_all) {
	unhurt.assign(p_unhurt.ptr(), p_unhurt.ptr() + p_unhurt.size());
	see_all = p_see_all;
}

void WarField::set_cities(const PackedVector2Array &at, const PackedInt32Array &owner) {
	city_at.assign(at.ptr(), at.ptr() + at.size());
	city_owner.assign(owner.ptr(), owner.ptr() + owner.size());
	cities_version++;
	cities_of.clear();
	for (int i = 0; i < (int)city_owner.size(); i++) {
		if (city_owner[i] >= (int)cities_of.size()) {
			cities_of.resize(city_owner[i] + 1);
		}
		if (city_owner[i] >= 0) {
			cities_of[city_owner[i]].push_back(i);
		}
	}
}

void WarField::set_eyes(const PackedInt32Array &sides, const PackedVector2Array &at, double km) {
	ERR_FAIL_COND(sides.size() != at.size());
	eyes_side.assign(sides.ptr(), sides.ptr() + sides.size());
	eyes_at.assign(at.ptr(), at.ptr() + at.size());
	eyes_km = km;
}

static std::vector<double> doubles(const Array &list) {
	std::vector<double> out;
	for (int64_t i = 0; i < list.size(); i++) {
		out.push_back(list[i]);
	}
	return out;
}

void WarField::set_rules(const Dictionary &data, const PackedByteArray &p_terrain) {
	rules.ship_kmh = data["ship_kmh"];
	rules.loading_hours = data["loading_hours"];
	rules.in_battle_speed = data["in_battle_speed"];
	rules.dug_in = data["dug_in"];
	rules.retreating = data["retreating"];
	rules.fort_cover = data["fort_cover"];
	rules.fort_cover_km = data["fort_cover_km"];
	terrain_speed = doubles(data["terrain_speed"]);
	terrain_cover = doubles(data["terrain_cover"]);
	terrain.assign(p_terrain.ptr(), p_terrain.ptr() + p_terrain.size());
	rails.resize(terrain.size(), 0);
}

void WarField::set_ways(const PackedInt32Array &ways) {
	rails.resize(ways.size());
	const int32_t *in = ways.ptr();
	for (int64_t i = 0; i < ways.size(); i++) {
		rails[i] = (in[i] & 0xff) != 0;
	}
}

// ---------------------------------------------------------------- marching

bool WarField::needs_chasing(const UnitData *u, int player, double now, double straight_km) const {
	const UnitData *enemy = u->target.ptr();
	const bool seen_now = u->side != player || enemy->visible;
	if (!enemy->alive || enemy->flying || !at_war(u->side, enemy->side) || !(seen_now || enemy->seen)) {
		return true;
	}
	// The player's units only know where the enemy was last seen.
	const Vector2 aim = seen_now ? enemy->position : enemy->last_seen;
	const double stop_at = seen_now ? u->range_km * 0.85 : 2.0;
	const double gap = map.distance(u->position, aim);
	const bool marching = !u->path.is_empty() || u->waiting_for_route;
	if (gap <= stop_at + 0.1 || (seen_now && !marching && gap <= u->range_km * 0.98)) {
		return marching || (!seen_now && enemy->mobile);
	}
	if (u->at_sea()) {
		return false;
	}
	if (gap < straight_km) {
		// Is it already marching straight at the enemy?
		return u->path.size() != 1 || u->waiting_for_route || map.distance(u->path[0], aim) >= 1.0;
	}
	if (u->waiting_for_route) {
		return false;
	}
	return (u->path.is_empty() || map.distance(u->path[u->path.size() - 1], aim) > std::max(5.0, gap * 0.3)) && now - u->chase_requested > 6.0;
}

Array WarField::chasers(int player, double now, double straight_km) const {
	std::vector<std::vector<int>> found(parts_of((int)units.size(), GRAIN));
	in_parallel((int)units.size(), GRAIN, [&](int begin, int end, int part) {
		for (int i = begin; i < end; i++) {
			const UnitData *u = units[i].ptr();
			if (u->mobile && u->alive && !u->is_air && u->target.is_valid() && needs_chasing(u, player, now, straight_km)) {
				found[part].push_back(i);
			}
		}
	});
	Array out;
	for (const std::vector<int> &list : found) {
		for (const int i : list) {
			out.push_back(units[i]);
		}
	}
	return out;
}

// It was hit in the last two hours, and is still in the hex where the fight
// caught it (or within 5 km of the spot, if that was at the edge of the hex).
bool WarField::in_battle(const Ref<UnitData> &u, double now) const {
	ERR_FAIL_COND_V(u.is_null(), false);
	return held_up(u.ptr(), now);
}

bool WarField::held_up(const UnitData *u, double now) const {
	if (!u->battle_at.is_finite() || now - u->last_hit > 24.0) {
		return false;
	}
	return map.distance_squared(u->position, u->battle_at) < 25.0 || map.hex_at(u->position) == map.hex_at(u->battle_at);
}

double WarField::speed_of(const UnitData *u, double now) const {
	if (u->at_sea()) {
		return rules.ship_kmh;
	}
	// Badly mauled units move slowly (the prototype's rule), and vehicles
	// without fuel hardly at all.
	// (Falling back, they leave their guns and wagons and keep the pace.)
	double health = u->strength < 40.0 && !u->recovering ? 0.6 : 1.0;
	if (u->fuel <= 0.0) {
		health *= 0.15;
	}
	// Under fire nobody marches off: it takes hours to get out of a fight.
	if (held_up(u, now)) {
		health *= rules.in_battle_speed;
	}
	if (!u->path_speed.is_empty() && u->path_speed[0] > 0.0) {
		return u->path_speed[0] * health;
	}
	const int c = map.cell_at(u->position);
	return (c >= 0 ? u->speed_kmh * terrain_speed[terrain[c]] : u->speed_kmh) * health;
}

double WarField::speed_to_next(const Ref<UnitData> &u, double now) const {
	ERR_FAIL_COND_V(u.is_null(), 0.0);
	return speed_of(u.ptr(), now);
}

// A vehicle uses fuel for the km it just drove (not on a train or a ship).
void WarField::burn_fuel(UnitData *u, double km) const {
	if (u->fuel_km <= 0.0 || u->path_sea[0] == 1) {
		return;
	}
	const int cell = map.cell_at(u->position);
	if (u->path_speed[0] > 0.0 && cell >= 0 && rails[cell]) {
		return;
	}
	u->fuel = std::max(0.0, u->fuel - 100.0 * km / u->fuel_km);
}

int WarField::march_unit(UnitData *u, double hours, double now) const {
	if (u->path.is_empty()) {
		return NOTHING;
	}
	if (u->wait_hours > 0.0) {
		u->wait_hours -= hours;
		return NOTHING;
	}
	double left = hours;
	while (left > 0.0 && !u->path.is_empty()) {
		const double speed = speed_of(u, now);
		const double km = speed * left;
		const Vector2 next = u->path[0];
		const Vector2 way = map.delta(u->position, next);
		const double d = way.length();
		// Turn the picture only for a real change of direction: not for every bend
		// in the road, nor in a fight (there it faces the enemy it fires at).
		const double x = std::fabs((double)way.x), y = std::fabs((double)way.y);
		if (x > 3.0 && x > y * 0.5 && now - u->last_fired > 6.0) {
			u->face(way.x > 0.0 ? 1 : -1, now);
		}
		if (d > km) {
			u->position = map.wrap(u->position + way / (float)d * (float)km);
			burn_fuel(u, km);
			return NOTHING;
		}
		u->position = next;
		burn_fuel(u, d);
		left -= d / speed;
		const bool was_at_sea = u->path_sea[0] == 1;
		u->next_point();
		if (!was_at_sea && u->at_sea()) {
			// At the port: board the troop ships (and land again at the far end).
			u->wait_hours = rules.loading_hours;
			return BOARDS_SHIP;
		}
	}
	return u->path.is_empty() && u->target.is_null() ? ARRIVED : NOTHING;
}

int WarField::march_one(const Ref<UnitData> &u, double hours, double now) const {
	ERR_FAIL_COND_V(u.is_null(), NOTHING);
	return march_unit(u.ptr(), hours, now);
}

Array WarField::march(double hours, double now) {
	std::vector<std::vector<std::pair<int, int>>> events(parts_of((int)units.size(), GRAIN));
	in_parallel((int)units.size(), GRAIN, [&](int begin, int end, int part) {
		for (int i = begin; i < end; i++) {
			UnitData *u = units[i].ptr();
			if (!u->mobile || !u->alive || u->is_air) {
				continue;
			}
			u->previous_position = u->position;
			const int event = march_unit(u, hours, now);
			if (event != NOTHING) {
				events[part].push_back({ i, event });
			}
		}
	});
	Array out;
	for (const auto &list : events) {
		for (const auto &event : list) {
			out.push_back(units[event.first]);
			out.push_back(event.second);
		}
	}
	return out;
}

// ---------------------------------------------------------------- sight

void WarField::look_again(const PackedFloat64Array &factors, double city_km, double parked_km) {
	sight_factor.assign(factors.ptr(), factors.ptr() + factors.size());
	city_sight_km = city_km;
	parked_sight_km = parked_km;
	std::vector<std::vector<int>> members(countries);
	for (int i = 0; i < (int)units.size(); i++) {
		if (knows(units[i]->side)) {
			members[units[i]->side].push_back(i);
		}
	}
	in_parallel(countries, 1 + countries / 16, [&](int begin, int end, int part) {
		for (int side = begin; side < end; side++) {
			build_sight(side, members[side]);
		}
	});
}

// `members`: the units of this country.
void WarField::build_sight(int side, const std::vector<int> &members) {
	Sight &sight = sights[side];
	sight.sensors.clear();
	const double further = side < (int)sight_factor.size() ? sight_factor[side] : 1.0;
	for (const int i : members) {
		const UnitData *u = units[i].ptr();
		if (u->alive) {
			sight.sensors.push_back({ u->position, (u->is_air && !u->flying ? parked_sight_km : u->sight_km) * further });
		}
	}
	for (size_t i = 0; i < eyes_at.size(); i++) {
		if (eyes_side[i] == side) {
			sight.sensors.push_back({ eyes_at[i], eyes_km });
		}
	}
	sort_sensors(sight);
	Sight &towns = town_sights[side];
	const double city_km = city_sight_km * further;
	if (towns.version != cities_version || towns.km != city_km) {
		towns.version = cities_version;
		towns.km = city_km;
		towns.sensors.clear();
		if (side < (int)cities_of.size()) {
			for (const int i : cities_of[side]) {
				towns.sensors.push_back({ city_at[i], city_km });
			}
		}
		sort_sensors(towns);
	}
	sight.towns = &towns;
	sight.ready = true;
}

// Finds the squares that each sensor reaches.
void WarField::sort_sensors(Sight &sight) const {
	std::vector<int64_t> keys, wide_keys;
	std::vector<int> values, wide_values;
	for (int i = 0; i < (int)sight.sensors.size(); i++) {
		const Sensor &s = sight.sensors[i];
		if (s.km > WIDE_KM) {
			const double km = SQUARE_KM * WIDE;
			const int first_col = (int)std::floor((s.at.x - s.km) / km);
			const int last_col = std::min(first_col + square_cols / WIDE - 1, (int)std::floor((s.at.x + s.km) / km));
			for (int row = (int)std::floor((s.at.y - s.km) / km); row <= (int)std::floor((s.at.y + s.km) / km); row++) {
				for (int col = first_col; col <= last_col; col++) {
					wide_keys.push_back(wide_square(col, row));
					wide_values.push_back(i);
				}
			}
			continue;
		}
		const int last_row = (int)std::floor((s.at.y + s.km) / SQUARE_KM), last_col = (int)std::floor((s.at.x + s.km) / SQUARE_KM);
		for (int row = (int)std::floor((s.at.y - s.km) / SQUARE_KM); row <= last_row; row++) {
			for (int col = (int)std::floor((s.at.x - s.km) / SQUARE_KM); col <= last_col; col++) {
				keys.push_back(square_of(col, row));
				values.push_back(i);
			}
		}
	}
	sight.squares.build(keys, values);
	sight.wide.build(wide_keys, wide_values);
}

const WarField::Sight &WarField::sight_of(int64_t side) {
	if (!knows(side)) {
		return blind;
	}
	if (!sights[side].ready) {
		std::vector<int> members;
		for (int i = 0; i < (int)units.size(); i++) {
			if (units[i]->side == side) {
				members.push_back(i);
			}
		}
		build_sight((int)side, members);
	}
	return sights[side];
}

bool WarField::in_sight(const Sight &sight, const Vector2 &p) const {
	return sensed(sight, p) || (sight.towns != nullptr && sensed(*sight.towns, p));
}

bool WarField::sensed(const Sight &sight, const Vector2 &p) const {
	for (const int i : sight.squares.find(square_of(p))) {
		const Sensor &s = sight.sensors[i];
		if (map.distance_squared(s.at, p) <= s.km * s.km) {
			return true;
		}
	}
	const double km = SQUARE_KM * WIDE;
	for (const int i : sight.wide.find(wide_square((int)std::floor(p.x / km), (int)std::floor(p.y / km)))) {
		const Sensor &s = sight.sensors[i];
		if (map.distance_squared(s.at, p) <= s.km * s.km) {
			return true;
		}
	}
	return false;
}

bool WarField::sees(int side, const Vector2 &p) {
	return in_sight(sight_of(side), p);
}

Array WarField::update_visibility(int player, const PackedByteArray &owner) {
	const Sight &sight = sight_of(player);
	const uint8_t *owners = owner.ptr();
	std::vector<std::vector<int>> found(parts_of((int)units.size(), GRAIN));
	in_parallel((int)units.size(), GRAIN, [&](int begin, int end, int part) {
		for (int i = begin; i < end; i++) {
			UnitData *u = units[i].ptr();
			if (u->side == player) {
				continue;
			}
			u->visible = see_all || in_sight(sight, u->position);
			if (!u->visible && u->flying) {
				// Over the player's own land people look up and telephone.
				const int hex = map.hex_at(u->position);
				u->visible = hex >= 0 && owners[hex] == player;
			}
			if (u->visible) {
				if (!u->seen && u->mobile && at_war(player, u->side)) {
					found[part].push_back(i);
				}
				u->seen = true;
				u->last_seen = u->position;
			}
		}
	});
	Array out;
	for (const std::vector<int> &list : found) {
		for (const int i : list) {
			out.push_back(units[i]);
		}
	}
	return out;
}

// ---------------------------------------------------------------- contacts

void WarField::scan(double blocked_km, double margin_km) {
	scanned = units;
	const int count = (int)scanned.size();
	contact.clear();
	forts.clear();
	for (int i = 0; i < count; i++) {
		UnitData *q = scanned[i].ptr();
		q->scan_slot = i;
		if (q->is_fort && q->alive) {
			forts.push_back(i);
		}
	}
	sort_targets();
	const int parts = parts_of(count, GRAIN);
	foes.assign(count, Foes());
	foe_lists.assign(parts, std::vector<int>());
	std::vector<std::vector<int>> close(parts);
	in_parallel(count, GRAIN, [&](int begin, int end, int part) {
		std::vector<int> &list = foe_lists[part];
		for (int i = begin; i < end; i++) {
			const UnitData *u = scanned[i].ptr();
			if (!u->alive || !is_warring(u->side) || !(u->fights() || u->captures)) {
				continue;
			}
			const double reach = std::max(u->range_km, blocked_km) + margin_km;
			const double firing_reach = u->range_km + margin_km;
			const int row = (int)std::floor(u->position.y / SQUARE_KM), col = (int)std::floor(u->position.x / SQUARE_KM);
			const int around = (int)std::ceil(reach / SQUARE_KM); // rockets reach beyond the next square
			const int start = (int)list.size();
			bool in_reach = false;
			for (int y = row - around; y <= row + around; y++) {
				for (int x = col - around; x <= col + around; x++) {
					for (const int j : targets.find(square_of(x, y))) {
						const UnitData *q = scanned[j].ptr();
						if (!at_war(u->side, q->side)) {
							continue;
						}
						const double gap = std::max(map.gap_x(q->position.x, u->position.x), std::fabs((double)q->position.y - u->position.y));
						if (gap < reach) {
							list.push_back(j);
							in_reach = in_reach || gap < firing_reach;
						}
					}
				}
			}
			foes[i] = { part, start, (int)list.size() - start };
			if (in_reach && u->fights()) {
				close[part].push_back(i);
			}
		}
	});
	for (const std::vector<int> &list : close) {
		contact.insert(contact.end(), list.begin(), list.end());
	}
}

void WarField::sort_targets() {
	std::vector<int64_t> keys;
	std::vector<int> values;
	for (int i = 0; i < (int)scanned.size(); i++) {
		const UnitData *q = scanned[i].ptr();
		if (q->alive && !q->flying && is_warring(q->side)) {
			keys.push_back(square_of(q->position));
			values.push_back(i);
		}
	}
	targets.build(keys, values);
}

// (Empty for a unit that is newer than the last scan.)
Squares::List WarField::foes_of(const UnitData *u) const {
	const int i = u->scan_slot;
	if (i < 0 || i >= (int)scanned.size() || scanned[i].ptr() != u) {
		return Squares::List();
	}
	return Squares::List{ foe_lists[foes[i].part].data() + foes[i].start, foes[i].count };
}

Array WarField::in_contact() const {
	Array out;
	for (const int i : contact) {
		out.push_back(scanned[i]);
	}
	return out;
}

bool WarField::is_in_contact(const Ref<UnitData> &u) const {
	for (const int i : contact) {
		if (scanned[i] == u) {
			return true;
		}
	}
	return false;
}

Array WarField::foes_near(const Ref<UnitData> &u) const {
	ERR_FAIL_COND_V(u.is_null(), Array());
	Array out;
	for (const int i : foes_of(u.ptr())) {
		out.push_back(scanned[i]);
	}
	return out;
}

Array WarField::threats(const Ref<UnitData> &u, double km) {
	ERR_FAIL_COND_V(u.is_null(), Array());
	Array out;
	for (const int i : foes_of(u.ptr())) {
		const UnitData *q = scanned[i].ptr();
		if (q->alive && q->fights() && at_war(q->side, u->side) &&
				map.distance_squared(q->position, u->position) < km * km && in_sight(sight_of(u->side), q->position)) {
			out.push_back(scanned[i]);
		}
	}
	return out;
}

// For each unit with enemies near it: its id, 1 if it may fire, how many
// enemies, their ids. And first, after their number, the forts.
PackedInt64Array WarField::pack_contacts() const {
	std::vector<uint8_t> close(scanned.size(), 0);
	for (const int i : contact) {
		close[i] = 1;
	}
	PackedInt64Array out;
	out.push_back((int64_t)forts.size());
	for (const int i : forts) {
		out.push_back(scanned[i]->id);
	}
	for (int i = 0; i < (int)scanned.size(); i++) {
		if (foes[i].count == 0) {
			continue;
		}
		out.push_back(scanned[i]->id);
		out.push_back(close[i]);
		out.push_back(foes[i].count);
		for (const int j : foes_of(scanned[i].ptr())) {
			out.push_back(scanned[j]->id);
		}
	}
	return out;
}

void WarField::unpack_contacts(const PackedInt64Array &data) {
	scanned = units;
	std::unordered_map<int64_t, int> slots;
	for (int i = 0; i < (int)scanned.size(); i++) {
		scanned[i]->scan_slot = i;
		slots[scanned[i]->id] = i;
	}
	sort_targets();
	foes.assign(scanned.size(), Foes());
	foe_lists.assign(1, std::vector<int>());
	contact.clear();
	forts.clear();
	const int64_t *in = data.ptr();
	const int64_t size = data.size();
	int64_t k = 0;
	if (size > 0) {
		for (int64_t left = in[k++]; left > 0 && k < size; left--, k++) {
			const auto fort = slots.find(in[k]);
			if (fort != slots.end()) {
				forts.push_back(fort->second);
			}
		}
	}
	while (k + 2 < size) {
		const auto unit = slots.find(in[k]);
		const bool close = in[k + 1] != 0;
		const int64_t count = in[k + 2];
		const int start = (int)foe_lists[0].size();
		k += 3;
		for (int64_t left = count; left > 0 && k < size; left--, k++) {
			const auto foe = slots.find(in[k]);
			if (foe != slots.end() && unit != slots.end()) { // (destroyed ones are gone)
				foe_lists[0].push_back(foe->second);
			}
		}
		if (unit != slots.end()) {
			foes[unit->second] = { 0, start, (int)foe_lists[0].size() - start };
			if (close) {
				contact.push_back(unit->second);
			}
		}
	}
}

// ---------------------------------------------------------------- firing

static constexpr double SIM_SECONDS_PER_DAY = 288.0;
// How long a shell flies, in sim seconds.
static constexpr double SHELL_SECONDS = 0.5;
// With less ammunition than this (percent) a unit saves its shots (Supply.LOW).
static constexpr double LOW_AMMO = 25.0;
// No more than this many things wait to be drawn: at 100x speed a big battle
// would make thousands, which nobody can tell apart.
static constexpr int64_t MOST_EFFECTS = 600;
// A unit that was not hit for this long is out of the fight (6 game hours).
static constexpr double FIGHT_OVER = 72.0;

// Its attack target if that is in range and seen; otherwise the enemy it is
// already firing at; otherwise the nearest enemy in range that its country sees.
UnitData *WarField::find_target(const UnitData *u) const {
	const Sight &sight = known_sight(u->side);
	for (UnitData *t : { u->target.ptr(), u->firing_at.ptr() }) {
		if (t != nullptr && t->alive && !t->flying && at_war(u->side, t->side) &&
				map.distance(u->position, t->position) <= u->range_km && in_sight(sight, t->position)) {
			return t;
		}
	}
	UnitData *best = nullptr;
	double best_d = u->range_km;
	for (const int i : foes_of(u)) {
		UnitData *q = scanned[i].ptr();
		if (!q->alive || q->flying || !at_war(q->side, u->side)) {
			continue;
		}
		const double d = map.distance(u->position, q->position);
		if (d <= best_d && in_sight(sight, q->position)) {
			best_d = d;
			best = q;
		}
	}
	return best;
}

Ref<UnitData> WarField::pick_target(const Ref<UnitData> &u) {
	ERR_FAIL_COND_V(u.is_null(), Ref<UnitData>());
	sight_of(u->side);
	return Ref<UnitData>(find_target(u.ptr()));
}

double WarField::against(const Ref<UnitData> &u, const Ref<UnitData> &target) {
	ERR_FAIL_COND_V(u.is_null() || target.is_null(), 1.0);
	const double hard = u->damage_hard / std::max(u->damage_per_day, 1.0);
	return (1.0 + (hard - 1.0) * target->armour) / target->defence;
}

// Targets are looked for on all cores. Then the volleys are fired one after
// the other: they need the dice, and a volley can destroy the next one's target.
void WarField::fire(double dt, double now, int player, const Ref<RandomNumberGenerator> &dice, Array effects) {
	std::vector<int> due;
	for (const int i : contact) {
		UnitData *u = scanned[i].ptr();
		if (!u->alive) {
			continue;
		}
		u->cooldown -= dt;
		if (u->cooldown <= 0.0 && (u->ammo > 0.0 || u->ammo_days <= 0.0)) {
			due.push_back(i);
			sight_of(u->side);
		}
	}
	const Sight &player_sight = sight_of(player);
	std::vector<UnitData *> picked(due.size());
	in_parallel((int)due.size(), 64, [&](int begin, int end, int part) {
		for (int k = begin; k < end; k++) {
			picked[k] = find_target(scanned[due[k]].ptr());
		}
	});
	for (size_t k = 0; k < due.size(); k++) {
		const Ref<UnitData> &u = scanned[due[k]];
		if (!u->alive) {
			continue;
		}
		const Ref<UnitData> target(picked[k] == nullptr || picked[k]->alive ? picked[k] : find_target(u.ptr()));
		if (u->firing_at != target) {
			u->firing_at = target;
		}
		if (target.is_null()) {
			u->cooldown = 0.5; // look again soon
			continue;
		}
		u->cooldown = u->fire_seconds * dice->randf_range(0.85, 1.15);
		const double aim_x = map.delta(u->position, target->position).x;
		if (std::fabs(aim_x) > 0.8) {
			u->face(aim_x > 0.0 ? 1 : -1, now);
		}
		// Damage of one volley at full strength.
		double power = u->damage_per_day * u->fire_seconds / SIM_SECONDS_PER_DAY;
		power *= u->strength / 100.0 * 0.7 + 0.3;
		u->last_fired = now;
		if (u->ammo_days > 0.0) {
			if (u->ammo < LOW_AMMO) {
				power *= 0.6; // saving its shots
			}
			u->ammo = std::max(0.0, u->ammo - 100.0 * u->fire_seconds / (SIM_SECONDS_PER_DAY * u->ammo_days));
		}
		const bool shown = effects.size() < MOST_EFFECTS &&
				(in_sight(player_sight, u->position) || in_sight(player_sight, target->position));
		if (u->splash_km > 0.0) {
			// Artillery: a shell that lands near the target a moment later.
			const double spread = u->splash_km * 0.6;
			const float x = (float)dice->randf_range(-spread, spread), y = (float)dice->randf_range(-spread, spread);
			const Vector2 at = target->position + Vector2(x, y);
			shells.push_back({ u->side, at, now + SHELL_SECONDS, power, u->splash_km, u });
			if (shown) {
				Dictionary flash;
				flash["kind"] = "flash";
				flash["at"] = u->position;
				flash["age"] = 0.0;
				flash["life"] = 0.3;
				flash["a"] = u;
				effects.push_back(flash);
				Dictionary shell;
				shell["kind"] = "shell";
				shell["from"] = u->position;
				shell["to"] = at;
				shell["age"] = 0.0;
				shell["life"] = 0.7;
				shell["a"] = u;
				effects.push_back(shell);
			}
			continue;
		}
		if (shown) {
			Dictionary tracer;
			tracer["kind"] = "tracer";
			tracer["from"] = u->position;
			tracer["to"] = target->position;
			tracer["age"] = 0.0;
			tracer["life"] = 0.45;
			tracer["own"] = u->side == player;
			tracer["a"] = u;
			tracer["b"] = target;
			effects.push_back(tracer);
			// (Not from the dice: what is drawn must not change how the war goes.)
			const int64_t mix = u->id * 7919 + (int64_t)(now * 10.0) * 104729;
			const float x = (mix % 13 - 6) * 0.1f, y = (mix % 11 - 5) * 0.1f;
			Dictionary puff;
			puff["kind"] = "puff";
			puff["at"] = target->position + Vector2(x, y);
			puff["age"] = 0.0;
			puff["life"] = 0.6;
			puff["b"] = target;
			effects.push_back(puff);
		}
		damage(target.ptr(), power * against(u, target) * dice->randf_range(0.6, 1.3), u, now);
	}
	if (shells.empty()) {
		return;
	}
	std::vector<Shell> still;
	std::vector<int> below;
	for (const Shell &shell : shells) {
		if (shell.lands > now) {
			still.push_back(shell);
			continue;
		}
		if (effects.size() < MOST_EFFECTS && (shell.side == player || in_sight(player_sight, shell.at))) {
			Dictionary boom;
			boom["kind"] = "boom";
			boom["at"] = shell.at;
			boom["age"] = 0.0;
			boom["life"] = 0.8;
			boom["radius"] = shell.radius * 0.6;
			effects.push_back(boom);
		}
		const double reach = shell.radius + SCAN_MARGIN_KM;
		below.clear();
		for (int row = (int)std::floor((shell.at.y - reach) / SQUARE_KM); row <= (int)std::floor((shell.at.y + reach) / SQUARE_KM); row++) {
			for (int col = (int)std::floor((shell.at.x - reach) / SQUARE_KM); col <= (int)std::floor((shell.at.x + reach) / SQUARE_KM); col++) {
				for (const int i : targets.find(square_of(col, row))) {
					const UnitData *q = scanned[i].ptr();
					if (q->alive && !q->flying && at_war(q->side, shell.side) && map.distance(q->position, shell.at) < shell.radius) {
						below.push_back(i);
					}
				}
			}
		}
		std::sort(below.begin(), below.end());
		for (const int i : below) {
			const double d = map.distance(scanned[i]->position, shell.at);
			damage(scanned[i].ptr(), shell.power * against(shell.by, scanned[i]) * (1.0 - d / (shell.radius * 1.36)) * dice->randf_range(0.7, 1.3), shell.by, now);
		}
	}
	shells = still;
}

// Damage factor for a unit on the ground: the land, its trenches, a fort.
double WarField::cover_of(const UnitData *u) const {
	double factor = 1.0;
	const int c = map.cell_at(u->position);
	if (c >= 0) {
		factor *= terrain_cover[terrain[c]];
	}
	if (!u->is_moving()) {
		factor *= rules.dug_in;
	} else if (u->recovering) {
		factor *= rules.retreating; // its back to the enemy, out of its trenches
	}
	if (!u->is_fort && near_own_fort(u)) {
		factor *= rules.fort_cover;
	}
	return factor;
}

double WarField::cover(const Ref<UnitData> &u) const {
	return u.is_valid() ? cover_of(u.ptr()) : 1.0;
}

bool WarField::near_own_fort(const UnitData *u) const {
	for (const int i : forts) {
		const UnitData *q = scanned[i].ptr();
		if (q->side == u->side && q->alive && map.distance_squared(q->position, u->position) < rules.fort_cover_km * rules.fort_cover_km) {
			return true;
		}
	}
	return false;
}

void WarField::damage(UnitData *u, double amount, const Ref<UnitData> &by, double now) {
	if (!u->alive) {
		return;
	}
	if ((uint64_t)u->side < unhurt.size() && unhurt[u->side]) {
		amount = 0.0; // sandbox mode
	}
	if (!u->flying) { // there is no cover in the sky
		amount *= cover_of(u);
	}
	if (knows(u->side)) {
		men_lost[u->side] += std::min(amount, u->strength) / 100.0 * u->men;
	}
	anything_lost = true;
	u->strength -= amount;
	// A new fight holds it up until it is out of this hex (see in_battle).
	if (now - u->last_hit > FIGHT_OVER) {
		u->battle_at = u->position;
	}
	u->last_hit = now;
	if (u->strength > 0.0) {
		return;
	}
	u->strength = 0.0;
	u->alive = false;
	u->target.unref();
	destroyed.push_back({ Ref<UnitData>(u), by });
}

void WarField::hit(const Ref<UnitData> &u, double amount, const Ref<UnitData> &by, double now) {
	ERR_FAIL_COND(u.is_null());
	damage(u.ptr(), amount, by, now);
}

Array WarField::take_results() {
	Array out;
	if (!anything_lost) {
		return out;
	}
	anything_lost = false;
	PackedInt32Array sides;
	PackedFloat64Array men;
	for (int side = 0; side < countries; side++) {
		if (men_lost[side] > 0.0) {
			sides.push_back(side);
			men.push_back(men_lost[side]);
			men_lost[side] = 0.0;
		}
	}
	Array lost;
	for (const auto &one : destroyed) {
		lost.push_back(one.first);
		lost.push_back(one.second);
	}
	destroyed.clear();
	out.push_back(sides);
	out.push_back(men);
	out.push_back(lost);
	return out;
}

Array WarField::pack_shells() const {
	Array out;
	for (const Shell &shell : shells) {
		Dictionary one;
		one["side"] = shell.side;
		one["at"] = shell.at;
		one["lands"] = shell.lands;
		one["power"] = shell.power;
		one["radius"] = shell.radius;
		one["by"] = shell.by;
		out.push_back(one);
	}
	return out;
}

void WarField::unpack_shells(const Array &list) {
	shells.clear();
	for (int64_t i = 0; i < list.size(); i++) {
		const Dictionary one = list[i];
		shells.push_back({ one["side"], one["at"], one["lands"], one["power"], one["radius"], one["by"] });
	}
}

// ---------------------------------------------------------------- repair and capture

Array WarField::resting(double now, double quiet) const {
	const int count = (int)units.size();
	std::vector<std::vector<std::pair<int, double>>> found(parts_of(count, GRAIN));
	in_parallel(count, GRAIN, [&](int begin, int end, int part) {
		for (int i = begin; i < end; i++) {
			const UnitData *u = units[i].ptr();
			if (!u->alive || u->flying || u->strength >= 100.0 || now - u->last_hit < quiet) {
				continue;
			}
			double best = INFINITY;
			for (size_t c = 0; c < city_at.size(); c++) {
				if (city_owner[c] == u->side) {
					best = std::min(best, map.distance(city_at[c], u->position));
				}
			}
			for (const int f : forts) {
				const UnitData *q = scanned[f].ptr();
				if (q->alive && q->side == u->side) {
					best = std::min(best, map.distance(q->position, u->position));
				}
			}
			found[part].push_back({ i, best });
		}
	});
	Array out;
	for (const auto &list : found) {
		for (const auto &one : list) {
			out.push_back(units[one.first]);
			out.push_back(one.second);
		}
	}
	return out;
}

void WarField::hexes_to_take(const UnitData *u, const uint8_t *owner, double take_km, std::vector<int> &out) const {
	const double x = u->position.x, y = u->position.y;
	const int r0 = std::max((int)((y - take_km) / map.hex_row) - 1, 0);
	const int r1 = std::min((int)((y + take_km) / map.hex_row) + 1, map.hex_rows - 1);
	const int c0 = (int)((x - take_km) / map.hex_width) - 1, c1 = (int)((x + take_km) / map.hex_width) + 1;
	for (int row = r0; row <= r1; row++) {
		for (int col = c0; col <= c1; col++) {
			const int h = row * map.hex_cols + MapMath::posmod(col, map.hex_cols);
			const int holder = owner[h];
			if (holder != 0 && holder != u->side && at_war(holder, u->side) &&
					map.distance(map.hex_center(h), u->position) < take_km) {
				out.push_back(h);
			}
		}
	}
}

Array WarField::captures(const PackedByteArray &owner, double take_km, double blocked_km) const {
	const int count = (int)units.size();
	const uint8_t *owners = owner.ptr();
	struct Taken {
		int unit;
		std::vector<int> hexes;
	};
	std::vector<std::vector<Taken>> found(parts_of(count, GRAIN));
	in_parallel(count, GRAIN, [&](int begin, int end, int part) {
		std::vector<int> hexes;
		for (int i = begin; i < end; i++) {
			const UnitData *u = units[i].ptr();
			if (!u->alive || !u->captures || !is_warring(u->side) || u->at_sea()) {
				continue;
			}
			bool blocked = false;
			for (const int j : foes_of(u)) {
				const UnitData *q = scanned[j].ptr();
				if (q->alive && q->mobile && q->fights() && map.distance_squared(q->position, u->position) < blocked_km * blocked_km) {
					blocked = true;
					break;
				}
			}
			if (blocked) {
				continue;
			}
			hexes.clear();
			hexes_to_take(u, owners, take_km, hexes);
			if (!hexes.empty()) {
				found[part].push_back({ i, hexes });
			}
		}
	});
	Array out;
	for (const std::vector<Taken> &list : found) {
		for (const Taken &one : list) {
			PackedInt32Array hexes;
			hexes.resize(one.hexes.size());
			std::copy(one.hexes.begin(), one.hexes.end(), hexes.ptrw());
			out.push_back(units[one.unit]);
			out.push_back(hexes);
		}
	}
	return out;
}

// ----------------------------------------------------------------

void WarField::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_map", "width_km", "hexes", "cells"), &WarField::set_map);
	ClassDB::bind_method(D_METHOD("set_units", "list"), &WarField::set_units);
	ClassDB::bind_method(D_METHOD("set_wars", "table", "countries"), &WarField::set_wars);
	ClassDB::bind_method(D_METHOD("set_cities", "at", "owner"), &WarField::set_cities);
	ClassDB::bind_method(D_METHOD("set_eyes", "sides", "at", "km"), &WarField::set_eyes);
	ClassDB::bind_method(D_METHOD("look_again", "factors", "city_km", "parked_km"), &WarField::look_again);
	ClassDB::bind_method(D_METHOD("sees", "side", "p"), &WarField::sees);
	ClassDB::bind_method(D_METHOD("update_visibility", "player", "owner"), &WarField::update_visibility);
	ClassDB::bind_method(D_METHOD("scan", "blocked_km", "margin_km"), &WarField::scan);
	ClassDB::bind_method(D_METHOD("in_contact"), &WarField::in_contact);
	ClassDB::bind_method(D_METHOD("is_in_contact", "u"), &WarField::is_in_contact);
	ClassDB::bind_method(D_METHOD("foes_near", "u"), &WarField::foes_near);
	ClassDB::bind_method(D_METHOD("threats", "u", "km"), &WarField::threats);
	ClassDB::bind_method(D_METHOD("pack_contacts"), &WarField::pack_contacts);
	ClassDB::bind_method(D_METHOD("unpack_contacts", "data"), &WarField::unpack_contacts);
	ClassDB::bind_method(D_METHOD("set_rules", "data", "terrain"), &WarField::set_rules);
	ClassDB::bind_method(D_METHOD("set_ways", "ways"), &WarField::set_ways);
	ClassDB::bind_method(D_METHOD("straight_hours", "a", "b", "open", "limits"), &WarField::straight_hours);
	ClassDB::bind_method(D_METHOD("shape_route", "u", "points", "sea", "speeds", "open", "limits", "spur_km"), &WarField::shape_route);
	ClassDB::bind_method(D_METHOD("hours_left", "u"), &WarField::hours_left);
	ClassDB::bind_method(D_METHOD("count_units", "side"), &WarField::count_units);
	ClassDB::bind_method(D_METHOD("men_under_arms", "side"), &WarField::men_under_arms);
	ClassDB::bind_method(D_METHOD("army_upkeep", "side", "by_kind", "land", "air_level", "sea"), &WarField::army_upkeep);
	ClassDB::bind_method(D_METHOD("set_flying", "data"), &WarField::set_flying);
	ClassDB::bind_method(D_METHOD("fly_on", "first", "hours", "player", "owner"), &WarField::fly_on);
	ClassDB::bind_method(D_METHOD("next_fight", "first", "hours", "owner"), &WarField::next_fight);
	ClassDB::bind_method(D_METHOD("fight_foe", "u", "hours", "owner"), &WarField::fight_foe);
	ClassDB::bind_method(D_METHOD("fighting_place", "u", "foe"), &WarField::place_to_fight);
	ClassDB::bind_method(D_METHOD("scramblers", "player", "owner"), &WarField::scramblers);
	ClassDB::bind_method(D_METHOD("flying_count"), &WarField::flying_count);
	ClassDB::bind_method(D_METHOD("set_thinking", "data"), &WarField::set_thinking);
	ClassDB::bind_method(D_METHOD("gather", "side", "owner"), &WarField::gather);
	ClassDB::bind_method(D_METHOD("thinkers", "side", "player", "now"), &WarField::thinkers);
	ClassDB::bind_method(D_METHOD("invader_near", "u"), &WarField::invader_near);
	ClassDB::bind_method(D_METHOD("foe_near", "p", "km"), &WarField::foe_near);
	ClassDB::bind_method(D_METHOD("is_safe", "p", "km"), &WarField::is_safe);
	ClassDB::bind_method(D_METHOD("known_foes", "visible"), &WarField::known_foes);
	ClassDB::bind_method(D_METHOD("helpers", "u", "wanted", "player"), &WarField::helpers);
	ClassDB::bind_method(D_METHOD("chasers", "player", "now", "straight_km"), &WarField::chasers);
	ClassDB::bind_method(D_METHOD("march", "hours", "now"), &WarField::march);
	ClassDB::bind_method(D_METHOD("march_one", "u", "hours", "now"), &WarField::march_one);
	ClassDB::bind_method(D_METHOD("speed_to_next", "u", "now"), &WarField::speed_to_next);
	ClassDB::bind_method(D_METHOD("in_battle", "u", "now"), &WarField::in_battle);
	BIND_ENUM_CONSTANT(NOTHING);
	BIND_ENUM_CONSTANT(BOARDS_SHIP);
	BIND_ENUM_CONSTANT(ARRIVED);
	ClassDB::bind_method(D_METHOD("fire", "dt", "now", "player", "dice", "effects"), &WarField::fire);
	ClassDB::bind_method(D_METHOD("hit", "u", "amount", "by", "now"), &WarField::hit);
	ClassDB::bind_method(D_METHOD("take_results"), &WarField::take_results);
	ClassDB::bind_static_method("WarField", D_METHOD("against", "u", "target"), &WarField::against);
	ClassDB::bind_method(D_METHOD("cover", "u"), &WarField::cover);
	ClassDB::bind_method(D_METHOD("take_dead"), &WarField::take_dead);
	ClassDB::bind_method(D_METHOD("by_id", "id"), &WarField::by_id);
	ClassDB::bind_method(D_METHOD("aircraft"), &WarField::aircraft);
	ClassDB::bind_method(D_METHOD("needing_supply"), &WarField::needing_supply);
	ClassDB::bind_method(D_METHOD("troop_hexes", "side"), &WarField::troop_hexes);
	ClassDB::bind_method(D_METHOD("fort_positions", "side"), &WarField::fort_positions);
	ClassDB::bind_method(D_METHOD("installations_at", "hex", "except_side"), &WarField::installations_at);
	ClassDB::bind_method(D_METHOD("tally", "side"), &WarField::tally);
	ClassDB::bind_method(D_METHOD("readiness", "side"), &WarField::readiness);
	ClassDB::bind_method(D_METHOD("set_cheats", "unhurt", "see_all"), &WarField::set_cheats);
	ClassDB::bind_method(D_METHOD("count_by_area", "area_of_hex", "areas", "player"), &WarField::count_by_area);
	ClassDB::bind_method(D_METHOD("divide", "points", "count"), &WarField::divide);
	ClassDB::bind_method(D_METHOD("spread", "places", "count", "from", "weights"), &WarField::spread);
	ClassDB::bind_method(D_METHOD("nearest_units", "list", "posts", "count", "fit"), &WarField::nearest_units);
	ClassDB::bind_method(D_METHOD("nearest_coast", "land", "reach"), &WarField::nearest_coast);
	ClassDB::bind_method(D_METHOD("nearest_point", "points", "from", "limit"), &WarField::nearest_point);
	ClassDB::bind_method(D_METHOD("open_place", "places", "weights", "homes", "own", "from"), &WarField::open_place);
	ClassDB::bind_method(D_METHOD("mini_map", "size", "player", "now"), &WarField::mini_map);
	ClassDB::bind_method(D_METHOD("sight_circles", "side", "factor", "city_km", "parked_km"), &WarField::sight_circles);
	ClassDB::bind_method(D_METHOD("set_in_air", "list"), &WarField::set_in_air);
	ClassDB::bind_method(D_METHOD("air_foe", "u", "reach"), &WarField::air_foe);
	ClassDB::bind_method(D_METHOD("nearest_aircraft", "side", "from", "around", "km", "owner"), &WarField::nearest_aircraft);
	ClassDB::bind_method(D_METHOD("flak"), &WarField::flak);
	ClassDB::bind_method(D_METHOD("pick_aircraft", "u"), &WarField::pick_aircraft);
	ClassDB::bind_method(D_METHOD("km_inside", "a", "b", "centre", "r"), &WarField::km_inside);
	ClassDB::bind_method(D_METHOD("enemies_below", "side", "p", "km"), &WarField::enemies_below);
	ClassDB::bind_method(D_METHOD("bomb_target", "side", "base", "km", "now", "attack", "owner"), &WarField::bomb_target);
	ClassDB::bind_method(D_METHOD("troops_within", "side", "p", "km", "enemies_too"), &WarField::troops_within);
	ClassDB::bind_method(D_METHOD("pack_shells"), &WarField::pack_shells);
	ClassDB::bind_method(D_METHOD("unpack_shells", "list"), &WarField::unpack_shells);
	ClassDB::bind_method(D_METHOD("pick_target", "u"), &WarField::pick_target);
	ClassDB::bind_method(D_METHOD("resting", "now", "quiet"), &WarField::resting);
	ClassDB::bind_method(D_METHOD("captures", "owner", "take_km", "blocked_km"), &WarField::captures);
}

} // namespace empire
