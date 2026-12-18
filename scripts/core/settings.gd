extends Node
## Player settings: graphics presets, audio, language, controls.
## Persisted to user://settings.cfg (IndexedDB on web, app storage on Android).

const PATH := "user://settings.cfg"

const PRESET_NAMES := ["low", "medium", "high", "uhd"]

## Every preset changes real engine / world parameters. World systems read the
## values through `gfx()`; viewport-level values are applied in `apply()`.
const PRESETS := {
	"low": {
		"render_scale": 0.65, "msaa": 0, "fxaa": false, "shadows": false, "shadow_size": 1024,
		"shadow_distance": 0.0, "aniso": 0, "detail_radius": 1, "view_radius": 3,
		"lod_scale": 0.6, "vegetation_density": 0.35, "reflections": 0, "glow": false,
		"post": false, "rain_particles": 1200, "traffic_scale": 0.55, "ped_scale": 0.5,
		"street_lights": 2, "fog_far": 900.0,
	},
	"medium": {
		"render_scale": 0.85, "msaa": 1, "fxaa": false, "shadows": true, "shadow_size": 1024,
		"shadow_distance": 70.0, "aniso": 2, "detail_radius": 1, "view_radius": 4,
		"lod_scale": 0.85, "vegetation_density": 0.6, "reflections": 1, "glow": false,
		"post": true, "rain_particles": 2500, "traffic_scale": 0.8, "ped_scale": 0.75,
		"street_lights": 4, "fog_far": 1300.0,
	},
	"high": {
		"render_scale": 1.0, "msaa": 1, "fxaa": false, "shadows": true, "shadow_size": 2048,
		"shadow_distance": 120.0, "aniso": 4, "detail_radius": 2, "view_radius": 5,
		"lod_scale": 1.0, "vegetation_density": 0.85, "reflections": 2, "glow": true,
		"post": true, "rain_particles": 4000, "traffic_scale": 1.0, "ped_scale": 1.0,
		"street_lights": 6, "fog_far": 1700.0,
	},
	"uhd": {
		"render_scale": 1.0, "msaa": 2, "fxaa": false, "shadows": true, "shadow_size": 4096,
		"shadow_distance": 180.0, "aniso": 8, "detail_radius": 2, "view_radius": 6,
		"lod_scale": 1.35, "vegetation_density": 1.0, "reflections": 2, "glow": true,
		"post": true, "rain_particles": 6000, "traffic_scale": 1.15, "ped_scale": 1.2,
		"street_lights": 8, "fog_far": 2100.0,
	},
}

var graphics_preset := "medium"
var show_fps := true
var adaptive_resolution := true
var master_volume := 0.9
var music_volume := 0.6
var sfx_volume := 0.85
var ambience_volume := 0.7
var music_enabled := true
var language := "en"
var steering_sensitivity := 1.0
var touch_controls_mode := "auto"     # auto / always / never
var touch_scale := 1.0
var camera_distance := 1.0            # multiplier for chase camera
var speed_unit := "kmh"
var minimap_rotate := true

var _effective := {}

func _ready() -> void:
	InputSetup.setup()
	I18n.install()
	load_settings()
	if not FileAccess.file_exists(PATH):
		graphics_preset = recommended_preset()
	apply()

## Picks a starting preset from the platform (weaker defaults on phones/web).
func recommended_preset() -> String:
	if OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios"):
		return "low"
	if OS.has_feature("web"):
		return "medium"
	return "high"

func is_constrained_device() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")

## Effective graphics values (preset with device safety clamps applied).
func gfx(key: String):
	if _effective.is_empty():
		_rebuild_effective()
	return _effective.get(key)

func _rebuild_effective() -> void:
	_effective = PRESETS.get(graphics_preset, PRESETS["medium"]).duplicate()
	if is_constrained_device():
		# UHD must never force unsupported/expensive settings on phones.
		_effective["msaa"] = mini(_effective["msaa"], 1)
		_effective["shadow_size"] = mini(_effective["shadow_size"], 2048)
		_effective["view_radius"] = mini(_effective["view_radius"], 5)
		_effective["rain_particles"] = mini(_effective["rain_particles"], 2500)
	if OS.has_feature("web"):
		_effective["shadow_size"] = mini(_effective["shadow_size"], 2048)

## Most 3D pixel rows each preset may render. Phone screens are often 2-3x
## denser than their CSS size, so without this cap a phone renders the 3D view
## at 1200+ rows and the GPU drowns in pixels.
const MAX_3D_ROWS := {"low": 720, "medium": 900, "high": 1440, "uhd": 2160}
const MAX_3D_ROWS_MOBILE := {"low": 600, "medium": 720, "high": 900, "uhd": 1080}

## Render scale for the current preset after the per-screen pixel cap.
func effective_render_scale() -> float:
	if is_constrained_device():
		# Phones: the preset picks a pixel-row budget instead of a fixed scale,
		# because screen densities differ too much for one scale to fit all.
		return max_render_scale()
	return minf(float(gfx("render_scale")), max_render_scale())

## Highest useful 3D render scale for this screen size and preset.
func max_render_scale() -> float:
	var rows_tbl: Dictionary = MAX_3D_ROWS_MOBILE if is_constrained_device() else MAX_3D_ROWS
	var rows := float(rows_tbl.get(graphics_preset, 720))
	var h := float(DisplayServer.window_get_size().y)
	if h <= 0.0:
		return 1.0
	return clampf(rows / h, 0.25, 1.0)

## Lowest scale adaptive resolution may drop to: about 432 rows on phones and
## 540 on desktop, so the picture never falls to "90s game" resolution.
func min_render_scale() -> float:
	var h := float(DisplayServer.window_get_size().y)
	var rows := 432.0 if is_constrained_device() else 540.0
	return clampf(rows / maxf(h, 1.0), 0.25, 1.0)

func apply() -> void:
	_rebuild_effective()
	# Slow devices: cap catch-up physics steps so a slow frame cannot snowball
	# into several physics steps the next frame (the "spiral of death").
	Engine.max_physics_steps_per_frame = 3 if is_constrained_device() or OS.has_feature("web") else 4
	var vp := get_viewport()
	if vp:
		vp.scaling_3d_scale = effective_render_scale()
		vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][gfx("msaa")]
		# FXAA only exists in the Forward+/Mobile renderers; Compatibility uses MSAA.
		if RenderingServer.get_current_rendering_method() != "gl_compatibility":
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if gfx("fxaa") else Viewport.SCREEN_SPACE_AA_DISABLED
		var aniso_map := {0: Viewport.ANISOTROPY_DISABLED, 2: Viewport.ANISOTROPY_2X, 4: Viewport.ANISOTROPY_4X, 8: Viewport.ANISOTROPY_8X}
		vp.anisotropic_filtering_level = aniso_map.get(gfx("aniso"), Viewport.ANISOTROPY_DISABLED)
		vp.mesh_lod_threshold = 1.0 / float(gfx("lod_scale"))
	RenderingServer.directional_shadow_atlas_set_size(gfx("shadow_size"), true)
	TranslationServer.set_locale(language)
	var am := get_node_or_null("/root/AudioManager")
	if am:
		am.apply_volumes()
	EventBus.settings_applied.emit()

func set_preset(p: String) -> void:
	if PRESETS.has(p):
		graphics_preset = p
		apply()
		save_settings()

func touch_controls_wanted() -> bool:
	match touch_controls_mode:
		"always": return true
		"never": return false
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile")

func save_settings() -> void:
	var cf := ConfigFile.new()
	for k in _keys():
		cf.set_value("settings", k, get(k))
	var err := cf.save(PATH)
	if err != OK:
		push_warning("Settings save failed: %s" % err)

func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	for k in _keys():
		if cf.has_section_key("settings", k):
			var v = cf.get_value("settings", k)
			if typeof(v) == typeof(get(k)) or (typeof(get(k)) == TYPE_FLOAT and typeof(v) == TYPE_INT):
				set(k, v)
	if not PRESETS.has(graphics_preset):
		graphics_preset = recommended_preset()
	if not I18n.LANGUAGES.has(language):
		language = "en"

func _keys() -> Array:
	return ["graphics_preset", "show_fps", "adaptive_resolution", "master_volume", "music_volume",
		"sfx_volume", "ambience_volume", "music_enabled", "language", "steering_sensitivity",
		"touch_controls_mode", "touch_scale", "camera_distance", "speed_unit", "minimap_rotate"]
