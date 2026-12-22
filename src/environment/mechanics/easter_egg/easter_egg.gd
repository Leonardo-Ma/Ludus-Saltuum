class_name EasterEgg
extends TriggerArea3D

enum Name {
	UNDEFINED = 0,
	FORTY_TWO = 1,
}

## NOTE Persistent save IDs, never change or reuse once shipped
const NAME_PERSISTENT_IDS: Dictionary[Name, StringName] = { Name.FORTY_TWO: &"forty_two" }

@export var easter_egg_name: Name = Name.UNDEFINED


func _child_ready() -> void:
	assert(easter_egg_name != Name.UNDEFINED, "Easter egg name not defined in " + owner.name)


func _on_trigger_entered(body: Node3D) -> void:
	if body is PlayerEntity and body.is_in_group(Groups.CONTROLLED):
		var player: PlayerEntity = body
		var discovery: EasterEggController = player.get_node(^"%EasterEggController")
		assert(discovery, "EasterEggController missing in " + player.name)
		discovery.discover(easter_egg_name)


#region Persistent IDs
static func encode_easter_eggs(found: Dictionary[Name, bool]) -> Array[StringName]:
	var saved: Array[StringName] = []
	for egg: Name in found:
		saved.append(NAME_PERSISTENT_IDS[egg])
	return saved


## Unknown easter egg IDs are skipped
static func decode_easter_eggs(saved: Array[StringName]) -> Array[Name]:
	var eggs: Array[Name] = []
	for egg_id: StringName in saved:
		var egg: Variant = NAME_PERSISTENT_IDS.find_key(egg_id)
		if egg == null:
			push_warning("Save references unknown easter egg '%s', skipped" % [egg_id])
			continue
		eggs.append(egg)
	return eggs
#endregion
