class_name ToolWorkshop
extends Workshop

# Keep a small spare supply of each tool. Recipe order breaks ties.
const SPARES_PER_TOOL: int = 2

func _product_capacity() -> int:
	return SPARES_PER_TOOL

func _pick_recipe() -> RecipeData:
	var best: RecipeData = null
	var lowest := SPARES_PER_TOOL
	for recipe: RecipeData in recipes:
		if not recipe.enabled or not _is_recipe_executable(recipe):
			continue
		var stock := _output_bag_for(recipe.output).count
		if stock < lowest:
			best = recipe
			lowest = stock
	return best

const CONSUME_LOG: int = 1
const CONSUME_STONE: int = 1
# 斧头配方:1 原木 + 1 石头 → 1 把斧头;比采伐更费工(更大的深加工件)。
const AXE_WORKLOAD: float = 4.0
# 镐子配方:1 原木 + 1 石头 → 1 把镐子;与斧头同工(同规格的深加工件)。
const PICKAXE_WORKLOAD: float = 4.0
# 锤子配方:1 原木 + 1 石头 → 1 把锤子;与斧头/镐子同工(同规格的深加工件)。
const HAMMER_WORKLOAD: float = 4.0

func _ready():
	recipes = [_make_axe_recipe(), _make_pickaxe_recipe(), _make_hammer_recipe()]
	super._ready()

# 声明单张配方:1 原木 + 1 石头 → 1 把斧头
func _make_axe_recipe() -> RecipeData:
	var recipe := RecipeData.new()
	recipe.label = "Axe"
	recipe.output = "axe"
	recipe.workload_per_unit = AXE_WORKLOAD
	recipe.tool_bonuses = {"hammer": 2.0}
	var log_input := RecipeInputData.new()
	log_input.item_type = "log"
	log_input.count = CONSUME_LOG
	var stone_input := RecipeInputData.new()
	stone_input.item_type = "stone"
	stone_input.count = CONSUME_STONE
	recipe.inputs = [log_input, stone_input]
	return recipe

# 声明单张配方:1 原木 + 1 石头 → 1 把镐子
func _make_pickaxe_recipe() -> RecipeData:
	var recipe := RecipeData.new()
	recipe.label = "Pickaxe"
	recipe.output = "pickaxe"
	recipe.workload_per_unit = PICKAXE_WORKLOAD
	recipe.tool_bonuses = {"hammer": 2.0}
	var log_input := RecipeInputData.new()
	log_input.item_type = "log"
	log_input.count = CONSUME_LOG
	var stone_input := RecipeInputData.new()
	stone_input.item_type = "stone"
	stone_input.count = CONSUME_STONE
	recipe.inputs = [log_input, stone_input]
	return recipe

# 声明单张配方:1 原木 + 1 石头 → 1 把锤子
func _make_hammer_recipe() -> RecipeData:
	var recipe := RecipeData.new()
	recipe.label = "Hammer"
	recipe.output = "hammer"
	recipe.workload_per_unit = HAMMER_WORKLOAD
	recipe.tool_bonuses = {"hammer": 2.0}
	var log_input := RecipeInputData.new()
	log_input.item_type = "log"
	log_input.count = CONSUME_LOG
	var stone_input := RecipeInputData.new()
	stone_input.item_type = "stone"
	stone_input.count = CONSUME_STONE
	recipe.inputs = [log_input, stone_input]
	return recipe
