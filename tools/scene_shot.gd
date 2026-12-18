extends SceneTree
## Dev helper: godot -s res://tools/scene_shot.gd -- <scene> <out.png> [seconds] [action]
## Opens a scene, optionally performs an action, and saves a screenshot.

func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var scene: String = a[0]
	var out: String = a[1]
	var secs := float(a[2]) if a.size() > 2 else 3.0
	var action: String = a[3] if a.size() > 3 else ""
	change_scene_to_file(scene)
	await create_timer(secs * 0.5).timeout
	if action != "":
		_do(action)
	await create_timer(secs * 0.5).timeout
	var img := root.get_texture().get_image()
	img.save_png(out)
	print("saved ", out)
	quit()

func _do(action: String) -> void:
	var cs := current_scene
	match action:
		"settings":
			cs.call("_open_settings")
		"garage_buy":
			cs.call("_select", "kencana_lincah")
		"garage_perf":
			cs._tabs.current_tab = 3
		"play":
			cs.call("_play")
		"touch_play":
			# real touch press/release on the first menu button (Play/Continue)
			root.get_node("/root/Settings").touch_controls_mode = "always"
			for b in cs.find_children("*", "Button", true, false):
				if b.is_visible_in_tree() and b.size.x > 150:
					var p: Vector2 = b.get_global_rect().get_center()
					for pressed in [true, false]:
						var ev := InputEventScreenTouch.new()
						ev.index = 0
						ev.position = p
						ev.pressed = pressed
						Input.parse_input_event(ev)
						print("[shot] touch ", pressed)
						await process_frame
						await process_frame
						print("[shot] after frames ", pressed)
					break
			await create_timer(25.0).timeout
			print("[shot] pedals")
			# hold gas + steer with two fingers on the touch pedals
			var vp := root.get_visible_rect().size
			for i in 2:
				var ev := InputEventScreenTouch.new()
				ev.index = i
				ev.position = Vector2(vp.x - 60, vp.y - 120) if i == 0 else Vector2(80, vp.y - 80)
				ev.pressed = true
				Input.parse_input_event(ev)
		"pause":
			pass
