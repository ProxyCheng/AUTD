class_name LevelActor
extends Node

const CURSORS: Dictionary[Input.CursorShape, Texture2D] = { # Gesture or placement state to artwork.
	Input.CURSOR_ARROW: preload("res://runtime/frontend/ui/cursors/pointer.svg"),
	Input.CURSOR_MOVE: preload("res://runtime/frontend/ui/cursors/pan.svg"),
	Input.CURSOR_DRAG: preload("res://runtime/frontend/ui/cursors/orbit.svg"),
	Input.CURSOR_CAN_DROP: preload("res://runtime/frontend/ui/cursors/place.svg"),
	Input.CURSOR_FORBIDDEN: preload("res://runtime/frontend/ui/cursors/blocked.svg"),
}
var _drag_cursor: Input.CursorShape = Input.CURSOR_ARROW
var _placement_cursor: Input.CursorShape = Input.CURSOR_ARROW
var _cursor: Input.CursorShape = Input.CURSOR_ARROW

const CAMPAIGN: Array[LevelData] = [
	preload("res://runtime/configs/level0.tres"),
	preload("res://runtime/configs/level1.tres"),
	preload("res://runtime/configs/level2.tres"),
]
const PROGRESS_FILE: String = "user://islands.cfg"
static var _selected_stage: int = 0
var _stage: int = -1
var _furthest: int = 0

@export
var level_data: LevelData

@export
var speed: float = 1.0:
	set(in_speed):
		if is_equal_approx(speed, in_speed):
			return
		speed = in_speed
		speed_changed.emit(speed)

signal mode_changed()
signal speed_changed(rate: float)

var level: Level = null
var mode: Mode = null

# —— 当前选中的检视目标(frontend 持有;表现层概念,backend 不作记录)——
# selected_target 变化 → selected_changed;drives 高亮 + 检视面板。
# 目标可为 Building,也可为 Entity(工人等),故用 Object 承载。
var selected_target: Object = null
signal selected_changed(target: Object)

# actor 按可见性回收/重建,故选中高亮通过 actor 处理(见 map_actor 与 room_actor),
# 这里记录的是 backend 对象(生命周期在 Map / Room)。

func bind(in_level: Level):
	level = in_level
	level.owner = owner
	add_child(level)
	%map.bind(level.map)
	%room.bind(level.room, level.logistics)
	# 选中实体被移除(死亡/命中)时关闭检视面板:queue_free 延迟执行,回调期间实体仍有效,
	# 读 .id 安全(Room.entities_changed 移除事件)。
	level.room.entities_changed.connect(_on_room_entities_changed)

# 房间实体增删:仅关心当前选中实体被移除的情况(其余表现交给 room_actor)。
func _on_room_entities_changed(in_added_entity_ids: Array, in_removed_entity_ids: Array):
	var target_entity: Entity = selected_target as Entity
	if not target_entity:
		return
	if in_removed_entity_ids.has(target_entity.id):
		close_inspector()

func get_camera() -> CameraController:
	return %camera

# 跨 actor 的世界空间表现(如物品搬运飞行)按 backend 建筑取当前 actor;
# 建筑不可见/未放置 → null。收敛在此,免得各 actor 自己去摸 %map。
func get_building_actor(in_building: Building) -> BuildingActor:
	return %map.get_building_actor(in_building)

# 相机的"点击世界"事件转发给当前模式(触屏与鼠标统一入口)。
func _on_camera_tapped(in_screen_position: Vector2):
	if mode:
		mode.on_tap(in_screen_position)

# Compare visible surfaces before considering empty floor or small-unit tolerance.
func pick_target(in_screen_position: Vector2) -> Object:
	var camera: CameraController = get_camera()
	if not camera:
		return null
	var origin: Vector3 = camera.project_ray_origin(in_screen_position)
	var direction: Vector3 = camera.project_ray_normal(in_screen_position)
	var candidates: Array[Node3D] = %map.pick_candidates()
	var units: Array[Node3D] = %room.pick_candidates()
	candidates.append_array(units)
	var best_distance: float = INF
	var picked: Object = null
	for actor: Node3D in candidates:
		var distance: float = actor.ray_hit_distance(origin, direction)
		if distance >= 0.0 and distance < best_distance:
			best_distance = distance
			picked = actor.pick_target()
	if picked:
		return picked
	var ground := camera.ground_point_from_screen(in_screen_position)
	if ground.is_finite():
		var cell := level.map.get_cell(Vector2i(roundi(ground.x), roundi(ground.z)))
		if cell and cell.building:
			return cell.building
	for unit: EntityActor in units:
		var distance := unit.near_hit_distance(origin, direction)
		if distance < best_distance:
			best_distance = distance
			picked = unit.pick_target()
	return picked

# —— 检视目标(GUI 侧栏)——
# 打开选中目标的检视面板:记录选中 → 高亮 → 分发到面板 → 切到 inspect mode。
# 目标可为 Building 或 Entity;面板是屏幕空间 Control(挂 %inspector CanvasLayer),非世界空间头顶条。
func inspect_target(in_target: Object) -> bool:
	select_target(in_target)
	var panel: Node = %inspector.get_node("Panel")
	if not panel or not panel.has_method(&"configure"):
		return false
	# configure 返回 true 才说明有对应面板被打开;
	# 无面板目标(main_base/enemy_spawner 等)撤销选中(去掉高亮),保持当前模式。
	if panel.call(&"configure", in_target):
		AudioManager.sfx(&"ui_open")
		set_mode(&"inspect")
		return true
	# 该目标没有对应面板:选中随即被撤销。
	# 给一声"点到了但不可检视"的反馈,避免点击完全没响应。
	AudioManager.sfx(&"ui_select")
	clear_selection()
	return false

# 记录当前选中目标并广播(高亮 actor 由 map_actor / room_actor 监听 selected_changed 驱动)。
func select_target(in_target: Object):
	if in_target == selected_target:
		return
	selected_target = in_target
	selected_changed.emit(in_target)

# 清空选中(关闭检视或取消选中时);不发强制的无面板关闭。
func clear_selection():
	if selected_target == null:
		return
	selected_target = null
	selected_changed.emit(null)

# —— 检视面板开关 ——
# _dismissing 防重入:panel.close() 会同步回调 BuildingInspectorHost → close_inspector(),
# 若不拦截会形成 close_inspector → _dismiss_inspector → panel.close 的级联递归
# (重复关面板 / 二次 set_mode / ui_toggle 响两声)。
var _dismissing: bool = false

# 关闭面板但**不**切模式(close_inspector 与 set_mode 共用);级联重入在此被拦下。
func _dismiss_inspector():
	if _dismissing:
		return
	_dismissing = true
	clear_selection()
	%inspector.get_node("Panel").call(&"close")
	_dismissing = false

# 关闭检视面板并回到 roaming;先清空选中(面板已在关闭时清除绑定)。
func close_inspector():
	if _dismissing:
		return
	_dismiss_inspector()
	set_mode(&"roaming")

# 删除建筑(检视面板内 Delete 按钮触发):先关闭面板(断开其对 building 的绑定),
# 再经 backend map.remove_building(axis) 销毁建筑并广播 cells_changed,由 frontend 回收 actor。
func delete_building(in_building: Building):
	if in_building == null:
		return
	close_inspector()
	if level and level.map:
		var axis: Vector2i = in_building.axis
		level.map.remove_building(axis)
		AudioManager.sfx_at(&"build_remove", Vector3(axis.x, 0, axis.y))

func set_mode(in_mode_id: StringName):
	# 切到非检视模式时,先关掉还开着的检视面板,避免面板跨模式残留。
	# _dismiss_inspector 自带 _dismissing 守卫:close_inspector 自己的 set_mode 不会二次关闭。
	if in_mode_id != &"inspect" and mode is InspectMode:
		_dismiss_inspector()
	var switching_build := mode is BuildingMode or (mode and in_mode_id == &"building")
	if mode:
		mode.leave()
		mode = null
	for m in %modes.get_children():
		if m.name == in_mode_id:
			mode = m as Mode
			break
	if mode:
		mode.enter()
	%battle_hud.get_node("%language").visible = mode is not InspectMode
	mode_changed.emit()
	# 仅"已有模式 → 切换"时发声:启动首个 set_mode 静默,inspect 另用开面板音。
	if switching_build:
		AudioManager.sfx(&"ui_toggle", 1.06 if in_mode_id == &"building" else 0.86)

func _enter_tree():
	BattleHud.setup_language()

func _on_drag_cursor_changed(in_shape: Input.CursorShape):
	_drag_cursor = in_shape
	_refresh_cursor()

func _on_placement_cursor_changed(in_shape: Input.CursorShape):
	_placement_cursor = in_shape
	_refresh_cursor()

func _refresh_cursor(in_force: bool = false):
	var shape := _drag_cursor if _drag_cursor != Input.CURSOR_ARROW else _placement_cursor
	if not in_force and shape == _cursor:
		return
	_cursor = shape
	var centered := shape == Input.CURSOR_DRAG or shape == Input.CURSOR_MOVE
	var hotspot := Vector2(18, 18) if centered else Vector2(3, 3)
	if DisplayServer.get_name() != "headless":
		Input.set_custom_mouse_cursor(CURSORS[shape], Input.CURSOR_ARROW, hotspot)

func _exit_tree():
	if DisplayServer.get_name() != "headless":
		Input.set_custom_mouse_cursor(null)

func _ready():
	get_camera().drag_cursor_changed.connect(_on_drag_cursor_changed)
	%building.placement_cursor_changed.connect(_on_placement_cursor_changed)
	_refresh_cursor(true)
	assert(level_data)
	_stage = CAMPAIGN.find(level_data)
	if _stage >= 0:
		var save := ConfigFile.new()
		if save.load(PROGRESS_FILE) == OK:
			_furthest = clampi(save.get_value("campaign", "unlocked", 0), 0, CAMPAIGN.size() - 1)
		if _stage == 0:
			_stage = clampi(_selected_stage, 0, _furthest)
			level_data = CAMPAIGN[_stage]
		if _stage > 0:
			speed = 0.0
	if get_viewport().msaa_3d == Viewport.MSAA_DISABLED:
		get_viewport().msaa_3d = Viewport.MSAA_2X
	# 子节点 %audio 的 _ready 先于本节点执行,故此处赋值时播放器已就绪(§5.1)。
	AudioManager.current = %audio
	%audio.bind_buttons()
	%effects.rate = speed
	speed_changed.connect(_on_effect_rate_changed)
	# Warm lazy-loaded gameplay resources before the first tick starts; guarded
	# by _process's level check so no simulation runs behind the loading cover.
	var assets: AssetLoader = AssetLoader.new()
	assets.name = "assets"
	add_child(assets)
	await assets.warm_up()
	# Keep the cover up through level construction and the first drawn frames so
	# terrain creation, model uploads and shader compilation stay off-screen.
	assets.set_stage(0.88, tr("Building the island..."))
	await get_tree().process_frame
	bind(Level.new())
	Level.current = level
	get_camera().set_map_size(level_data.map.size)
	level.load_data(level_data)
	level.map.research_changed.connect(%building.refresh_blueprints)
	%building.refresh_blueprints()
	%battle_hud.bind(level)
	if _stage >= 0:
		%battle_hud.setup_campaign(_stage, _furthest)
		%battle_hud.stage_requested.connect(_on_stage_requested)
	if level.gate:
		level.gate.battle_finished.connect(_on_battle_finished)
	%battle_hud.speed_requested.connect(_on_speed_requested)
	speed_changed.connect(%battle_hud.set_speed)
	%battle_hud.set_speed(speed)
	_start_audio()
	get_camera().tapped.connect(_on_camera_tapped)

	set_mode(&"roaming")
	if _stage >= 0:
		%guide.bind(self, _stage)
	assets.set_stage(0.95, tr("Entering the island..."))
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
	await assets.finish()

# 启动背景音乐与环境音;素材与授权见 runtime/frontend/audio/LICENSES/。
# 资源未登记时 AudioManager 静默跳过,故可先行调用。
func _start_audio():
	AudioManager.music(&"bgm")
	AudioManager.ambience(&"ambience")

func _on_effect_rate_changed(in_rate: float):
	%effects.rate = in_rate

func _on_speed_requested(in_speed: float):
	speed = in_speed

func _on_stage_requested(in_stage: int):
	if in_stage < 0 or in_stage > _furthest:
		return
	_selected_stage = in_stage
	get_tree().reload_current_scene()

func _on_battle_finished(in_won: bool):
	if in_won and _stage >= 0 and _stage + 1 < CAMPAIGN.size() and _furthest <= _stage:
		_furthest = _stage + 1
		var save := ConfigFile.new()
		save.set_value("campaign", "unlocked", _furthest)
		if save.save(PROGRESS_FILE) != OK:
			push_warning("Could not save campaign progress.")
	_dismiss_inspector()
	if mode:
		mode.leave()
		mode = null
	get_camera().set_process(false)
	_on_drag_cursor_changed(Input.CURSOR_ARROW)
	set_process(false)

func _process(in_delta: float):
	if not level:
		return
	# A zero-duration tick can still advance tasks and issue orders.
	if speed > 0.0:
		level.tick(in_delta * speed)
		if level.gate and level.gate.finished:
			return
		ConveyorModel.advance_surface(in_delta * speed)
		DriveStationModel.advance(in_delta * speed)
	if mode:
		mode.tick(in_delta)
	else:
		set_mode(&"roaming")
