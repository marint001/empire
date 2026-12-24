## MinHeap: a "priority queue" that always hands back the item with the
## smallest cost first. Used by the searches that find borders and routes
## (Dijkstra's algorithm and A*).
##
## It is a binary heap: a standard structure that keeps the smallest item on
## top, and needs only a few swaps for each item added or removed.
##
##     var heap := MinHeap.new()
##     heap.push(42, 3.5)         # item 42 with cost 3.5
##     var cost := heap.top_cost() # 3.5
##     var item := heap.pop()      # 42
class_name MinHeap
extends RefCounted

var _items := PackedInt32Array()
var _costs := PackedFloat32Array()


func is_empty() -> bool:
	return _items.is_empty()


func size() -> int:
	return _items.size()


func push(item: int, cost: float) -> void:
	_items.append(item)
	_costs.append(cost)
	var i := _items.size() - 1
	while i > 0:
		var parent := (i - 1) >> 1
		if _costs[parent] <= _costs[i]:
			break
		_swap(i, parent)
		i = parent


## The cost of the item pop() would return next.
func top_cost() -> float:
	return _costs[0]


## Remove and return the item with the smallest cost.
func pop() -> int:
	var top := _items[0]
	var last := _items.size() - 1
	_swap(0, last)
	_items.resize(last)
	_costs.resize(last)
	var i := 0
	while true:
		var smallest := i
		var l := 2 * i + 1
		var r := l + 1
		if l < last and _costs[l] < _costs[smallest]:
			smallest = l
		if r < last and _costs[r] < _costs[smallest]:
			smallest = r
		if smallest == i:
			break
		_swap(i, smallest)
		i = smallest
	return top


func _swap(a: int, b: int) -> void:
	var item := _items[a]
	_items[a] = _items[b]
	_items[b] = item
	var cost := _costs[a]
	_costs[a] = _costs[b]
	_costs[b] = cost
