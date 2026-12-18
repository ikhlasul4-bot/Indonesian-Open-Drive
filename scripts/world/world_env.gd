class_name WorldEnv
extends RefCounted
## Static access point to world-wide state shared between systems that are not
## in a parent/child relationship (vehicles, traffic, UI). Set by GameWorld.

static var active := false
static var night_factor := 0.0       # 0 day .. 1 full night
static var visibility := 1.0         # 1 clear .. 0.2 dense fog / storm
static var wetness := 0.0
static var traction := 1.0
static var hour := 8.0
static var weather := "clear"
static var road_network = null       # RoadNetwork
static var terrain = null            # Terrain
static var world = null              # GameWorld node
static var player: Node3D = null

static func reset() -> void:
	active = false
	road_network = null
	terrain = null
	world = null
	player = null
