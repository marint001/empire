// The part of WarField that flies aircraft (see AirForce). Most of the time an
// aircraft just goes on: straight on to where it is going, or round and round
// over a place. That is done here; whenever something happens (it takes off,
// lands, drops its bombs, turns back, is lost) the script does it.
#include "parallel.h"
#include "war_field.h"

#include <algorithm>
#include <cmath>

using namespace godot;

namespace empire {

void WarField::set_flying(const Dictionary &data) {
	air.beaten = data["beaten"];
	air.loaded = data["loaded"];
	air.fit = data["fit"];
	air.engage_km = data["engage_km"];
	air.dogfight_km = data["dogfight_km"];
	air.keep_away = data["keep_away"];
	air.turn = data["turn"];
	air.chase_km = data["chase_km"];
	air.reserve = data["reserve"];
	air.radius_share = data["radius_share"];
	air.most_on_one = data["most_on_one"];
}

// Where a fighter flies to fight an aircraft. With missiles it keeps its
// distance, and slowly flies round the enemy, so that nobody comes near. With
// guns only it has to get close, and stays there.
Vector2 WarField::fighting_place(const UnitData *u, const UnitData *foe) const {
	Vector2 away = map.delta(foe->position, u->position);
	const double d = away.length();
	if (u->missile_km <= 0.0) {
		return d <= air.dogfight_km ? u->position : map.wrap(foe->position + away * (float)(air.dogfight_km / d));
	}
	const double keep = u->missile_km * air.keep_away;
	if (d < 0.1) {
		away = Vector2(u->id % 2 == 0 ? 1.0f : -1.0f, 0.0f);
	} else if (d < keep * 1.2) {
		away = away.rotated((float)air.turn);
	}
	return map.wrap(foe->position + away.normalized() * (float)keep);
}

Vector2 WarField::place_to_fight(const Ref<UnitData> &u, const Ref<UnitData> &foe) const {
	ERR_FAIL_COND_V(u.is_null() || foe.is_null(), Vector2());
	return fighting_place(u.ptr(), foe.ptr());
}

// CHANGE THIS TOGETHER WITH AirForce._fly. True: done. False: the script has to
// do it (then nothing has changed that it would not change in the same way).
bool WarField::fly(UnitData *u, double hours, int player, const PackedByteArray &owner) {
	const double km = u->speed_kmh * hours;
	if (!u->based || u->fuel - 100.0 * km / u->fuel_km <= 0.0) {
		return false;
	}
	if (!u->going_home) {
		const UnitData *q = u->target.ptr();
		switch (u->mission_code) {
			case UnitData::PATROL: {
				const int hex = map.hex_at(u->aim);
				const int holder = hex >= 0 ? owner[hex] : 0;
				if (holder > 0 && holder != u->side && !may_enter(u->side, holder)) {
					return false;
				}
			} break;
			case UnitData::STRIKE:
				if (q == nullptr || !q->alive || !at_war(u->side, q->side) || q->flying) {
					return false;
				}
				break;
			case UnitData::INTERCEPT:
				if (q == nullptr || !q->alive || !q->flying || !at_war(u->side, q->side)) {
					return false;
				}
				sight_of(u->side);
				if (!spotted((int)u->side, q, owner.ptr())) {
					return false;
				}
				break;
			default:
				return false;
		}
		if (u->strength < air.beaten || (u->line_code == UnitData::FIGHTER && u->ammo <= 0.0)) {
			return false;
		}
		// Just enough fuel to get back?
		if (u->fuel - 100.0 * km / u->fuel_km <= 100.0 * map.distance(u->position, u->base_at) / u->fuel_km + air.reserve) {
			u->going_home = true;
		}
	}
	Vector2 to = u->base_at;
	const UnitData *foe = nullptr; // the aircraft it is after
	if (!u->going_home) {
		if (u->mission_code == UnitData::STRIKE) {
			// The player's units only know where the enemy was last seen.
			const UnitData *q = u->target.ptr();
			u->aim = u->side != player || q->visible || !q->seen ? q->position : q->last_seen;
		} else if (u->mission_code == UnitData::INTERCEPT) {
			u->aim = u->target->position;
		}
		to = u->aim;
		if (u->mission_code == UnitData::PATROL && u->damage_air > 0.0 && u->line_code == UnitData::FIGHTER) {
			// Fighters on patrol go after what they see near their place.
			u->target = u->ammo > 0.0 ? nearest_aircraft((int)u->side, u->position, u->aim, std::max(air.chase_km, u->missile_km), owner) : Ref<UnitData>();
		}
		if (u->mission_code != UnitData::STRIKE && u->target.is_valid()) {
			foe = u->target.ptr();
			to = fighting_place(u, foe);
		}
	}
	const Vector2 way = map.delta(u->position, to);
	const double d = way.length();
	auto turn_to = [&](double x) {
		if (std::abs(x) > 0.3) {
			u->facing = x > 0.0 ? 1 : -1;
		}
	};
	const bool stays = !u->going_home && (foe != nullptr || u->mission_code == UnitData::PATROL);
	if (d <= km && !stays) {
		return false; // it is there
	}
	u->circling = !stays || d > km ? 0 : foe == nullptr ? 1 : u->missile_km > 0.0 ? 0 : 2;
	if (d <= km) {
		// It holds over the place, or fights there.
		if (foe != nullptr) {
			turn_to(map.delta(u->position, foe->position).x);
		}
		u->position = to;
		if (!u->path.is_empty()) {
			u->set_route(PackedVector2Array(), PackedByteArray(), PackedFloat32Array());
		}
	} else {
		turn_to(way.x);
		u->position = map.wrap(u->position + way / (float)d * (float)km);
		if (u->path.is_empty() || u->path[0] != to) {
			PackedVector2Array path;
			PackedByteArray sea;
			PackedFloat32Array speed;
			path.push_back(to);
			sea.push_back(0);
			speed.push_back(0.0f);
			u->set_route(path, sea, speed);
		}
	}
	u->fuel = std::max(0.0, u->fuel - 100.0 * km / u->fuel_km);
	return true;
}

Ref<UnitData> WarField::fly_on(bool first, double hours, int player, const PackedByteArray &owner) {
	if (first) {
		wings.clear();
		for (const Ref<UnitData> &u : units) {
			if (u->is_air) {
				wings.push_back(u);
			}
		}
		next_wing = 0;
	}
	while (next_wing < wings.size()) {
		const Ref<UnitData> &u = wings[next_wing++];
		if (!u->alive) {
			continue;
		}
		u->previous_position = u->position;
		if (u->flying ? !fly(u.ptr(), hours, player, owner) : u->mission_code != UnitData::NO_MISSION) {
			return u;
		}
	}
	// All have moved: those still in the air.
	in_air.clear();
	for (const Ref<UnitData> &u : wings) {
		if (u->flying && u->alive) {
			in_air.push_back(u);
		}
	}
	return Ref<UnitData>();
}

// Whom an aircraft fires at now: with missiles at any enemy it knows of within
// their reach, its target first; with guns at who is close. In one tick a
// fighter with guns gets at anything it can fly to in that time.
Ref<UnitData> WarField::fight_foe(const Ref<UnitData> &u, double hours, const PackedByteArray &owner) const {
	ERR_FAIL_COND_V(u.is_null(), Ref<UnitData>());
	if (u->missile_km > 0.0 && u->ammo > 0.0) {
		const UnitData *q = u->target.ptr();
		if (q != nullptr && q->alive && q->flying && at_war(q->side, u->side) && map.distance(q->position, u->position) <= u->missile_km &&
				spotted((int)u->side, q, owner.ptr())) {
			return u->target;
		}
		return Ref<UnitData>(nearest_flyer((int)u->side, u->position, u->position, u->missile_km, owner.ptr()));
	}
	const bool chases = u->line_code == UnitData::FIGHTER && !u->going_home && u->missile_km <= 0.0;
	return air_foe(u, air.engage_km + (chases ? u->speed_kmh * hours : 0.0));
}

Ref<UnitData> WarField::next_fight(bool first, double hours, const PackedByteArray &owner) {
	if (first) {
		next_fighter = 0;
	}
	while (next_fighter < in_air.size()) {
		const Ref<UnitData> &u = in_air[next_fighter++];
		// (Whoever has fired all missiles still has a gun.)
		if (u->damage_air <= 0.0 || !u->alive || (u->line_code == UnitData::FIGHTER && u->ammo <= 0.0 && u->missile_km <= 0.0)) {
			continue;
		}
		if (u->missile_km > 0.0) {
			sight_of(u->side); // (what it knows of)
		}
		if (fight_foe(u, hours, owner).is_valid()) {
			return u;
		}
	}
	return Ref<UnitData>();
}

Array WarField::scramblers(int player, const PackedByteArray &owner) {
	for (int side = 0; side < countries; side++) {
		if (is_warring(side)) {
			sight_of(side); // (worked out before the threads need it)
		}
	}
	const uint8_t *owners = owner.ptr();
	const int grain = 32, count = (int)wings.size();
	std::vector<uint8_t> wanted(count, 0);
	in_parallel(count, grain, [&](int begin, int end, int part) {
		for (int i = begin; i < end; i++) {
			const UnitData *u = wings[i].ptr();
			if (u->line_code != UnitData::FIGHTER || !u->alive || u->flying || u->mission_code != UnitData::NO_MISSION ||
					!is_warring(u->side) || u->strength < air.fit || u->fuel < air.loaded ||
					(u->ammo_days > 0.0 && u->ammo < air.loaded) || (u->side == player && u->stance != 1 && u->stance != 2)) {
				continue;
			}
			const UnitData *foe = nearest_flyer((int)u->side, u->position, u->base_at, u->fuel_km * air.radius_share, owners);
			if (foe == nullptr) {
				continue;
			}
			if (u->side == player && u->stance != 2) {
				const int hex = map.hex_at(foe->position);
				if (hex < 0 || owners[hex] != u->side) {
					continue;
				}
			}
			int after_it = 0;
			for (int k = 0; k < count; k++) {
				after_it += wings[k]->alive && wings[k]->mission_code == UnitData::INTERCEPT && wings[k]->target.ptr() == foe;
			}
			wanted[i] = after_it < air.most_on_one;
		}
	});
	Array out;
	for (int i = 0; i < count; i++) {
		if (wanted[i]) {
			out.push_back(wings[i]);
		}
	}
	return out;
}

} // namespace empire
