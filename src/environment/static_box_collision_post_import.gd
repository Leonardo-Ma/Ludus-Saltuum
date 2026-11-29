@tool
class_name StaticBoxCollisionPostImport
extends EditorScenePostImport

## To be added as importer script and reimport asset
## Adds static box collision to each imported mesh


func _post_import(scene: Node) -> Object:
	var mesh_nodes: Array[Node] = scene.find_children("*", "MeshInstance3D")
	if scene is MeshInstance3D:
		mesh_nodes.push_front(scene)

	for mesh_instance: MeshInstance3D in mesh_nodes:
		if mesh_instance.mesh == null:
			continue

		var bounds: AABB = mesh_instance.mesh.get_aabb()
		var box: BoxShape3D = BoxShape3D.new()
		box.size = bounds.size

		var body: StaticBody3D = StaticBody3D.new()
		body.name = &"StaticCollision"
		mesh_instance.add_child(body)
		body.owner = scene

		var collider: CollisionShape3D = CollisionShape3D.new()
		collider.name = &"CollisionShape3D"
		collider.shape = box
		collider.position = bounds.get_center()
		body.add_child(collider)
		collider.owner = scene

	return scene
