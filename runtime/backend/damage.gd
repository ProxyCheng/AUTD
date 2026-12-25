class_name Damage

const PHYSICAL: int = 0
const MAGICAL: int = 1
const MIXED: int = 2
const TRUE_DAMAGE: int = 3
var magic_part: float = 0.0

var type: int = PHYSICAL
var amount: float = 10

static func physical(in_amount: float) -> Damage:
	return Damage.new(PHYSICAL, in_amount)

static func magical(in_amount: float) -> Damage:
	return Damage.new(MAGICAL, in_amount)

static func mixed(in_physical: float, in_magical: float) -> Damage:
	var hit := Damage.new(MIXED, in_physical + in_magical)
	hit.magic_part = in_magical
	return hit

static func unmitigated(in_amount: float) -> Damage:
	return Damage.new(TRUE_DAMAGE, in_amount)

# Each blast shares its source hit. Never apply one victim's defenses to the next.
func mitigated(in_armor: float, in_resistance: float) -> Damage:
	if type == TRUE_DAMAGE or (in_armor == 0.0 and in_resistance == 0.0):
		return self
	var physical_scale := 100.0 / (100.0 + maxf(0.0, in_armor))
	var magic_scale := 100.0 / (100.0 + maxf(0.0, in_resistance))
	match type:
		MAGICAL:
			return magical(amount * magic_scale)
		MIXED:
			return mixed((amount - magic_part) * physical_scale, magic_part * magic_scale)
	return physical(amount * physical_scale)

func _init(in_type: int, in_amount: float):
	type = in_type
	amount = in_amount
