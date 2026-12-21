class_name OperationComponent
extends InspectorComponent

func supports(in_target: Object) -> bool:
	return in_target is Workshop or in_target is Turret

func _ready():
	apply_bar_fill(%cycle, WorkProgressBar.COLOR_WORK)
	if target:
		refresh()

func _connect_signals():
	var building := target as Building
	building.state_changed.connect(refresh)
	building.progress_changed.connect(refresh)
	var turret := target as Turret
	if turret:
		turret.load_progress_changed.connect(refresh)

func _disconnect_signals():
	var building := target as Building
	building.state_changed.disconnect(refresh)
	building.progress_changed.disconnect(refresh)
	var turret := target as Turret
	if turret:
		turret.load_progress_changed.disconnect(refresh)

func refresh():
	if not is_node_ready():
		return
	var building := target as Building
	var turret := target as Turret
	var ratio := building.progress
	if turret and turret.state == "loading":
		ratio = turret.load_progress
	%operation.text = building.state.capitalize()
	# Workshops already show the exact cycle on the active recipe.
	%cycle.visible = turret != null and building.state in ["loading", "charging", "working"]
	%cycle.value = ratio
