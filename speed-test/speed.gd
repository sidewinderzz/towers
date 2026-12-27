extends SceneTree
# Plays one battle and goes round the picture qualities, so that each is measured in the same fighting. In a version of the game
# that has no qualities it measures the one picture there is.
# godot --path fight --fullscreen -s speed.gd -- armyA.json armyB.json --map=meadow --size=large --seed=11 --out=FOLDER [--rounds=2] [--each=3] [--only=0,1]
# Writes speed.txt and a picture of each quality into the folder, and closes by itself.
var game
var world
var grade = load("res://quality.gd") if ResourceLoader.exists("res://quality.gd") else null
var out := "."
var rounds := 2
var each := 3.0            # seconds measured at a time
var levels := [0, 1, 2, 3]
var lines := PackedStringArray()

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
		if a.begins_with("--rounds="): rounds = int(a.trim_prefix("--rounds="))
		if a.begins_with("--each="): each = float(a.trim_prefix("--each="))
		if a.begins_with("--only="): levels = Array(a.trim_prefix("--only=").split(",")).map(func(s: String) -> int: return int(s))
	if grade == null:
		levels = [0]
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	_run.call_deferred()

func say(line: String) -> void:
	print("SPEED ", line)
	lines.append(line)
	var f := FileAccess.open(out + "/speed.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()

func _run() -> void:
	var born := Time.get_ticks_msec()
	create_timer(240.0, true, false, true).timeout.connect(quit)          # never sits on the screen for good
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var view := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	await process_frame
	for n in game.get_children():
		if n is World:
			world = n
	say("card %s (%s), driver %s" % [RenderingServer.get_video_adapter_name(), ["other", "integrated", "separate", "virtual", "cpu"][RenderingServer.get_video_adapter_type()], " ".join(OS.get_video_adapter_driver_info())])
	say("processor %s, %d threads, %d MB memory" % [OS.get_processor_name(), OS.get_processor_count(), OS.get_memory_info().physical / 1048576])
	say("window %s, starts at %s" % [root.size, grade.NAMES[grade.level] if grade else "the only picture"])
	while game.clock < 6.0:
		await process_frame
	say("first 6 seconds of battle done after %.0f s" % ((Time.get_ticks_msec() - born) / 1000.0))
	var sums := {}
	for q in levels:
		sums[q] = {"frames": 0, "secs": 0.0, "card": 0.0, "draw": 0.0, "prims": 0, "late": PackedFloat32Array()}
	for turn in rounds + 1:                       # the first time round the card is still getting its programs ready
		for q in levels:
			world._perf_acc = -1e9                    # keeps the full picture however slow it is
			if grade:
				grade.level = q
				grade.chosen = true
				grade.version += 1
			await create_timer(1.2, true, false, true).timeout
			var s: Dictionary = sums[q]
			var from := Time.get_ticks_usec()
			var last := from
			while Time.get_ticks_usec() - from < each * 1000000.0:
				await process_frame
				var now := Time.get_ticks_usec()
				if turn > 0:
					s.frames += 1
					s.secs += (now - last) / 1e6
					s.card += RenderingServer.viewport_get_measured_render_time_gpu(view)
					s.draw += RenderingServer.viewport_get_measured_render_time_cpu(view) + RenderingServer.get_frame_setup_time_cpu()
					s.prims += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
					s.late.append((now - last) / 1000.0)
				last = now
			if turn == rounds:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_jpg(out + "/%d-%s.jpg" % [q, grade.NAMES[q] if grade else "main"], 0.92)
	for q in levels:
		var s: Dictionary = sums[q]
		s.late.sort()
		var n: float = maxf(s.frames, 1)
		say("%-6s %5.1f frames a second (%.1f ms), slowest 1 in 20 %.1f ms, graphics card %.1f ms, processor for drawing %.1f ms, %.2f million triangles" % [grade.NAMES[q] if grade else "main", s.frames / maxf(s.secs, 0.001), s.secs * 1000.0 / n, s.late[int(s.late.size() * 0.95)] if s.late else 0.0, s.card / n, s.draw / n, s.prims / n / 1e6])
	say("%d MB on the card; battle at %.0f s, %d of %d men standing" % [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576, game.clock, game.men.filter(func(u) -> bool: return u.alive()).size(), game.men.size()])
	quit()
