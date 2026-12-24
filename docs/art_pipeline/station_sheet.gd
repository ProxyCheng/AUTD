class_name StationSheet
extends SceneTree

func _initialize():
	_run.call_deferred()

func _run():
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.4
	camera.position.z = 10
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("192d39")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.64
	camera.environment = env
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 0.79
	sun.shadow_enabled = true
	var keys: Array[String] = ["crossbow", "cannon", "conveyor", "crafting_workshop", "tool_workshop", "conveyor"]
	DriveStationModel.advance(0.13)
	for i: int in keys.size():
		var pivot := Node3D.new()
		root.add_child(pivot)
		pivot.position = Vector3((i % 3 - 1) * 1.84, 0.48 if i < 3 else -1.15, 0)
		var yaw := 0.74 if i == 0 else -0.66
		if keys[i] == "conveyor":
			yaw = -1.17 if i == 2 else -0.22
		pivot.basis = Basis(Vector3.RIGHT, 0.48) * Basis(Vector3.UP, yaw)
		var tile := MeshInstance3D.new()
		tile.mesh = BoxMesh.new()
		tile.mesh.size = Vector3(1.05, 0.09, 1.05)
		tile.position.y = -0.047
		tile.material_override = StandardMaterial3D.new()
		tile.material_override.albedo_color = Color("668455")
		pivot.add_child(tile)
		var model: Node3D = load("res://runtime/frontend/models/buildings/%s/%s.tscn" % [keys[i], keys[i]]).instantiate()
		pivot.add_child(model)
		var labor: LaborModel = load("res://runtime/frontend/models/entities/labor/labor.tscn").instantiate()
		pivot.add_child(labor)
		labor.scale = Vector3.ONE * EntityActor.MODEL_SCALE
		labor.position.z = 0.445
		labor.set_hat(keys[i])
		labor.set_state("work", keys[i])
		if model is TurretModel:
			model.set_aim_direction(pivot.global_basis * Vector3(-0.82 if i == 0 else 0.82, 0, -0.57))
			model.set_state("charging")
		if model is ConveyorModel:
			labor.position = Vector3.ZERO
			labor.set_state("walk")
			labor.rotation.y = -PI * 0.5
			labor.advance_step(0.06)
			if i == 5:
				model.set_input_side(pivot.global_basis.x)
				labor.hide()
				tile.material_override.albedo_color = Color("bf9263")
				var slime: SlimeModel = load("res://runtime/frontend/models/entities/slime/slime.tscn").instantiate()
				pivot.add_child(slime)
				slime.scale = Vector3.ONE * EntityActor.MODEL_SCALE
				slime.rotation.y = 2.7
			var items: Array[Dictionary] = [{"type": "cannonball", "progress": 0.5, "phase": "travel"}]
			model.set_transit(items)
		else:
			var bag := Bag.new()
			root.add_child(bag)
			bag.item_type = ["arrow", "cannonball", "", "arrow", "axe"][i]
			bag.max_count = 10
			bag.add_count(6 if i == 1 else 8)
			model.bind_bag(bag)
			if model.has_method("bind_outputs"):
				model.set_state("working")
				var outputs: Dictionary[String, Bag] = {} # Output type to preview bag.
				for key: String in ["cannonball", "pickaxe", "hammer"]:
					var other := Bag.new()
					root.add_child(other)
					other.item_type = key
					other.add_count(5)
					outputs[key] = other
				model.bind_outputs(outputs)
		pivot.process_mode = Node.PROCESS_MODE_DISABLED
	if DisplayServer.get_name() != "headless":
		for frame: int in 5:
			await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png("res://docs/art_pipeline/stations.png") != OK:
			quit(1)
			return
	quit()
