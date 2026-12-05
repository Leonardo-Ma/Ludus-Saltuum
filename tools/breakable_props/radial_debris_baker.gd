@tool
class_name RadialDebrisBaker
extends Node3D

## Bakes cuts to the mesh to be used as a destructible props
##
## Use for barrels, pots, and similar, where radial seams fit the shape
## Use pre-fractured .glb assets when seams, normals, or UVs need art direction
##
## 1. Assign MeshInstance3D child with a closed, manifold mesh to Source
##    Orient it upright along local Y and match its transform to the intact prop's visual
## 3. Set Radial Sections for wedges, Height Layers for horizontal slices, and Seam Angle to rotate the pattern
## 4. Set Cut Material for new faces and Output Scene to a .tscn path, then click Bake radial debris
##    Baking to an existing path replaces that scene
## 5. Assign the generated scene to Break Effect on the BreakableProp

@export var source: MeshInstance3D
@export var cut_material: Material
## Number of wedges around local Y axis
## Treat 32 as a soft ceiling for simple, closed manifold meshes
## Use fewer wedges for thin or complex meshes, or when adding height layers
## Each wedge per layer needs one CSG intersection, and any empty or degenerate cut aborts the bake
@export_range(3, 32, 1, "or_greater") var radial_sections: int = 8
## Number of horizontal layers per wedge
@export_range(1, 8, 1, "or_greater") var height_layers: int = 1
@export_range(0.0, 360.0, 1.0, "radians_as_degrees") var seam_angle: float = 0.0
@export_file("*.tscn") var output_scene: String
@export_tool_button("Bake radial debris") var bake_debris: Callable = bake

var _baking: bool = false


#region Mesh Baking
func bake() -> void:
	if _baking:
		return
	assert(
		source and source.mesh and source.get_parent() == self and not output_scene.is_empty(),
		"Expected a direct mesh child and output scene in " + name,
	)
	assert(radial_sections >= 3 and height_layers >= 1, "Invalid radial sections or height layers in " + name)
	_baking = true
	var mesh: Mesh = source.mesh.duplicate()
	for surface: int in mesh.get_surface_count():
		mesh.surface_set_material(surface, source.get_active_material(surface))

	var bounds: AABB = source.transform * mesh.get_aabb()
	var effect: FractureScatter3D = FractureScatter3D.new()
	effect.name = &"Fragments"
	var radius: float = Vector2(bounds.size.x, bounds.size.z).length() * 2.0
	var accumulated_mass: float = 0.0
	var weighted_center: Vector3 = Vector3.ZERO
	for layer: int in height_layers:
		var lower: float = lerpf(bounds.position.y, bounds.end.y, float(layer) / height_layers)
		var upper: float = lerpf(bounds.position.y, bounds.end.y, float(layer + 1) / height_layers)
		if layer == 0:
			lower -= bounds.size.y
		if layer == height_layers - 1:
			upper += bounds.size.y
		for section: int in radial_sections:
			var from_angle: float = seam_angle + TAU * float(section) / radial_sections
			var to_angle: float = seam_angle + TAU * float(section + 1) / radial_sections
			var cut: CSGCombiner3D = _create_cut(mesh, bounds.get_center(), radius, from_angle, to_angle, lower, upper)
			add_child(cut)
			await get_tree().process_frame
			var fragment: ArrayMesh = cut.bake_static_mesh()
			cut.free()
			var properties: Vector4 = _mass_properties(fragment)
			if is_zero_approx(properties.w):
				effect.free()
				_baking = false
				push_error("Empty or degenerate cut at layer %d, section %d in %s" % [layer + 1, section + 1, name])
				return
			var center: Vector3 = Vector3(properties.x, properties.y, properties.z)
			_add_fragment(effect, fragment, center)
			weighted_center += center * properties.w
			accumulated_mass += properties.w

	effect.center_of_mass = weighted_center / accumulated_mass
	_save_effect(effect)
	effect.free()
	_baking = false


func _create_cut(mesh: Mesh, center: Vector3, radius: float, from_angle: float, to_angle: float, lower: float, upper: float) -> CSGCombiner3D:
	var cut: CSGCombiner3D = CSGCombiner3D.new()
	var original: CSGMesh3D = CSGMesh3D.new()
	original.mesh = mesh
	original.transform = source.transform
	cut.add_child(original)

	var wedge: CSGPolygon3D = CSGPolygon3D.new()
	wedge.operation = CSGShape3D.OPERATION_INTERSECTION
	wedge.polygon = PackedVector2Array([Vector2.ZERO, Vector2.from_angle(from_angle) * radius, Vector2.from_angle(to_angle) * radius])
	wedge.material = cut_material
	wedge.depth = upper - lower
	wedge.rotation.x = -PI / 2.0
	wedge.position = Vector3(center.x, upper, center.z)
	cut.add_child(wedge)
	return cut
#endregion


#region Fragment Geometry and Output
## Accumulates signed tetrahedra to find volume and centroid of closed fragment mesh
func _mass_properties(mesh: ArrayMesh) -> Vector4:
	if not mesh or mesh.get_surface_count() == 0:
		return Vector4.ZERO
	var reference: Vector3 = mesh.get_aabb().get_center()
	var faces: PackedVector3Array = mesh.get_faces()
	var signed_volume: float = 0.0
	var weighted_center: Vector3 = Vector3.ZERO
	for index: int in range(0, faces.size(), 3):
		var a: Vector3 = faces[index] - reference
		var b: Vector3 = faces[index + 1] - reference
		var c: Vector3 = faces[index + 2] - reference
		var tetrahedron_volume: float = a.dot(b.cross(c))
		signed_volume += tetrahedron_volume
		weighted_center += (a + b + c) * tetrahedron_volume
	if is_zero_approx(signed_volume):
		return Vector4.ZERO
	var center: Vector3 = reference + weighted_center / (4.0 * signed_volume)
	return Vector4(center.x, center.y, center.z, absf(signed_volume) / 6.0)


func _add_fragment(effect: FractureScatter3D, fragment: ArrayMesh, center: Vector3) -> void:
	var centered_mesh: ArrayMesh = ArrayMesh.new()
	for surface: int in fragment.get_surface_count():
		var arrays: Array = fragment.surface_get_arrays(surface)
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for index: int in positions.size():
			positions[index] -= center
		arrays[Mesh.ARRAY_VERTEX] = positions
		centered_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		centered_mesh.surface_set_material(surface, fragment.surface_get_material(surface))

	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.name = "Fragment%d" % (effect.get_child_count() + 1)
	visual.mesh = centered_mesh
	visual.position = center
	effect.add_child(visual)
	visual.owner = effect


func _save_effect(effect: FractureScatter3D) -> void:
	var scene: PackedScene = PackedScene.new()
	var existing_uid: int = ResourceLoader.get_resource_uid(output_scene) if FileAccess.file_exists(output_scene) else ResourceUID.INVALID_ID
	var error: Error = scene.pack(effect)
	if error == OK:
		error = ResourceSaver.save(scene, output_scene)
	if error == OK and existing_uid != ResourceUID.INVALID_ID:
		error = ResourceSaver.set_uid(output_scene, existing_uid)
	if error != OK:
		push_error("Could not bake %s in %s (%s)" % [output_scene, name, error])
#endregion
