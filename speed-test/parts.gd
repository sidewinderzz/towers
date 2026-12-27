extends SceneTree
# What each part of the picture costs the graphics card, at one still moment of a battle. Only for the new version.
# godot --path fight --fullscreen -s parts.gd -- armyA.json armyB.json --map=meadow --size=large --seed=11 --quality=high --out=FOLDER [--at=12] [--each=0.6]
var game
var world
var out := "."
var at := 12.0
var each := 0.6
var view: RID
var base := 0.0
var lines := PackedStringArray()

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
		if a.begins_with("--at="): at = float(a.trim_prefix("--at="))
		if a.begins_with("--each="): each = float(a.trim_prefix("--each="))
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	_run.call_deferred()

func say(line: String) -> void:
	print("SPEED ", line)
	lines.append(line)
	var f := FileAccess.open(out + "/parts.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()

# the middle one of the card's times for some frames, in milliseconds
func card() -> float:
	await create_timer(minf(each, 0.35), true, false, true).timeout
	var all := PackedFloat32Array()
	var from := Time.get_ticks_usec()
	while Time.get_ticks_usec() - from < each * 1e6 or all.size() < 3:
		await process_frame
		all.append(RenderingServer.viewport_get_measured_render_time_gpu(view))
	all.sort()
	return all[all.size() / 2]

func without(what: String, change: Callable) -> void:
	change.call()
	var ms: float = await card()
	if _hidden:
		_show(_hidden, true)
	world._sun.shadow_enabled = true
	world._refine()
	game.lod.crowd.refine()
	base = (base + await card()) * 0.5          # the card warms up and slows down: measured again after every part
	say("  %-34s %5.1f ms, saves %4.1f" % [what, ms, base - ms])

var _hidden := []

func _show(nodes: Array, on: bool) -> void:
	_hidden = [] if on else nodes
	for n in nodes:
		if is_instance_valid(n):
			n.visible = on

func all_of(n: Node, found: Array) -> Array:
	if n is GeometryInstance3D and n.visible:
		found.append(n)
	for c in n.get_children():
		all_of(c, found)
	return found

func shader_of(n: GeometryInstance3D) -> String:
	var m = n.material_override
	if m == null and n is MeshInstance3D and n.mesh and n.mesh.get_surface_count():
		m = n.get_active_material(0)
	if m == null and n is MultiMeshInstance3D and n.multimesh and n.multimesh.mesh and n.multimesh.mesh.get_surface_count():
		m = n.multimesh.mesh.surface_get_material(0)
	return m.shader.resource_path.get_file().get_basename() if m is ShaderMaterial and m.shader else "plain"

func _run() -> void:
	create_timer(240.0, true, false, true).timeout.connect(quit)          # never sits on the screen for good
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	view = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	await process_frame
	for n in game.get_children():
		if n is World:
			world = n
	world._perf_acc = -1e9
	Quality.chosen = true
	RenderingServer.render_loop_enabled = false          # nobody has to see how it got there
	while game.clock < at:
		await process_frame
	game.speed = 0.0
	RenderingServer.render_loop_enabled = true
	await create_timer(each * 4.0, true, false, true).timeout
	base = await card()
	base = await card()
	say("%s on %s at %s, %.0f s into the battle: %.1f ms on the card, %.2f million triangles, %d draws" % [Quality.NAMES[Quality.level], RenderingServer.get_video_adapter_name(), root.size, game.clock, base, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1e6, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
	var sun: DirectionalLight3D = world._sun
	var air: Environment = world._air
	await without("shadows half as fine", func() -> void: RenderingServer.directional_shadow_atlas_set_size(Quality.SHADOW[Quality.level] / 2, true))
	await without("shadows to 60 m", func() -> void: sun.directional_shadow_max_distance = 60.0)
	await without("shadows in two steps", func() -> void: sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)
	await without("no shadow of the crowd", func() -> void:
		for n: GeometryInstance3D in game.lod.crowd._nodes:
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	await without("no shadows", func() -> void: sun.shadow_enabled = false)
	await without("no soft dark corners (SSAO)", func() -> void: air.ssao_enabled = false)
	await without("no glow", func() -> void: air.glow_enabled = false)
	await without("grounds seen aslant 4 times over", func() -> void: root.anisotropic_filtering_level = Viewport.ANISOTROPY_4X)
	await without("grounds seen aslant 2 times over", func() -> void: root.anisotropic_filtering_level = Viewport.ANISOTROPY_2X)
	await without("FSR 2 from 0.77 of the points", func() -> void:
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		root.scaling_3d_scale = 0.77)
	await without("FSR 2 from 0.6 of the points", func() -> void:
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		root.scaling_3d_scale = 0.6)
	await without("FXAA at all points, no FSR 2", func() -> void:
		root.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
		root.scaling_3d_scale = 1.0
		root.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA)
	await without("lighter copies, twice as early", func() -> void: root.mesh_lod_threshold = Quality.COARSE[Quality.level] * 2.0)
	await without("half the grass", func() -> void:
		for patch in world._grass:
			patch.multimesh.visible_instance_count /= 2)
	var kinds := {}
	for n in all_of(root, []):
		var s := shader_of(n)
		if not kinds.has(s):
			kinds[s] = []
		kinds[s].append(n)
	for s: String in kinds:
		await without("no %s (%d nodes)" % [s, kinds[s].size()], _show.bind(kinds[s], false))
	var again: float = await card()
	say("everything again: %.1f ms" % again)
	quit()
