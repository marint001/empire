// The part of WarField that helps the generals (see ArmyAI). Once a game hour a
// country's generals look at every unit, and nearly always there is nothing to
// decide. So this goes through all of them on every core and hands the script
// only those with a decision to make; the script then decides, one after another.
#include "parallel.h"
#include "war_field.h"

#include <algorithm>

using namespace godot;

namespace empire {

void WarField::set_thinking(const Dictionary &data) {
	thinking.fit = data["fit"];
	thinking.fall_back_below = data["fall_back_below"];
	thinking.call_strength = data["call_strength"];
	thinking.call_ammo = data["call_ammo"];
	thinking.threat_km = data["threat_km"];
	thinking.near_post_km = data["near_post_km"];
	thinking.near_home_km = data["near_home_km"];
	thinking.chase_km = data["chase_km"];
	thinking.pursue_km = data["pursue_km"];
	thinking.wait_after = data["wait_after"];
	thinking.backup_km = data["backup_km"];
	thinking.reserve_km = data["reserve_km"];
	thinking.day = data["day"];
}

// ---------------------------------------------------------------- the enemy

void WarField::gather(int side, const PackedByteArray &owner) {
	known.side = side;
	known.foes.clear();
	known.cells.clear();
	if (!is_warring(side)) {
		return;
	}
	for (const Ref<UnitData> &u : units) {
		if (u->alive && u->mobile && !u->is_air && at_war(u->side, side)) {
			known.foes.push_back(Foe{ u, u->position, false, false });
		}
	}
	const Sight &sight = sight_of(side);
	const uint8_t *owners = owner.ptr();
	in_parallel((int)known.foes.size(), GRAIN, [&](int begin, int end, int part) {
		for (int i = begin; i < end; i++) {
			Foe &foe = known.foes[i];
			const int hex = map.hex_at(foe.at);
			foe.inside = hex >= 0 && owners[hex] == side;
			foe.seen = in_sight(sight, foe.at);
		}
	});
	// By squares of a good 80 km. (Those that cannot be seen do not matter.)
	known.cols = std::max(1, (int)(map.width / 80.0));
	known.square_km = map.width / known.cols;
	double lowest = 0.0;
	for (const Foe &foe : known.foes) {
		lowest = std::max(lowest, (double)foe.at.y);
	}
	known.rows = (int)(lowest / known.square_km) + 1;
	known.cells.assign((size_t)known.cols * known.rows, {});
	for (int i = 0; i < (int)known.foes.size(); i++) {
		const Foe &foe = known.foes[i];
		if (foe.seen) {
			const int col = MapMath::posmod((int)std::floor(foe.at.x / known.square_km), known.cols);
			const int row = std::max(0, (int)(foe.at.y / known.square_km));
			known.cells[(size_t)row * known.cols + col].push_back(i);
		}
	}
}

// Calls use(number of the foe, distance) for every enemy in sight within `km`.
template <typename Use>
void WarField::seen_foes(const Vector2 &p, double km, const Use &use) const {
	if (known.cells.empty()) {
		return;
	}
	const int first_row = std::max(0, (int)std::floor((p.y - km) / known.square_km));
	const int last_row = std::min(known.rows - 1, (int)std::floor((p.y + km) / known.square_km));
	const int first_col = (int)std::floor((p.x - km) / known.square_km);
	const int last_col = std::min(first_col + known.cols - 1, (int)std::floor((p.x + km) / known.square_km));
	for (int row = first_row; row <= last_row; row++) {
		for (int col = first_col; col <= last_col; col++) {
			for (const int i : known.cells[(size_t)row * known.cols + MapMath::posmod(col, known.cols)]) {
				const double d = map.distance(known.foes[i].at, p);
				if (d < km) {
					use(i, d);
				}
			}
		}
	}
}

// The nearest enemy in sight that has come too close to a unit's post: on the
// country's own land from further away than outside it. -1: none.
int WarField::invader(const Vector2 &home) const {
	int best = -1;
	double best_d = 0.0;
	seen_foes(home, std::max(thinking.near_home_km, thinking.near_post_km), [&](int i, double d) {
		if ((d < thinking.near_post_km || (known.foes[i].inside && d < thinking.near_home_km)) &&
				(best < 0 || d < best_d || (d == best_d && i < best))) {
			best = i;
			best_d = d;
		}
	});
	return best;
}

Ref<UnitData> WarField::invader_near(const Ref<UnitData> &u) const {
	ERR_FAIL_COND_V(u.is_null(), Ref<UnitData>());
	const int i = invader(u->home);
	return i >= 0 ? known.foes[i].unit : Ref<UnitData>();
}

Ref<UnitData> WarField::foe_near(const Vector2 &p, double km) const {
	int best = -1;
	double best_d = km;
	seen_foes(p, km, [&](int i, double d) {
		if (d < best_d || (d == best_d && i < best)) {
			best = i;
			best_d = d;
		}
	});
	return best >= 0 ? known.foes[best].unit : Ref<UnitData>();
}

bool WarField::is_safe(const Vector2 &p, double km) const {
	bool safe = true;
	seen_foes(p, km, [&](int i, double d) { safe = safe && !known.foes[i].unit->fights(); });
	return safe;
}

Array WarField::known_foes(bool visible) const {
	Array out;
	for (const Foe &foe : known.foes) {
		if (visible ? foe.unit->visible : !foe.unit->recovering) {
			out.push_back(foe.unit);
		}
	}
	return out;
}

// ---------------------------------------------------------------- whose turn it is

bool WarField::has_threats(const UnitData *u) const {
	const Sight &sight = known_sight(u->side);
	for (const int i : foes_of(u)) {
		const UnitData *q = scanned[i].ptr();
		if (q->alive && q->fights() && at_war(q->side, u->side) &&
				map.distance_squared(q->position, u->position) < thinking.threat_km * thinking.threat_km && in_sight(sight, q->position)) {
			return true;
		}
	}
	return false;
}

// Would ArmyAI._think_unit do anything with this unit? It goes through the same
// questions in the same order. When in doubt it says yes. CHANGE BOTH TOGETHER.
bool WarField::has_to_think(const UnitData *u, int player, double now) const {
	const Thinking &t = thinking;
	const bool moving = u->is_moving();
	const bool idle = u->target.is_null() && !moving;
	const bool threatened = has_threats(u);
	if (threatened && now >= u->next_call && (u->strength < t.call_strength || (u->ammo < t.call_ammo && u->ammo_days > 0.0))) {
		return true;
	}
	if (u->resupplying) {
		return false;
	}
	if (u->recovering) {
		return u->strength >= t.fit || (idle && threatened);
	}
	const bool hold = u->side == player && u->stance == 0;
	if (u->strength < t.fall_back_below && !hold) {
		if (u->target.is_valid() || threatened || now - u->last_hit < t.day) {
			return true;
		}
		return u->player_order && idle;
	}
	if (u->player_order) {
		return idle || !u->by_hand;
	}
	if (hold) {
		return false;
	}
	if (u->helping.is_valid()) {
		return true;
	}
	if (u->target.is_valid()) {
		const UnitData *q = u->target.ptr();
		if (threatened && u->line_code != UnitData::ARTILLERY) {
			return true; // it may turn on somebody nearer
		}
		if (q->recovering && map.distance(q->position, u->position) > t.pursue_km) {
			return true;
		}
		return !(q->alive && at_war(u->side, q->side) &&
				(u->push_until > now || map.distance(q->position, u->home) < t.chase_km));
	}
	const int64_t stance = u->side == player ? u->stance : 1;
	if (!(stance == 3 && !threatened) && invader(u->home) >= 0) {
		return u->line_code != UnitData::ARTILLERY;
	}
	if (moving && u->push_until > now) {
		return false;
	}
	if (stance == 2) {
		return true;
	}
	return !moving && !threatened && now - u->target_lost > t.wait_after && map.distance(u->position, u->home) > 6.0;
}

Array WarField::thinkers(int side, int player, double now) {
	sight_of(side); // (worked out before the threads need it)
	std::vector<int> members;
	for (int i = 0; i < (int)units.size(); i++) {
		const UnitData *u = units[i].ptr();
		if (u->side == side && u->alive && u->mobile && u->fights() && !u->at_sea()) {
			members.push_back(i);
		}
	}
	const int grain = 64;
	std::vector<std::vector<int>> found(parts_of((int)members.size(), grain));
	in_parallel((int)members.size(), grain, [&](int begin, int end, int part) {
		for (int i = begin; i < end; i++) {
			if (has_to_think(units[members[i]].ptr(), player, now)) {
				found[part].push_back(members[i]);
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

// ---------------------------------------------------------------- backup

// Who can come to help a unit that wants `wanted` others: first how many more it
// needs (those beside it or on their way count), then the units that are free
// to come, the nearest first. Reserves count as much nearer than they are.
Array WarField::helpers(const Ref<UnitData> &u, int wanted, int player) {
	ERR_FAIL_COND_V(u.is_null(), Array());
	sight_of(u->side);
	struct Able {
		double nearness;
		int number;
	};
	std::vector<Able> able;
	for (int i = 0; i < (int)units.size(); i++) {
		const UnitData *q = units[i].ptr();
		if (q->side != u->side || q == u.ptr() || !q->alive || !q->mobile || !q->fights()) {
			continue;
		}
		if (q->helping == u) {
			wanted--;
			continue;
		}
		const double d = map.distance(q->position, u->position);
		if (d < 15.0 && q->strength >= thinking.call_strength && q->ammo >= thinking.call_ammo) {
			wanted--; // already standing beside it
			continue;
		}
		const bool reserve = q->stance == 3;
		if (d >= (reserve ? thinking.reserve_km : thinking.backup_km) || !q->captures || q->resupplying || q->recovering ||
				q->helping.is_valid() || q->strength < 60.0 || q->ammo < 50.0 || q->at_sea() || q->player_order ||
				(q->side == player && q->stance == 0)) {
			continue;
		}
		able.push_back({ d * (reserve ? 0.4 : 1.0), i });
	}
	Array out;
	out.push_back(wanted);
	if (wanted <= 0) {
		return out;
	}
	std::sort(able.begin(), able.end(), [](const Able &a, const Able &b) {
		return a.nearness != b.nearness ? a.nearness < b.nearness : a.number < b.number;
	});
	for (const Able &each : able) {
		if (out.size() > 200) {
			break; // (two are needed at most, and hardly anybody is refused)
		}
		if (!has_threats(units[each.number].ptr())) { // else it has a fight of its own
			out.push_back(units[each.number]);
		}
	}
	return out;
}

} // namespace empire
