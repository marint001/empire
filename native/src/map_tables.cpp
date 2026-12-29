#include "map_tables.h"

#include "parallel.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>
#include <unordered_map>
#include <vector>

using namespace godot;

namespace empire {

namespace {

constexpr int GRAIN = 65536;

// The neighbours of a hex, exactly like HexGrid.neighbour (the same order too).
struct Around {
	int cols, rows;
	explicit Around(const Vector2i &size) :
			cols(size.x), rows(size.y) {}
	int count() const { return cols * rows; }
	int next(int row, int col, int direction) const {
		static const int even[6][2] = { { 1, 0 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 } };
		static const int odd[6][2] = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 1, -1 } };
		const int *step = (row & 1 ? odd : even)[direction];
		const int r = row + step[1];
		if (r < 0 || r >= rows) {
			return -1;
		}
		int c = col + step[0];
		c = c < 0 ? c + cols : (c >= cols ? c - cols : c);
		return r * cols + c;
	}
};

PackedInt32Array packed(const std::vector<int32_t> &list) {
	PackedInt32Array out;
	out.resize((int64_t)list.size());
	if (!list.empty()) {
		std::memcpy(out.ptrw(), list.data(), list.size() * sizeof(int32_t));
	}
	return out;
}

// The hexes for which `test(hex)` is true, looked for on all cores.
template <typename Test>
PackedInt32Array all_where(int count, const Test &test) {
	std::vector<std::vector<int32_t>> found(parts_of(count, GRAIN));
	in_parallel(count, GRAIN, [&](int begin, int end, int part) {
		for (int h = begin; h < end; h++) {
			if (test(h)) {
				found[part].push_back(h);
			}
		}
	});
	size_t all = 0;
	for (const auto &list : found) {
		all += list.size();
	}
	PackedInt32Array out;
	out.resize((int64_t)all);
	int32_t *to = out.ptrw();
	for (const auto &list : found) {
		if (!list.empty()) {
			std::memcpy(to, list.data(), list.size() * sizeof(int32_t));
			to += list.size();
		}
	}
	return out;
}

} // namespace

PackedInt32Array MapTables::of_owner(const PackedByteArray &owner, int side) {
	const uint8_t *owners = owner.ptr();
	return all_where((int)owner.size(), [&](int h) { return owners[h] == side; });
}

PackedByteArray MapTables::shades(const PackedByteArray &owner, const PackedFloat32Array &values, const PackedFloat32Array &steps, const PackedColorArray &colours) {
	PackedByteArray out;
	out.resize(owner.size() * 4);
	out.fill(0);
	uint8_t *to = out.ptrw();
	const uint8_t *owners = owner.ptr();
	const float *value = values.ptr();
	const int count = (int)MIN(steps.size(), colours.size());
	for (int64_t h = 0; h < MIN(owner.size(), values.size()); h++) {
		if (!owners[h] || count == 0) {
			continue;
		}
		int i = 1;
		while (i < count && value[h] >= steps[i]) {
			i++;
		}
		Color colour = colours[MIN(i, count) - 1];
		if (i < count) {
			colour = colour.lerp(colours[i], CLAMP((value[h] - steps[i - 1]) / (steps[i] - steps[i - 1]), 0.0f, 1.0f));
		}
		to[h * 4] = colour.get_r8();
		to[h * 4 + 1] = colour.get_g8();
		to[h * 4 + 2] = colour.get_b8();
		to[h * 4 + 3] = colour.get_a8();
	}
	return out;
}

PackedInt32Array MapTables::zones_held(const PackedByteArray &owner, const PackedInt32Array &zone_of_hex, int zones, const PackedByteArray &sides, int mine) {
	PackedInt32Array out;
	out.resize(zones);
	out.fill(-1);
	int32_t *to = out.ptrw();
	const uint8_t *owners = owner.ptr();
	const int32_t *zone = zone_of_hex.ptr();
	for (int64_t h = 0; h < zone_of_hex.size(); h++) {
		if (zone[h] >= 0 && zone[h] < zones && owners[h] < sides.size() && sides[owners[h]]) {
			int32_t &n = to[zone[h]];
			n = MAX(n, 0) + (owners[h] == mine);
		}
	}
	return out;
}

PackedByteArray MapTables::zone_picture(const PackedInt32Array &zone_of_hex, const PackedInt32Array &theater_of_zone) {
	PackedByteArray out;
	out.resize(zone_of_hex.size() * 3);
	out.fill(0);
	uint8_t *to = out.ptrw();
	const int32_t *zones = zone_of_hex.ptr();
	const int32_t *theaters = theater_of_zone.ptr();
	for (int64_t h = 0; h < zone_of_hex.size(); h++) {
		const int zone = zones[h];
		if (zone >= 0 && zone < theater_of_zone.size()) {
			to[h * 3] = (zone + 1) % 256;
			to[h * 3 + 1] = (zone + 1) / 256;
			to[h * 3 + 2] = theaters[zone] % 255 + 1;
		}
	}
	return out;
}

PackedInt32Array MapTables::abroad(const PackedByteArray &owner, const PackedByteArray &home, int side) {
	const uint8_t *owners = owner.ptr();
	const uint8_t *homes = home.ptr();
	return all_where((int)MIN(owner.size(), home.size()), [&](int h) { return owners[h] == side && homes[h] != side && homes[h] != 0; });
}

Array MapTables::by_owner(const PackedByteArray &owner, int count) {
	std::vector<std::vector<int32_t>> lists(256);
	const uint8_t *owners = owner.ptr();
	for (int h = 0; h < owner.size(); h++) {
		if (owners[h]) {
			lists[owners[h]].push_back(h);
		}
	}
	Array out;
	for (int i = 0; i < count; i++) {
		out.append(packed(i < 256 ? lists[i] : std::vector<int32_t>()));
	}
	return out;
}

PackedInt32Array MapTables::border(const PackedByteArray &owner, int side, const PackedByteArray &beside, const Vector2i &size) {
	const Around around(size);
	ERR_FAIL_COND_V(owner.size() != around.count(), PackedInt32Array());
	const uint8_t *owners = owner.ptr();
	uint8_t wanted[256] = {};
	for (int i = 0; i < std::min<int64_t>(256, beside.size()); i++) {
		wanted[i] = beside[i];
	}
	return all_where(around.count(), [&](int h) {
		if (owners[h] != side) {
			return false;
		}
		for (int direction = 0; direction < 6; direction++) {
			const int n = around.next(h / around.cols, h % around.cols, direction);
			if (n >= 0 && wanted[owners[n]]) {
				return true;
			}
		}
		return false;
	});
}

PackedInt32Array MapTables::neighbours(const PackedByteArray &owner, const Vector2i &size) {
	const Around around(size);
	PackedInt32Array out;
	ERR_FAIL_COND_V(owner.size() != around.count(), out);
	const uint8_t *owners = owner.ptr();
	std::vector<uint8_t> known(65536, 0);
	for (int h = 0; h < around.count(); h++) {
		const int a = owners[h];
		if (a == 0) {
			continue;
		}
		for (int direction = 0; direction < 3; direction++) { // half the directions find every pair once
			const int n = around.next(h / around.cols, h % around.cols, direction);
			const int b = n >= 0 ? owners[n] : 0;
			if (b == 0 || b == a) {
				continue;
			}
			const int low = std::min(a, b), high = std::max(a, b);
			if (!known[low * 256 + high]) {
				known[low * 256 + high] = 1;
				out.push_back(low);
				out.push_back(high);
			}
		}
	}
	return out;
}

PackedVector2Array MapTables::middles(const PackedInt32Array &hexes, int cols, double hex_km, double row_km) {
	PackedVector2Array out;
	out.resize(hexes.size());
	Vector2 *to = out.ptrw();
	for (int64_t i = 0; i < hexes.size(); i++) {
		const int row = hexes[i] / cols, col = hexes[i] % cols;
		to[i] = Vector2((float)(hex_km * (col + 0.5 * (row & 1))), (float)(row_km * row));
	}
	return out;
}

PackedInt32Array MapTables::taken(const PackedInt32Array &values, const PackedInt32Array &places) {
	PackedInt32Array out;
	out.resize(places.size());
	int32_t *to = out.ptrw();
	for (int64_t i = 0; i < places.size(); i++) {
		to[i] = places[i] >= 0 && places[i] < values.size() ? values[places[i]] : -1;
	}
	return out;
}

Array MapTables::grouped(const PackedInt32Array &hexes, const PackedInt32Array &labels) {
	Array out;
	ERR_FAIL_COND_V(hexes.size() != labels.size(), out);
	std::unordered_map<int, int> number;
	std::vector<PackedInt32Array> groups;
	for (int64_t i = 0; i < hexes.size(); i++) {
		const auto found = number.try_emplace(labels[i], (int)groups.size());
		if (found.second) {
			groups.emplace_back();
		}
		groups[found.first->second].push_back(hexes[i]);
	}
	for (const PackedInt32Array &group : groups) {
		out.append(group);
	}
	return out;
}

Array MapTables::islands(const PackedByteArray &land, const Vector2i &size, double hex_km, double row_km) {
	const Around around(size);
	Array out;
	ERR_FAIL_COND_V(land.size() != around.count(), out);
	const uint8_t *is_land = land.ptr();
	PackedInt32Array number, sizes;
	PackedVector2Array middles;
	number.resize(around.count());
	number.fill(-1);
	int32_t *numbers = number.ptrw();
	std::vector<int32_t> queue(around.count());
	for (int start = 0; start < around.count(); start++) {
		if (!is_land[start] || numbers[start] >= 0) {
			continue;
		}
		const int island = (int)sizes.size();
		int head = 0, tail = 0;
		queue[tail++] = start;
		numbers[start] = island;
		Vector2 sum;
		while (head < tail) {
			const int h = queue[head++], row = h / around.cols, col = h % around.cols;
			sum += Vector2((float)(hex_km * (col + 0.5 * (row & 1))), (float)(row_km * row));
			for (int direction = 0; direction < 6; direction++) {
				const int n = around.next(row, col, direction);
				if (n >= 0 && is_land[n] == is_land[start] && numbers[n] < 0) {
					numbers[n] = island;
					queue[tail++] = n;
				}
			}
		}
		sizes.push_back(tail);
		middles.push_back(sum / (float)tail);
	}
	out.append(number);
	out.append(sizes);
	out.append(middles);
	return out;
}

Array MapTables::pockets(const PackedByteArray &owner, const PackedByteArray &war_table, const Dictionary &sources, const Vector2i &size) {
	const Around around(size);
	Array out;
	ERR_FAIL_COND_V(owner.size() != around.count(), out);
	const uint8_t *owners = owner.ptr(), *wars = war_table.ptr();
	const int columns = (int)std::lround(std::sqrt((double)war_table.size())); // one row for each country
	const Array ids = sources.keys();
	// What each country can reach over its own land. (One table will do: a hex
	// has one owner.)
	std::vector<uint8_t> reached(around.count(), 0);
	uint8_t asked[256] = {};
	std::vector<int32_t> queue;
	for (int i = 0; i < ids.size(); i++) {
		const int id = ids[i];
		asked[id] = 1;
		const PackedInt32Array from = sources[ids[i]];
		queue.clear();
		for (int k = 0; k < from.size(); k++) {
			const int h = from[k];
			if (h >= 0 && owners[h] == id && !reached[h]) {
				reached[h] = 1;
				queue.push_back(h);
			}
		}
		for (size_t at = 0; at < queue.size(); at++) {
			const int row = queue[at] / around.cols, col = queue[at] % around.cols;
			for (int direction = 0; direction < 6; direction++) {
				const int n = around.next(row, col, direction);
				if (n >= 0 && !reached[n] && owners[n] == id) {
					reached[n] = 1;
					queue.push_back(n);
				}
			}
		}
	}
	// The rest, once for each country in the order of `sources`.
	std::vector<std::vector<int32_t>> cut_off(256);
	for (int h = 0; h < around.count(); h++) {
		if (asked[owners[h]] && owners[h] && !reached[h]) {
			cut_off[owners[h]].push_back(h);
		}
	}
	std::vector<uint8_t> collected(around.count(), 0);
	for (int i = 0; i < ids.size(); i++) {
		const int id = ids[i];
		for (const int start : cut_off[id]) {
			if (collected[start]) {
				continue;
			}
			queue.assign(1, start);
			collected[start] = 1;
			std::vector<std::pair<int, int>> beside; // enemy, how often (in the order they were met)
			for (size_t at = 0; at < queue.size(); at++) {
				const int row = queue[at] / around.cols, col = queue[at] % around.cols;
				for (int direction = 0; direction < 6; direction++) {
					const int n = around.next(row, col, direction);
					if (n < 0) {
						continue;
					}
					const int o = owners[n];
					if (o == id) {
						if (!reached[n] && !collected[n]) {
							collected[n] = 1;
							queue.push_back(n);
						}
					} else if (o > 0 && asked[o] && reached[n] && wars[o * columns + id] == 1) {
						bool known = false;
						for (auto &each : beside) {
							if (each.first == o) {
								each.second++;
								known = true;
							}
						}
						if (!known) {
							beside.push_back({ o, 1 });
						}
					}
				}
			}
			if (!beside.empty()) {
				std::pair<int, int> best = beside[0];
				for (const auto &each : beside) {
					if (each.second > best.second) {
						best = each;
					}
				}
				Array pocket;
				pocket.append(id);
				pocket.append(packed(queue));
				pocket.append(best.first);
				out.append(pocket);
			}
		}
	}
	return out;
}

int MapTables::nearest(const PackedByteArray &owner, int side, const Vector2 &at, const Vector2i &size, double hex_km, double row_km) {
	const int count = size.x * size.y;
	ERR_FAIL_COND_V(owner.size() != count, -1);
	const uint8_t *owners = owner.ptr();
	const double around = hex_km * size.x;
	std::vector<std::pair<double, int>> best(parts_of(count, GRAIN), { std::numeric_limits<double>::infinity(), -1 });
	in_parallel(count, GRAIN, [&](int begin, int end, int part) {
		for (int h = begin; h < end; h++) {
			if (owners[h] != side) {
				continue;
			}
			const int row = h / size.x, col = h % size.x;
			// (32 bits, like the Vector2 of Globe.distance_squared.)
			Vector2 d = at - Vector2((float)(hex_km * (col + 0.5 * (row & 1))), (float)(row_km * row));
			if (d.x > around / 2.0) {
				d.x = (float)(d.x - around);
			} else if (d.x < -around / 2.0) {
				d.x = (float)(d.x + around);
			}
			const double far = d.length_squared();
			if (far < best[part].first) {
				best[part] = { far, h };
			}
		}
	});
	std::pair<double, int> out = best.empty() ? std::pair<double, int>(0.0, -1) : best[0];
	for (const auto &each : best) {
		if (each.first < out.first) {
			out = each;
		}
	}
	return out.second;
}

PackedInt32Array MapTables::inside(const PackedVector2Array &points, const Rect2 &area, double width_km) {
	PackedInt32Array out;
	const Vector2 *from = points.ptr();
	const double left = area.position.x, top = area.position.y, bottom = top + area.size.y, wide = area.size.x;
	for (int64_t i = 0; i < points.size(); i++) {
		if (from[i].y < top || from[i].y > bottom) {
			continue;
		}
		double x = std::fmod(from[i].x - left, width_km);
		if (x < 0.0) {
			x += width_km;
		}
		if (x <= wide) {
			out.push_back((int32_t)i);
		}
	}
	return out;
}

Array MapTables::land_parts(const PackedByteArray &owner, const Vector2i &size, int countries, int least) {
	Array out;
	const Around around(size);
	const int64_t count = around.count();
	ERR_FAIL_COND_V(owner.size() != count, out);
	struct Part {
		int side, hexes = 0, first_col = 0, best = -1;
		double x = 0.0, y = 0.0, best_d = 1e30;
	};
	std::unordered_map<int64_t, Part> parts;
	const uint8_t *owners = owner.ptr();
	// Hexes of the same country next to each other belong together: `up` leads
	// from each to an earlier one, and in the end to the first of its part.
	std::vector<int32_t> up(count);
	const auto first_of = [&](int32_t h) {
		while (up[h] != h) {
			up[h] = up[up[h]];
			h = up[h];
		}
		return h;
	};
	for (int32_t h = 0; h < count; h++) {
		up[h] = h;
		if (!owners[h]) {
			continue;
		}
		for (int direction = 0; direction < 6; direction++) {
			const int n = around.next(h / size.x, h % size.x, direction);
			if (n >= 0 && n < h && owners[n] == owners[h]) {
				const int32_t a = first_of(h), b = first_of(n);
				up[std::max(a, b)] = std::min(a, b);
			}
		}
	}
	const auto from_first = [&](int col, const Part &part) {
		int d = col - part.first_col;
		if (d > size.x / 2) {
			d -= size.x;
		} else if (d < -size.x / 2) {
			d += size.x;
		}
		return d;
	};
	for (int pass = 0; pass < 2; pass++) {
		for (int64_t h = 0; h < count; h++) {
			if (!owners[h]) {
				continue;
			}
			const int row = (int)(h / size.x), col = (int)(h % size.x);
			Part &part = parts[first_of((int32_t)h)];
			if (pass == 0) {
				if (part.hexes++ == 0) {
					part.side = owners[h];
					part.first_col = col;
				}
				part.x += from_first(col, part);
				part.y += row;
			} else {
				const double dx = from_first(col, part) - part.x / part.hexes, dy = row - part.y / part.hexes, d = dx * dx + dy * dy;
				if (d < part.best_d) {
					part.best_d = d;
					part.best = (int)h;
				}
			}
		}
	}
	std::vector<std::vector<const Part *>> of_side(countries);
	for (const auto &each : parts) {
		if (each.second.side < countries) {
			of_side[each.second.side].push_back(&each.second);
		}
	}
	for (std::vector<const Part *> &list : of_side) {
		std::sort(list.begin(), list.end(), [](const Part *a, const Part *b) { return a->hexes != b->hexes ? a->hexes > b->hexes : a->best < b->best; });
		PackedInt32Array pieces;
		for (const Part *part : list) {
			if (pieces.is_empty() || part->hexes >= least) {
				pieces.push_back(part->best);
				pieces.push_back(part->hexes);
			}
		}
		out.push_back(pieces);
	}
	return out;
}

PackedFloat64Array MapTables::areas(const PackedByteArray &owner, const Vector2i &size, const PackedFloat32Array &of_row, int count) {
	PackedFloat64Array out;
	ERR_FAIL_COND_V(owner.size() != (int64_t)size.x * size.y || of_row.size() != size.y, out);
	std::vector<double> sums(256, 0.0);
	const uint8_t *owners = owner.ptr();
	for (int row = 0; row < size.y; row++) {
		for (int col = 0; col < size.x; col++) {
			sums[*owners++] += of_row[row];
		}
	}
	out.resize(count);
	for (int i = 0; i < count; i++) {
		out.set(i, i < 256 ? sums[i] : 0.0);
	}
	return out;
}

PackedFloat64Array MapTables::add_up(const PackedByteArray &owner, const PackedFloat32Array &values, int count) {
	PackedFloat64Array out;
	ERR_FAIL_COND_V(owner.size() != values.size(), out);
	std::vector<double> sums(256, 0.0);
	const uint8_t *owners = owner.ptr();
	const float *value = values.ptr();
	for (int64_t h = 0; h < owner.size(); h++) {
		if (owners[h]) {
			sums[owners[h]] += value[h];
		}
	}
	out.resize(count);
	for (int i = 0; i < count; i++) {
		out.set(i, i < 256 ? sums[i] : 0.0);
	}
	return out;
}

PackedFloat32Array MapTables::times(const PackedFloat32Array &values, const PackedByteArray &owner, const PackedFloat64Array &factors) {
	PackedFloat32Array out = values;
	ERR_FAIL_COND_V(owner.size() != values.size(), out);
	const uint8_t *owners = owner.ptr();
	const double *factor = factors.ptr();
	const int known = (int)factors.size();
	float *value = out.ptrw();
	in_parallel((int)values.size(), GRAIN, [&](int begin, int end, int) {
		for (int h = begin; h < end; h++) {
			if (owners[h] < known) {
				value[h] = (float)(value[h] * factor[owners[h]]);
			}
		}
	});
	return out;
}

PackedFloat32Array MapTables::people(const PackedByteArray &bytes, double share) {
	PackedFloat32Array out;
	const int count = (int)(bytes.size() / 2);
	const uint8_t *first = bytes.ptr(), *second = bytes.ptr() + count;
	out.resize(count);
	float *to = out.ptrw();
	in_parallel(count, GRAIN, [&](int begin, int end, int) {
		for (int h = begin; h < end; h++) {
			const double steps = first[h] * (1.0 - share) + second[h] * share;
			to[h] = first[h] || second[h] ? (float)(10.0 * std::pow(1.05, steps)) : 0.0f;
		}
	});
	return out;
}

PackedByteArray MapTables::sea_bands(const PackedInt32Array &coast, const Vector2i &size, double hex_km, double row_km, double near_km) {
	PackedByteArray out;
	const int count = size.x * size.y;
	ERR_FAIL_COND_V(coast.size() != count, out);
	out.resize(count);
	uint8_t *to = out.ptrw();
	const int32_t *coasts = coast.ptr();
	const double around = hex_km * size.x;
	const auto center = [&](int h) {
		const int row = h / size.x, col = h % size.x;
		return Vector2((float)(hex_km * (col + 0.5 * (row & 1))), (float)(row_km * row));
	};
	in_parallel(count, GRAIN, [&](int begin, int end, int) {
		for (int h = begin; h < end; h++) {
			if (coasts[h] < 0) {
				to[h] = 0;
				continue;
			}
			// (32 bits, like Globe.distance.)
			Vector2 d = center(coasts[h]) - center(h);
			if (d.x > around / 2.0) {
				d.x = (float)(d.x - around);
			} else if (d.x < -around / 2.0) {
				d.x = (float)(d.x + around);
			}
			to[h] = d.length() <= near_km ? 1 : 2;
		}
	});
	return out;
}

PackedInt32Array MapTables::before_coast(const PackedInt32Array &coast, int hex, const Vector2i &size, int reach) {
	PackedInt32Array out;
	ERR_FAIL_COND_V(coast.size() != (int64_t)size.x * size.y || hex < 0 || hex >= coast.size(), out);
	const int32_t *coasts = coast.ptr();
	const int row = hex / size.x, col = hex % size.x;
	reach = std::min(reach, size.x / 2 - 1);
	for (int r = std::max(0, row - reach); r <= std::min(size.y - 1, row + reach); r++) {
		// (In the order of their numbers, also across the edge of the map.)
		const int from = col - reach, to = col + reach;
		const int parts[2][2] = { { from < 0 ? 0 : (to >= size.x ? 0 : from), from < 0 ? to : (to >= size.x ? to - size.x : to) },
			{ from < 0 ? from + size.x : (to >= size.x ? from : 0), from < 0 || to >= size.x ? size.x - 1 : -1 } };
		for (const auto &part : parts) {
			for (int c = part[0]; c <= part[1]; c++) {
				if (coasts[r * size.x + c] == hex) {
					out.push_back(r * size.x + c);
				}
			}
		}
	}
	return out;
}

Array MapTables::cut_off(const Dictionary &held, const Dictionary &lanes, const PackedInt32Array &places,
		const Vector2i &size, double hex_km, double row_km, const Vector2i &cells, double cell_km) {
	Array out;
	Dictionary cut_lanes, cut_places;
	const auto cell_at = [&](double x, double y) {
		const int col = (int)std::floor(x / cell_km), row = (int)std::floor(y / cell_km);
		return row < 0 || row >= cells.y ? -1 : row * cells.x + (col % cells.x + cells.x) % cells.x;
	};
	// For each cell of the movement grid with held sea in it a number, and who they are.
	std::vector<int32_t> slot((size_t)cells.x * cells.y, -1);
	std::vector<std::vector<int>> who;
	const auto add = [](std::vector<int> &list, int side) {
		const auto at = std::lower_bound(list.begin(), list.end(), side);
		if (at == list.end() || *at != side) {
			list.insert(at, side);
		}
	};
	const Array hexes = held.keys();
	for (int64_t i = 0; i < hexes.size(); i++) {
		const int h = hexes[i], row = h / size.x, col = h % size.x;
		const int c = cell_at(hex_km * (col + 0.5 * (row & 1)), row_km * row);
		if (c < 0) {
			continue;
		}
		if (slot[c] < 0) {
			slot[c] = (int32_t)who.size();
			who.push_back({});
		}
		add(who[slot[c]], held[hexes[i]]);
	}
	const auto packed = [](const std::vector<int> &list) {
		PackedInt32Array sides;
		for (const int side : list) {
			sides.push_back(side);
		}
		return sides;
	};
	const Array names = who.empty() ? Array() : lanes.keys();
	std::vector<int> found;
	for (int64_t i = 0; i < names.size(); i++) {
		const PackedVector2Array points = lanes[names[i]];
		const Vector2 *p = points.ptr();
		found.clear();
		for (int64_t k = 1; k + 1 < points.size(); k++) {
			const int c = cell_at(p[k].x, p[k].y);
			if (c >= 0 && slot[c] >= 0) {
				for (const int side : who[slot[c]]) {
					add(found, side);
				}
			}
		}
		if (!found.empty()) {
			cut_lanes[names[i]] = packed(found);
		}
	}
	for (int64_t i = 0; i < places.size() && !who.empty(); i++) {
		if (places[i] >= 0 && slot[places[i]] >= 0) {
			cut_places[i] = packed(who[slot[places[i]]]);
		}
	}
	out.push_back(cut_lanes);
	out.push_back(cut_places);
	return out;
}

PackedByteArray MapTables::sea_holders(const PackedInt32Array &coast, const PackedByteArray &owner, const PackedByteArray &bands) {
	PackedByteArray out;
	ERR_FAIL_COND_V(coast.size() != owner.size() || bands.size() != owner.size(), out);
	out.resize(owner.size() * 2);
	uint8_t *to = out.ptrw();
	const int32_t *coasts = coast.ptr();
	const uint8_t *owners = owner.ptr(), *band = bands.ptr();
	in_parallel((int)owner.size(), GRAIN, [&](int begin, int end, int) {
		for (int h = begin; h < end; h++) {
			to[h * 2] = band[h] ? owners[coasts[h]] : 0;
			to[h * 2 + 1] = band[h];
		}
	});
	return out;
}

int MapTables::building_place(const Vector2 &anchor, const Dictionary &where, const Vector2i &size, double hex_km, double row_km) {
	const Around around(size);
	const PackedByteArray owner = where["owner"], deposits = where.get("deposits", PackedByteArray()), open_sea = where.get("open_sea", PackedByteArray()),
						  cell_land = where.get("cell_land", PackedByteArray());
	const PackedVector2Array all_taken = where["taken"], all_cities = where.get("cities", PackedVector2Array());
	const PackedInt32Array all_full = where["full"], island = where.get("island", PackedInt32Array()), islands = where.get("islands", PackedInt32Array());
	const int count = around.count(), side = where["side"], bits = where.get("bits", 0);
	const double reach = where["reach"], least = where["least"], crowd = where["crowd"], city_km = where.get("city_km", 0.0), cell_km = where.get("cell_km", 1.0);
	const Vector2i cells = where.get("cells", Vector2i());
	const bool near_city = where.has("cities");
	ERR_FAIL_COND_V(owner.size() != count || (!deposits.is_empty() && deposits.size() != count) || (!open_sea.is_empty() && open_sea.size() != count)
			|| (!island.is_empty() && island.size() != count) || (!cell_land.is_empty() && cell_land.size() != (int64_t)cells.x * cells.y), -1);
	const Vector2i rows = where.get("rows", Vector2i(0, size.y - 1)); // the country lies between these
	const int r0 = std::max(rows.x, (int)((anchor.y - reach) / row_km)), r1 = std::min(rows.y, (int)((anchor.y + reach) / row_km) + 1);
	if (r0 > r1) {
		return -1;
	}
	const int c0 = std::max(0, (int)((anchor.x - reach) / hex_km)), c1 = std::min(size.x - 1, (int)((anchor.x + reach) / hex_km) + 1);
	const uint8_t *owners = owner.ptr(), *deposit = deposits.ptr(), *sea = open_sea.ptr(), *cell_lands = cell_land.ptr();
	const int32_t *island_of = island.ptr();
	// Only what is near enough to matter: the whole Earth has thousands of each.
	const auto near_ones = [&](const PackedVector2Array &all, double extra) {
		std::vector<Vector2> out;
		const Vector2 *from = all.ptr();
		for (int64_t i = 0; i < all.size(); i++) {
			if (std::fabs((double)from[i].x - anchor.x) <= reach + extra && std::fabs((double)from[i].y - anchor.y) <= reach + extra) {
				out.push_back(from[i]);
			}
		}
		return out;
	};
	const std::vector<Vector2> taken = near_ones(all_taken, crowd + 2.0 * hex_km), cities = near_ones(all_cities, city_km + 2.0 * hex_km);
	std::vector<int32_t> full;
	for (int64_t i = 0; i < all_full.size(); i++) {
		const int row = all_full.ptr()[i] / size.x;
		if (row >= r0 && row <= r1) {
			full.push_back(all_full.ptr()[i]);
		}
	}
	std::sort(full.begin(), full.end());
	int best = -1;
	double best_d = std::numeric_limits<double>::infinity();
	const auto fits = [&](int h, int row, int col, const Vector2 &p) {
		if (bits && !(deposit[h] & bits)) {
			return false;
		}
		if (!open_sea.is_empty()) {
			bool coast = false;
			for (int direction = 0; direction < 6 && !coast; direction++) {
				const int n = around.next(row, col, direction);
				coast = n >= 0 && sea[n];
			}
			if (!coast) {
				return false;
			}
		}
		if (!cell_land.is_empty()) {
			const int i = (int)std::floor(p.x / cell_km), j = (int)std::floor(p.y / cell_km);
			// (South of the map: the last cell, as a script reads number -1.)
			const int64_t cell = j < 0 || j >= cells.y ? cell_land.size() - 1 : (int64_t)j * cells.x + ((i % cells.x) + cells.x) % cells.x;
			if (!cell_lands[cell]) {
				return false;
			}
		}
		if (!islands.is_empty() && islands.find(island_of[h]) < 0) {
			return false;
		}
		if (near_city) {
			bool near = false;
			for (size_t i = 0; i < cities.size() && !near; i++) {
				const Vector2 &q = cities[i];
				near = std::fabs((double)q.x - p.x) < city_km && std::fabs((double)q.y - p.y) < city_km && q.distance_to(p) < city_km;
			}
			if (!near) {
				return false;
			}
		}
		for (const Vector2 &q : taken) {
			if (std::fabs((double)q.x - p.x) < crowd && std::fabs((double)q.y - p.y) < crowd) {
				return false;
			}
		}
		return !std::binary_search(full.begin(), full.end(), h);
	};
	// From the row of the point outwards, up and down in turn, until no nearer place can come.
	const int middle = std::min(r1, std::max(r0, (int)std::lround(anchor.y / row_km)));
	for (int step = 0; step <= 2 * (r1 - r0) + 1; step++) {
		const int row = middle + (step & 1 ? (step + 1) / 2 : -step / 2);
		if (row < r0 || row > r1) {
			continue;
		}
		if (std::fabs(row * row_km - anchor.y) > best_d + 0.1) {
			if (std::abs(row - middle) * row_km > best_d + 2.0 * row_km) {
				break;
			}
			continue;
		}
		int from = c0, to = c1;
		if (best >= 0) {
			from = std::max(c0, (int)std::floor((anchor.x - best_d) / hex_km) - 1);
			to = std::min(c1, (int)std::ceil((anchor.x + best_d) / hex_km) + 1);
		}
		for (int col = from; col <= to; col++) {
			const int h = row * size.x + col;
			if (owners[h] != side) {
				continue;
			}
			const Vector2 p((float)(hex_km * (col + 0.5 * (row & 1))), (float)(row_km * row));
			const double d = p.distance_to(anchor);
			// (Of two at the same distance, the more northern one.)
			if (d > best_d || (d == best_d && h > best) || d < least || !fits(h, row, col, p)) {
				continue;
			}
			best_d = d;
			best = h;
		}
	}
	return best;
}

PackedByteArray MapTables::open_sea(const PackedByteArray &land, int start, const Vector2i &size) {
	const Around around(size);
	PackedByteArray out;
	ERR_FAIL_COND_V(land.size() != around.count() || start < 0 || start >= around.count(), out);
	out.resize(around.count());
	out.fill(0);
	uint8_t *to = out.ptrw();
	const uint8_t *is_land = land.ptr();
	std::vector<int32_t> list(1, start);
	to[start] = 1;
	while (!list.empty()) {
		const int h = list.back();
		list.pop_back();
		for (int direction = 0; direction < 6; direction++) {
			const int n = around.next(h / size.x, h % size.x, direction);
			if (n >= 0 && !to[n] && !is_land[n]) {
				to[n] = 1;
				list.push_back(n);
			}
		}
	}
	return out;
}

int MapTables::count_pairs(const PackedByteArray &bytes, int first, int second) {
	const uint8_t *byte = bytes.ptr();
	int count = 0;
	for (int64_t i = 0; i + 1 < bytes.size(); i += 2) {
		count += byte[i] == first && byte[i + 1] == second;
	}
	return count;
}

PackedFloat32Array MapTables::building_costs(const PackedByteArray &land, const PackedByteArray &owner, const PackedByteArray &terrain, const PackedInt32Array &ways,
		const PackedByteArray &allowed, const PackedFloat32Array &by_terrain, int reuse, double reuse_cost) {
	PackedFloat32Array out;
	ERR_FAIL_COND_V(owner.size() != land.size() || terrain.size() != land.size() || ways.size() != land.size() || by_terrain.size() != 256 || allowed.size() > 256, out);
	out.resize(land.size());
	float *to = out.ptrw();
	const uint8_t *lands = land.ptr(), *owners = owner.ptr(), *terrains = terrain.ptr();
	const int32_t *way = ways.ptr();
	const float *costs = by_terrain.ptr();
	uint8_t may[256] = {};
	std::memcpy(may, allowed.ptr(), allowed.size());
	for (int64_t c = 0; c < land.size(); c++) {
		to[c] = !lands[c] || !may[owners[c]] ? std::numeric_limits<float>::infinity() : (way[c] & reuse ? (float)reuse_cost : costs[terrains[c]]);
	}
	return out;
}

PackedFloat32Array MapTables::sea_costs(const PackedByteArray &land, double cost) {
	PackedFloat32Array out;
	out.resize(land.size());
	float *to = out.ptrw();
	const uint8_t *lands = land.ptr();
	for (int64_t c = 0; c < land.size(); c++) {
		to[c] = lands[c] ? std::numeric_limits<float>::infinity() : (float)cost;
	}
	return out;
}

Array MapTables::cells(const PackedFloat32Array &heights, const PackedByteArray &terrain, const Vector2i &picture, double pixels_per_km, double sea_level,
		const Vector2i &cells, double cell_km) {
	Array out;
	ERR_FAIL_COND_V(heights.size() != (int64_t)picture.x * picture.y || terrain.size() != heights.size(), out);
	PackedByteArray land, kind;
	land.resize((int64_t)cells.x * cells.y);
	kind.resize((int64_t)cells.x * cells.y);
	uint8_t *lands = land.ptrw(), *kinds = kind.ptrw();
	const float *height = heights.ptr();
	const uint8_t *terrains = terrain.ptr();
	for (int row = 0; row < cells.y; row++) {
		const float y = (float)((row + 0.5) * cell_km);
		const int py = (int)std::floor(y * pixels_per_km + 0.5);
		for (int col = 0; col < cells.x; col++) {
			const float x = (float)((col + 0.5) * cell_km);
			const int px = (int)std::floor(x * pixels_per_km + 0.5) % picture.x;
			const int64_t at = py < picture.y ? (int64_t)py * picture.x + px : -1;
			lands[row * cells.x + col] = at >= 0 && height[at] >= sea_level ? 1 : 0;
			kinds[row * cells.x + col] = at >= 0 ? terrains[at] : 0;
		}
	}
	out.append(land);
	out.append(kind);
	return out;
}

PackedByteArray MapTables::holders(const PackedInt32Array &hex_of_cell, const PackedByteArray &owner) {
	PackedByteArray out;
	out.resize(hex_of_cell.size());
	uint8_t *to = out.ptrw();
	const int32_t *hexes = hex_of_cell.ptr();
	const uint8_t *owners = owner.ptr();
	for (int64_t c = 0; c < hex_of_cell.size(); c++) {
		to[c] = hexes[c] >= 0 && hexes[c] < owner.size() ? owners[hexes[c]] : 0;
	}
	return out;
}

PackedFloat32Array MapTables::paces(const PackedByteArray &land, const PackedByteArray &terrain, const PackedFloat32Array &by_terrain) {
	PackedFloat32Array out;
	ERR_FAIL_COND_V(land.size() != terrain.size() || by_terrain.size() != 256, out);
	out.resize(land.size());
	const uint8_t *is_land = land.ptr(), *kind = terrain.ptr();
	const float *costs = by_terrain.ptr();
	float *to = out.ptrw();
	for (int64_t c = 0; c < land.size(); c++) {
		to[c] = is_land[c] ? costs[kind[c]] : std::numeric_limits<float>::infinity();
	}
	return out;
}

PackedInt32Array MapTables::with_bits(const PackedInt32Array &values, int bits) {
	PackedInt32Array out;
	const int32_t *from = values.ptr();
	for (int64_t i = 0; i < values.size(); i++) {
		if (from[i] & bits) {
			out.push_back((int32_t)i);
		}
	}
	return out;
}

// Hours per km along the roads for a kind of unit. `bonus`: how much faster the
// road of each cell is (0: there is none).
PackedFloat32Array MapTables::road_paces(const PackedFloat64Array &bonus, const PackedByteArray &terrain,
		const PackedFloat64Array &by_terrain, double speed) {
	PackedFloat32Array out;
	ERR_FAIL_COND_V(bonus.size() != terrain.size() || by_terrain.size() < 256, out);
	out.resize(bonus.size());
	float *to = out.ptrw();
	const double *b = bonus.ptr(), *factor = by_terrain.ptr();
	const uint8_t *t = terrain.ptr();
	for (int64_t i = 0; i < bonus.size(); i++) {
		to[i] = b[i] > 0.0 ? (float)(1.0 / (speed * b[i] * factor[t[i]])) : std::numeric_limits<float>::infinity();
	}
	return out;
}

// Only the part of a country's supply map where something is: [Rect2i, hours,
// towards]. The box may go on past the last column (round the world).
Array MapTables::boxed(const PackedFloat32Array &hours, const PackedInt32Array &towards, int cols) {
	Array out;
	ERR_FAIL_COND_V(cols <= 0 || hours.size() != towards.size() || hours.size() % cols != 0, out);
	const int rows = (int)(hours.size() / cols);
	const float *h = hours.ptr();
	const int32_t *t = towards.ptr();
	const float none = std::numeric_limits<float>::infinity();
	std::vector<uint8_t> used(cols, 0);
	int first_row = rows, last_row = -1;
	for (int row = 0; row < rows; row++) {
		for (int col = 0; col < cols; col++) {
			if (h[row * cols + col] < none) {
				used[col] = 1;
				first_row = std::min(first_row, row);
				last_row = row;
			}
		}
	}
	// The widest stretch of columns without anything is left out.
	int gap = 0, widest = 0, after = 0;
	for (int i = 0; i < cols * 2; i++) {
		gap = used[i % cols] ? 0 : std::min(gap + 1, cols);
		if (gap > widest) {
			widest = gap;
			after = (i + 1) % cols;
		}
	}
	const int width = cols - widest, height = std::max(0, last_row - first_row + 1);
	const Rect2i box(width > 0 ? after : 0, height > 0 ? first_row : 0, width, height);
	PackedFloat32Array small_hours;
	PackedInt32Array small_towards;
	small_hours.resize((int64_t)width * height);
	small_towards.resize((int64_t)width * height);
	float *to_hours = small_hours.ptrw();
	int32_t *to_towards = small_towards.ptrw();
	for (int row = 0; row < height; row++) {
		for (int col = 0; col < width; col++) {
			const int from = (box.position.y + row) * cols + (box.position.x + col) % cols;
			to_hours[row * width + col] = h[from];
			to_towards[row * width + col] = t[from];
		}
	}
	out.append(box);
	out.append(small_hours);
	out.append(small_towards);
	return out;
}

PackedFloat32Array MapTables::divided(const PackedFloat32Array &values, double by) {
	PackedFloat32Array out;
	out.resize(values.size());
	const float *from = values.ptr();
	float *to = out.ptrw();
	for (int64_t i = 0; i < values.size(); i++) {
		to[i] = (float)((double)from[i] / by);
	}
	return out;
}

void MapTables::_bind_methods() {
	ClassDB::bind_static_method("MapTables", D_METHOD("of_owner", "owner", "side"), &MapTables::of_owner);
	ClassDB::bind_static_method("MapTables", D_METHOD("shades", "owner", "values", "steps", "colours"), &MapTables::shades);
	ClassDB::bind_static_method("MapTables", D_METHOD("zones_held", "owner", "zone_of_hex", "zones", "sides", "mine"), &MapTables::zones_held);
	ClassDB::bind_static_method("MapTables", D_METHOD("zone_picture", "zone_of_hex", "theater_of_zone"), &MapTables::zone_picture);
	ClassDB::bind_static_method("MapTables", D_METHOD("abroad", "owner", "home", "side"), &MapTables::abroad);
	ClassDB::bind_static_method("MapTables", D_METHOD("by_owner", "owner", "count"), &MapTables::by_owner);
	ClassDB::bind_static_method("MapTables", D_METHOD("border", "owner", "side", "beside", "size"), &MapTables::border);
	ClassDB::bind_static_method("MapTables", D_METHOD("neighbours", "owner", "size"), &MapTables::neighbours);
	ClassDB::bind_static_method("MapTables", D_METHOD("middles", "hexes", "cols", "hex_km", "row_km"), &MapTables::middles);
	ClassDB::bind_static_method("MapTables", D_METHOD("taken", "values", "places"), &MapTables::taken);
	ClassDB::bind_static_method("MapTables", D_METHOD("grouped", "hexes", "labels"), &MapTables::grouped);
	ClassDB::bind_static_method("MapTables", D_METHOD("islands", "land", "size", "hex_km", "row_km"), &MapTables::islands);
	ClassDB::bind_static_method("MapTables", D_METHOD("pockets", "owner", "war_table", "sources", "size"), &MapTables::pockets);
	ClassDB::bind_static_method("MapTables", D_METHOD("nearest", "owner", "side", "at", "size", "hex_km", "row_km"), &MapTables::nearest);
	ClassDB::bind_static_method("MapTables", D_METHOD("inside", "points", "area", "width_km"), &MapTables::inside);
	ClassDB::bind_static_method("MapTables", D_METHOD("land_parts", "owner", "size", "countries", "least"), &MapTables::land_parts);
	ClassDB::bind_static_method("MapTables", D_METHOD("areas", "owner", "size", "of_row", "count"), &MapTables::areas);
	ClassDB::bind_static_method("MapTables", D_METHOD("add_up", "owner", "values", "count"), &MapTables::add_up);
	ClassDB::bind_static_method("MapTables", D_METHOD("times", "values", "owner", "factors"), &MapTables::times);
	ClassDB::bind_static_method("MapTables", D_METHOD("people", "bytes", "share"), &MapTables::people);
	ClassDB::bind_static_method("MapTables", D_METHOD("sea_bands", "coast", "size", "hex_km", "row_km", "near_km"), &MapTables::sea_bands);
	ClassDB::bind_static_method("MapTables", D_METHOD("before_coast", "coast", "hex", "size", "reach"), &MapTables::before_coast);
	ClassDB::bind_static_method("MapTables", D_METHOD("cut_off", "held", "lanes", "places", "size", "hex_km", "row_km", "cells", "cell_km"), &MapTables::cut_off);
	ClassDB::bind_static_method("MapTables", D_METHOD("sea_holders", "coast", "owner", "bands"), &MapTables::sea_holders);
	ClassDB::bind_static_method("MapTables", D_METHOD("building_costs", "land", "owner", "terrain", "ways", "allowed", "by_terrain", "reuse", "reuse_cost"), &MapTables::building_costs);
	ClassDB::bind_static_method("MapTables", D_METHOD("sea_costs", "land", "cost"), &MapTables::sea_costs);
	ClassDB::bind_static_method("MapTables", D_METHOD("building_place", "anchor", "where", "size", "hex_km", "row_km"), &MapTables::building_place);
	ClassDB::bind_static_method("MapTables", D_METHOD("open_sea", "land", "start", "size"), &MapTables::open_sea);
	ClassDB::bind_static_method("MapTables", D_METHOD("count_pairs", "bytes", "first", "second"), &MapTables::count_pairs);
	ClassDB::bind_static_method("MapTables", D_METHOD("cells", "heights", "terrain", "picture", "pixels_per_km", "sea_level", "cells", "cell_km"), &MapTables::cells);
	ClassDB::bind_static_method("MapTables", D_METHOD("holders", "hex_of_cell", "owner"), &MapTables::holders);
	ClassDB::bind_static_method("MapTables", D_METHOD("paces", "land", "terrain", "by_terrain"), &MapTables::paces);
	ClassDB::bind_static_method("MapTables", D_METHOD("with_bits", "values", "bits"), &MapTables::with_bits);
	ClassDB::bind_static_method("MapTables", D_METHOD("road_paces", "bonus", "terrain", "by_terrain", "speed"), &MapTables::road_paces);
	ClassDB::bind_static_method("MapTables", D_METHOD("boxed", "hours", "towards", "cols"), &MapTables::boxed);
	ClassDB::bind_static_method("MapTables", D_METHOD("divided", "values", "by"), &MapTables::divided);
}

} // namespace empire
