// WarField, part 2: searches through all units that scripts ask for: the
// aircraft's (see AirForce), and small ones that would be slow in a script.
#include "war_field.h"

#include "parallel.h"

#include <algorithm>

using namespace godot;

namespace empire {

// ---------------------------------------------------------------- lists

PackedInt32Array WarField::take_dead() {
	PackedInt32Array gone;
	Units left;
	for (int i = 0; i < (int)units.size(); i++) {
		if (!units[i]->alive) {
			gone.push_back(i);
		}
	}
	if (gone.is_empty()) {
		return gone;
	}
	left.reserve(units.size());
	for (const Ref<UnitData> &u : units) {
		if (u->alive) {
			left.push_back(u);
		}
	}
	units.swap(left);
	version++;
	return gone;
}

// (New units get higher numbers and stand at the end of the list, so nearly
// always the list is in order.)
Ref<UnitData> WarField::by_id(int64_t id) const {
	const auto place = std::lower_bound(units.begin(), units.end(), id,
			[](const Ref<UnitData> &u, int64_t number) { return u->id < number; });
	if (place != units.end() && (*place)->id == id) {
		return *place;
	}
	for (const Ref<UnitData> &u : units) {
		if (u->id == id) {
			return u;
		}
	}
	return Ref<UnitData>();
}

Array WarField::aircraft() const {
	Array out;
	for (const Ref<UnitData> &u : units) {
		if (u->is_air && u->alive) {
			out.push_back(u);
		}
	}
	return out;
}

Array WarField::needing_supply() const {
	Array out;
	for (const Ref<UnitData> &u : units) {
		if (u->alive && (u->ammo < 100.0 || u->fuel < 100.0 || u->resupplying)) {
			out.push_back(u);
		}
	}
	return out;
}

PackedInt32Array WarField::troop_hexes(int side) const {
	PackedInt32Array out;
	for (const Ref<UnitData> &u : units) {
		if (u->side == side && u->alive && u->mobile && !u->is_air) {
			out.push_back(map.hex_at(u->position));
		}
	}
	return out;
}

PackedVector2Array WarField::fort_positions(int side) const {
	PackedVector2Array out;
	for (const Ref<UnitData> &u : units) {
		if (u->side == side && u->is_fort && u->alive) {
			out.push_back(u->position);
		}
	}
	return out;
}

Array WarField::installations_at(int hex, int except_side) const {
	Array out;
	for (const Ref<UnitData> &u : units) {
		if (!u->mobile && u->alive && u->side != except_side && map.hex_at(u->position) == hex) {
			out.push_back(u);
		}
	}
	return out;
}

// ---------------------------------------------------------------- for the windows and the fog of war

Array WarField::tally(int side) const {
	std::vector<std::pair<const Ref<UnitData> *, int>> kinds;
	for (const Ref<UnitData> &u : units) {
		if (u->side != side || !u->mobile || !u->alive) {
			continue;
		}
		size_t k = 0;
		while (k < kinds.size() && (*kinds[k].first)->kind != u->kind) {
			k++;
		}
		if (k == kinds.size()) {
			kinds.push_back({ &u, 0 });
		}
		kinds[k].second++;
	}
	Array out;
	for (const auto &[u, count] : kinds) {
		out.push_back(*u);
		out.push_back(count);
	}
	return out;
}

PackedInt32Array WarField::readiness(int side) const {
	int reserve = 0, own_orders = 0;
	for (const Ref<UnitData> &u : units) {
		if (u->side == side && u->mobile && u->alive) {
			if (u->by_hand || u->player_order) {
				own_orders++;
			} else if (u->stance == 3) {
				reserve++;
			}
		}
	}
	PackedInt32Array out;
	out.push_back(reserve);
	out.push_back(own_orders);
	return out;
}

PackedFloat32Array WarField::sight_circles(int side, double factor, double city_km, double parked_km) const {
	std::vector<float> out;
	auto add = [&](const Vector2 &at, double km) {
		const float r = (float)(km * factor);
		auto circle = [&](float x) {
			const float one[8] = { r, 0, 0, x, 0, r, 0, at.y };
			out.insert(out.end(), one, one + 8);
		};
		circle(at.x);
		if (at.x - r < 0.0f) {
			circle(at.x + (float)map.width);
		} else if (at.x + r > map.width) {
			circle(at.x - (float)map.width);
		}
	};
	for (const Ref<UnitData> &u : units) {
		if (u->side == side && u->alive) {
			add(u->position, u->is_air && !u->flying ? parked_km : u->sight_km);
		}
	}
	for (size_t i = 0; i < city_at.size(); i++) {
		if (city_owner[i] == side) {
			add(city_at[i], city_km);
		}
	}
	PackedFloat32Array packed;
	packed.resize(out.size());
	std::copy(out.begin(), out.end(), packed.ptrw());
	return packed;
}

// ---------------------------------------------------------------- in the air

void WarField::set_in_air(const Array &list) {
	in_air.clear();
	for (int64_t i = 0; i < list.size(); i++) {
		const Ref<UnitData> u = list[i];
		ERR_CONTINUE(u.is_null());
		in_air.push_back(u);
	}
}

bool WarField::spotted(int side, const UnitData *q, const uint8_t *owners) const {
	const int hex = map.hex_at(q->position);
	return (hex >= 0 && owners[hex] == side) || in_sight(known_sight(side), q->position);
}

Ref<UnitData> WarField::air_foe(const Ref<UnitData> &u, double reach) const {
	ERR_FAIL_COND_V(u.is_null(), Ref<UnitData>());
	Ref<UnitData> best;
	double best_d = reach;
	for (const Ref<UnitData> &q : in_air) {
		if (!q->alive || q->side == u->side || !at_war(q->side, u->side)) {
			continue;
		}
		const bool wanted = q == u->target;
		const double d = map.distance(q->position, u->position) - (wanted ? reach : 0.0);
		if (d <= best_d && (!wanted || d <= 0.0)) {
			best_d = d;
			best = q;
		}
	}
	return best;
}

Ref<UnitData> WarField::nearest_aircraft(int side, const Vector2 &from, const Vector2 &around, double km, const PackedByteArray &owner) {
	sight_of(side);
	Ref<UnitData> best;
	double best_d = INFINITY;
	for (const Ref<UnitData> &q : in_air) {
		if (!q->flying || !q->alive || !at_war(q->side, side) || map.distance(q->position, around) > km) {
			continue;
		}
		const double d = map.distance(q->position, from);
		if (d < best_d && spotted(side, q.ptr(), owner.ptr())) {
			best_d = d;
			best = q;
		}
	}
	return best;
}

// How many km of the way from a to b lie within `r` km of a place.
double WarField::km_inside(const Vector2 &a, const Vector2 &b, const Vector2 &centre, double r) const {
	const Vector2 from = map.delta(centre, a);
	const Vector2 way = map.delta(a, b);
	const double km = way.length();
	if (km < 0.001) {
		return 0.0;
	}
	const Vector2 dir = way / (float)km;
	const double nearest = -(double)from.dot(dir); // km along the way where it is closest
	const double off = (from + dir * (float)nearest).length_squared();
	if (off >= r * r) {
		return 0.0;
	}
	const double half = std::sqrt(r * r - off);
	return std::max(0.0, std::min(km, nearest + half) - std::max(0.0, nearest - half));
}

// The aircraft that is longest within reach of a gun or missile site.
const UnitData *WarField::flak_target(const UnitData *u, double &hours) const {
	const UnitData *best = nullptr;
	hours = 0.0;
	for (const Ref<UnitData> &q : in_air) {
		if (!q->alive || !at_war(q->side, u->side)) {
			continue;
		}
		const double inside = km_inside(q->previous_position, q->position, u->position, u->range_air_km) / q->speed_kmh;
		if (inside > hours) {
			hours = inside;
			best = q.ptr();
		}
	}
	return best;
}

Array WarField::flak() const {
	const int count = (int)units.size();
	std::vector<std::vector<int>> found(parts_of(count, GRAIN));
	in_parallel(count, GRAIN, [&](int begin, int end, int part) {
		double hours = 0.0;
		for (int i = begin; i < end; i++) {
			const UnitData *u = units[i].ptr();
			if (u->range_air_km > 0.0 && u->alive && u->ammo > 0.0 && !u->at_sea() && flak_target(u, hours) != nullptr) {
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

Array WarField::pick_aircraft(const Ref<UnitData> &u) const {
	ERR_FAIL_COND_V(u.is_null(), Array());
	double hours = 0.0;
	const UnitData *foe = flak_target(u.ptr(), hours);
	Array out;
	if (foe != nullptr) {
		out.push_back(Ref<UnitData>(foe));
		out.push_back(hours);
	}
	return out;
}

// ---------------------------------------------------------------- what aircraft look for on the ground

// Units on the ground around a place, at the last scan, in the order of the
// list. `accept` decides about each one, where it is now.
template <typename Accept>
void WarField::on_ground(const Vector2 &p, double km, std::vector<int> &out, const Accept &accept) const {
	const double reach = km + SCAN_MARGIN_KM;
	out.clear();
	const int last_row = (int)std::floor((p.y + reach) / SQUARE_KM), last_col = (int)std::floor((p.x + reach) / SQUARE_KM);
	for (int row = (int)std::floor((p.y - reach) / SQUARE_KM); row <= last_row; row++) {
		for (int col = (int)std::floor((p.x - reach) / SQUARE_KM); col <= last_col; col++) {
			for (const int i : targets.find(square_of(col, row))) {
				if (accept(scanned[i].ptr())) {
					out.push_back(i);
				}
			}
		}
	}
	std::sort(out.begin(), out.end());
}

Array WarField::enemies_below(int side, const Vector2 &p, double km) const {
	std::vector<int> found;
	on_ground(p, km, found, [&](const UnitData *q) {
		return q->alive && !q->flying && at_war(q->side, side) && map.distance(q->position, p) < km;
	});
	Array out;
	for (const int i : found) {
		out.push_back(scanned[i]);
	}
	return out;
}

Ref<UnitData> WarField::bomb_target(int side, const Vector2 &base, double km, double now, bool attack, const PackedByteArray &owner) {
	const Sight &sight = sight_of(side);
	const uint8_t *owners = owner.ptr();
	Ref<UnitData> best;
	double best_score = INFINITY;
	std::vector<int> friends;
	for (const Ref<UnitData> &q : units) {
		if (!q->alive || q->is_air || q->is_balloon || !at_war(q->side, side) || q->at_sea()) {
			continue;
		}
		const double away = map.distance(q->position, base);
		if (away > km) {
			continue;
		}
		// Units in a fight count as nearer.
		const double score = away + (now - q->last_hit < 72.0 ? 0.0 : 200.0);
		if (score >= best_score || !in_sight(sight, q->position)) {
			continue;
		}
		if (!attack) {
			const int hex = map.hex_at(q->position);
			if (hex < 0 || owners[hex] != side) {
				on_ground(q->position, 25.0, friends, [&](const UnitData *v) {
					return v->side == side && v->fights() && map.distance(v->position, q->position) < 25.0;
				});
				if (friends.empty()) {
					continue;
				}
			}
		}
		best_score = score;
		best = q;
	}
	return best;
}

PackedVector2Array WarField::troops_within(int side, const Vector2 &p, double km, bool enemies_too) const {
	PackedVector2Array out;
	for (const Ref<UnitData> &q : units) {
		if (q->is_air || !q->alive || !q->mobile || map.distance(q->position, p) >= km) {
			continue;
		}
		if (q->side == side) {
			out.push_back(q->position);
		} else if (enemies_too && q->seen && at_war(q->side, side)) {
			out.push_back(q->last_seen);
		}
	}
	return out;
}

} // namespace empire
