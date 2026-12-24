class_name OperationComponent
extends InspectorComponent

func supports(in_target: Object) -> bool:
	return in_target is Workshop or (in_target is Building and in_target.construction != null)

func _ready():
	apply_bar_fill(%cycle, WorkProgressBar.COLOR_WORK)
	if target:
		refresh()

func _connect_signals():
	if target.construction:
		var site: ConstructionSite = target.construction
		target.construction_finished.connect(refresh, CONNECT_ONE_SHOT)
		site.progress_changed.connect(refresh)
		site.staffing_changed.connect(refresh)
		for bag: Bag in site.get_transfer_bags():
			bag.count_changed.connect(refresh)
	var building := target as Workshop
	if not building:
		return
	building.operation_issue_changed.connect(refresh)
	building.state_changed.connect(refresh)
	building.progress_changed.connect(refresh)
	var turret := target as Turret
	if turret:
		turret.load_progress_changed.connect(refresh)

func _disconnect_signals():
	if target.construction:
		var site: ConstructionSite = target.construction
		target.construction_finished.disconnect(refresh)
		site.progress_changed.disconnect(refresh)
		site.staffing_changed.disconnect(refresh)
		for bag: Bag in site.get_transfer_bags():
			bag.count_changed.disconnect(refresh)
	var building := target as Workshop
	if not building:
		return
	building.operation_issue_changed.disconnect(refresh)
	building.state_changed.disconnect(refresh)
	building.progress_changed.disconnect(refresh)
	var turret := target as Turret
	if turret:
		turret.load_progress_changed.disconnect(refresh)

func refresh():
	if not is_node_ready():
		return
	var site: ConstructionSite = target.construction
	if site:
		var parts: PackedStringArray = []
		for input: RecipeInputData in site.recipes[0].inputs:
			parts.append("%s %d/%d" % [tr(input.item_type.capitalize()), site.get_stock(input.item_type), input.count])
		%operation.text = tr("Building %d%%   Crew %d/%d") % [floori(100 * site.progress), site.assigned_count(), ConstructionSite.POSTS.size()] + "\n" + "   ".join(parts)
		%operation.modulate = Color("ffca69")
		%cycle.show()
		%cycle.value = site.progress
		return
	var building := target as Workshop
	if not building:
		hide()
		return
	var turret := target as Turret
	var ratio := building.progress
	if turret and turret.state == "loading":
		ratio = turret.load_progress
	%operation.modulate = Color.WHITE
	match building.operation_issue:
		Workshop.Issue.MissingInput:
			%operation.text = tr("Waiting for %s") % tr(building.missing_input.capitalize())
			%operation.modulate = Color("ff916d")
		Workshop.Issue.NoOperator:
			%operation.text = "No operator. Raise priority."
			%operation.modulate = Color("ffca69")
		Workshop.Issue.OperatorTraveling:
			%operation.text = "Operator on the way"
		Workshop.Issue.OutputFull:
			%operation.text = "Output full. Make room."
			%operation.modulate = Color("7bd9ed")
		Workshop.Issue.Disabled:
			%operation.text = "All recipes disabled"
		_:
			%operation.text = building.state.capitalize()
	# Workshops already show the exact cycle on the active recipe.
	%cycle.visible = turret != null and building.state in ["loading", "charging", "working"]
	%cycle.value = ratio
