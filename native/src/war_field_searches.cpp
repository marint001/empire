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

PackedInt32Array WarField::count_by_area(const PackedInt32Array &area_of_hex, int areas, int player) const {
	PackedInt32Array out;
	out.resize(std::max(areas, 0) * 2);
	out.fill(0);
	int32_t *counts = out.ptrw();
	const int32_t *area = area_of_hex.ptr();
	for (const Ref<UnitData> &u : units) {
		const bool own = u->side == player;
		if (!u->alive || !u->mobile || !(own || (u->visible && at_war(player, u->side)))) {
			continue;
		}
		const int hex = map.hex_at(u->position);
		if (hex >= 0 && hex < area_of_hex.size() && area[hex] >= 0 && area[hex] < areas) {
			counts[area[hex] * 2 + (own ? 0 : 1)]++;
		}
	}
	return out;
}

PackedVector2Array WarField::spread(const PackedVector2Array &places, int count, const Vector2 &from, const PackedFloat32Array &weights) const {
	PackedVector2Array out;
	const int64_t n = places.size();
	if (n == 0) {
		return out;
	}
	const Vector2 *at = places.ptr();
	const bool weighted = weights.size() == n;
	const float *weight = weighted ? weights.ptr() : nullptr;
	// (Numbers with single precision, as in the script this comes from.)
	std::vector<float> gaps(n);
	int64_t next = 0;
	for (int64_t i = 0; i < n; i++) {
		gaps[i] = !weighted || weight[i] > 0.0f ? INFINITY : 0.0f;
		if (weighted && weight[i] != weight[next]) {
			if (weight[i] > weight[next]) {
				next = i;
			}
		} else if (map.distance_squared(at[i], from) < map.distance_squared(at[next], from)) {
			next = i;
		}
	}
	const int64_t most = std::min<int64_t>(count, n);
	while (out.size() < most) {
		const Vector2 taken = at[next];
		out.push_back(taken);
		next = 0;
		for (int64_t i = 0; i < n; i++) {
			if (!weighted) {
				gaps[i] = (float)std::min((double)gaps[i], map.distance_squared(at[i], taken));
			} else if (weight[i] > 0.0f) {
				// (Distances are squared, so the weight is too.)
				gaps[i] = (float)std::min((double)gaps[i], map.distance_squared(at[i], taken) * weight[i] * weight[i]);
			}
			if (gaps[i] > gaps[next]) {
				next = i;
			}
		}
		if (weighted && gaps[next] <= 0.0f) {
			break; // every place that matters has somebody
		}
	}
	return out;
}

PackedInt32Array WarField::nearest_units(const Array &list, const PackedVector2Array &posts, int count, double fit) const {
	PackedInt32Array out;
	struct Free {
		Vector2 at;
		double extra;
		int number;
	};
	std::vector<Free> free;
	free.reserve(list.size());
	for (int i = 0; i < (int)list.size(); i++) {
		const UnitData *u = Object::cast_to<UnitData>(list[i]);
		if (u != nullptr) {
			free.push_back({ u->position, u->strength >= fit ? 0.0 : 1000.0, i });
		}
	}
	for (int i = 0; i < count && !free.empty() && posts.size() > 0; i++) {
		const Vector2 post = posts[i % posts.size()];
		size_t best = 0;
		double best_d = 1.0e18;
		for (size_t k = 0; k < free.size(); k++) {
			const double d = map.distance(free[k].at, post) + free[k].extra;
			if (d < best_d) {
				best_d = d;
				best = k;
			}
		}
		out.push_back(free[best].number);
		free.erase(free.begin() + best); // (the order counts when two are equally near)
	}
	return out;
}

PackedInt32Array WarField::nearest_coast(const PackedByteArray &land, double reach) const {
	const int count = map.hex_cols * map.hex_rows;
	PackedInt32Array out;
	ERR_FAIL_COND_V(land.size() != count, out);
	const uint8_t *is_land = land.ptr();
	// The coast, by squares of about 100 km: only land beside the sea can be nearest.
	const int cols = std::max(1, (int)(map.width / 100.0));
	const double km = map.width / cols;
	const int rows = (int)(map.hex_row * map.hex_rows / km) + 1;
	std::vector<std::vector<int>> squares((size_t)cols * rows);
	for (int h = 0; h < count; h++) {
		if (!is_land[h]) {
			continue;
		}
		const Vector2 at = map.hex_center(h);
		bool coast = false;
		for (int k = 0; k < 6 && !coast; k++) {
			const double angle = k * 3.14159265358979 / 3.0;
			const int n = map.hex_at(at + Vector2((float)(std::cos(angle) * map.hex_width), (float)(std::sin(angle) * map.hex_width)));
			coast = n >= 0 && !is_land[n];
		}
		if (coast) {
			squares[(size_t)std::min(rows - 1, (int)(at.y / km)) * cols + MapMath::posmod((int)(at.x / km), cols)].push_back(h);
		}
	}
	out.resize(count);
	int32_t *nearest = out.ptrw();
	in_parallel(map.hex_rows, 4, [&](int begin, int end, int part) {
		for (int h = begin * map.hex_cols; h < end * map.hex_cols; h++) {
			nearest[h] = -1;
			if (is_land[h]) {
				continue;
			}
			const Vector2 at = map.hex_center(h);
			const int row = (int)(at.y / km), col = (int)(at.x / km);
			double best = reach * reach;
			// Ring by ring, until nothing nearer can come.
			for (int ring = 0; ring <= cols / 2 && (ring - 1) * km < std::sqrt(best); ring++) {
				for (int y = std::max(0, row - ring); y <= std::min(rows - 1, row + ring); y++) {
					const bool edge = std::abs(y - row) == ring;
					for (int x = col - ring; x <= col + ring; x += edge || ring == 0 ? 1 : 2 * ring) {
						for (const int c : squares[(size_t)y * cols + MapMath::posmod(x, cols)]) {
							const double d = map.distance_squared(at, map.hex_center(c));
							if (d < best || (d == best && c < nearest[h])) {
								best = d;
								nearest[h] = c;
							}
						}
					}
				}
			}
		}
	});
	return out;
}

int WarField::nearest_point(const PackedVector2Array &points, const Vector2 &from, double limit) const {
	const Vector2 *at = points.ptr();
	int best = -1;
	double best_d = limit;
	for (int i = 0; i < (int)points.size(); i++) {
		const double d = map.distance(from, at[i]);
		if (d < best_d) {
			best_d = d;
			best = i;
		}
	}
	return best;
}

int WarField::open_place(const PackedVector2Array &places, const PackedFloat32Array &weights, const PackedVector2Array &homes, int own, const Vector2 &from) const {
	const Vector2 *at = places.ptr();
	const Vector2 *home = homes.ptr();
	int best = -1;
	double best_score = -1.0e18;
	for (int i = 0; i < (int)places.size(); i++) {
		double gap = 300.0;
		for (int k = 0; k < (int)homes.size(); k++) {
			if (k != own) {
				gap = std::min(gap, map.distance(home[k], at[i]));
			}
		}
		if (weights.size() == places.size()) {
			gap *= weights[i];
		}
		const double score = gap - map.distance(at[i], from);
		if (score > best_score) {
			best_score = score;
			best = i;
		}
	}
	return best;
}

PackedInt32Array WarField::divide(const PackedVector2Array &points, int count) const {
	const int64_t n = points.size();
	const Vector2 *at = points.ptr();
	PackedInt32Array out;
	out.resize(n);
	out.fill(0);
	if (n == 0 || count <= 1) {
		return out;
	}
	int32_t *group = out.ptrw();
	// Start with points far from each other; then a few times: every point goes to the
	// nearest middle, and each middle to the middle of its points.
	std::vector<Vector2> middles = { at[0] };
	std::vector<double> gap(n, 1.0e18);
	while ((int)middles.size() < count) {
		int64_t next = 0;
		for (int64_t i = 0; i < n; i++) {
			gap[i] = std::min(gap[i], map.distance_squared(at[i], middles.back()));
			if (gap[i] > gap[next]) {
				next = i;
			}
		}
		middles.push_back(at[next]);
	}
	for (int round = 0; round < 12; round++) {
		std::vector<Vector2> sums(count);
		std::vector<int> sizes(count, 0);
		for (int64_t i = 0; i < n; i++) {
			int best = 0;
			double best_d = 1.0e18;
			for (int k = 0; k < count; k++) {
				const double d = map.distance_squared(at[i], middles[k]);
				if (d < best_d) {
					best_d = d;
					best = k;
				}
			}
			group[i] = best;
			sums[best] += map.delta(middles[best], at[i]);
			sizes[best]++;
		}
		for (int k = 0; k < count; k++) {
			if (sizes[k] > 0) {
				middles[k] += sums[k] / (float)sizes[k];
			}
		}
	}
	return out;
}

PackedByteArray WarField::mini_map(const Vector2i &size, int player, double now) const {
	PackedByteArray out;
	out.resize((int64_t)size.x * size.y * 4);
	out.fill(0);
	uint8_t *pixels = out.ptrw();
	// Later ones are drawn over earlier ones: others, own, enemies, fighting.
	static const uint8_t COLOURS[4][3] = { { 205, 205, 200 }, { 90, 200, 255 }, { 255, 70, 55 }, { 255, 225, 70 } };
	const double across = size.x / map.width, down = size.y / (map.cell_rows * map.cell_km);
	for (int layer = 0; layer < 4; layer++) {
		for (const Ref<UnitData> &u : units) {
			const bool own = u->side == player;
			if (!u->alive || !(own || u->visible)) {
				continue;
			}
			const int kind = own ? 1 : at_war(player, u->side) ? 2 : 0;
			if (layer < 3 ? kind != layer : (now - u->last_hit > 6.0 || kind == 0)) {
				continue;
			}
			const int x = (int)(u->position.x * across), y = (int)(u->position.y * down);
			for (int dy = 0; dy < 2; dy++) {
				for (int dx = 0; dx < 2; dx++) {
					const int px = (x + dx) % size.x, py = y + dy;
					if (px >= 0 && py >= 0 && py < size.y) {
						uint8_t *p = pixels + ((int64_t)py * size.x + px) * 4;
						p[0] = COLOURS[layer][0];
						p[1] = COLOURS[layer][1];
						p[2] = COLOURS[layer][2];
						p[3] = 255;
					}
				}
			}
		}
	}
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
	for (size_t i = 0; i < eyes_at.size(); i++) {
		if (eyes_side[i] == side) {
			add(eyes_at[i], eyes_km / factor);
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
	return Ref<UnitData>(nearest_flyer(side, from, around, km, owner.ptr()));
}

const UnitData *WarField::nearest_flyer(int side, const Vector2 &from, const Vector2 &around, double km, const uint8_t *owners) const {
	const UnitData *best = nullptr;
	double best_d = INFINITY;
	for (const Ref<UnitData> &q : in_air) {
		if (!q->flying || !q->alive || !at_war(q->side, side) || map.distance(q->position, around) > km) {
			continue;
		}
		const double d = map.distance(q->position, from);
		if (d < best_d && spotted(side, q.ptr(), owners)) {
			best_d = d;
			best = q.ptr();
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
