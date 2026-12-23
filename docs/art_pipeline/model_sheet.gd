class_name ModelSheet
extends SceneTree

const BASE: String = "res://runtime/frontend/models"
const OUTPUT: String = "res://.godot/model_sheet.png"
const COLUMNS: int = 5
var _failed: bool = false

func _initialize():
	_run.call_deferred()

func _run():
	var selected := OS.get_cmdline_user_args()
	var paths := PackedStringArray()
	for kind: String in ["buildings", "entities"]:
		var folder := BASE.path_join(kind)
		for key: String in DirAccess.get_directories_at(folder):
			if not selected.is_empty() and not selected.has(key):
				continue
			paths.append("%s/%s/%s.tscn" % [folder, key, key])
	if paths.is_empty() or (not selected.is_empty() and paths.size() != selected.size()):
		push_error("Unknown or duplicate model selection")
		quit(1)
		return
	var columns := mini(COLUMNS, paths.size())
	var rows := ceili(float(paths.size()) / columns)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(rows, columns / root.get_visible_rect().size.aspect())
	camera.position.z = 8.0
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("243241")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.52
	camera.environment = env
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	sun.rotation_degrees = Vector3(-45, -35, 0)
	sun.light_energy = 1.15
	for i: int in paths.size():
		var center := Vector3(i % columns - (columns - 1) * 0.5, (rows - 1) * 0.5 - floorf(float(i) / columns), 0)
		_show(paths[i], center)
	if DisplayServer.get_name() != "headless" and not _failed:
		for frame: int in 4:
			await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(OUTPUT) != OK:
			_failed = true
		else:
			print(ProjectSettings.globalize_path(OUTPUT))
	print("Models checked: %d, failed: %s" % [paths.size(), _failed])
	quit(int(_failed))

func _show(in_path: String, in_center: Vector3):
	var scene := load(in_path) as PackedScene
	if not scene or not scene.can_instantiate():
		push_error("Invalid scene %s" % in_path)
		_failed = true
		return
	var pivot := Node3D.new()
	root.add_child(pivot)
	var model := scene.instantiate() as Node3D
	if not model:
		push_error("Expected Node3D in %s" % in_path)
		_failed = true
		return
	pivot.add_child(model)
	pivot.process_mode = Node.PROCESS_MODE_DISABLED
	# Pitch in camera space after yaw so every turntable looks down on the model.
	pivot.basis = Basis(Vector3.RIGHT, 0.58) * Basis(Vector3.UP, -2.55)
	if in_path.get_file().get_basename() in ["axe", "hammer", "pickaxe"]:
		pivot.basis = Basis(Vector3.RIGHT, -0.95) * Basis(Vector3.UP, 0.58)
	var bounds := AABB()
	var found := false
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		meshes.append(model)
	for part: MeshInstance3D in meshes:
		if not part.mesh or not part.is_visible_in_tree():
			continue
		var box := part.global_transform * part.get_aabb()
		bounds = bounds.merge(box) if found else box
		found = true
	var extent := maxf(bounds.size.x, bounds.size.y)
	if not found or not bounds.is_finite() or extent <= 0.0:
		push_error("No visible geometry in %s" % in_path)
		_failed = true
		return
	var factor := 0.72 / extent
	pivot.scale = Vector3.ONE * factor
	pivot.position = in_center + Vector3.UP * 0.065 - bounds.get_center() * factor
	var label := Label3D.new()
	root.add_child(label)
	label.text = in_path.get_file().get_basename()
	label.pixel_size = 0.002
	label.font_size = 28
	label.outline_size = 0
	label.position = in_center + Vector3(0, -0.38, 1.0)
	print("%s extent %s" % [label.text, bounds.size])
