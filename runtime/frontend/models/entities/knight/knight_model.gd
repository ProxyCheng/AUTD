class_name KnightModel
extends RaiderModel

func _frequency() -> float:
	return 8.0

func _animate(in_stride: float):
	super(in_stride)
	%shield.rotation.z = -0.12 + in_stride * 0.12
