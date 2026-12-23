class_name LoadingOverlay
extends Control

# Full-screen progress cover shown while AssetLoader warms the resource cache
# and the battle scene finishes its first frames.

@onready var _bar: ProgressBar = %bar
@onready var _stage: Label = %stage
@onready var _percent: Label = %percent
@onready var _subtitle: Label = %subtitle

var _target_progress: float = 0.0
var _shown_progress: float = 0.0

func _ready():
	_subtitle.text = tr("ISLAND DEFENSE")
	_bar.value = 0.0
	_percent.text = "0%"

func _process(in_delta: float):
	if is_equal_approx(_shown_progress, _target_progress):
		return
	var blend: float = 1.0 - exp(-in_delta * 14.0)
	_shown_progress = lerpf(_shown_progress, _target_progress, blend)
	if absf(_target_progress - _shown_progress) < 0.002:
		_shown_progress = _target_progress
	_bar.value = _shown_progress
	_percent.text = "%d%%" % roundi(_shown_progress * 100.0)

func set_progress(in_value: float, in_detail: String = ""):
	_target_progress = clampf(in_value, 0.0, 1.0)
	if not in_detail.is_empty() and _stage:
		_stage.text = in_detail

# Fills the bar for the fade-out reveal without waiting for the easing pass.
func complete():
	_target_progress = 1.0
	_shown_progress = 1.0
	_bar.value = 1.0
	_percent.text = "100%"
