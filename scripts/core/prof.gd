class_name Prof
extends RefCounted
## Dev-only CPU timer per system, switched on by the --perf test flag.
## When off, each call is one branch, so it can stay in shipping code.

static var enabled := false
static var acc: Dictionary = {}

static func now() -> int:
	return Time.get_ticks_usec() if enabled else 0

static func add(key: String, t0: int) -> void:
	if enabled:
		acc[key] = int(acc.get(key, 0)) + (Time.get_ticks_usec() - t0)
