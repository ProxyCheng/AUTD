extends SceneTree

# Exported builds need the ICU break-iterator data or CJK text will not wrap.
var _failed: int = 0

func _initialize():
	_run.call_deferred()

func _check(in_ok: bool, in_label: String):
	print(in_label, " ok=", in_ok)
	if not in_ok:
		_failed += 1

func _run():
	_check(bool(ProjectSettings.get_setting("internationalization/locale/include_text_server_data", false)), "export includes text server data")
	root.size = Vector2i(1152, 648)
	await process_frame
	var battle: LevelActor = load("res://runtime/frontend/scenes/battle.tscn").instantiate()
	battle.level_data = LevelActor.CAMPAIGN[2]
	root.add_child(battle)
	current_scene = battle
	while not battle.level:
		await process_frame
	TranslationServer.set_locale("zh_CN")
	for i: int in 4:
		await process_frame
	var hud: BattleHud = battle.get_node("%battle_hud")
	var panel: Control = hud.get_node("%dispatch")
	var label: Label = hud.get_node("%dispatch_text")
	var shown := TranslationServer.translate(label.text)
	_check(shown != label.text, "briefing has a Chinese translation")
	label.text = shown
	await process_frame
	await process_frame
	_check(label.get_line_count() >= 2, "Chinese briefing wraps to multiple lines")
	_check(label.size.x <= panel.size.x and panel.get_global_rect().encloses(label.get_global_rect()), "briefing text stays inside the panel")
	_check(label.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART, "briefing uses smart word wrap")
	var stock_scene: PackedScene = load("res://runtime/frontend/ui/stockpile_content_component.tscn")
	var stock_component: Node = stock_scene.instantiate()
	var detail: Label = stock_component.get_node("%detail")
	_check(detail.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART, "stockpile detail uses smart word wrap")
	stock_component.free()
	battle.queue_free()
	await process_frame
	print("RESULT failed=", _failed)
	quit(_failed)
