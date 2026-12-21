class_name BuildingCapacityBar
extends HeadBar

const COLOR_CAPACITY: Color = Color("54d7ed")

var building: Building = null

func configure(in_building: Building):
	building = in_building
	if building:
		set_fill_color(COLOR_CAPACITY)
	else:
		hide()

func _value() -> float:
	if not building:
		return -1.0
	var fill := building.occupancy_fill()
	return fill if fill > 0.0 else -1.0

func _draw_mark(in_color: Color):
	draw_rect(Rect2(2, 2, 7, 2), in_color)
	draw_rect(Rect2(3, 5, 5, 3), in_color)
	draw_rect(Rect2(5, 5, 1, 1), FRAME)
	# These are quarter marks, independent of the bag's slot count.
	for i: int in range(1, 4):
		var x := TRACK_ORIGIN.x + roundf(_track_width() * i / 4.0)
		draw_rect(Rect2(x, TRACK_ORIGIN.y, 1, 4), Color("162d3999"))
