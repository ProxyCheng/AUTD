class_name BatModel
extends RaiderModel

func _frequency() -> float:
	return 16.0

func _animate(in_stride: float):
	var flap := sin(_phase) * (0.22 if _state == "dizzy" else 0.77)
	%left.rotation.z = -flap
	%right.rotation.z = flap
	%body.position.y = 0.09 * cos(_phase) + 0.018 * in_stride
