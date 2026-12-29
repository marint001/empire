// UnitData: the numbers of a unit that the simulation reads all the time, kept
// in C++ so that WarField can go through thousands of units on every core.
// The script class Unit (scripts/units/unit.gd) builds on this one and adds
// the rest; in scripts both look the same: unit.position, unit.strength...
//
// To add a number: add a line to the list below. It is saved with the game by
// itself (see SaveGame), like the variables of Unit.
#pragma once

#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/vector2.hpp>

#include <limits>
#include <vector>

namespace empire {

// FIELD(kind of value in C++, the same for Godot, name, value of a new unit)
#define UNIT_FIELDS(FIELD) \
	/* Every unit has its own number. */ \
	FIELD(int64_t, INT, id, 0) \
	/* The country it belongs to. */ \
	FIELD(int64_t, INT, side, 0) \
	/* Where it is, in km, and where it was at the last marching tick. */ \
	FIELD(godot::Vector2, VECTOR2, position, godot::Vector2()) \
	FIELD(godot::Vector2, VECTOR2, previous_position, godot::Vector2()) \
	/* 0 to 100. */ \
	FIELD(double, FLOAT, strength, 100.0) \
	/* False once destroyed; Army then removes it. */ \
	FIELD(bool, BOOL, alive, true) \
	/* 1 when facing right (east), -1 when facing left, and when it last turned. */ \
	FIELD(int64_t, INT, facing, 1) \
	FIELD(double, FLOAT, faced_at, -1.0e9) \
	\
	/* --- from data/units.json */ \
	FIELD(bool, BOOL, mobile, false) \
	FIELD(double, FLOAT, speed_kmh, 0.0) \
	FIELD(double, FLOAT, sight_km, 0.0) \
	/* Combat numbers (0 for units that do not fight, such as balloons). */ \
	FIELD(double, FLOAT, range_km, 0.0) \
	FIELD(double, FLOAT, damage_per_day, 0.0) \
	/* The same against armour, how armoured it is itself (0 to 1), and what */ \
	/* the damage it takes is divided by. */ \
	FIELD(double, FLOAT, damage_hard, 0.0) \
	FIELD(double, FLOAT, armour, 0.0) \
	FIELD(double, FLOAT, defence, 1.0) \
	FIELD(double, FLOAT, fire_seconds, 0.0) \
	FIELD(double, FLOAT, splash_km, 0.0) \
	/* True for infantry and cavalry: they take enemy land they stand on. */ \
	FIELD(bool, BOOL, captures, false) \
	/* Days of steady fire its ammunition lasts (0: it needs none). */ \
	FIELD(double, FLOAT, ammo_days, 0.0) \
	/* How far a vehicle drives on a full tank (0: it needs no fuel). */ \
	FIELD(double, FLOAT, fuel_km, 0.0) \
	/* How many men it has (see Personnel). */ \
	FIELD(double, FLOAT, men, 0.0) \
	/* Aircraft: strength taken off another aircraft in an hour of fighting, */ \
	/* and strength taken off a ground target by one load of bombs. */ \
	FIELD(double, FLOAT, damage_air, 0.0) \
	FIELD(double, FLOAT, bomb, 0.0) \
	/* Air defence: how far around it aircraft are fired at (0: it cannot). */ \
	FIELD(double, FLOAT, range_air_km, 0.0) \
	/* Fighters: how far their missiles reach (0: they only have guns). */ \
	FIELD(double, FLOAT, missile_km, 0.0) \
	\
	/* --- state */ \
	/* Aircraft: in the air now? */ \
	FIELD(bool, BOOL, flying, false) \
	/* On its way back to its airfield; where it flies to; its airfield, and */ \
	/* whether that is still its own (see Unit.base). */ \
	FIELD(bool, BOOL, going_home, false) \
	/* Aircraft that stay about where they are: 0 no, 1 holding over a place, */ \
	/* 2 in a dogfight. They are drawn flying round (see UnitPainter). */ \
	FIELD(int64_t, INT, circling, 0) \
	FIELD(godot::Vector2, VECTOR2, aim, godot::Vector2()) \
	FIELD(godot::Vector2, VECTOR2, base_at, godot::Vector2()) \
	FIELD(bool, BOOL, based, false) \
	/* Percent of a full load. */ \
	FIELD(double, FLOAT, ammo, 100.0) \
	FIELD(double, FLOAT, fuel, 100.0) \
	/* Sim time of its last volley. */ \
	FIELD(double, FLOAT, last_fired, -1.0e9) \
	/* Sim seconds until the next volley. */ \
	FIELD(double, FLOAT, cooldown, 0.0) \
	/* Sim time (Army.time) when it was last hit. */ \
	FIELD(double, FLOAT, last_hit, -1.0e9) \
	/* Where the fight it is in caught it. While it is under fire near there */ \
	/* it moves only slowly (see Army.in_battle). */ \
	FIELD(godot::Vector2, VECTOR2, battle_at, godot::Vector2(INFINITY, INFINITY)) \
	/* Fell back badly hurt; it returns to its post once it is fit again. */ \
	FIELD(bool, BOOL, recovering, false) \
	/* Pulled back to fetch ammunition; then it returns to where it was. */ \
	FIELD(bool, BOOL, resupplying, false) \
	/* Sim time of its last route request while chasing a target. */ \
	FIELD(double, FLOAT, chase_requested, -1.0e9) \
	\
	/* --- its route. Change it with set_route() and next_point(): scripts get */ \
	/* a copy of these lists, so path.append() would change nothing. */ \
	/* The points still to travel through, in km; the last is the destination. */ \
	FIELD(godot::PackedVector2Array, PACKED_VECTOR2_ARRAY, path, godot::PackedVector2Array()) \
	/* One entry per point of `path`: 1 if the way to that point is by ship. */ \
	FIELD(godot::PackedByteArray, PACKED_BYTE_ARRAY, path_sea, godot::PackedByteArray()) \
	/* One entry per point of `path`: the speed in km/h if the way to that */ \
	/* point is along a road or railway, 0 across open land (or by ship). */ \
	FIELD(godot::PackedFloat32Array, PACKED_FLOAT32_ARRAY, path_speed, godot::PackedFloat32Array()) \
	/* Game hours left before the unit moves on (boarding a ship). */ \
	FIELD(double, FLOAT, wait_hours, 0.0) \
	/* True while a route is being worked out on a background thread. */ \
	FIELD(bool, BOOL, waiting_for_route, false) \
	\
	/* --- acting by itself (see ArmyAI) */ \
	/* One of Unit.Stance: 0 hold, 1 defend, 2 attack, 3 reserve. */ \
	FIELD(int64_t, INT, stance, 1) \
	/* True while it carries out an order of the player; the helper leaves it alone. */ \
	FIELD(bool, BOOL, player_order, false) \
	/* The player gave it an order or a stance: it ignores the alert level until */ \
	/* it is handed back (see Alerts). */ \
	FIELD(bool, BOOL, by_hand, false) \
	/* The unit's post: where it was placed at the start, or where the player */ \
	/* last sent it. It returns there when it has nothing else to do. */ \
	FIELD(godot::Vector2, VECTOR2, home, godot::Vector2()) \
	/* AI: keep pressing this attack until this sim time. */ \
	FIELD(double, FLOAT, push_until, 0.0) \
	/* Sim time when it last lost a target. (The generals use it so that units */ \
	/* do not change their minds all the time.) */ \
	FIELD(double, FLOAT, target_lost, -1.0e9) \
	/* Sim time from which it may call for backup again. */ \
	FIELD(double, FLOAT, next_call, 0.0) \
	\
	/* --- what the player knows about this unit (other countries' units) */ \
	/* One of the player's sensors can see it now. */ \
	FIELD(bool, BOOL, visible, false) \
	/* The player has seen it once; it is then shown faded where it was last. */ \
	FIELD(bool, BOOL, seen, false) \
	FIELD(godot::Vector2, VECTOR2, last_seen, godot::Vector2())

class UnitData : public godot::RefCounted {
	GDCLASS(UnitData, godot::RefCounted)

protected:
	static void _bind_methods();

public:
#define FIELD(m_type, m_variant, m_name, m_default) \
	m_type m_name = m_default; \
	m_type get_##m_name() const { return m_name; } \
	void set_##m_name(const m_type &p_value) { m_name = p_value; }
	UNIT_FIELDS(FIELD)
#undef FIELD

	// The kind, a key of "kinds" in data/units.json: "infantry", "fort"...
	godot::String kind;
	int kind_code = 0; // the same as a number
	static int kind_number(const godot::String &name);
	static int kind_count();
	bool is_fort = false;
	bool is_balloon = false;
	godot::String get_kind() const { return kind; }
	void set_kind(const godot::String &p_value);

	// "land", "air" or "sea".
	godot::String domain = "land";
	bool is_air = false, is_sea = false;
	godot::String get_domain() const { return domain; }
	void set_domain(const godot::String &p_value);

	// What sort of unit it is, whatever its model: "infantry", "cavalry",
	// "artillery", "tank" or "airdef" (the kind itself for forts and balloons).
	godot::String line;
	enum Line : uint8_t { TANK, INFANTRY, CAVALRY, ARTILLERY, FIGHTER, BOMBER, RECON, AIRDEF, OTHER };
	Line line_code = OTHER;
	godot::String get_line() const { return line; }
	void set_line(const godot::String &p_value);

	// Aircraft: "patrol", "strike", "intercept", "ferry" or "" (nothing to do).
	godot::String mission;
	enum Mission : uint8_t { NO_MISSION, PATROL, STRIKE, INTERCEPT, FERRY };
	Mission mission_code = NO_MISSION;
	godot::String get_mission() const { return mission; }
	void set_mission(const godot::String &p_value);

	// How it is drawn (see UnitArt), also as a number: every picture has one.
	godot::String picture;
	int picture_code = -1;
	godot::String get_picture() const { return picture; }
	void set_picture(const godot::String &p_value);
	// The picture with a number, and how many there are.
	static int picture_number(const godot::String &name);
	static godot::String picture_name(int code);
	static int picture_count();

	// The enemy unit it was ordered to attack, and the one it last fired at
	// (it keeps firing at it while it can), or null.
	godot::Ref<UnitData> target;
	godot::Ref<UnitData> get_target() const { return target; }
	void set_target(const godot::Ref<UnitData> &p_value) { target = p_value; }
	godot::Ref<UnitData> firing_at;
	godot::Ref<UnitData> get_firing_at() const { return firing_at; }
	void set_firing_at(const godot::Ref<UnitData> &p_value) { firing_at = p_value; }

	// The unit it covers after a call for backup, or null.
	godot::Ref<UnitData> helping;
	godot::Ref<UnitData> get_helping() const { return helping; }
	void set_helping(const godot::Ref<UnitData> &p_value) { helping = p_value; }

	// Its place in the list of the last scan of WarField.
	int32_t scan_slot = -1;
	// The stack UnitPainter drew it in, and in which frame; and the selection
	// it was last part of.
	int32_t drawn_stack = -1;
	uint32_t drawn_frame = 0;
	uint32_t chosen_in = 0;

	// Can it fire at all?
	bool fights() const { return damage_per_day > 0.0; }
	bool is_moving() const { return flying || !path.is_empty() || waiting_for_route; }
	// Aboard a ship (sailing, or boarding)?
	bool at_sea() const { return !path_sea.is_empty() && path_sea[0] == 1; }
	// Turn the picture to the east (1) or the west (-1), but not again within
	// three hours: with enemies on both sides it would flip all the time.
	void face(int64_t way, double now);
	// Take a new route (all three lists have the same length).
	void set_route(const godot::PackedVector2Array &points, const godot::PackedByteArray &sea,
			const godot::PackedFloat32Array &speeds);
	// The first point of the route is reached: on to the next.
	void next_point();
};

} // namespace empire
