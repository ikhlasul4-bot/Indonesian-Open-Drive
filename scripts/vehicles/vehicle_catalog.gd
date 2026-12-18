class_name VehicleCatalog
extends RefCounted
## Loads every VehicleData resource from res://resources/vehicles/.

const DIR := "res://resources/vehicles/"
static var _cache: Dictionary = {}
static var _order: Array = []

static func all() -> Array:
	_ensure()
	var out := []
	for id in _order:
		out.append(_cache[id])
	return out

static func get_data(id: String) -> VehicleData:
	_ensure()
	return _cache.get(id)

static func has(id: String) -> bool:
	_ensure()
	return _cache.has(id)

static func _ensure() -> void:
	if not _cache.is_empty():
		return
	var files := ResourceLoader.list_directory(DIR)
	var list := []
	for f in files:
		if f.ends_with(".tres") or f.ends_with(".res"):
			var r = load(DIR + f)
			if r is VehicleData:
				list.append(r)
	list.sort_custom(func(a, b): return a.price < b.price)
	for r in list:
		_cache[r.id] = r
		_order.append(r.id)
