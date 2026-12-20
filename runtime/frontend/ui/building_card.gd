extends Control
class_name BuildingCard

signal clicked()

@onready var _panel: Button = %Panel

func _ready():
	if DisplayServer.is_touchscreen_available():
		return
	_panel.mouse_entered.connect(_on_panel_hover)

func set_selected(in_selected: bool):
	_panel.theme_type_variation = &"ChosenBlueprint" if in_selected else &"Blueprint"

func _on_panel_hover():
	AudioManager.sfx(&"ui_hover", 1.0, -8.0)

func _on_panel_pressed():
	AudioManager.sfx(&"ui_click")
	clicked.emit()
