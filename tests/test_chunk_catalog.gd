extends ProjectTest

## Verifies all level chunk scenes in base_levels/ and skills/ are registered in the ChunkCatalog
## and each chunk fits Compatibility renderer light budget

const CHUNK_CATALOG: ChunkCatalog = preload("uid://dwe2glcvgdfgs")
const COMPATIBILITY_RENDERING_METHOD: String = "gl_compatibility"
## Current and next chunk render in same frame, so two full chunks must fit max_renderable_lights
const MAX_LIGHTS_PER_CHUNK: int = 32


func run_tests() -> void:
	_test_all_scenes_in_catalog()
	_test_catalog_scenes_exist_on_disk()
	_test_metadata_matches_scenes()
	_test_chunk_light_budget()
	print("Chunk catalog test completed.")


#region Catalog Registration
func _test_all_scenes_in_catalog() -> void:
	var catalog_paths: Array[String] = []
	for chunk: PackedScene in CHUNK_CATALOG.chunks:
		catalog_paths.append(chunk.resource_path)

	var base_levels_dir: DirAccess = DirAccess.open("res://src/environment/levels/base_levels/")
	assert(base_levels_dir != null, "ChunkCatalogTest: base_levels directory missing")
	_check_directory_scenes(base_levels_dir, catalog_paths, "base_levels")

	var skills_dir: DirAccess = DirAccess.open("res://src/environment/levels/skills/")
	assert(skills_dir != null, "ChunkCatalogTest: skills directory missing")
	_check_directory_scenes(skills_dir, catalog_paths, "skills")


func _check_directory_scenes(dir: DirAccess, catalog_paths: Array[String], dir_name: String) -> void:
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if file_name.ends_with(".tscn"):
			var path: String = "res://src/environment/levels/" + dir_name + "/" + file_name
			assert(path in catalog_paths, "ChunkCatalogTest: '%s' not found in catalog" % path)
		file_name = dir.get_next()
	dir.list_dir_end()


func _test_catalog_scenes_exist_on_disk() -> void:
	var base_levels_dir: DirAccess = DirAccess.open("res://src/environment/levels/base_levels/")
	assert(base_levels_dir != null, "ChunkCatalogTest: base_levels directory missing")
	var catalog_paths: PackedStringArray = _get_catalog_scene_paths()

	var base_levels_files: PackedStringArray = _list_tscn_files(base_levels_dir)
	for catalog_path: String in catalog_paths:
		var file_name: String = catalog_path.get_file()
		assert(
			file_name in base_levels_files or file_name in _list_tscn_files(DirAccess.open("res://src/environment/levels/skills/")),
			"ChunkCatalogTest: catalog entry '%s' has no corresponding file on disk" % catalog_path,
		)


func _get_catalog_scene_paths() -> PackedStringArray:
	var paths: PackedStringArray = []
	for chunk: PackedScene in CHUNK_CATALOG.chunks:
		paths.append(chunk.resource_path)
	return paths


func _list_tscn_files(dir: DirAccess) -> PackedStringArray:
	var files: PackedStringArray = []
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if file_name.ends_with(".tscn"):
			files.append(file_name)
		file_name = dir.get_next()
	dir.list_dir_end()
	return files
#endregion


#region Metadata
## Metadata is read without instantiating, so real instances confirm it
func _test_metadata_matches_scenes() -> void:
	for scene: PackedScene in CHUNK_CATALOG.chunks:
		var data: ChunkData = ChunkData.from_scene(scene)
		var chunk: LevelChunk = scene.instantiate()
		var entrance: Area3D = chunk.get_node(^"%EntranceTrigger")
		var exit: Area3D = chunk.get_node(^"%ExitTrigger")
		var path: String = scene.resource_path
		assert(
			data.min_score == chunk.min_score and data.features == chunk.features
			and data.required_skill == chunk.required_skill and data.unlocks_skill == chunk.unlocks_skill,
			"ChunkCatalogTest: availability metadata differs from '%s'" % path,
		)
		assert(is_equal_approx(data.height_shift, exit.position.y - entrance.position.y), "ChunkCatalogTest: height shift differs from '%s'" % path)
		assert(
			data.entrance_transform.is_equal_approx(chunk.transform.affine_inverse() * entrance.transform),
			"ChunkCatalogTest: entrance differs from '%s'" % path,
		)
		var turn: float = entrance.basis.z.normalized().angle_to(exit.basis.z.normalized())
		assert(data.is_turn == (turn > 0.1), "ChunkCatalogTest: turn differs from '%s'" % path)
		chunk.free()
#endregion


#region Light Budget
## Compatibility renderer silently drops positional lights past max_renderable_lights in a frame
func _test_chunk_light_budget() -> void:
	var rendering_method: String = ProjectSettings.get_setting_with_override("rendering/renderer/rendering_method")
	if rendering_method != COMPATIBILITY_RENDERING_METHOD:
		return

	var max_renderable_lights: int = ProjectSettings.get_setting_with_override("rendering/limits/opengl/max_renderable_lights")
	assert(
		max_renderable_lights >= MAX_LIGHTS_PER_CHUNK * 2,
		"ChunkCatalogTest: max_renderable_lights %d cannot fit two adjacent chunks of %d lights" % [max_renderable_lights, MAX_LIGHTS_PER_CHUNK],
	)

	for chunk: PackedScene in CHUNK_CATALOG.chunks:
		var root: Node = chunk.instantiate()
		var light_count: int = _count_positional_lights(root)
		root.free()
		assert(
			light_count <= MAX_LIGHTS_PER_CHUNK,
			"ChunkCatalogTest: '%s' has %d positional lights, max %d" % [chunk.resource_path, light_count, MAX_LIGHTS_PER_CHUNK],
		)


## Hidden lights count too, scripts may show them at runtime
func _count_positional_lights(node: Node) -> int:
	var count: int = 1 if node is OmniLight3D or node is SpotLight3D else 0
	for child: Node in node.get_children():
		count += _count_positional_lights(child)
	return count
#endregion
