class_name EntityHealthBar
extends HeadBar

const COLOR_ENEMY: Color = Color("ff7064")
const COLOR_FRIENDLY: Color = Color("92e676")

var creature: Creature = null

func configure(in_entity: Entity):
	creature = in_entity as Creature
	if creature:
		set_fill_color(color_for(creature))
	else:
		hide()

static func color_for(in_creature: Creature) -> Color:
	return COLOR_ENEMY if in_creature is Enemy else COLOR_FRIENDLY

func _value() -> float:
	if not creature:
		return -1.0
	if creature.health <= 0.0 or creature.health >= creature.max_health:
		return -1.0
	return creature.health / creature.max_health

func _draw_mark(in_color: Color):
	draw_rect(Rect2(3, 2, 2, 1), in_color)
	draw_rect(Rect2(6, 2, 2, 1), in_color)
	draw_rect(Rect2(2, 3, 7, 2), in_color)
	draw_rect(Rect2(3, 5, 5, 1), in_color)
	draw_rect(Rect2(4, 6, 3, 1), in_color)
	draw_rect(Rect2(5, 7, 1, 1), in_color)
