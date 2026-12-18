class_name VehicleData
extends Resource
## Data-driven vehicle definition: body shape, handling and economy.
## Add a new car by creating a new .tres in res://resources/vehicles/.

@export var id := "vehicle"
@export var display_name := "Vehicle"
@export var brand := "Kencana"
@export_enum("hatch", "mpv", "suv", "sedan", "pickup", "van") var category := "hatch"
@export_multiline var description := ""
@export var price := 50_000_000
@export var required_level := 0
@export var default_color := Color(0.8, 0.1, 0.1)

@export_group("Body")
@export var length := 3.9
@export var width := 1.65
@export var height := 1.52
@export var wheelbase := 2.45
@export var track := 1.42
@export var wheel_radius := 0.30
@export var tire_width := 0.18
@export var ground_clearance := 0.17
@export var hood_length := 0.62          ## metres from nose to windshield base
@export var windshield_length := 0.75    ## horizontal run of the windshield
@export var roof_end := 0.55             ## metres from tail to end of roof
@export var rear_glass_length := 0.25
@export var belt_height := 0.95          ## beltline above ground
@export var nose_height := 0.72
@export var tail_height := 0.95
@export var trunk_length := 0.0          ## sedans / pickups bed length
@export_enum("hatch", "sedan", "suv", "pickup", "van") var rear_style := "hatch"
@export var roundness := 0.5
@export var grille_style := 0
@export var has_roof_rails := false

@export_group("Handling")
@export var mass := 900.0
@export var engine_torque := 110.0       ## N·m peak
@export var max_rpm := 6200.0
@export var idle_rpm := 850.0
@export var gear_ratios := PackedFloat32Array([3.1, 1.9, 1.3, 1.0, 0.8])
@export var final_drive := 4.1
@export_enum("fwd", "rwd", "awd") var drive := "fwd"
@export var top_speed_kmh := 155.0
@export var grip := 1.0
@export var steer_angle := 34.0
@export var suspension_stiffness := 38.0  ## spring rate per wheel, kN/m
@export var suspension_damping := 3.2     ## kN·s/m
@export var suspension_travel := 0.18
@export var brake_force := 1.0
@export var drift_tendency := 0.5
@export var engine_sound := "small"       ## small / medium / diesel / sport

func power_rating() -> float:
	return engine_torque / mass * 100.0
