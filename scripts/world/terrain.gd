class_name Terrain
extends RefCounted
## Deterministic terrain + land-use for the whole island, evaluated on demand.
## natural_height(): the landscape before roads.
## height(): final ground height with roads cut/filled into the terrain.
## Everything is a pure function of (x, z) so chunks can be built in any order,
## unloaded and rebuilt identically.

enum Use { GRASS, PADDY, FOREST, VILLAGE, URBAN, SUBURB, TEA, BEACH, GARDEN, SEA, SHOULDER }

const PADDY_CELL := Vector2(34.0, 24.0)
const PADDY_DIKE := 0.7

var layout: Dictionary
var roads: RoadNetwork
var sea_level := 0.0
var _n_low := FastNoiseLite.new()
var _n_ridge := FastNoiseLite.new()
var _n_detail := FastNoiseLite.new()
var _n_use := FastNoiseLite.new()
var _zones: Array = []
var _mountains: Array = []
var _places: Array = []

func _init(world_layout: Dictionary) -> void:
	layout = world_layout
	sea_level = float(layout.get("sea_level", 0.0))
	_n_low.seed = 1337
	_n_low.frequency = 0.0016
	_n_low.fractal_octaves = 3
	_n_ridge.seed = 4242
	_n_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_ridge.frequency = 0.0026
	_n_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_n_ridge.fractal_octaves = 4
	_n_detail.seed = 99
	_n_detail.frequency = 0.012
	_n_detail.fractal_octaves = 2
	_n_use.seed = 777
	_n_use.frequency = 0.004
	for z in layout.get("zones", []):
		var r: Array = z["rect"]
		_zones.append({"type": z["type"], "rect": Rect2(r[0], r[1], r[2] - r[0], r[3] - r[1])})
	for m in layout.get("mountains", []):
		_mountains.append(Vector4(m["x"], m["z"], m["r"], m["h"]))
	for p in layout.get("places", []):
		_places.append(p)

# ------------------------------------------------------------------ masks
func zone_weight(type: String, x: float, z: float, margin := 120.0) -> float:
	var w := 0.0
	for zn in _zones:
		if zn["type"] != type:
			continue
		var r: Rect2 = zn["rect"]
		var dx := maxf(maxf(r.position.x - x, x - r.end.x), 0.0)
		var dz := maxf(maxf(r.position.y - z, z - r.end.y), 0.0)
		var d := sqrt(dx * dx + dz * dz)
		w = maxf(w, 1.0 - clampf(d / margin, 0.0, 1.0))
	return w

func mountain_height(x: float, z: float) -> float:
	var h := 0.0
	for m in _mountains:
		var d := Vector2(x - m.x, z - m.y).length()
		var f := clampf(1.0 - d / m.z, 0.0, 1.0)
		f = f * f * (3.0 - 2.0 * f)
		h = maxf(h, f * m.w)
	return h

func place_at(x: float, z: float) -> Dictionary:
	for p in _places:
		var d := Vector2(x - p["x"], z - p["z"]).length()
		if d < p["radius"]:
			return p
	return {}

func village_weight(x: float, z: float) -> float:
	var w := 0.0
	for p in _places:
		if p["region"] != "village" and p["region"] != "mountain":
			continue
		var d := Vector2(x - p["x"], z - p["z"]).length()
		w = maxf(w, 1.0 - clampf((d - p["radius"] * 0.6) / (p["radius"] * 0.6), 0.0, 1.0))
	return w

# ------------------------------------------------------------------ heights
func natural_height(x: float, z: float) -> float:
	return _natural(x, z, mountain_height(x, z))

func _natural(x: float, z: float, mh: float) -> float:
	var low := _n_low.get_noise_2d(x, z)
	var h := 9.0 + low * 6.0
	if mh > 0.5:
		var ridge := (_n_ridge.get_noise_2d(x, z) + 1.0) * 0.5
		h += mh * (0.72 + 0.45 * ridge) + mh * 0.06 * _n_detail.get_noise_2d(x, z)
	# coastline in the south
	var coast := 1450.0 + _n_low.get_noise_2d(x * 0.7, 900.0) * 90.0
	if z > coast - 200.0:
		var t := smoothstep(coast - 200.0, coast + 260.0, z)
		h = lerpf(h, -9.0, t)
	# urban areas are graded flat
	var u := maxf(zone_weight("city", x, z, 260.0), zone_weight("suburb", x, z, 220.0))
	if u > 0.0:
		h = lerpf(h, 11.0 + low * 1.5, u)
	# lowland rice plains are very flat
	var flat := (1.0 - clampf(mh / 60.0, 0.0, 1.0)) * (1.0 - u)
	if flat > 0.0 and z < coast - 150.0:
		h = lerpf(h, 8.0 + low * 2.5, flat * 0.75)
	return h

## Paddy fields are flat plots, which also creates terraces on slopes.
func paddy_cell(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / PADDY_CELL.x), floori(z / PADDY_CELL.y))

func paddy_cell_height(c: Vector2i) -> float:
	var cx := (c.x + 0.5) * PADDY_CELL.x
	var cz := (c.y + 0.5) * PADDY_CELL.y
	return snappedf(natural_height(cx, cz), 0.25)

func is_paddy_cell(c: Vector2i) -> bool:
	var cx := (c.x + 0.5) * PADDY_CELL.x
	var cz := (c.y + 0.5) * PADDY_CELL.y
	if _base_use(cx, cz) != Use.PADDY:
		return false
	var hsh := _hash2(c.x, c.y)
	return hsh % 100 < 86

## 0 flooded seedlings, 1 young, 2 lush green, 3 ripening gold, 4 harvested
func paddy_stage(c: Vector2i) -> int:
	var season := (_n_use.get_noise_2d(c.x * PADDY_CELL.x * 0.5, c.y * PADDY_CELL.y * 0.5) + 1.0) * 2.5
	var jitter := (_hash2(c.x * 3, c.y * 7) % 100) / 100.0 - 0.5
	return clampi(int(season + jitter * 1.4), 0, 4)

func height(x: float, z: float) -> float:
	var h := natural_height(x, z)
	if roads == null:
		return h
	# paddy plots: flatten to the plot level
	var c := paddy_cell(x, z)
	var use := _base_use(x, z)
	if use == Use.PADDY and is_paddy_cell(c):
		var ph := paddy_cell_height(c)
		var lx := fposmod(x, PADDY_CELL.x)
		var lz := fposmod(z, PADDY_CELL.y)
		var edge := minf(minf(lx, PADDY_CELL.x - lx), minf(lz, PADDY_CELL.y - lz))
		h = ph - 0.25 + clampf((PADDY_DIKE - edge) / PADDY_DIKE, 0.0, 1.0) * 0.45
	var inf: Vector3 = roads.road_influence(x, z)
	# inf = (road height, weight, distance beyond edge)
	if inf.y > 0.0:
		h = lerpf(h, inf.x - 0.12, inf.y)
	return h

## Fast path for chunk meshes: fills heights and colours of an n x n grid in
## one pass (shares the expensive intermediate values per vertex).
func fill_grid(origin: Vector2, step: float, n: int, heights: PackedFloat32Array, colors: PackedColorArray, row0 := 0, row1 := -1) -> void:
	if row1 < 0:
		row1 = n
	var cell_cache := {}
	for j in range(row0, row1):
		var z := origin.y + j * step
		for i in n:
			var x := origin.x + i * step
			var mh := mountain_height(x, z)
			var nh := _natural(x, z, mh)
			var use := _base_use2(x, z, nh, mh)
			var h := nh
			var c: Color
			var cell := paddy_cell(x, z)
			var info: Vector3 = Vector3.ZERO
			if use == Use.PADDY:
				if not cell_cache.has(cell):
					cell_cache[cell] = Vector3(1.0 if is_paddy_cell(cell) else 0.0, paddy_cell_height(cell), paddy_stage(cell))
				info = cell_cache[cell]
			if use == Use.PADDY and info.x > 0.5:
				var lx := fposmod(x, PADDY_CELL.x)
				var lz := fposmod(z, PADDY_CELL.y)
				var edge := minf(minf(lx, PADDY_CELL.x - lx), minf(lz, PADDY_CELL.y - lz))
				h = info.y - 0.25 + clampf((PADDY_DIKE - edge) / PADDY_DIKE, 0.0, 1.0) * 0.45
				if edge > PADDY_DIKE:
					c = STAGE_COLORS[int(info.z)]
				else:
					c = Color(0.28, 0.42, 0.12)
			else:
				if use == Use.PADDY:
					use = Use.GARDEN
				c = USE_COLORS[use]
			if roads:
				var inf: Vector3 = roads.road_influence(x, z)
				if inf.y > 0.0:
					h = lerpf(h, inf.x - 0.12, inf.y)
					if inf.z < 2.0:
						c = c.lerp(USE_COLORS[Use.SHOULDER], clampf(1.0 - inf.z / 2.0, 0.0, 1.0) * 0.85)
			var n2 := _n_detail.get_noise_2d(x * 3.0, z * 3.0)
			c = c.lightened(n2 * 0.06) if n2 > 0.0 else c.darkened(-n2 * 0.08)
			var idx := j * n + i
			heights[idx] = h
			colors[idx] = c

# ------------------------------------------------------------------ land use
func _base_use(x: float, z: float) -> int:
	var mh := mountain_height(x, z)
	return _base_use2(x, z, _natural(x, z, mh), mh)

func _base_use2(x: float, z: float, nh: float, mh: float) -> int:
	if zone_weight("city", x, z, 1.0) > 0.5:
		return Use.URBAN
	if zone_weight("suburb", x, z, 1.0) > 0.5:
		return Use.SUBURB
	if nh < sea_level - 0.4:
		return Use.SEA
	if nh < sea_level + 2.2 and z > 1200.0:
		return Use.BEACH
	if village_weight(x, z) > 0.55:
		return Use.VILLAGE
	if mh > 60.0:
		var tea := _n_use.get_noise_2d(x * 1.7, z * 1.7)
		if nh > 150.0 and nh < 420.0 and tea > 0.05:
			return Use.TEA
		return Use.FOREST
	if zone_weight("highway", x, z, 1.0) > 0.5 and absf(_n_use.get_noise_2d(x, z)) < 0.12:
		return Use.GRASS
	var g := _n_use.get_noise_2d(x, z)
	if z > 1100.0:
		return Use.GARDEN if g > -0.25 else Use.PADDY
	if mh > 25.0:
		return Use.GARDEN if g > 0.2 else Use.PADDY
	return Use.GARDEN if g > 0.32 else Use.PADDY

func landuse(x: float, z: float) -> int:
	var u := _base_use(x, z)
	if u == Use.PADDY and not is_paddy_cell(paddy_cell(x, z)):
		return Use.GARDEN
	return u

func region_at(x: float, z: float) -> String:
	if zone_weight("city", x, z, 1.0) > 0.5:
		return "city"
	if zone_weight("suburb", x, z, 1.0) > 0.5:
		return "suburb"
	if zone_weight("highway", x, z, 1.0) > 0.5:
		return "highway"
	if mountain_height(x, z) > 70.0:
		return "mountain"
	if village_weight(x, z) > 0.4:
		return "village"
	return "rice"

## Paddy ground colour per growth stage (also the far-LOD look of the crop).
const STAGE_COLORS := [Color(0.27, 0.32, 0.28), Color(0.34, 0.5, 0.19), Color(0.27, 0.47, 0.14), Color(0.6, 0.56, 0.24), Color(0.52, 0.45, 0.27)]
## Crop colour for the rice shells per stage.
const CROP_COLORS := [Color(0.4, 0.6, 0.22), Color(0.38, 0.62, 0.2), Color(0.3, 0.55, 0.15), Color(0.75, 0.66, 0.25), Color(0.55, 0.48, 0.3)]

const USE_COLORS := {
	Use.GRASS: Color(0.25, 0.37, 0.1),
	Use.PADDY: Color(0.27, 0.4, 0.11),
	Use.FOREST: Color(0.13, 0.22, 0.07),
	Use.VILLAGE: Color(0.3, 0.35, 0.14),
	Use.URBAN: Color(0.36, 0.36, 0.33),
	Use.SUBURB: Color(0.26, 0.37, 0.12),
	Use.TEA: Color(0.16, 0.3, 0.08),
	Use.BEACH: Color(0.76, 0.69, 0.52),
	Use.GARDEN: Color(0.22, 0.34, 0.1),
	Use.SEA: Color(0.55, 0.5, 0.38),
	Use.SHOULDER: Color(0.38, 0.32, 0.22),
}

func ground_color(x: float, z: float) -> Color:
	var u := landuse(x, z)
	var c: Color = USE_COLORS[u]
	if u == Use.PADDY:
		var cell := paddy_cell(x, z)
		var lx := fposmod(x, PADDY_CELL.x)
		var lz := fposmod(z, PADDY_CELL.y)
		var edge := minf(minf(lx, PADDY_CELL.x - lx), minf(lz, PADDY_CELL.y - lz))
		if edge > PADDY_DIKE:
			c = Color(0.3, 0.27, 0.18) if paddy_stage(cell) != 4 else Color(0.55, 0.47, 0.28)
		else:
			c = Color(0.28, 0.42, 0.12)
	if roads:
		var inf: Vector3 = roads.road_influence(x, z)
		if inf.y > 0.0 and inf.z < 2.0:
			c = c.lerp(USE_COLORS[Use.SHOULDER], clampf(1.0 - inf.z / 2.0, 0.0, 1.0) * 0.85)
	var n := _n_detail.get_noise_2d(x * 3.0, z * 3.0)
	return c.lightened(n * 0.06) if n > 0.0 else c.darkened(-n * 0.08)

static func _hash2(x: int, y: int) -> int:
	var h := x * 374761393 + y * 668265263
	h = (h ^ (h >> 13)) * 1274126177
	return absi(h ^ (h >> 16))
