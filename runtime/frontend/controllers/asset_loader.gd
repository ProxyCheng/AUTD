class_name AssetLoader
extends Node

# Warms every resource that gameplay loads lazily into the ResourceLoader cache
# before the match starts, so building, entity, item and behavior-tree scenes
# never block the main thread on first use.
#
# Where the engine has worker threads (desktop builds) resources load in the
# background through ResourceLoader's threaded API. The single-threaded web
# build can only parse on the main thread, so it loads one resource per frame
# behind a progress overlay to keep the loading state visible and the cost out
# of gameplay.
#
# On the web the custom HTML shell owns the loading cover for the whole boot:
# it shows the engine download, then the scene reports its warm-up through
# AUTDLoader into that same DOM cover so the bar never resets or swaps screens.

const OVERLAY_SCENE: PackedScene = preload("res://runtime/frontend/ui/loading_overlay.tscn")
# Resource warm-up owns most of the bar; scene construction and its first
# rendered frames cover the rest before the overlay is removed.
const RESOURCE_PROGRESS_SHARE: float = 0.85
# Share of the web bar covered by downloading the engine and game pack; must
# match WEB_DOWNLOAD_SHARE in runtime/frontend/web/web_shell.html.
const WEB_DOWNLOAD_SHARE: float = 0.70

const BUILDING_TYPES: Array[String] = [
	"cannon",
	"conveyor",
	"crafting_workshop",
	"crossbow",
	"enemy_spawner",
	"main_base",
	"stockpile",
	"stone_mine",
	"tool_workshop",
	"tree_workshop",
]

const ENTITY_TYPES: Array[String] = [
	"arrow",
	"axe",
	"cannonball",
	"hammer",
	"labor",
	"log",
	"pickaxe",
	"slime",
	"bat",
	"knight",
	"mage",
	"stone",
]

const EXTRA_SCENES: Array[String] = [
	"res://runtime/frontend/models/entities/cannonball/cannonball_burst.tscn",
	"res://runtime/frontend/ui/workshop_recipe_row.tscn",
]

const BEHAVIOR_TREES: Array[String] = [
	"res://runtime/backend/entities/ai/enemy_siege.tres",
	"res://runtime/backend/entities/ai/idle.tres",
	"res://runtime/backend/entities/ai/man_building.tres",
	"res://runtime/backend/entities/ai/shed_load.tres",
	"res://runtime/backend/entities/ai/transport_haul.tres",
]

const BASE_SCRIPTS: Array[String] = [
	"res://runtime/backend/buildings/building.gd",
	"res://runtime/backend/buildings/attack_building.gd",
	"res://runtime/backend/buildings/turret.gd",
	"res://runtime/backend/buildings/workshop.gd",
	"res://runtime/backend/entities/entity.gd",
	"res://runtime/backend/entities/creature.gd",
	"res://runtime/backend/entities/ballistic.gd",
	"res://runtime/backend/entities/tool.gd",
	"res://runtime/backend/entities/enemy.gd",
	"res://runtime/backend/entities/labor.gd",
]

var _cache: Dictionary = {}  # { resource_path: String -> Resource }
var _overlay_layer: CanvasLayer = null
var _overlay: LoadingOverlay = null
var _web_shell_bridge: Object = null
var _web_shell_active: bool = false

# Paths loaded on demand during play, derived from the type registries used by
# the frontend actors and backend factories.
static func resource_paths() -> Array[String]:
	var paths: Array[String] = []
	var seen: Dictionary = {}  # { resource_path: String -> true }
	for building_type: String in BUILDING_TYPES:
		_add_path(paths, seen, "res://runtime/frontend/models/buildings/%s/%s.tscn" % [building_type, building_type])
		_add_path(paths, seen, "res://runtime/backend/buildings/%s.gd" % building_type)
	for entity_type: String in ENTITY_TYPES:
		_add_path(paths, seen, "res://runtime/frontend/models/entities/%s/%s.tscn" % [entity_type, entity_type])
		_add_path(paths, seen, "res://runtime/backend/entities/%s.gd" % entity_type)
	for item_type: String in ItemStack.ITEM_MODEL_SCENES.keys():
		_add_path(paths, seen, String(ItemStack.ITEM_MODEL_SCENES[item_type]))
	for path: String in EXTRA_SCENES:
		_add_path(paths, seen, path)
	for path: String in BEHAVIOR_TREES:
		_add_path(paths, seen, path)
	for path: String in BASE_SCRIPTS:
		_add_path(paths, seen, path)
	return paths

static func _add_path(in_paths: Array[String], in_seen: Dictionary, in_path: String) -> void:
	if in_seen.has(in_path):
		return
	in_seen[in_path] = true
	if ResourceLoader.exists(in_path):
		in_paths.append(in_path)

# Loads the whole manifest and keeps a strong reference so resources stay in
# ResourceLoader's cache for the rest of the scene's lifetime.
func warm_up():
	var paths: Array[String] = resource_paths()
	if paths.is_empty():
		return
	if _try_web_shell():
		_web_shell_active = true
		_update_overlay(0, paths.size())
	else:
		_show_overlay()
	await get_tree().process_frame
	if OS.has_feature("threads"):
		await _warm_threaded(paths)
	else:
		await _warm_sequential(paths)

# Advances the loading cover during the scene-construction phase.
func set_stage(in_progress: float, in_detail: String):
	if _web_shell_active:
		_web_shell_call(&"setProgress", [in_progress, in_detail])
	elif _overlay:
		_overlay.set_progress(in_progress, in_detail)

# Fades out the completed loading cover and removes it.
func finish():
	if _web_shell_active:
		_web_shell_call(&"finish", [])
		_web_shell_active = false
		return
	if not _overlay:
		return
	if DisplayServer.get_name() == "headless":
		_hide_overlay()
		return
	_overlay.complete()
	var tween: Tween = create_tween()
	tween.tween_property(_overlay, "modulate:a", 0.0, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	_hide_overlay()

# Hooks into the custom HTML shell when running on the web; the shell keeps
# one continuous progress cover across download, warm-up and scene setup.
func _try_web_shell() -> bool:
	if not OS.has_feature("web") or not Engine.has_singleton(&"JavaScriptBridge"):
		return false
	var bridge: Object = Engine.get_singleton(&"JavaScriptBridge")
	if not bridge:
		return false
	var has_loader: Variant = bridge.call(&"eval", "!!(window.AUTDLoader && window.AUTDLoader.attach)", true)
	if not bool(has_loader):
		return false
	_web_shell_bridge = bridge
	_web_shell_call(&"attach", [])
	return true

func _web_shell_call(in_method: String, in_args: Array) -> void:
	if not _web_shell_bridge:
		return
	var encoded: PackedStringArray = PackedStringArray()
	for arg: Variant in in_args:
		encoded.append(JSON.stringify(arg))
	var script: String = "window.AUTDLoader && window.AUTDLoader.%s(%s)" % [in_method, ", ".join(encoded)]
	_web_shell_bridge.call(&"eval", script, true)

func _warm_threaded(in_paths: Array[String]):
	var pending: Array[String] = []
	for path: String in in_paths:
		if _cache.has(path):
			continue
		if ResourceLoader.load_threaded_request(path) == OK:
			pending.append(path)
		else:
			_load_now(path)
	_update_overlay(in_paths.size() - pending.size(), in_paths.size())
	while not pending.is_empty():
		await get_tree().process_frame
		var remaining: Array[String] = []
		for path: String in pending:
			var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
			if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				remaining.append(path)
			elif status == ResourceLoader.THREAD_LOAD_LOADED:
				_cache[path] = ResourceLoader.load_threaded_get(path)
			else:
				push_warning("AssetLoader: failed to load %s" % path)
		pending = remaining
		_update_overlay(in_paths.size() - pending.size(), in_paths.size())

func _warm_sequential(in_paths: Array[String]):
	var total: int = in_paths.size()
	var slice_start: int = Time.get_ticks_msec()
	for index: int in total:
		var path: String = in_paths[index]
		if not _cache.has(path):
			_load_now(path)
		# Yield once the frame budget is spent, not after every tiny script or tree,
		# so the overlay stays responsive without adding 50+ idle frames of delay.
		if Time.get_ticks_msec() - slice_start >= 24 or index == total - 1:
			_update_overlay(index + 1, total)
			await get_tree().process_frame
			slice_start = Time.get_ticks_msec()

func _load_now(in_path: String):
	var res: Resource = load(in_path)
	if res:
		_cache[in_path] = res
	else:
		push_warning("AssetLoader: failed to load %s" % in_path)

func _show_overlay():
	if not _overlay:
		_overlay_layer = CanvasLayer.new()
		_overlay_layer.layer = 20
		add_child(_overlay_layer)
		_overlay = OVERLAY_SCENE.instantiate() as LoadingOverlay
		_overlay_layer.add_child(_overlay)
	_overlay.show()
	_update_overlay(0, resource_paths().size())

func _update_overlay(in_done: int, in_total: int):
	var fraction: float = float(in_done) / float(maxi(in_total, 1))
	var detail: String = tr("Loading resources...")
	if _web_shell_active:
		var progress: float = lerpf(WEB_DOWNLOAD_SHARE, RESOURCE_PROGRESS_SHARE, fraction)
		_web_shell_call(&"setProgress", [progress, detail])
	elif _overlay:
		_overlay.set_progress(RESOURCE_PROGRESS_SHARE * fraction, detail)

func _hide_overlay():
	if _overlay_layer:
		if _overlay:
			_overlay.hide()
		_overlay_layer.queue_free()
		_overlay_layer = null
		_overlay = null
