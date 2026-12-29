#include "route_search.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/vector2i.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <unordered_map>
#include <utility>
#include <vector>

using namespace godot;

namespace empire {

namespace {

constexpr float INF_F = std::numeric_limits<float>::infinity();

// The 8 directions, in the order of MovementGrid.STEPS.
constexpr int STEP_X[8] = { 1, -1, 0, 0, 1, 1, -1, -1 };
constexpr int STEP_Y[8] = { 0, 0, 1, -1, 1, -1, 1, -1 };
const double STEP_LENGTH[8] = { 1, 1, 1, 1, 1.41421356f, 1.41421356f, 1.41421356f, 1.41421356f };

// The same binary heap as MinHeap.gd, so that of two equally good ways both
// versions choose the same one.
struct Heap {
	struct Entry {
		float cost;
		int item;
	};
	std::vector<Entry> list;

	void push(int item, double cost) {
		list.push_back({ (float)cost, item });
		size_t i = list.size() - 1;
		while (i > 0) {
			size_t parent = (i - 1) >> 1;
			if (list[parent].cost <= list[i].cost) {
				break;
			}
			std::swap(list[i], list[parent]);
			i = parent;
		}
	}

	Entry pop() {
		Entry top = list[0];
		size_t last = list.size() - 1;
		std::swap(list[0], list[last]);
		list.pop_back();
		size_t i = 0;
		while (true) {
			size_t smallest = i;
			size_t l = 2 * i + 1;
			size_t r = l + 1;
			if (l < last && list[l].cost < list[smallest].cost) {
				smallest = l;
			}
			if (r < last && list[r].cost < list[smallest].cost) {
				smallest = r;
			}
			if (smallest == i) {
				break;
			}
			std::swap(list[i], list[smallest]);
			i = smallest;
		}
		return top;
	}
};

// The working memory of one search. After use only the cells that were touched
// are wiped, so a small search on a huge map stays quick.
struct Page {
	std::vector<float> best;
	std::vector<int32_t> came_from;
	std::vector<uint8_t> done;
	std::vector<int32_t> touched;
	Heap heap;

	void begin(int count) {
		if ((int)best.size() != count) {
			best.assign(count, INF_F);
			came_from.assign(count, -1);
			done.assign(count, 0);
		} else {
			for (int c : touched) {
				best[c] = INF_F;
				came_from[c] = -1;
				done[c] = 0;
			}
		}
		touched.clear();
		heap.list.clear();
	}

	void reach(int c, double cost, int from) {
		if (best[c] == INF_F) {
			touched.push_back(c);
		}
		best[c] = (float)cost;
		came_from[c] = from;
		heap.push(c, cost);
	}
};

// Three pages for each thread: find() needs three searches side by side.
Page &page(int number) {
	static thread_local Page pages[3];
	return pages[number];
}

using Lanes = std::unordered_map<int, std::vector<std::pair<int, double>>>;

Lanes read_lanes(const Dictionary &lanes, int count) {
	Lanes out;
	Array cells = lanes.keys();
	for (int64_t i = 0; i < cells.size(); i++) {
		Array list = lanes[cells[i]];
		std::vector<std::pair<int, double>> &links = out[(int)cells[i]];
		for (int64_t k = 0; k < list.size(); k++) {
			Array link = list[k];
			int to = link[0];
			if (to >= 0 && to < count) {
				links.push_back({ to, (double)link[1] });
			}
		}
	}
	return out;
}

struct Map {
	int cols = 0;
	int rows = 0;
	double cell_km = 0.0;
	OpenCosts open;
	const float *road = nullptr;
	const float *rail = nullptr;
	const int32_t *ways = nullptr;
	// One cell that costs something else for this search only (the goal, when it
	// is mostly sea).
	int special = -1;
	float special_cost = 0.0f;

	float cost(int c) const { return c == special ? special_cost : open[c]; }
	int count() const { return cols * rows; }
	int column_gap(int a, int b) const {
		int d = std::abs(a - b);
		return std::min(d, cols - d);
	}
};

// Dijkstra's search from every cell already put on the page with reach().
void run(Page &p, const Map &map, int around, int radius, bool only_ways, const Lanes &lanes) {
	const int ax = around % map.cols;
	const int ay = around / map.cols;
	const bool limited = radius > 0;
	while (!p.heap.list.empty()) {
		const Heap::Entry entry = p.heap.pop();
		const double g = entry.cost;
		const int c = entry.item;
		if (p.done[c]) {
			continue; // an old entry: already reached at least as quickly
		}
		p.done[c] = 1;
		const float own = map.cost(c);
		const double here = own != INF_F ? own : 1.0;
		if (!lanes.empty()) {
			auto it = lanes.find(c);
			if (it != lanes.end()) {
				for (const std::pair<int, double> &lane : it->second) {
					const double lg = g + lane.second;
					if (map.cost(lane.first) != INF_F && lg < p.best[lane.first]) {
						p.reach(lane.first, lg, c);
					}
				}
			}
		}
		const int leaving = map.ways ? map.ways[c] : 0;
		if (only_ways && (leaving & 0xffff) == 0) {
			continue;
		}
		const int cx = c % map.cols;
		const int cy = c / map.cols;
		for (int i = 0; i < 8; i++) {
			const bool by_rail = leaving & (1 << i);
			const bool by_road = leaving & (256 << i);
			if (only_ways && !by_rail && !by_road) {
				continue;
			}
			int nx = cx + STEP_X[i];
			const int ny = cy + STEP_Y[i];
			if (ny < 0 || ny >= map.rows) {
				continue;
			}
			if (nx < 0) {
				nx += map.cols;
			} else if (nx >= map.cols) {
				nx -= map.cols;
			}
			if (limited && (map.column_gap(nx, ax) > radius || std::abs(ny - ay) > radius)) {
				continue;
			}
			const int n = ny * map.cols + nx;
			const float there = map.cost(n);
			if (there == INF_F) {
				continue;
			}
			double pace; // hours per km, twice
			if (by_rail) {
				pace = (double)map.rail[c] + map.rail[n];
			} else if (by_road) {
				pace = (double)map.road[c] + map.road[n];
			} else if (i >= 4 && (map.cost(cy * map.cols + nx) == INF_F || map.cost(ny * map.cols + cx) == INF_F)) {
				continue; // no cutting corners past cells that cannot be entered
			} else {
				pace = here + there;
			}
			const double ng = g + STEP_LENGTH[i] * map.cell_km * pace * 0.5;
			if (ng < p.best[n]) {
				p.reach(n, ng, c);
			}
		}
	}
}

// The cells from start to goal, following came_from backwards.
std::vector<int32_t> route(const Page &p, int start, int goal) {
	std::vector<int32_t> cells;
	for (int c = goal; c != -1; c = p.came_from[c]) {
		cells.push_back(c);
		if (c == start) {
			break;
		}
	}
	std::reverse(cells.begin(), cells.end());
	return cells;
}

PackedInt32Array pack(const std::vector<int32_t> &cells) {
	PackedInt32Array out;
	out.resize((int64_t)cells.size());
	std::copy(cells.begin(), cells.end(), out.ptrw());
	return out;
}

bool make_map(Map &map, const PackedFloat32Array &open, const Array &limits, const PackedFloat32Array &road,
		const PackedFloat32Array &rail, const PackedInt32Array &ways, const Vector2i &size, double cell_km) {
	map.cols = size.x;
	map.rows = size.y;
	map.cell_km = cell_km;
	ERR_FAIL_COND_V_MSG(size.x < 3 || size.y < 1 || open.size() != (int64_t)size.x * size.y, false, "Cost table and map size differ.");
	if (!map.open.set(open, limits)) {
		return false;
	}
	if (ways.size() == open.size()) {
		map.ways = ways.ptr();
		bool lines = road.size() == open.size() && rail.size() == open.size();
		if (!lines) {
			// Tables without roads (ships): the ways must be empty as well.
			map.ways = nullptr;
		} else {
			map.road = road.ptr();
			map.rail = rail.ptr();
		}
	}
	return true;
}

} // namespace

Array RouteSearch::spread(const Dictionary &starts, const PackedFloat32Array &open, const Array &limits,
		const PackedFloat32Array &road, const PackedFloat32Array &rail, const PackedInt32Array &ways,
		const Vector2i &size, double cell_km, int around, int radius, bool only_ways, const Dictionary &lanes) {
	Array out;
	Map map;
	if (!make_map(map, open, limits, road, rail, ways, size, cell_km)) {
		return out;
	}
	const int count = map.count();
	Page &p = page(0);
	p.begin(count);
	Array cells = starts.keys();
	for (int64_t i = 0; i < cells.size(); i++) {
		const int c = cells[i];
		ERR_FAIL_INDEX_V(c, count, out);
		p.reach(c, (double)starts[cells[i]], -1);
	}
	run(p, map, around, radius, only_ways, read_lanes(lanes, count));
	PackedFloat32Array best;
	best.resize(count);
	std::copy(p.best.begin(), p.best.end(), best.ptrw());
	PackedInt32Array came_from;
	came_from.resize(count);
	std::copy(p.came_from.begin(), p.came_from.end(), came_from.ptrw());
	out.append(best);
	out.append(came_from);
	return out;
}

PackedFloat32Array RouteSearch::hours_to(int start, const PackedInt32Array &goals, const PackedFloat32Array &open, const Array &limits,
		const PackedFloat32Array &road, const PackedFloat32Array &rail, const PackedInt32Array &ways,
		const Vector2i &size, double cell_km, int radius, bool only_ways) {
	PackedFloat32Array out;
	Map map;
	if (!make_map(map, open, limits, road, rail, ways, size, cell_km)) {
		return out;
	}
	ERR_FAIL_INDEX_V(start, map.count(), out);
	Page &p = page(0);
	p.begin(map.count());
	p.reach(start, 0.0, -1);
	run(p, map, start, radius, only_ways, Lanes());
	for (int64_t i = 0; i < goals.size(); i++) {
		out.push_back(goals[i] >= 0 && goals[i] < map.count() ? p.best[goals[i]] : INF_F);
	}
	return out;
}

PackedInt32Array RouteSearch::a_star(int start, int goal, const PackedFloat32Array &cost, const Vector2i &size,
		double cell_km, double min_cost, double goal_cost) {
	PackedInt32Array none;
	Map map;
	if (start < 0 || goal < 0 || !make_map(map, cost, Array(), PackedFloat32Array(), PackedFloat32Array(), PackedInt32Array(), size, cell_km)) {
		return none;
	}
	ERR_FAIL_INDEX_V(start, map.count(), none);
	ERR_FAIL_INDEX_V(goal, map.count(), none);
	if (map.open[goal] > goal_cost) {
		map.special = goal;
		map.special_cost = (float)goal_cost;
	}
	Page &p = page(0);
	p.begin(map.count());
	const int goal_col = goal % map.cols;
	const int goal_row = goal / map.cols;
	p.reach(start, 0.0, -1);
	while (!p.heap.list.empty()) {
		const int c = p.heap.pop().item;
		if (c == goal) {
			return pack(route(p, start, goal));
		}
		if (p.done[c]) {
			continue;
		}
		p.done[c] = 1;
		const double here = c == start ? 1.0 : (double)map.cost(c);
		const int cx = c % map.cols;
		const int cy = c / map.cols;
		for (int i = 0; i < 8; i++) {
			int nx = cx + STEP_X[i];
			const int ny = cy + STEP_Y[i];
			if (ny < 0 || ny >= map.rows) {
				continue;
			}
			if (nx < 0) {
				nx += map.cols;
			} else if (nx >= map.cols) {
				nx -= map.cols;
			}
			const int n = ny * map.cols + nx;
			const float there = map.cost(n);
			if (p.done[n] || there == INF_F) {
				continue;
			}
			if (i >= 4 && (map.cost(cy * map.cols + nx) == INF_F || map.cost(ny * map.cols + cx) == INF_F)) {
				continue;
			}
			const double g = p.best[c] + STEP_LENGTH[i] * map.cell_km * (here + there) * 0.5;
			if (g < p.best[n]) {
				if (p.best[n] == INF_F) {
					p.touched.push_back(n);
				}
				p.best[n] = (float)g;
				p.came_from[n] = c;
				// (Vector2.length() works with 32-bit numbers.)
				const float dx = (float)map.column_gap(nx, goal_col);
				const float dy = (float)(ny - goal_row);
				const double left = (double)std::sqrt(dx * dx + dy * dy) * map.cell_km * min_cost;
				p.heap.push(n, g + left);
			}
		}
	}
	return none;
}

Array RouteSearch::find(int s, int t, const PackedFloat32Array &open, const Array &limits, const PackedFloat32Array &road,
		const PackedFloat32Array &rail, const PackedInt32Array &ways, const Vector2i &size, double cell_km,
		int local_radius, const Dictionary &lanes) {
	Array out;
	out.append(PackedInt32Array());
	out.append(0.0);
	Map map;
	if (s < 0 || t < 0 || !make_map(map, open, limits, road, rail, ways, size, cell_km)) {
		return out;
	}
	const int count = map.count();
	ERR_FAIL_INDEX_V(s, count, out);
	ERR_FAIL_INDEX_V(t, count, out);
	if (map.open[t] == INF_F) {
		map.special = t; // a coastal target: it can be entered at walking pace
		map.special_cost = (float)(1.0 / 5.0);
	}
	std::vector<int32_t> cells;
	if (s == t) {
		cells.push_back(s);
		out[0] = pack(cells);
		return out;
	}
	const Lanes no_lanes;
	const Lanes links = read_lanes(lanes, count);
	Page &near_start = page(0);
	near_start.begin(count);
	near_start.reach(s, 0.0, -1);
	run(near_start, map, s, local_radius, false, no_lanes);
	Page &near_goal = page(1);
	near_goal.begin(count);
	near_goal.reach(t, 0.0, -1);
	run(near_goal, map, t, local_radius, false, no_lanes);
	double best_hours = std::numeric_limits<double>::infinity();

	// Candidate 1: straight there, if the goal is close.
	if (near_start.best[t] < INF_F) {
		best_hours = near_start.best[t];
		cells = route(near_start, s, t);
	}

	// Candidate 2: get on the road and rail network, ride it, get off near the goal.
	auto around = [&](int centre) {
		std::vector<int32_t> list;
		const int cx = centre % map.cols;
		const int cy = centre / map.cols;
		for (int y = std::max(0, cy - local_radius); y < std::min(map.rows, cy + local_radius + 1); y++) {
			for (int x = cx - local_radius; x <= cx + local_radius; x++) {
				list.push_back(y * map.cols + ((x % map.cols) + map.cols) % map.cols);
			}
		}
		return list;
	};
	if (map.ways) {
		Page &network = page(2);
		network.begin(count);
		for (int c : around(s)) {
			if (map.ways[c] && near_start.best[c] < INF_F) {
				network.reach(c, near_start.best[c], -1);
			}
		}
		if (!network.heap.list.empty()) {
			run(network, map, 0, 0, true, links);
			int exit = -1;
			for (int c : around(t)) {
				if (map.ways[c] && network.best[c] < INF_F && near_goal.best[c] < INF_F) {
					const double total = (double)network.best[c] + near_goal.best[c];
					if (total < best_hours) {
						best_hours = total;
						exit = c;
					}
				}
			}
			if (exit >= 0) {
				std::vector<int32_t> ride;
				for (int c = exit; c != -1; c = network.came_from[c]) {
					ride.push_back(c);
				}
				std::reverse(ride.begin(), ride.end());
				cells = route(near_start, s, ride[0]);
				cells.insert(cells.end(), ride.begin() + 1, ride.end());
				for (int c = near_goal.came_from[exit]; c != -1; c = near_goal.came_from[c]) {
					cells.push_back(c);
				}
			}
		}
	}

	if (cells.empty()) {
		// Candidate 3: no roads near either end: search everywhere, ships included.
		near_start.begin(count);
		near_start.reach(s, 0.0, -1);
		run(near_start, map, 0, 0, false, links);
		if (near_start.best[t] == INF_F) {
			return out;
		}
		cells = route(near_start, s, t);
		best_hours = near_start.best[t];
	}
	out[0] = pack(cells);
	out[1] = best_hours;
	return out;
}

void RouteSearch::_bind_methods() {
	ClassDB::bind_static_method("RouteSearch", D_METHOD("spread", "starts", "open", "limits", "road", "rail", "ways", "size", "cell_km", "around", "radius", "only_ways", "lanes"), &RouteSearch::spread);
	ClassDB::bind_static_method("RouteSearch", D_METHOD("hours_to", "start", "goals", "open", "limits", "road", "rail", "ways", "size", "cell_km", "radius", "only_ways"), &RouteSearch::hours_to);
	ClassDB::bind_static_method("RouteSearch", D_METHOD("a_star", "start", "goal", "cost", "size", "cell_km", "min_cost", "goal_cost"), &RouteSearch::a_star);
	ClassDB::bind_static_method("RouteSearch", D_METHOD("find", "start", "goal", "open", "limits", "road", "rail", "ways", "size", "cell_km", "local_radius", "lanes"), &RouteSearch::find);
}

} // namespace empire
