class_name WorkProgressBar
extends HeadBar

const COLOR_WORK: Color = Color("ffc450")
const SPARKLE_SHADER: Shader = preload("res://runtime/frontend/ui/work_sparkle.gdshader")

var building: Building = null

var _sparkle: ColorRect = null
var _sparkle_material: ShaderMaterial = null

func _ready():
	super()
	_ensure_sparkle()

func configure(in_building: Building):
	building = in_building
	_set_sparkle(0.0, 0.0)
	if building:
		set_fill_color(COLOR_WORK)
	else:
		hide()

func _update_visual(in_value: float):
	if building is not Workshop:
		_set_sparkle(0.0, 0.0)
		return
	var workshop: Workshop = building
	_set_sparkle(clampf(workshop.work_efficiency - 1.0, 0.0, 1.0), in_value)

func _value() -> float:
	if not building or building is not Workshop:
		return -1.0
	# Ignore floating-point residue immediately after completing a unit.
	return -1.0 if is_zero_approx(building.progress) else building.progress

func _ensure_sparkle():
	if _sparkle:
		return
	_sparkle_material = ShaderMaterial.new()
	_sparkle_material.shader = SPARKLE_SHADER
	_sparkle_material.set_shader_parameter(&"corner_radius", 0.0)
	_sparkle = ColorRect.new()
	_sparkle.name = "sparkle"
	_sparkle.material = _sparkle_material
	_sparkle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sparkle.hide()
	add_child(_sparkle)

func _set_sparkle(in_intensity: float, in_fill: float):
	if _sparkle == null:
		_ensure_sparkle()
	if in_intensity <= 0.0 or in_fill <= 0.0:
		_sparkle.hide()
		return
	_sparkle.position = TRACK_ORIGIN
	_sparkle.size = _fill_size(in_fill)
	_sparkle_material.set_shader_parameter(&"intensity", in_intensity)
	_sparkle_material.set_shader_parameter(&"overlay_size", _sparkle.size)
	_sparkle.show()

func _draw_mark(in_color: Color):
	draw_colored_polygon(PackedVector2Array([
		Vector2(5, 1), Vector2(8, 1), Vector2(6, 4), Vector2(9, 4),
		Vector2(4, 9), Vector2(5, 6), Vector2(2, 6)]), in_color)
