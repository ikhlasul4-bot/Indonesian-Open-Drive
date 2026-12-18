class_name UiIcons
extends RefCounted
## Procedurally rasterised vector icons (no font glyph / image dependencies,
## renders identically on desktop, web and Android).

static var _cache: Dictionary = {}

static func _shapes(icon_name: String) -> Array:
	match icon_name:
		"play":
			return [[Vector2(0.3, 0.2), Vector2(0.8, 0.5), Vector2(0.3, 0.8)]]
		"pause":
			return [_rect(0.27, 0.2, 0.16, 0.6), _rect(0.57, 0.2, 0.16, 0.6)]
		"next":
			return [[Vector2(0.2, 0.22), Vector2(0.58, 0.5), Vector2(0.2, 0.78)], _rect(0.62, 0.22, 0.13, 0.56)]
		"prev":
			return [[Vector2(0.8, 0.22), Vector2(0.42, 0.5), Vector2(0.8, 0.78)], _rect(0.25, 0.22, 0.13, 0.56)]
		"left":
			return [[Vector2(0.62, 0.15), Vector2(0.25, 0.5), Vector2(0.62, 0.85), Vector2(0.62, 0.66), Vector2(0.45, 0.5), Vector2(0.62, 0.34)]]
		"right":
			return [[Vector2(0.38, 0.15), Vector2(0.75, 0.5), Vector2(0.38, 0.85), Vector2(0.38, 0.66), Vector2(0.55, 0.5), Vector2(0.38, 0.34)]]
		"gas":
			# pedal with upward chevron
			return [_rect(0.3, 0.42, 0.4, 0.45), [Vector2(0.5, 0.1), Vector2(0.75, 0.35), Vector2(0.25, 0.35)]]
		"brake":
			return [_rect(0.22, 0.5, 0.56, 0.32), [Vector2(0.25, 0.14), Vector2(0.75, 0.14), Vector2(0.5, 0.42)]]
		"handbrake":
			# "P" in a circle-ish ring
			return [_ring(Vector2(0.5, 0.5), 0.42, 0.34), _rect(0.38, 0.27, 0.09, 0.46), _ring_half(Vector2(0.5, 0.4), 0.15, 0.07)]
		"camera":
			return [_rect(0.15, 0.32, 0.5, 0.4), [Vector2(0.66, 0.45), Vector2(0.88, 0.32), Vector2(0.88, 0.72), Vector2(0.66, 0.59)]]
		"menu":
			return [_rect(0.36, 0.22, 0.1, 0.56), _rect(0.54, 0.22, 0.1, 0.56)]
		"reset":
			return [_ring(Vector2(0.5, 0.52), 0.32, 0.2), [Vector2(0.5, 0.06), Vector2(0.72, 0.2), Vector2(0.5, 0.34)]]
		"horn":
			return [[Vector2(0.15, 0.4), Vector2(0.35, 0.4), Vector2(0.7, 0.18), Vector2(0.7, 0.82), Vector2(0.35, 0.6), Vector2(0.15, 0.6)], _rect(0.76, 0.42, 0.1, 0.16)]
		"lights":
			return [_ring(Vector2(0.38, 0.5), 0.24, 0.0), _rect(0.66, 0.3, 0.22, 0.07), _rect(0.66, 0.47, 0.22, 0.07), _rect(0.66, 0.64, 0.22, 0.07)]
		"ind_left":
			return [[Vector2(0.15, 0.5), Vector2(0.5, 0.18), Vector2(0.5, 0.36), Vector2(0.85, 0.36), Vector2(0.85, 0.64), Vector2(0.5, 0.64), Vector2(0.5, 0.82)]]
		"ind_right":
			return [[Vector2(0.85, 0.5), Vector2(0.5, 0.18), Vector2(0.5, 0.36), Vector2(0.15, 0.36), Vector2(0.15, 0.64), Vector2(0.5, 0.64), Vector2(0.5, 0.82)]]
		"music":
			return [_ring(Vector2(0.35, 0.72), 0.14, 0.0), _rect(0.43, 0.18, 0.08, 0.55), [Vector2(0.43, 0.18), Vector2(0.75, 0.28), Vector2(0.75, 0.4), Vector2(0.51, 0.32)]]
	return []

static func _rect(x: float, y: float, w: float, h: float) -> Array:
	return [Vector2(x, y), Vector2(x + w, y), Vector2(x + w, y + h), Vector2(x, y + h)]

static func _ring(c: Vector2, r_out: float, r_in: float) -> Dictionary:
	return {"ring": true, "c": c, "ro": r_out, "ri": r_in}

static func _ring_half(c: Vector2, r_out: float, r_in: float) -> Dictionary:
	return {"ring": true, "c": c, "ro": r_out, "ri": r_in, "right": true}

static func _inside(shape, p: Vector2) -> bool:
	if shape is Dictionary:
		var d: float = p.distance_to(shape["c"])
		if shape.get("right", false) and p.x < shape["c"].x:
			return false
		return d <= shape["ro"] and d >= shape["ri"]
	return Geometry2D.is_point_in_polygon(p, PackedVector2Array(shape))

static func get_icon(icon_name: String, px := 64, col := Color.WHITE) -> Texture2D:
	var key := "%s_%d_%s" % [icon_name, px, col.to_html()]
	if _cache.has(key):
		return _cache[key]
	var shapes := _shapes(icon_name)
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	var ss := [Vector2(0.25, 0.25), Vector2(0.75, 0.25), Vector2(0.25, 0.75), Vector2(0.75, 0.75)]
	for y in px:
		for x in px:
			var cov := 0
			for o in ss:
				var p := Vector2((x + o.x) / px, (y + o.y) / px)
				for s in shapes:
					if _inside(s, p):
						cov += 1
						break
			if cov > 0:
				img.set_pixel(x, y, Color(col.r, col.g, col.b, col.a * cov / 4.0))
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex
