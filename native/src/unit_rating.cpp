#include "unit_rating.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>

using namespace godot;

namespace empire {

UnitRating::Group UnitRating::group_of(const UnitData *u) {
	if (u->range_air_km > 0.0) {
		return AIR_DEFENCE;
	}
	if (u->is_air) {
		return u->line_code == UnitData::FIGHTER ? FIGHTERS : u->line_code == UnitData::BOMBER ? BOMBERS : u->line_code == UnitData::RECON ? SCOUTS : NOBODY;
	}
	return u->fights() ? GROUND : NOBODY;
}

double UnitRating::full_power(const UnitData *u) const {
	switch (group_of(u)) {
		case GROUND: {
			const double firepower = u->damage_per_day + (u->damage_hard - u->damage_per_day) * armour;
			const double toughness = u->defence / (1.0 + (piercing - 1.0) * u->armour);
			return std::sqrt(firepower * toughness);
		}
		case AIR_DEFENCE:
			return std::sqrt(u->damage_air * u->range_air_km * u->defence);
		case FIGHTERS:
			return std::sqrt(u->damage_air * u->defence);
		case BOMBERS:
			return std::sqrt(u->bomb * u->defence);
		case SCOUTS:
			return std::sqrt(u->sight_km * u->speed_kmh);
		default:
			return 0.0;
	}
}

void UnitRating::look(const Ref<WarField> &field) {
	ERR_FAIL_COND(field.is_null());
	int count = 0;
	double armoured = 0.0, soft = 0.0, hard = 0.0;
	for (const Ref<UnitData> &u : field->all_units()) {
		if (u->alive && group_of(u.ptr()) == GROUND) {
			count++;
			armoured += u->armour;
			soft += u->damage_per_day;
			hard += u->damage_hard;
		}
	}
	armour = armoured / std::max(count, 1);
	piercing = std::clamp(hard / std::max(soft, 1.0), 0.05, 1.5);
	std::fill(std::begin(best), std::end(best), 0.0);
	for (const Ref<UnitData> &u : field->all_units()) {
		if (u->alive) {
			double &most = best[group_of(u.ptr())];
			most = std::max(most, full_power(u.ptr()));
		}
	}
}

int UnitRating::dots(const UnitData *u) const {
	const double most = best[group_of(u)];
	return most <= 0.0 ? 0 : std::clamp((int)std::floor(power(u) / most * MOST + 0.001) + 1, 1, MOST);
}

double UnitRating::ground_power(const Array &units) const {
	double sum = 0.0;
	for (int64_t i = 0; i < units.size(); i++) {
		const Ref<UnitData> u = units[i];
		if (u.is_valid() && group_of(u.ptr()) == GROUND) {
			sum += power(u.ptr());
		}
	}
	return sum;
}

void UnitRating::_bind_methods() {
	ClassDB::bind_method(D_METHOD("look", "field"), &UnitRating::look);
	ClassDB::bind_method(D_METHOD("group_of", "u"), &UnitRating::group_of_unit);
	ClassDB::bind_method(D_METHOD("power", "u"), &UnitRating::power_of_unit);
	ClassDB::bind_method(D_METHOD("dots", "u"), &UnitRating::dots_of_unit);
	ClassDB::bind_method(D_METHOD("ground_power", "units"), &UnitRating::ground_power);
}

} // namespace empire
