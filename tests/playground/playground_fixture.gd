class_name PlaygroundFixture
extends Node3D

## Applies optional starting skills and gear through the production player controllers

@export var starting_gear: CosmeticAsset
@export var starting_skills: Array[SkillDefinition]


func prepare_player(player: PlayerEntity) -> void:
	if not starting_skills.is_empty():
		var skills: SkillsController = player.get_node(^"%SkillsController")
		for definition: SkillDefinition in starting_skills:
			skills.unlock(definition)

	if starting_gear == null:
		return
	var cosmetics: CosmeticsController = player.get_node(^"%CosmeticsController")
	cosmetics.acquire(starting_gear.cosmetic_id)
	cosmetics.equip(starting_gear.cosmetic_id)
