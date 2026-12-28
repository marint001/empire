// Squares: things sorted by the 40 km square of the map they are in, so that
// whoever looks for something nearby only has to look into a few squares.
#pragma once

#include <cstdint>
#include <vector>

namespace empire {

class Squares {
	struct Slot {
		int64_t key = INT64_MIN;
		int start = 0, count = 0;
	};
	std::vector<Slot> slots; // a hash table
	uint64_t mask = 0;
	std::vector<int> items;

	size_t place_of(int64_t key) const {
		size_t i = ((uint64_t)key * 0x9E3779B97F4A7C15ull >> 32) & mask;
		while (slots[i].key != key && slots[i].key != INT64_MIN) {
			i = (i + 1) & mask;
		}
		return i;
	}

public:
	struct List {
		const int *first = nullptr;
		int count = 0;
		const int *begin() const { return first; }
		const int *end() const { return first + count; }
	};

	// Thing values[i] is in square keys[i]. They keep their order in each square.
	void build(const std::vector<int64_t> &keys, const std::vector<int> &values) {
		size_t size = 16;
		while (size < keys.size() * 2) {
			size *= 2;
		}
		mask = size - 1;
		slots.assign(size, Slot());
		for (const int64_t key : keys) {
			Slot &slot = slots[place_of(key)];
			slot.key = key;
			slot.count++;
		}
		int start = 0;
		for (Slot &slot : slots) {
			slot.start = start;
			start += slot.count;
			slot.count = 0;
		}
		items.resize(keys.size());
		for (size_t i = 0; i < keys.size(); i++) {
			Slot &slot = slots[place_of(keys[i])];
			items[slot.start + slot.count++] = values[i];
		}
	}

	List find(int64_t key) const {
		if (slots.empty()) {
			return List();
		}
		const Slot &slot = slots[place_of(key)];
		return List{ items.data() + slot.start, slot.key == key ? slot.count : 0 };
	}
};

} // namespace empire
