class_name WorldInstance
extends RefCounted

## Prepares persistent placements inside a detached instance of reusable content


static func instantiate(scene: PackedScene, instance_id: StringName) -> Node:
	var root: Node = scene.instantiate()
	if root == null:
		return null
	if not assign_placement_ids(root, instance_id):
		root.free()
		return null
	return root


static func assign_placement_ids(root: Node, instance_id: StringName) -> bool:
	var ids: Dictionary[StringName, bool] = { }
	for node: Node in root.find_children("*", "", true, false):
		if node is PersistentState:
			var state: PersistentState = node
			if not state.assign_instance_id(instance_id, root) or ids.has(state.entity_id):
				return false
			ids[state.entity_id] = true
	return true
