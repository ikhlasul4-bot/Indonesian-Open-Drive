class_name VehicleAudio
extends Node3D
## Player vehicle sounds: engine loop pitched by RPM and loaded by throttle,
## tyre squeal, wind/road roar by speed, horn, impacts, indicator relay.

const ENGINE_BASE_RPM := {"small": 1500.0, "medium": 1350.0, "diesel": 1080.0, "sport": 1800.0}

var car: PlayerVehicle
var _engine: AudioStreamPlayer
var _engine_hi: AudioStreamPlayer
var _skid: AudioStreamPlayer
var _road: AudioStreamPlayer
var _horn: AudioStreamPlayer
var _tick: AudioStreamPlayer
var _base_rpm := 1500.0
var _last_blink := false
var _impact_cool := 0.0

func setup(v: PlayerVehicle) -> void:
	car = v
	var kind := v.data.engine_sound
	_base_rpm = ENGINE_BASE_RPM.get(kind, 1400.0)
	var path := "res://assets/audio/sfx/engine_%s.wav" % kind
	_engine = AudioManager.make_loop(self, path, "SFX", -8.0)
	# second layer an octave up adds rasp at high revs
	_engine_hi = AudioManager.make_loop(self, path, "SFX", -40.0)
	_skid = AudioManager.make_loop(self, "res://assets/audio/sfx/tire_skid.wav", "SFX", -80.0)
	_road = AudioManager.make_loop(self, "res://assets/audio/ambience/road_noise.ogg", "SFX", -80.0)
	_horn = AudioManager.make_loop(self, "res://assets/audio/sfx/horn.wav", "SFX", -3.0)
	_horn.stop()
	_tick = AudioStreamPlayer.new()
	_tick.bus = "SFX"
	_tick.volume_db = -10.0
	add_child(_tick)
	v.crashed.connect(_on_crash)

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("vehicle_audio", _pt)

func _process_body(delta: float) -> void:
	if car == null or not is_instance_valid(car):
		return
	var rpm := car.rpm
	var load := clampf(car.throttle, 0.0, 1.0)
	var pitch := clampf(rpm / _base_rpm, 0.45, 4.0)
	_engine.pitch_scale = pitch
	_engine.volume_db = lerpf(-14.0, -5.0, load) + clampf((rpm - 3000.0) / 4000.0, 0.0, 1.0) * 2.0
	_engine_hi.pitch_scale = clampf(pitch * 2.0, 0.9, 4.0)
	_engine_hi.volume_db = lerpf(-40.0, -16.0, clampf((rpm - 2500.0) / 4000.0, 0.0, 1.0) * (0.4 + load * 0.6))
	var spd := car.speed_kmh()
	var slip := car.slip_amount
	AudioManager.set_loop_db(_skid, lerpf(-50.0, -4.0, clampf(slip, 0.0, 1.0)) if slip > 0.05 and spd > 5.0 else -80.0)
	_skid.pitch_scale = lerpf(0.9, 1.08, clampf(spd / 120.0, 0.0, 1.0)) * (0.85 if WorldEnv.wetness > 0.5 else 1.0)
	AudioManager.set_loop_db(_road, lerpf(-40.0, -8.0, clampf(spd / 130.0, 0.0, 1.0)) if spd > 4.0 else -80.0)
	_road.pitch_scale = lerpf(0.8, 1.3, clampf(spd / 150.0, 0.0, 1.0))
	# horn
	var horn := Input.is_action_pressed("horn") and car.controls_enabled
	if horn and not _horn.playing:
		_horn.play()
	elif not horn and _horn.playing:
		_horn.stop()
	# indicator relay
	var blink := car.indicator != 0 and fmod(car._blink_t, 0.72) < 0.38
	if blink != _last_blink and car.indicator != 0:
		_tick.stream = AudioManager.sfx("indicator_tick" if blink else "indicator_tock")
		_tick.play()
	_last_blink = blink
	_impact_cool = maxf(0.0, _impact_cool - delta)

func _on_crash(intensity: float) -> void:
	if _impact_cool > 0.0:
		return
	_impact_cool = 0.35
	var p := AudioStreamPlayer.new()
	p.bus = "SFX"
	p.stream = AudioManager.sfx("impact_big" if intensity > 0.45 else "impact_small")
	p.volume_db = lerpf(-12.0, 0.0, intensity)
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

func is_horn_on() -> bool:
	return _horn.playing
