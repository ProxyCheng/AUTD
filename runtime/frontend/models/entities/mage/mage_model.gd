class_name MageModel
extends RaiderModel

func _animate(in_stride: float):
	super(in_stride)
	%crystal.position.y = 1.07 + 0.048 * sin(_phase * 0.55)
	%crystal.rotation.y = _phase
