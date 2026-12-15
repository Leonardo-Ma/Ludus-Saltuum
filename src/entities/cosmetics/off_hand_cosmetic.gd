@tool
class_name OffHandCosmetic
extends CosmeticAsset

## Shop entry for off-hand gear or the empty-hand default

@export var equipment: OffHandEquipment


func get_slot() -> Slot:
	return Slot.OFF_HAND


func validate() -> void:
	assert(not is_built_in(), "Save off-hand cosmetic " + String(cosmetic_id) + " as a standalone resource")
	assert(not resource_name.strip_edges().is_empty(), "Set Resource Name on off-hand cosmetic " + resource_path)
	assert(is_default == (equipment == null), "Only the off-hand default may be empty in " + String(cosmetic_id))
	if equipment:
		equipment.validate(String(cosmetic_id))
