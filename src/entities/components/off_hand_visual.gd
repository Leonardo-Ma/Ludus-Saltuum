@tool
class_name OffHandVisual
extends Node

## Mounts the active off-hand item at the rig socket and previews it in editor

signal equipment_replaced

@export var socket: Node3D

var _instance: Node3D
var _preview_equipment: OffHandEquipment


func _ready() -> void:
	assert(socket, "Off-hand socket missing in " + name)


func equip(equipment: OffHandEquipment) -> void:
	if is_instance_valid(_instance):
		socket.remove_child(_instance)
		_instance.queue_free()
		_instance = null
	if equipment:
		_instance = equipment.held_scene.instantiate()
		assert(_instance, "Off-hand scene root must be Node3D in " + name)
		_instance.transform = equipment.grip * _instance.transform
		socket.add_child(_instance)
	equipment_replaced.emit()


#region Editor Preview
## Displays equipment without changing serialized scene
func preview_equipment(equipment: OffHandEquipment) -> void:
	if _preview_equipment == equipment:
		return
	if _preview_equipment:
		_preview_equipment.changed.disconnect(_refresh_preview)
	_preview_equipment = equipment
	if _preview_equipment:
		_preview_equipment.changed.connect(_refresh_preview)
	_refresh_preview()


## Equipment still being authored may have no scene yet
func _refresh_preview() -> void:
	equip(_preview_equipment if _preview_equipment and _preview_equipment.held_scene else null)
#endregion
