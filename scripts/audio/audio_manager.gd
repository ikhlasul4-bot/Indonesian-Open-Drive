extends Node
## Audio buses, background music player and one-shot UI/game sounds.
## Music lives in res://assets/audio/music/ (see playlist.json); any extra
## .ogg/.mp3/.wav dropped in that folder is picked up automatically.
## Playback only starts after a user interaction (browser autoplay rules).

signal track_changed(info: Dictionary)
signal music_state_changed(playing: bool)

const MUSIC_DIR := "res://assets/audio/music/"
const SFX_DIR := "res://assets/audio/sfx/"
const AMB_DIR := "res://assets/audio/ambience/"

var tracks: Array = []            # [{file, title, artist, genre}]
var current := -1
var unlocked := false             # set after first user gesture
var _music: AudioStreamPlayer
var _ui: AudioStreamPlayer
var _want_play := false
var _paused_by_user := false
var _cache: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	_music.finished.connect(_on_track_finished)
	add_child(_music)
	_ui = AudioStreamPlayer.new()
	_ui.bus = "SFX"
	add_child(_ui)
	_load_playlist()
	apply_volumes()

func _setup_buses() -> void:
	for bus_name in ["Music", "SFX", "Ambience"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")
	# Gentle limiter on master so stacked effects never clip.
	var master := AudioServer.get_bus_index("Master")
	if AudioServer.get_bus_effect_count(master) == 0:
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -0.5
		AudioServer.add_bus_effect(master, lim)

func apply_volumes() -> void:
	_set_bus("Master", Settings.master_volume)
	_set_bus("Music", Settings.music_volume if Settings.music_enabled else 0.0)
	_set_bus("SFX", Settings.sfx_volume)
	_set_bus("Ambience", Settings.ambience_volume)
	if not Settings.music_enabled and _music and _music.playing:
		_music.stream_paused = true
	elif Settings.music_enabled and _want_play and unlocked and not _paused_by_user:
		play()

func _set_bus(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.0001)))
		AudioServer.set_bus_mute(idx, linear <= 0.001)

func _input(event: InputEvent) -> void:
	if unlocked:
		return
	if event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventKey or event is InputEventJoypadButton:
		if event.is_pressed():
			unlocked = true
			if _want_play:
				play()

# ------------------------------------------------------------------ playlist
func _load_playlist() -> void:
	tracks.clear()
	var listed := {}
	var f := FileAccess.open(MUSIC_DIR + "playlist.json", FileAccess.READ)
	if f:
		var data = JSON.parse_string(f.get_as_text())
		if typeof(data) == TYPE_DICTIONARY:
			for t in data.get("tracks", []):
				if typeof(t) == TYPE_DICTIONARY and t.has("file") and ResourceLoader.exists(MUSIC_DIR + str(t["file"])):
					tracks.append(t)
					listed[str(t["file"])] = true
	for file in ResourceLoader.list_directory(MUSIC_DIR):
		if listed.has(file):
			continue
		var ext := file.get_extension().to_lower()
		if ext in ["ogg", "mp3", "wav"]:
			tracks.append({"file": file, "title": file.get_basename().capitalize(), "artist": "", "genre": ""})

func track_info() -> Dictionary:
	if current < 0 or current >= tracks.size():
		return {}
	return tracks[current]

func is_playing() -> bool:
	return _music.playing and not _music.stream_paused

## Request music. Actually starts once the browser allows audio.
func start_music() -> void:
	_want_play = true
	if unlocked and Settings.music_enabled and not _paused_by_user:
		play()

func play() -> void:
	if tracks.is_empty():
		return
	_want_play = true
	_paused_by_user = false
	if current < 0:
		current = randi() % tracks.size()
		_load_current()
	if _music.stream_paused:
		_music.stream_paused = false
	elif not _music.playing:
		_music.play()
	music_state_changed.emit(true)

func pause() -> void:
	_paused_by_user = true
	_music.stream_paused = true
	music_state_changed.emit(false)

func toggle() -> void:
	if is_playing():
		pause()
	else:
		play()

func next_track() -> void:
	if tracks.is_empty():
		return
	select((current + 1) % tracks.size())

func prev_track() -> void:
	if tracks.is_empty():
		return
	select((current - 1 + tracks.size()) % tracks.size())

func select(index: int) -> void:
	if index < 0 or index >= tracks.size():
		return
	current = index
	_load_current()
	_paused_by_user = false
	_want_play = true
	if unlocked and Settings.music_enabled:
		_music.play()
		music_state_changed.emit(true)

func _load_current() -> void:
	var path: String = MUSIC_DIR + str(tracks[current]["file"])
	var stream = load(path)
	if stream is AudioStreamOggVorbis:
		stream.loop = false
	elif stream is AudioStreamMP3:
		stream.loop = false
	_music.stream = stream
	_music.stream_paused = false
	track_changed.emit(tracks[current])

func _on_track_finished() -> void:
	next_track()

# ------------------------------------------------------------------ sfx
func get_stream(path: String, loop := false) -> AudioStream:
	var key := path + ("#loop" if loop else "")
	if _cache.has(key):
		return _cache[key]
	if not ResourceLoader.exists(path):
		push_warning("Missing audio: " + path)
		return null
	var s: AudioStream = load(path)
	if loop:
		s = s.duplicate()
		if s is AudioStreamWAV:
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD
			s.loop_begin = 0
			s.loop_end = int(s.get_length() * s.mix_rate)
		elif s is AudioStreamOggVorbis:
			s.loop = true
	_cache[key] = s
	return s

func sfx(name: String) -> AudioStream:
	return get_stream(SFX_DIR + name + ".wav")

func play_ui(name: String, volume_db := -4.0) -> void:
	var s := sfx(name)
	if s:
		_ui.stream = s
		_ui.volume_db = volume_db
		_ui.play()

## Sets a loop's volume and pauses it while it would be inaudible. A playing
## stream is decoded and mixed every frame even at -80 dB; on the web that
## happens on the main thread, so silent OGG loops (rain on a dry day,
## crickets at noon) cost frame time for nothing.
func set_loop_db(p: AudioStreamPlayer, db: float) -> void:
	p.volume_db = db
	var silent := db <= -60.0
	if p.stream_paused != silent:
		p.stream_paused = silent

## Creates a looping 2D player attached to `parent` (engine, rain, ambience...).
func make_loop(parent: Node, path: String, bus := "SFX", volume_db := 0.0) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = get_stream(path, true)
	p.bus = bus
	p.volume_db = volume_db
	p.autoplay = p.stream != null
	parent.add_child(p)
	return p
