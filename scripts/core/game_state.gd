extends Node
## Persistent player progression: money, garage, upgrades, discoveries.
## Only this node owns progression data; world systems (chunks, traffic,
## events) never store progress, so unloading them can never lose it.

const STARTING_MONEY := 25_000_000
const STARTER_VEHICLE := "kencana_mungil"
const MAX_UPGRADE := 3
const UPGRADE_KEYS := ["engine", "accel", "handling", "brakes"]
const UPGRADE_COSTS := [6_000_000, 12_000_000, 22_000_000]
const LEVEL_XP := 1000

const PAINTS := [
	Color("c8102e"), Color("f2f2f0"), Color("1c1c1f"), Color("9aa3ad"), Color("1f4e9c"),
	Color("2f7d4a"), Color("e8a317"), Color("7a1f3d"), Color("3fb5c9"), Color("d9652b"),
	Color("5a3b8c"), Color("c9b48a"),
]
const WHEEL_STYLES := 5     # 0 steel+hubcap, 1 five-spoke, 2 multi-spoke, 3 mesh, 4 offroad
const SPOILERS := 3         # 0 none, 1 lip, 2 wing
const BODYKITS := 3         # 0 stock, 1 sport skirts, 2 adventure cladding
const UPGRADE_PRICES_PAINT := 1_500_000
const PRICE_WHEELS := 3_000_000
const PRICE_SPOILER := 2_500_000
const PRICE_BODYKIT := 5_000_000

var money := STARTING_MONEY
var xp := 0
var owned: Dictionary = {}          # id -> customization dict
var current_vehicle := STARTER_VEHICLE
var completed_challenges: Dictionary = {}   # id -> best result
var discovered: Dictionary = {}             # landmark id -> true
var distance_m := 0.0
var distance_rewarded_km := 0
var total_earned := 0
var unlocked_events: Dictionary = {"time_trial": true, "speed_trap": true}
var time_of_day := 8.0
var last_position := Vector3.INF
var last_yaw := 0.0
var play_time := 0.0

var _autosave_timer := 0.0
var _dirty := false

func _ready() -> void:
	load_game()
	process_mode = Node.PROCESS_MODE_ALWAYS

func _process(delta: float) -> void:
	var _pt := Prof.now()
	_process_body(delta)
	Prof.add("game_state", _pt)

func _process_body(delta: float) -> void:
	play_time += delta
	_autosave_timer += delta
	if _autosave_timer > 45.0:
		_autosave_timer = 0.0
		if _dirty:
			save_game()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _dirty:
			save_game()

func level() -> int:
	return 1 + xp / LEVEL_XP

func default_custom(id: String) -> Dictionary:
	var d := VehicleCatalog.get_data(id)
	var col := d.default_color if d else PAINTS[0]
	return {"paint": col.to_html(false), "wheel_style": 0, "rim_color": "c0c4c8", "spoiler": 0,
		"bodykit": 0, "ride_height": 0.0,
		"upgrades": {"engine": 0, "accel": 0, "handling": 0, "brakes": 0}}

func custom_of(id: String) -> Dictionary:
	if not owned.has(id):
		return default_custom(id)
	var c: Dictionary = owned[id]
	# Fill missing keys (older saves).
	var def := default_custom(id)
	for k in def:
		if not c.has(k):
			c[k] = def[k]
	for k in def["upgrades"]:
		if not c["upgrades"].has(k):
			c["upgrades"][k] = 0
	return c

func add_money(amount: int, reason := "") -> void:
	money = maxi(0, money + amount)
	if amount > 0:
		total_earned += amount
		xp += amount / 10_000
	_dirty = true
	EventBus.money_changed.emit(money, amount)
	if reason != "" and amount > 0:
		EventBus.notify.emit("%s  +%s" % [reason, format_money(amount)], "reward")

func spend(amount: int) -> bool:
	if amount > money:
		EventBus.notify.emit(tr("NOT_ENOUGH"), "warning")
		return false
	money -= amount
	_dirty = true
	EventBus.money_changed.emit(money, -amount)
	save_game()
	return true

func buy_vehicle(id: String) -> bool:
	var d := VehicleCatalog.get_data(id)
	if d == null or owned.has(id):
		return false
	if level() < d.required_level:
		return false
	if not spend(d.price):
		return false
	owned[id] = default_custom(id)
	current_vehicle = id
	save_game()
	return true

func select_vehicle(id: String) -> void:
	if owned.has(id):
		current_vehicle = id
		_dirty = true
		save_game()
		EventBus.vehicle_selected.emit(id)

func upgrade_cost(id: String, key: String) -> int:
	var lvl: int = custom_of(id)["upgrades"].get(key, 0)
	if lvl >= MAX_UPGRADE:
		return -1
	var d := VehicleCatalog.get_data(id)
	var scale := 1.0 + (d.price / 200_000_000.0 if d else 0.0)
	return int(UPGRADE_COSTS[lvl] * scale)

func buy_upgrade(id: String, key: String) -> bool:
	var cost := upgrade_cost(id, key)
	if cost < 0 or not spend(cost):
		return false
	custom_of(id)["upgrades"][key] += 1
	save_game()
	return true

func set_custom(id: String, key: String, value, cost: int) -> bool:
	var c := custom_of(id)
	if c.get(key) == value:
		return true
	if cost > 0 and not spend(cost):
		return false
	c[key] = value
	owned[id] = c
	_dirty = true
	save_game()
	return true

func add_distance(meters: float) -> void:
	distance_m += meters
	_dirty = true
	var km := int(distance_m / 1000.0)
	# Milestone every 5 km driven.
	if km >= distance_rewarded_km + 5:
		distance_rewarded_km = km - km % 5
		add_money(2_500_000 + distance_rewarded_km * 50_000, "%s %d km" % [tr("DIST_REWARD"), distance_rewarded_km])

func record_challenge(id: String, result: float, reward: int) -> void:
	var first := not completed_challenges.has(id)
	if first or result < float(completed_challenges[id]):
		completed_challenges[id] = result
	add_money(reward if first else reward / 3, tr("COMPLETED"))
	xp += 250 if first else 60
	save_game()

func discover(id: String, reward: int) -> bool:
	if discovered.has(id):
		return false
	discovered[id] = true
	xp += 150
	add_money(reward, tr("DISCOVERED"))
	EventBus.landmark_discovered.emit(id)
	save_game()
	return true

static func format_money(v: int) -> String:
	var s := str(absi(v))
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "." + out
	return ("-" if v < 0 else "") + "Rp " + out

# ----------------------------------------------------------------- save/load
func to_dict() -> Dictionary:
	return {
		"money": money, "xp": xp, "owned": owned, "current_vehicle": current_vehicle,
		"completed_challenges": completed_challenges, "discovered": discovered,
		"distance_m": distance_m, "distance_rewarded_km": distance_rewarded_km,
		"total_earned": total_earned, "unlocked_events": unlocked_events,
		"time_of_day": time_of_day, "play_time": play_time,
		"last_position": [last_position.x, last_position.y, last_position.z] if last_position.is_finite() else [],
		"last_yaw": last_yaw,
	}

func save_game() -> void:
	_dirty = false
	if not SaveSystem.save_data(to_dict()):
		_dirty = true

func load_game() -> void:
	var d := SaveSystem.load_data()
	owned = {}
	if d.is_empty():
		_new_game()
		return
	money = int(d.get("money", STARTING_MONEY))
	xp = int(d.get("xp", 0))
	if typeof(d.get("owned")) == TYPE_DICTIONARY:
		for id in d["owned"]:
			if VehicleCatalog.has(id) and typeof(d["owned"][id]) == TYPE_DICTIONARY:
				owned[id] = d["owned"][id]
	if owned.is_empty():
		owned[STARTER_VEHICLE] = default_custom(STARTER_VEHICLE)
	current_vehicle = str(d.get("current_vehicle", STARTER_VEHICLE))
	if not owned.has(current_vehicle):
		current_vehicle = owned.keys()[0]
	completed_challenges = d.get("completed_challenges", {}) if typeof(d.get("completed_challenges")) == TYPE_DICTIONARY else {}
	discovered = d.get("discovered", {}) if typeof(d.get("discovered")) == TYPE_DICTIONARY else {}
	distance_m = float(d.get("distance_m", 0.0))
	distance_rewarded_km = int(d.get("distance_rewarded_km", 0))
	total_earned = int(d.get("total_earned", 0))
	if typeof(d.get("unlocked_events")) == TYPE_DICTIONARY:
		unlocked_events = d["unlocked_events"]
	time_of_day = clampf(float(d.get("time_of_day", 8.0)), 0.0, 24.0)
	play_time = float(d.get("play_time", 0.0))
	var lp = d.get("last_position", [])
	if typeof(lp) == TYPE_ARRAY and lp.size() == 3:
		last_position = Vector3(float(lp[0]), float(lp[1]), float(lp[2]))
	last_yaw = float(d.get("last_yaw", 0.0))
	for id in owned:
		custom_of(id)

func _new_game() -> void:
	money = STARTING_MONEY
	xp = 0
	owned = {STARTER_VEHICLE: default_custom(STARTER_VEHICLE)}
	current_vehicle = STARTER_VEHICLE
	completed_challenges = {}
	discovered = {}
	distance_m = 0.0
	distance_rewarded_km = 0
	last_position = Vector3.INF

func reset_progress() -> void:
	SaveSystem.delete_save()
	_new_game()
	save_game()
