class_name LoadingOverlay
extends Control

# Full-screen progress cover shown while AssetLoader warms the resource cache.

@onready var _bar: ProgressBar = %bar
@onready var _detail: Label = %detail

func set_progress(in_value: float, in_detail: String = ""):
	_bar.value = clampf(in_value, 0.0, 1.0)
	if not in_detail.is_empty():
		_detail.text = in_detail
