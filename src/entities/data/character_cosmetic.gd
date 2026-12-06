@tool
class_name CharacterCosmetic
extends CosmeticAsset

## Shop entry for a character appearance

@export var character: CharacterEntityAsset


func get_slot() -> Slot:
	return Slot.CHARACTER


func validate() -> void:
	assert(character, "Character asset missing in " + String(cosmetic_id))
	assert(character.character_mesh, "Character mesh missing in " + String(cosmetic_id))
