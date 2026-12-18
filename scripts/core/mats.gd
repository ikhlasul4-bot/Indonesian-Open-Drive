class_name Mats
extends RefCounted
## Shared material library. Materials are cached so that every chunk, car and
## prop reuses the same few materials (fewer state changes / draw-call batches).

static var _cache: Dictionary = {}

static func _cached(key: String, maker: Callable) -> Material:
	if not _cache.has(key):
		_cache[key] = maker.call()
	return _cache[key]

static func vertex_color(rough := 0.85, metal := 0.0) -> StandardMaterial3D:
	return _cached("vc_%.2f_%.2f" % [rough, metal], func():
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = rough
		m.metallic = metal
		return m)

static func vertex_color_unshaded() -> StandardMaterial3D:
	return _cached("vc_unshaded", func():
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		return m)

static func shader_mat(key: String, path: String) -> ShaderMaterial:
	return _cached(key, func():
		var m := ShaderMaterial.new()
		m.shader = load(path)
		return m)

static func terrain() -> ShaderMaterial:
	return shader_mat("terrain", "res://shaders/terrain.gdshader")

static func building() -> ShaderMaterial:
	return shader_mat("building", "res://shaders/building.gdshader")

static func foliage() -> ShaderMaterial:
	return shader_mat("foliage", "res://shaders/foliage.gdshader")

static func foliage_stiff() -> ShaderMaterial:
	return _cached("foliage_stiff", func():
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/foliage.gdshader")
		m.set_shader_parameter("sway_amount", 0.06)
		return m)

static func water() -> ShaderMaterial:
	return shader_mat("water", "res://shaders/water.gdshader")

static func flood_water() -> ShaderMaterial:
	return _cached("flood_water", func():
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/water.gdshader")
		m.set_shader_parameter("shallow", Color(0.42, 0.36, 0.25))
		m.set_shader_parameter("deep", Color(0.3, 0.26, 0.18))
		m.set_shader_parameter("ripple", 1.6)
		return m)

static func rice() -> ShaderMaterial:
	return shader_mat("rice", "res://shaders/rice.gdshader")

static func sea() -> ShaderMaterial:
	return _cached("sea", func():
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/water.gdshader")
		m.set_shader_parameter("shallow", Color(0.12, 0.42, 0.5))
		m.set_shader_parameter("deep", Color(0.04, 0.18, 0.3))
		m.set_shader_parameter("ripple", 1.4)
		return m)

static func zebra() -> ShaderMaterial:
	return shader_mat("zebra", "res://shaders/zebra.gdshader")

## Road material per road class: lines = [[pos_m, type], ...]
static func road(key: String, lines: Array, asphalt := Color(0.19, 0.19, 0.2), wear := 0.4) -> ShaderMaterial:
	return _cached("road_" + key, func():
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/road.gdshader")
		var pos := PackedFloat32Array()
		var typ := PackedInt32Array()
		pos.resize(10)
		typ.resize(10)
		for i in mini(lines.size(), 10):
			pos[i] = lines[i][0]
			typ[i] = lines[i][1]
		m.set_shader_parameter("line_count", mini(lines.size(), 10))
		m.set_shader_parameter("line_pos", pos)
		m.set_shader_parameter("line_type", typ)
		m.set_shader_parameter("asphalt_color", asphalt)
		m.set_shader_parameter("wear", wear)
		return m)

static func paint(col: Color) -> StandardMaterial3D:
	return _cached("paint_" + col.to_html(), func():
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.metallic = 0.45
		m.roughness = 0.28
		m.metallic_specular = 0.7
		return m)

static func glass(alpha := 0.55) -> StandardMaterial3D:
	return _cached("glass_%.2f" % alpha, func():
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.08, 0.1, 0.12, alpha)
		if alpha < 0.99:
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.metallic = 0.3
		m.roughness = 0.05
		m.metallic_specular = 0.9
		return m)

static func chrome() -> StandardMaterial3D:
	return _cached("chrome", func():
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.78, 0.8, 0.82)
		m.metallic = 0.95
		m.roughness = 0.18
		return m)

static func rubber() -> StandardMaterial3D:
	return _cached("rubber", func():
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.roughness = 0.92
		return m)

## Light lens material whose emission is driven at runtime (one per car part).
static func lamp(col: Color, energy := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col.darkened(0.25)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.roughness = 0.2
	return m

static func emissive(col: Color, energy := 2.0) -> StandardMaterial3D:
	return _cached("emis_%s_%.1f" % [col.to_html(), energy], func():
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = energy
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		return m)

static func marker(col: Color) -> StandardMaterial3D:
	return _cached("marker_" + col.to_html(), func():
		var m := StandardMaterial3D.new()
		m.albedo_color = col
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.emission_enabled = true
		m.emission = Color(col.r, col.g, col.b)
		return m)
