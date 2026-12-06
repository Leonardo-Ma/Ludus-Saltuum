class_name OffHandVisual
extends Node

## Mounts the active off-hand item at the rig socket

signal equipment_replaced

@export var socket: Node3D

var _instance: Node3D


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
