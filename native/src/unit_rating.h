// UnitRating: the fighting power of units next to each other, as dots. What it
// all means is explained in scripts/units/rating.gd, which uses this class.
#pragma once

#include "war_field.h"

namespace empire {

class UnitRating : public godot::RefCounted {
	GDCLASS(UnitRating, godot::RefCounted)

	static constexpr int MOST = 4;

	// What an average ground unit is like: how armoured, and how well its
	// weapons work on armour.
	double armour = 0.0, piercing = 0.1;
	double best[6] = {}; // of each group, at full strength

	double full_power(const UnitData *u) const;

protected:
	static void _bind_methods();

public:
	// With whom a unit is compared (NOBODY if it does not fight).
	enum Group { NOBODY, GROUND, AIR_DEFENCE, FIGHTERS, BOMBERS, SCOUTS };
	static Group group_of(const UnitData *u);

	// Look at all units of the world.
	void look(const godot::Ref<WarField> &field);
	double power(const UnitData *u) const { return full_power(u) * u->strength / 100.0; }
	int dots(const UnitData *u) const;

	int group_of_unit(const godot::Ref<UnitData> &u) const { return group_of(u.ptr()); }
	double power_of_unit(const godot::Ref<UnitData> &u) const { return power(u.ptr()); }
	int dots_of_unit(const godot::Ref<UnitData> &u) const { return dots(u.ptr()); }
	// The power of all ground units in a list together.
	double ground_power(const godot::Array &units) const;
};

} // namespace empire
