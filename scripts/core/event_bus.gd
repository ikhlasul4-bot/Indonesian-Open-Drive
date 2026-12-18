extends Node
## Global signal hub. Systems communicate through these signals instead of
## holding direct references to each other.

signal money_changed(new_amount: int, delta: int)
signal notify(text: String, kind: String)            # kind: info / reward / warning
signal challenge_started(challenge_id: String)
signal challenge_finished(challenge_id: String, success: bool, reward: int)
signal landmark_discovered(landmark_id: String)
signal time_period_changed(period: String)
signal weather_changed(weather: String)
signal settings_applied
signal vehicle_selected(vehicle_id: String)
signal camera_mode_changed(mode_name: String)
signal region_changed(region_id: String)
signal road_event_spawned(event_type: String, position: Vector3)
signal pause_requested
