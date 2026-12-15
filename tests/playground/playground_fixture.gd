class_name PlaygroundFixture
extends Node3D

## Applies optional starting gear through the production loadout controller

@export var starting_gear: CosmeticAsset


func prepare_player(player: PlayerEntity) -> void:
	if starting_gear == null:
		return
	var cosmetics: CosmeticsController = player.get_node(^"%CosmeticsController")
	cosmetics.acquire(starting_gear.cosmetic_id)
	cosmetics.equip(starting_gear.cosmetic_id)
