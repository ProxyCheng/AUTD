class_name BuildingMode
extends Mode

signal blueprint_changed()
signal placement_cursor_changed(shape: Input.CursorShape)

var _placement_cursor: Input.CursorShape = Input.CURSOR_ARROW:
	set(in_shape):
		if _placement_cursor == in_shape:
			return
		_placement_cursor = in_shape
		placement_cursor_changed.emit(in_shape)

const PREVIEW_TRANSPARENCY: float = 0.28
const VALID: Color = Color("80ffe2")
const BLOCKED: Color = Color("ff7665")
const OUTLINE: Color = Color("122b37")
# Building type -> player-facing purpose shown beside the rotation controls.
const HINTS: Dictionary[String, String] = {
	"crossbow": "Crossbow   /   Fires arrows at enemies",
	"cannon": "Cannon   /   Fires explosive cannonballs",
	"tree_workshop": "Sawmill   /   Produces logs",
	"stone_mine": "Stone Mine   /   Produces stone",
	"crafting_workshop": "Workshop   /   Makes arrows and cannonballs",
	"tool_workshop": "Tool Shop   /   Makes axes, picks and hammers",
	"stockpile": "Stockpile   /   Stores one type of item",
	"conveyor": "Raised belt   /   Can cross roads. Follow the arrow.",
}

var _can_place: bool = false
var placement_filter: Callable = Callable()

var building_data: BuildingData = null
var building_model: Node3D = null

var _preview_holder: Node3D = null

var _placement_direction: Vector2i = Vector2i.UP

func _ready():
	$ui.hide()
	%back_button.pressed.connect(_on_back_pressed)
	%rotate_left.pressed.connect(_rotate_placement.bind(false))
	%rotate_right.pressed.connect(_rotate_placement.bind(true))
	%footprint.draw.connect(_draw_footprint)
	_refresh_rotation_labels()
	for card: BuildingCard in %cards.get_children():
		card.clicked.connect(_on_card_clicked.bind(String(card.name).trim_prefix("card_")))

func refresh_blueprints():
	var number := 0
	for card: BuildingCard in %cards.get_children():
		card.visible = Level.current.map.has_blueprint(String(card.name).trim_prefix("card_"))
		if card.visible:
			number += 1
			card.set_shortcut(number)
			card.set_selected(building_data and card.name == "card_%s" % building_data.type)
		else:
			card.clear_shortcut()

func _notification(in_what: int):
	if in_what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh_rotation_labels()
		if building_data:
			_highlight_card(building_data.type)

func _refresh_rotation_labels():
	%rotate_left.text = _rotation_label("Left", &"rotate_building_left")
	%rotate_right.text = _rotation_label("Right", &"rotate_building_right")

func _rotation_label(in_label: String, in_action: StringName) -> String:
	if not DisplayServer.is_touchscreen_available():
		for event: InputEvent in InputMap.action_get_events(in_action):
			if event is InputEventKey:
				var code: Key = event.physical_keycode if event.physical_keycode else event.keycode
				return "%s  [%s]" % [tr(in_label), OS.get_keycode_string(code)]
	return in_label

func _highlight_card(in_type: String):
	%build_hint.text = HINTS.get(in_type, "Choose a building")
	if ConstructionSite.COSTS.has(in_type):
		var cost := ConstructionSite.COSTS[in_type]
		%build_hint.text = tr("Building kits %d   Builders 1-%d") % [cost.x, ConstructionSite.POSTS.size()] + "   /   " + tr(HINTS[in_type])
	%rotate_left.disabled = in_type.is_empty()
	%rotate_right.disabled = in_type.is_empty()
	for card: BuildingCard in %cards.get_children():
		card.set_selected(card.name == "card_%s" % in_type)

func enter():
	_highlight_card("")
	_hide_preview()
	%map.set_grid_visible(true)
	$ui.show()

@warning_ignore("unused_parameter")
func tick(in_delta: float):
	if Input.is_key_pressed(KEY_ESCAPE):
		owner.set_mode(&"roaming")
		return
	if Input.is_action_just_pressed(&"rotate_building_left"):
		_rotate_placement(false)
	if Input.is_action_just_pressed(&"rotate_building_right"):
		_rotate_placement(true)
	if get_viewport().gui_get_hovered_control():
		_hide_preview()
	else:
		_update_preview(get_viewport().get_mouse_position())

func _allows_placement(in_axis: Vector2i) -> bool:
	if placement_filter.is_valid() and not placement_filter.call(in_axis):
		return false
	return Level.current.map.can_place_building(in_axis, building_data)

func on_tap(in_screen_position: Vector2):
	if not building_model or not building_data:
		return
	var axis: Variant = get_pointing_axis(in_screen_position)
	if axis == null:
		return
	var map: Map = Level.current.map
	if not _allows_placement(axis):
		AudioManager.sfx(&"ui_error")
		return
	# Each placement owns its direction even if the next preview rotates.
	var placed := map.start_construction(axis, building_data.duplicate(true))
	if not placed:
		AudioManager.sfx(&"ui_error")
		return
	var actor: BuildingActor = owner.get_building_actor(placed)
	if actor:
		%effects.placement(actor.global_position)
		actor.play_placement()
	AudioManager.sfx_at(&"build_place", Vector3(axis.x, 0, axis.y))

func _rotate_placement(in_clockwise: bool):
	if not building_data:
		return
	var x: int = _placement_direction.x
	var y: int = _placement_direction.y
	_placement_direction = Vector2i(-y, x) if in_clockwise else Vector2i(y, -x)
	building_data.direction = _placement_direction
	_apply_preview_direction()
	AudioManager.sfx(&"ui_click", 1.12 if in_clockwise else 0.94, -3.0)
	blueprint_changed.emit()

# Rotate the holder, preserving each mesh's authored rest transform.
func _apply_preview_direction():
	if not _preview_holder:
		return
	_preview_holder.look_at(_preview_holder.global_position + Vector3(_placement_direction.x, 0, _placement_direction.y), Vector3.UP)
	if building_model is TurretModel:
		building_model.set_aim_direction(-_preview_holder.global_basis.z)

func _hide_preview():
	_placement_cursor = Input.CURSOR_ARROW
	if _preview_holder:
		_preview_holder.hide()
	%footprint.hide()
	%placement_status.text = ""

func _update_preview(in_screen_position: Vector2):
	if not _preview_holder or not building_data:
		return
	var axis: Variant = get_pointing_axis(in_screen_position)
	var map: Map = Level.current.map
	if axis == null or not map.get_cell(axis):
		_hide_preview()
		return
	_preview_holder.position = Vector3(axis.x, 0, axis.y)
	_can_place = _allows_placement(axis)
	_placement_cursor = Input.CURSOR_CAN_DROP if _can_place else Input.CURSOR_FORBIDDEN
	_preview_holder.visible = _can_place
	if _can_place:
		_apply_preview_shape(axis)
	# Keep the existing building legible on a blocked cell.
	var status := "Ready" if _can_place else "Blocked"
	if not _can_place and map.get_cell(axis).building:
		status = "Occupied"
	if %placement_status.text != status:
		%placement_status.text = status
		%placement_status.add_theme_color_override(&"font_color", VALID if _can_place else BLOCKED)
	%footprint.show()
	%footprint.queue_redraw()

# Project the cell into the same canvas as the menu. Strokes stay readable
# at distant zoom levels and remain visible on top of occupied cells.
func _draw_footprint():
	if not _preview_holder:
		return
	var camera: Camera3D = owner.get_camera()
	var center := _preview_holder.global_position
	var corners := PackedVector2Array()
	for offset: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var point := center + Vector3(offset.x, 0, offset.y) * 0.49
		if camera.is_position_behind(point):
			return
		corners.append(camera.unproject_position(point))
	var tint := VALID if _can_place else BLOCKED
	%footprint.draw_colored_polygon(corners, Color(tint, 0.1 if _can_place else 0.27))
	for i: int in 4:
		var a := corners[i].lerp(corners[(i + 3) % 4], 0.26)
		var b := corners[i].lerp(corners[(i + 1) % 4], 0.26)
		_stroke(PackedVector2Array([a, corners[i], b]), tint)
	var origin := camera.unproject_position(center)
	if not _can_place:
		for sign_x: float in [-1.0, 1.0]:
			var diagonal := Vector2(sign_x, 1) * 8.0
			_stroke(PackedVector2Array([origin - diagonal, origin + diagonal]), BLOCKED)
		return
	var facing := Vector3(_placement_direction.x, 0, _placement_direction.y)
	var edge := camera.unproject_position(center + facing * 0.5)
	var forward := origin.direction_to(edge)
	var wing := forward.orthogonal() * 8.0
	_stroke(PackedVector2Array([edge + wing, edge + forward * 8.0, edge - wing]), VALID)

func _stroke(in_points: PackedVector2Array, in_tint: Color):
	%footprint.draw_polyline(in_points, OUTLINE, 6.0, true)
	%footprint.draw_polyline(in_points, in_tint, 3.0, true)

func _apply_preview_shape(in_axis: Vector2i):
	if not building_model or not building_model.has_method(&"set_input_side"):
		return
	var map: Map = Level.current.map
	if not map:
		return
	var input_direction: Vector2i = Conveyor.input_direction_at(map, in_axis, _placement_direction)
	building_model.set_input_side(Vector3(input_direction.x, 0.0, input_direction.y))

func leave():
	placement_filter = Callable()
	_highlight_card("")
	%map.set_grid_visible(false)
	if _preview_holder:
		building_data = null
		_clear_preview()
	$ui.hide()

func _clear_preview():
	_hide_preview()
	if not _preview_holder:
		return
	remove_child(_preview_holder)
	_preview_holder.queue_free()
	_preview_holder = null
	building_model = null

func _on_back_pressed():
	owner.set_mode(&"roaming")

func _on_card_clicked(in_building_type: String):
	if not Level.current.map.has_blueprint(in_building_type):
		return
	if in_building_type == (building_data.type if building_data else ""):
		return
	building_data = BuildingData.new()
	building_data.type = in_building_type
	building_data.direction = _placement_direction
	_highlight_card(in_building_type)
	_clear_preview()
	var building_path: String = "res://runtime/frontend/models/buildings/%s/%s.tscn" % [building_data.type, building_data.type]
	var building_scene: PackedScene = load(building_path)
	_preview_holder = Node3D.new()
	_preview_holder.name = "preview_holder"
	add_child(_preview_holder)
	building_model = building_scene.instantiate()
	_preview_holder.add_child(building_model)
	building_model.owner = owner
	_apply_preview_transparency(building_model)
	_apply_preview_direction()
	_preview_holder.hide()
	blueprint_changed.emit()

func _apply_preview_transparency(in_root: Node):
	for child: Node in in_root.find_children("*", "GeometryInstance3D", true, false):
		var geometry: GeometryInstance3D = child
		geometry.transparency = PREVIEW_TRANSPARENCY
		geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
