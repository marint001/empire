// WarField: everything that has to be worked out for all units of the world
// many times a second: who sees what, which enemies are near each other, who
// can fire at whom, which land is taken; and it marches and fires. It goes through the units on all CPU
// cores (see parallel.h) and never needs a script to do so.
//
// Army owns it (Army.field). It holds the same Unit objects as Army.units; the
// numbers it reads and writes are in UnitData.
//
// How it stays fast with 30,000 units: things are sorted into squares of 40 km
// first, and each unit only looks into the squares around it.
#pragma once

#include "map_math.h"
#include "open_costs.h"
#include "squares.h"
#include "unit_data.h"

#include <godot_cpp/classes/random_number_generator.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>

#include <vector>

namespace empire {

class WarField : public godot::RefCounted {
	GDCLASS(WarField, godot::RefCounted)

public:
	typedef std::vector<godot::Ref<UnitData>> Units;
	struct WayPoint {
		godot::Vector2 at;
		float speed;
		uint8_t sea;
	};

private:
	static constexpr double SQUARE_KM = 40.0;
	// Those who see further than this would be in too many squares.
	static constexpr double WIDE_KM = 90.0;
	// Nothing on the ground gets further than this between two scans.
	static constexpr double SCAN_MARGIN_KM = 10.0;
	// Units one thread takes at a time.
	static constexpr int GRAIN = 512;

	MapMath map;
	int square_cols = 128;
	Units units;

	// at_war[a * countries + b], and whether a country is in any war.
	int countries = 0;
	std::vector<uint8_t> war_table;
	std::vector<uint8_t> warring;

	// From data/units.json (see Army.setup).
	struct Rules {
		double ship_kmh = 1.0, loading_hours = 0.0, in_battle_speed = 1.0;
		double dug_in = 1.0, retreating = 1.0, fort_cover = 1.0, fort_cover_km = 0.0;
	} rules;
	std::vector<uint8_t> terrain; // of each movement cell
	std::vector<double> terrain_speed, terrain_cover; // of each kind of terrain
	std::vector<uint8_t> rails; // 1 for movement cells with a railway

	std::vector<godot::Vector2> city_at;
	std::vector<int> city_owner;
	std::vector<std::vector<int>> cities_of; // country -> its cities
	std::vector<godot::Vector2> eyes_at; // places that spies watch
	std::vector<int> eyes_side;
	double eyes_km = 0.0;

	// What each country sees with.
	struct Sensor {
		godot::Vector2 at;
		double km;
	};
	struct Sight {
		bool ready = false;
		std::vector<Sensor> sensors;
		// By squares; those who see far by squares that are WIDE times as large.
		Squares squares, wide;
		// What its towns see: they stay where they are, so this is made only when
		// a town changes hands.
		const Sight *towns = nullptr;
		int version = -1;
		double km = 0.0;
	};
	std::vector<Sight> sights, town_sights;
	int cities_version = 0;
	Sight blind;
	std::vector<double> sight_factor;
	double city_sight_km = 0.0, parked_sight_km = 0.0;

	// The units at the last scan, and for each the enemies near it. Every part
	// of the work has a list of its own; foes[i] says where in it.
	struct Foes {
		int part = 0, start = 0, count = 0;
	};
	Units scanned;
	std::vector<Foes> foes;
	std::vector<std::vector<int>> foe_lists;
	std::vector<int> contact;
	std::vector<int> forts;
	// Those at war and on the ground, by square, for shells that come down.
	Squares targets;

	struct Shell {
		int64_t side;
		godot::Vector2 at;
		double lands, power, radius;
		godot::Ref<UnitData> by;
	};
	std::vector<Shell> shells;
	Units in_air; // aircraft in flight at the last tick
	Units wings; // all aircraft, while they move
	size_t next_wing = 0, next_fighter = 0;
	struct Air {
		double beaten = 0.0, loaded = 0.0, fit = 0.0, engage_km = 0.0, dogfight_km = 0.0, keep_away = 0.0, turn = 0.0, chase_km = 0.0, reserve = 0.0, radius_share = 0.0;
		int most_on_one = 0;
	} air;
	godot::Vector2 fighting_place(const UnitData *u, const UnitData *foe) const;
	bool fly(UnitData *u, double hours, int player, const godot::PackedByteArray &owner);
	const UnitData *nearest_flyer(int side, const godot::Vector2 &from, const godot::Vector2 &around, double km, const uint8_t *owners) const;
	// What happened since take_results(): men lost by each country, and units
	// destroyed (and by whom).
	bool anything_lost = false;
	std::vector<double> men_lost;
	// Sandbox mode (see Cheats): countries whose units cannot be hurt, and
	// whether the player sees every unit of the world.
	std::vector<uint8_t> unhurt;
	bool see_all = false;
	std::vector<std::pair<godot::Ref<UnitData>, godot::Ref<UnitData>>> destroyed;

	// The numbers of ArmyAI, and what the country whose generals are thinking
	// knows about the enemy's field units (see gather).
	struct Thinking {
		double fit = 0.0, fall_back_below = 0.0, call_strength = 0.0, call_ammo = 0.0, threat_km = 0.0;
		double near_post_km = 0.0, near_home_km = 0.0, chase_km = 0.0, pursue_km = 0.0, wait_after = 0.0;
		double backup_km = 0.0, reserve_km = 0.0, day = 288.0;
	} thinking;
	struct Foe {
		godot::Ref<UnitData> unit;
		godot::Vector2 at;
		bool inside, seen; // on the country's own land; in its sight
	};
	struct Known {
		int side = 0;
		std::vector<Foe> foes;
		// Those in sight, by squares.
		int cols = 0, rows = 0;
		double square_km = 1.0;
		std::vector<std::vector<int>> cells;
	} known;

	// (False for countries it does not know.)
	bool at_war(int64_t a, int64_t b) const {
		return (uint64_t)a < (uint64_t)countries && (uint64_t)b < (uint64_t)countries && war_table[a * countries + b] == 1;
	}
	// The table says 1 for a war, 2 for an ally in the same war who lets troops through.
	bool may_enter(int64_t a, int64_t b) const {
		return (uint64_t)a < (uint64_t)countries && (uint64_t)b < (uint64_t)countries && war_table[a * countries + b] != 0;
	}
	bool knows(int64_t side) const { return (uint64_t)side < (uint64_t)countries; }
	static constexpr int WIDE = 4;
	int64_t wide_square(int col, int row) const { return (int64_t)row * square_cols + MapMath::posmod(col, square_cols / WIDE); }
	int64_t square_of(int col, int row) const { return (int64_t)row * square_cols + MapMath::posmod(col, square_cols); }
	int64_t square_of(const godot::Vector2 &p) const {
		return square_of((int)std::floor(p.x / SQUARE_KM), (int)std::floor(p.y / SQUARE_KM));
	}
	Squares::List foes_of(const UnitData *u) const;
	void build_sight(int side, const std::vector<int> &members);
	void sort_sensors(Sight &sight) const;
	bool sensed(const Sight &sight, const godot::Vector2 &p) const;
	bool in_sight(const Sight &sight, const godot::Vector2 &p) const;
	// Worked out now if it was not yet. (Nothing for countries it does not know.)
	const Sight &sight_of(int64_t side);
	// The same without working anything out, for use on several threads.
	const Sight &known_sight(int64_t side) const { return knows(side) ? sights[side] : blind; }
	bool is_warring(int64_t side) const { return knows(side) && warring[side]; }
	void sort_targets();
	double line_hours(const godot::Vector2 &a, const godot::Vector2 &b, const OpenCosts &cost, int from_cell, int to_cell) const;
	template <typename Use>
	void seen_foes(const godot::Vector2 &p, double km, const Use &use) const;
	int invader(const godot::Vector2 &home) const;
	bool has_threats(const UnitData *u) const;
	bool has_to_think(const UnitData *u, int player, double now) const;
	bool needs_chasing(const UnitData *u, int player, double now, double straight_km) const;
	bool held_up(const UnitData *u, double now) const;
	double speed_of(const UnitData *u, double now) const;
	void burn_fuel(UnitData *u, double km) const;
	int march_unit(UnitData *u, double hours, double now) const;
	UnitData *find_target(const UnitData *u) const;
	double cover_of(const UnitData *u) const;
	bool near_own_fort(const UnitData *u) const;
	void damage(UnitData *u, double amount, const godot::Ref<UnitData> &by, double now);
	bool spotted(int side, const UnitData *q, const uint8_t *owners) const;
	const UnitData *flak_target(const UnitData *u, double &hours) const;
	template <typename Accept>
	void on_ground(const godot::Vector2 &p, double km, std::vector<int> &out, const Accept &accept) const;
	void hexes_to_take(const UnitData *u, const uint8_t *owner, double take_km, std::vector<int> &out) const;

protected:
	static void _bind_methods();

public:
	// For the other classes of this library: the list of units (`version`
	// changes whenever the list does) and the map.
	const Units &all_units() const { return units; }
	int64_t version = 0;
	const MapMath &map_math() const { return map; }

	// --- what it has to know (see Army.sync)
	void set_map(double width_km, const godot::Dictionary &hexes, const godot::Dictionary &cells);
	void set_units(const godot::Array &list);
	void set_wars(const godot::PackedByteArray &table, int p_countries);
	void set_cheats(const godot::PackedByteArray &p_unhurt, bool p_see_all);
	void set_cities(const godot::PackedVector2Array &at, const godot::PackedInt32Array &owner);
	// What spies watch: whose they are, and where.
	void set_eyes(const godot::PackedInt32Array &sides, const godot::PackedVector2Array &at, double km);

	void set_rules(const godot::Dictionary &data, const godot::PackedByteArray &p_terrain);
	// `ways`: RoadNetwork.ways.
	void set_ways(const godot::PackedInt32Array &ways);

	// --- the generals (see ArmyAI)
	void set_thinking(const godot::Dictionary &data);
	// Look up the enemy's field units for a country. The next ones use it.
	void gather(int side, const godot::PackedByteArray &owner);
	// Its units with something to decide now, in the order of all units.
	godot::Array thinkers(int side, int player, double now);
	// The nearest enemy in sight that has come too close to the unit's post.
	godot::Ref<UnitData> invader_near(const godot::Ref<UnitData> &u) const;
	// The nearest enemy in sight nearer than `km`.
	godot::Ref<UnitData> foe_near(const godot::Vector2 &p, double km) const;
	// No enemy that fights is in sight within `km`.
	bool is_safe(const godot::Vector2 &p, double km) const;
	// Those the player can see, or else those that are not beaten and running.
	godot::Array known_foes(bool visible) const;
	godot::Array helpers(const godot::Ref<UnitData> &u, int wanted, int player);

	// --- marching
	enum MarchEvent { NOTHING, BOARDS_SHIP, ARRIVED };
	// Units with a target for which a script has something to decide now (see
	// Army._chase). Most just march on, or stand and fire.
	godot::Array chasers(int player, double now, double straight_km) const;
	// All units march for some game hours. Returns [unit, MarchEvent, unit...].
	godot::Array march(double hours, double now);
	// The same for one unit.
	int march_one(const godot::Ref<UnitData> &u, double hours, double now) const;
	// Its speed right now in km/h, on its way to the next point of its route.
	double speed_to_next(const godot::Ref<UnitData> &u, double now) const;
	// Is it held up by a fight?
	bool in_battle(const godot::Ref<UnitData> &u, double now) const;

	// Hours to march straight from a to b over open land (INF: it cannot).
	double straight_hours(const godot::Vector2 &a, const godot::Vector2 &b, const godot::PackedFloat32Array &open, const godot::Array &limits) const;
	// Give a unit this route, without its zigzags and spurs.
	void shape_route(const godot::Ref<UnitData> &u, const godot::PackedVector2Array &points, const godot::PackedByteArray &sea,
			const godot::PackedFloat32Array &speeds, const godot::PackedFloat32Array &open, const godot::Array &limits, double spur_km) const;
	double hours_left(const godot::Ref<UnitData> &u) const;

	// --- what an army costs
	int count_units(int side) const;
	double men_under_arms(int side) const;
	// `by_kind`: what a unit of each kind costs. The others: how many times that
	// on the alert level of the ground, air and sea forces.
	double army_upkeep(int side, const godot::Dictionary &by_kind, double land, double air_level, double sea) const;

	// --- sight
	// Work out what every country sees now. It stays like that until next time.
	// `factors`: how many times further than in 1900 each country sees.
	void look_again(const godot::PackedFloat64Array &factors, double city_km, double parked_km);
	bool sees(int side, const godot::Vector2 &p);
	// Which units of other countries does the player see now? Returns enemy
	// units that were never seen before.
	godot::Array update_visibility(int player, const godot::PackedByteArray &owner);

	// --- contacts, once a sim second
	void scan(double blocked_km, double margin_km);
	godot::Array in_contact() const;
	bool is_in_contact(const godot::Ref<UnitData> &u) const;
	godot::Array foes_near(const godot::Ref<UnitData> &u) const;
	godot::Array threats(const godot::Ref<UnitData> &u, double km);
	// For saved games: the contacts as numbers of units, and back.
	godot::PackedInt64Array pack_contacts() const;
	void unpack_contacts(const godot::PackedInt64Array &data);

	// --- firing
	// `dt` sim seconds pass: units in contact fire, shells come down. Things to
	// draw are added to `effects` (see Combat.effects).
	void fire(double dt, double now, int player, const godot::Ref<godot::RandomNumberGenerator> &dice, godot::Array effects);
	godot::Ref<UnitData> pick_target(const godot::Ref<UnitData> &u);
	// Take strength off a unit, after its cover.
	void hit(const godot::Ref<UnitData> &u, double amount, const godot::Ref<UnitData> &by, double now);
	// What came of it since last time: [countries, men they lost, units
	// destroyed: unit, by whom (or null), unit...]. Empty if nothing.
	godot::Array take_results();
	// How well a unit's weapons work on another one (see Combat).
	static double against(const godot::Ref<UnitData> &u, const godot::Ref<UnitData> &target);
	// What is left of the damage a unit takes where it stands: the land, trenches, a fort.
	double cover(const godot::Ref<UnitData> &u) const;
	// For saved games: the shells in the air.
	godot::Array pack_shells() const;
	void unpack_shells(const godot::Array &list);

	// --- repair and capture, once a sim second
	// Hurt units that were not hit for a while: [unit, km to a depot, unit, km...]
	godot::Array resting(double now, double quiet) const;
	// Land that units take: [unit, its hexes, unit, its hexes...]
	godot::Array captures(const godot::PackedByteArray &owner, double take_km, double blocked_km) const;

	// --- lists (war_field_searches.cpp)
	// Take destroyed units off the list. Returns their places in it.
	godot::PackedInt32Array take_dead();
	godot::Ref<UnitData> by_id(int64_t id) const;
	godot::Array aircraft() const;
	// Units that are not full of ammunition and fuel, or away to get some.
	godot::Array needing_supply() const;
	godot::PackedInt32Array troop_hexes(int side) const;
	godot::PackedVector2Array fort_positions(int side) const;
	// Forts, balloon posts and other fixed units on a hex, but not of one country.
	godot::Array installations_at(int hex, int except_side) const;

	// --- for the windows and the fog of war
	// The field units of a country, by kind: [one of them, how many, ...]
	godot::Array tally(int side) const;
	// How many of its field units wait in reserve, and how many are on orders
	// of the player.
	godot::PackedInt32Array readiness(int side) const;
	// Field units in each area of the map (see Theaters): for each area two
	// numbers, the player's units and the enemies the player can see.
	godot::PackedInt32Array count_by_area(const godot::PackedInt32Array &area_of_hex, int areas, int player) const;
	// Points in `count` groups of about the same size that each lie together:
	// the number of its group for each point (see Theaters).
	// For the generals (scripts/units/alerts.gd and army_ai.gd). `spread`: places to guard,
	// evenly or closer together where the weight is higher. `nearest_units`: for each post in
	// turn (going round when there are more units than posts) the nearest unit of the list that
	// is still free, as its number; those weaker than `fit` count as 1,000 km further away.
	// `nearest_point`: the number of the nearest point within `limit` km, or -1. `open_place`:
	// the place that the other guards leave most open, but not far from `from`.
	godot::PackedVector2Array spread(const godot::PackedVector2Array &places, int count, const godot::Vector2 &from, const godot::PackedFloat32Array &weights) const;
	godot::PackedInt32Array nearest_units(const godot::Array &list, const godot::PackedVector2Array &posts, int count, double fit) const;
	// For every hex at sea the land hex nearest to it within `reach` km (-1: none,
	// or it is land). See Waters.
	godot::PackedInt32Array nearest_coast(const godot::PackedByteArray &land, double reach) const;
	int nearest_point(const godot::PackedVector2Array &points, const godot::Vector2 &from, double limit) const;
	int open_place(const godot::PackedVector2Array &places, const godot::PackedFloat32Array &weights, const godot::PackedVector2Array &homes, int own, const godot::Vector2 &from) const;
	godot::PackedInt32Array divide(const godot::PackedVector2Array &points, int count) const;
	// The units as a small picture of the world, one dot each: the player's in
	// blue, enemies in red, others in grey, and yellow where there is fighting.
	godot::PackedByteArray mini_map(const godot::Vector2i &size, int player, double now) const;
	// What a country sees now, as circles for FogSensors: 8 numbers each, as
	// RenderingServer.multimesh_set_buffer wants them. Circles over the join of
	// the map come twice. `factor`: how many times further than in 1900.
	godot::PackedFloat32Array sight_circles(int side, double factor, double city_km, double parked_km) const;

	// --- in the air
	void set_in_air(const godot::Array &list);
	void set_flying(const godot::Dictionary &data);
	// All aircraft fly on for some game hours, one after another. Stops at each
	// one that the script has to deal with and returns it (then call it again,
	// with `first` false), and returns null at the end.
	godot::Ref<UnitData> fly_on(bool first, double hours, int player, const godot::PackedByteArray &owner);
	// The next aircraft in the air with an enemy in reach (null: none).
	godot::Ref<UnitData> next_fight(bool first, double hours, const godot::PackedByteArray &owner);
	godot::Ref<UnitData> fight_foe(const godot::Ref<UnitData> &u, double hours, const godot::PackedByteArray &owner) const;
	// Fighters standing ready that could go after an enemy aircraft now.
	godot::Array scramblers(int player, const godot::PackedByteArray &owner);
	godot::Vector2 place_to_fight(const godot::Ref<UnitData> &u, const godot::Ref<UnitData> &foe) const;
	int flying_count() const { return (int)in_air.size(); }
	// Whom an aircraft can fire at within `reach` km: rather its target than others.
	godot::Ref<UnitData> air_foe(const godot::Ref<UnitData> &u, double reach) const;
	// The enemy aircraft nearest to `from` that a country knows of, within `km`
	// of `around`.
	godot::Ref<UnitData> nearest_aircraft(int side, const godot::Vector2 &from, const godot::Vector2 &around, double km,
			const godot::PackedByteArray &owner);
	// Air-defence units with an enemy aircraft in their sky, and which one each
	// fires at: [aircraft, hours it was within reach during this tick] or [].
	godot::Array flak() const;
	godot::Array pick_aircraft(const godot::Ref<UnitData> &u) const;
	double km_inside(const godot::Vector2 &a, const godot::Vector2 &b, const godot::Vector2 &centre, double r) const;

	// --- what aircraft look for on the ground
	godot::Array enemies_below(int side, const godot::Vector2 &p, double km) const;
	// See AirForce._nearest_enemy.
	godot::Ref<UnitData> bomb_target(int side, const godot::Vector2 &base, double km, double now, bool attack,
			const godot::PackedByteArray &owner);
	// Where a country's troops are, and where it last saw those of its enemies.
	godot::PackedVector2Array troops_within(int side, const godot::Vector2 &p, double km, bool enemies_too) const;
};

} // namespace empire

VARIANT_ENUM_CAST(empire::WarField::MarchEvent);
