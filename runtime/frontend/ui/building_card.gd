class_name BuildingCard
extends Control

signal clicked()

@onready var _panel: Button = %Panel

func clear_shortcut():
	_panel.shortcut = null

func set_shortcut(in_number: int):
	var key := InputEventKey.new()
	key.keycode = (KEY_0 + in_number) as Key
	var shortcut := Shortcut.new()
	shortcut.events = [key]
	_panel.shortcut = shortcut
	%key_hint.text = str(in_number)
	%key_hint.visible = not DisplayServer.is_touchscreen_available()
	set_selected(false)

func set_selected(in_selected: bool):
	%key_hint.add_theme_color_override(&"font_color", Color("6b4824") if in_selected else Color("afc8ce"))
	_panel.theme_type_variation = &"ChosenBlueprint" if in_selected else &"Blueprint"

func _on_panel_pressed():
	AudioManager.sfx(&"ui_select", 1.1, -2.0)
	clicked.emit()
