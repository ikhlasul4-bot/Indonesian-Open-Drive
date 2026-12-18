class_name ChunkData
extends RefCounted
## Plain data produced by a ChunkJob (safe to build on a worker thread).
## The main thread turns it into nodes in ChunkJob.instantiate().

var coord := Vector2i.ZERO
var lod := 0
var origin := Vector2.ZERO
var size := 256.0

# Terrain
var terrain_res := 64
var heights := PackedFloat32Array()
var colors := PackedColorArray()
var terrain_kit: MeshKit
var min_h := 0.0
var max_h := 0.0

# Mesh kits by material key (see ChunkJob.material_for)
var kits: Dictionary = {}
# Road collision triangles (world space)
var road_tris := PackedVector3Array()
var road_tri_surface := "asphalt"
# Static box colliders: [Transform3D, Vector3 size]
var boxes: Array = []
# Cylinder colliders (tree trunks): [Vector3 base, radius, height]
var trunks: Array = []
# MultiMesh instances: species key -> Array[Transform3D]
var instances: Dictionary = {}
# Labels: [text, Transform3D, font_size, Color, pixel_size]
var labels: Array = []
# World positions of street lamp heads (for the dynamic light pool)
var lamp_points := PackedVector3Array()
# Pedestrian activity spots: [{type, pos, yaw, radius}]
var spots: Array = []
# Sidewalk walk paths for pedestrians: Array[PackedVector3Array]
var walk_paths: Array = []
var has_sea := false

func kit(key: String) -> MeshKit:
	if not kits.has(key):
		var k := MeshKit.new()
		if key.begins_with("bld") or key == "furniture":
			k.use_uv2 = true
		kits[key] = k
	return kits[key]

func add_instance(species: String, xf: Transform3D) -> void:
	if not instances.has(species):
		instances[species] = []
	instances[species].append(xf)
