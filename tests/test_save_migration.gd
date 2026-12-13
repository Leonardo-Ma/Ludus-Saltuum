extends ProjectTest

## Verifies every save version in TEST_SAVES_DIR loads, migrates to current version and resolves all references

const TEST_SAVES_DIR: String = "res://tests/saves/"
const SKILL_CATALOGUE: SkillCatalogue = preload("uid://6ygr0ieawafb") # skill_catalogue.tres


func run_tests() -> void:
	var version_directory: DirAccess = DirAccess.open(TEST_SAVES_DIR)
	assert(version_directory != null, "Save version directory missing in " + name)

	var saves: int = 0
	for file_name: String in version_directory.get_files():
		if file_name.ends_with(".tres"):
			_test_save_migration(TEST_SAVES_DIR + file_name)
			saves += 1

	assert(saves > 0, "No save found in " + name)
	_test_v2_stable_placements()
	_test_future_version()
	_test_legacy_version_section()
	_test_text_snapshot()
	_test_thumbnail_snapshots()
	_test_non_finite_text_snapshot()
	_test_resource_snapshot()
	print("Save version test completed (%d version)." % saves)


func _test_save_migration(path: String) -> void:
	var snapshot: LocalSaveStore.SlotSnapshot = LocalSaveStore.read_snapshot(path, LocalSaveStore.parse_slot_id(path.get_file()))
	assert(snapshot != null, "Save failed to load: %s in %s" % [path, name])
	var data: SaveData = snapshot.data
	assert(data.thumbnail_webp.is_empty(), "Legacy save unexpectedly had a preview in " + name)
	var uses_path_based_ids: bool = data.save_version < 3 and data.world.entity_id_version == 0

	var migrated: bool = SaveMigration.upgrade(data)
	assert(migrated, "Save migration failed: %s in %s" % [path, name])
	assert(data.save_version == SaveData.CURRENT_VERSION, "Save not at current version: %s in %s" % [path, name])
	if uses_path_based_ids:
		assert(data.world.entity_states.is_empty(), "Path-based world state survived migration: %s in %s" % [path, name])

	_test_player(data.player, path)
	_test_chunks(data.chunks, data.checkpoint, path)


func _test_v2_stable_placements() -> void:
	var legacy: SaveData = SaveData.new()
	legacy.save_version = SaveData.LEGACY_IMPLICIT_VERSION
	legacy.player.gold = 23
	legacy.world.entity_id_version = 1
	legacy.world.collected_collectible_ids[&"coin"] = true
	legacy.world.killed_enemy_ids[&"enemy"] = true
	legacy.world.broken_prop_ids[&"barrel"] = true
	var file: FileAccess = FileAccess.create_temp(FileAccess.WRITE, "ludus-v2-world", "tres")
	assert(file != null, "Could not create temporary V2 save in " + name)
	var path: String = file.get_path_absolute()
	assert(ResourceSaver.save(legacy, path) == OK, "Could not write V2 save in " + name)
	var original: String = FileAccess.get_file_as_string(path)
	var implicit_version: String = original.replace("save_version = %d\n" % legacy.save_version, "")
	assert(implicit_version != original and file.store_string(implicit_version), "Could not omit V2 default from fixture in " + name)
	file.resize(file.get_position())
	file.flush()
	assert(not FileAccess.get_file_as_string(path).contains("save_version"), "V2 fixture unexpectedly serialized its default version in " + name)
	var loaded: SaveData = SaveSnapshotCodec.read(path)
	assert(loaded != null and loaded.save_version == SaveData.LEGACY_IMPLICIT_VERSION, "Missing V2 import default in " + name)
	assert(loaded != null and SaveMigration.upgrade(loaded), "V2 migration failed in " + name)
	assert(loaded.player.gold == 23, "V2 migration changed player data in " + name)
	assert(loaded.world.entity_states[&"coin"] == { &"collected": true }, "V2 migration lost collected state in " + name)
	assert(loaded.world.entity_states[&"enemy"] == { &"killed": true }, "V2 migration lost killed state in " + name)
	assert(loaded.world.entity_states[&"barrel"] == { &"broken": true }, "V2 migration lost broken state in " + name)
	assert(SaveSnapshotCodec.write(path, legacy) == OK, "Could not write migrated V2 snapshot in " + name)
	var rewritten: SaveData = SaveSnapshotCodec.read(path)
	assert(rewritten.save_version == SaveData.CURRENT_VERSION, "Writer committed a legacy schema in " + name)
	assert(rewritten.world.entity_states == loaded.world.entity_states, "Writer lost legacy world state in " + name)
	assert(legacy.save_version == SaveData.LEGACY_IMPLICIT_VERSION, "Writer mutated input schema in " + name)


func _test_future_version() -> void:
	var data: SaveData = SaveData.new()
	var future_version: int = SaveData.CURRENT_VERSION + 1
	data.save_version = future_version
	assert(not SaveMigration.upgrade(data), "Migration accepted a future save version in " + name)
	assert(data.save_version == future_version, "Migration changed a future save version in " + name)


func _test_legacy_version_section() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-legacy-version")
	assert(directory != null, "Could not create legacy version fixture in " + name)
	var path: String = directory.get_current_dir().path_join("slot_0.tres")
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	var text: String = (
		"[gd_resource type=\"Resource\" format=3]\n[resource]\nslot_index = 0\n"
		+ "[sub_resource type=\"Resource\" id=\"Other\"]\nsave_version = %d\n" % (SaveData.CURRENT_VERSION + 1)
	)
	assert(file != null and file.store_string(text), "Could not write legacy version fixture in " + name)
	file.close()
	assert(not LocalSaveStore.has_future_version(path), "Version scan crossed the root resource boundary in " + name)
	var unsupported_resource: String = "[gd_resource type=\"Resource\" format=3]\n[sub_resource type=\"Gradient\" id=\"Other\"]\n[resource]\n"
	assert(SaveLegacySnapshot.read(unsupported_resource) == null, "Legacy import accepted an unrelated resource type in " + name)


func _test_text_snapshot() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-text-save")
	assert(directory != null, "Could not create text snapshot fixture in " + name)
	var path: String = directory.get_current_dir().path_join("slot_0.sav")
	var data: SaveData = SaveData.new()
	assert(data.save_version == SaveData.CURRENT_VERSION, "New save defaulted to legacy schema in " + name)
	data.display_name = "São / 日本語"
	data.player.gold = 120
	data.player.unlocked_skill_ids.append(&"dash")
	data.world.entity_states[&"switch"] = { &"enabled": true }
	data.chunks.world_seed = 9_223_372_036_854_775_807
	data.chunks.chunk_key_to_scene_uid[3] = "uid://example"
	data.checkpoint.checkpoint_local_transform.origin = Vector3(1.25, -2.5, 3.125)
	assert(SaveSnapshotCodec.write(path, data) == OK, "Could not write editable text snapshot in " + name)
	var source: String = FileAccess.get_file_as_string(path)
	assert(source.contains('"gold": 120') and source.contains(data.display_name), "Common save fields were not editable text in " + name)
	var edited: String = source.replace('"gold": 120', '"gold": 135')
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(edited), "Could not edit the text snapshot in " + name)
	var snapshot: LocalSaveStore.SlotSnapshot = LocalSaveStore.read_snapshot(path, 0)
	assert(snapshot != null and snapshot.data.player.gold == 135, "Text edit did not load in " + name)
	assert(snapshot.data.thumbnail_webp.is_empty(), "Original JSON snapshot unexpectedly had a preview in " + name)
	assert(snapshot.data.world.entity_states.has(&"switch"), "StringName key did not round trip in " + name)
	assert(snapshot.data.chunks.chunk_key_to_scene_uid.has(3), "Integer key did not round trip in " + name)
	assert(snapshot.data.player.unlocked_skill_ids.is_same_typed(data.player.unlocked_skill_ids), "Skill array lost its type in " + name)
	data.player.gold = 135
	assert(SaveSnapshotCodec.has_same_state(snapshot.data, data), "Text round trip changed other snapshot fields in " + name)
	assert(not LocalSaveStore.has_future_version(path), "Current text snapshot was treated as future data in " + name)
	assert(
		FileAccess.open(path, FileAccess.WRITE).store_string(edited.replace('"gold": 135', '"gold": 1.5')),
		"Could not stage invalid edit in " + name,
	)
	assert(SaveSnapshotCodec.read(path) == null, "Text reader silently rounded an integer field in " + name)
	var document: Dictionary = JSON.parse_string(edited)
	document[SaveSnapshotCodec.TEXT_VERSION_KEY] = SaveData.CURRENT_VERSION + 1
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not stage compact future text in " + name)
	assert(LocalSaveStore.has_future_version(path), "Future text snapshot was not protected in " + name)
	assert(SaveSnapshotCodec.read(path) == null, "Future text snapshot was readable in " + name)


func _test_thumbnail_snapshots() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-thumbnail-save")
	assert(directory != null, "Could not create thumbnail snapshot fixture in " + name)
	var path: String = directory.get_current_dir().path_join("slot_0.sav")
	var data: SaveData = SaveData.new()
	data.player.gold = 7
	var image: Image = Image.create_empty(8, 8, false, Image.FORMAT_RGB8)
	image.fill(Color.CORNFLOWER_BLUE)
	data.thumbnail_webp = image.save_webp_to_buffer()
	assert(SaveSnapshotCodec.write(path, data) == OK, "Could not write JSON with WebP preview in " + name)
	var decoded: SaveData = SaveSnapshotCodec.read(path)
	assert(decoded != null and decoded.thumbnail_webp == data.thumbnail_webp, "JSON did not preserve WebP bytes in " + name)
	decoded.thumbnail_webp = PackedByteArray()
	assert(SaveSnapshotCodec.has_same_state(decoded, data), "Preview affected gameplay equality in " + name)
	var source: String = FileAccess.get_file_as_string(path)
	var encoded: String = Marshalls.raw_to_base64(data.thumbnail_webp)
	for damaged: String in ["!bad", encoded.substr(0, encoded.length() - 4), "YWJjZA=="]:
		assert(FileAccess.open(path, FileAccess.WRITE).store_string(source.replace(encoded, damaged)), "Could not stage damaged preview in " + name)
		decoded = SaveSnapshotCodec.read(path)
		assert(decoded != null and decoded.player.gold == 7 and decoded.thumbnail_webp.is_empty(), "Damaged preview prevented load in " + name)


func _test_non_finite_text_snapshot() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-save-non-finite")
	assert(directory != null, "Could not create non-finite snapshot fixture in " + name)
	var path: String = directory.get_current_dir().path_join("slot_0.sav")
	var data: SaveData = SaveData.new()
	assert(SaveSnapshotCodec.write(path, data) == OK, "Could not write baseline snapshot in " + name)
	var original: String = FileAccess.get_file_as_string(path)
	for number: float in [NAN, INF, -INF]:
		data.play_time_seconds = number
		assert(SaveSnapshotCodec.write(path, data) == ERR_INVALID_DATA, "Accepted non-finite play time in " + name)
		assert(FileAccess.get_file_as_string(path) == original, "Invalid write replaced baseline snapshot in " + name)
	data.play_time_seconds = 0.0
	data.world.entity_states[&"switch"] = { &"value": NAN }
	assert(SaveSnapshotCodec.write(path, data) == ERR_INVALID_DATA, "Accepted non-finite entity state in " + name)
	data.world.entity_states.clear()
	data.checkpoint.checkpoint_local_transform.origin.x = NAN
	assert(SaveSnapshotCodec.write(path, data) == ERR_INVALID_DATA, "Accepted non-finite transform in " + name)


func _test_resource_snapshot() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-resource-save")
	assert(directory != null, "Could not create snapshot fixture in " + name)
	var path: String = directory.get_current_dir().path_join("slot_0.sav")
	var data: SaveData = SaveData.new()
	data.chunks.world_seed = 9_223_372_036_854_775_807
	data.display_name = "São / 日本語"
	for index: int in range(100):
		data.world.entity_states[StringName("persistent_entity_%d" % index)] = { &"enabled": true }
	assert(SaveSnapshotCodec.write(path, data) == OK, "Could not write snapshot in " + name)
	var imported: SaveData = SaveSnapshotCodec.read(path)
	assert(imported != null and SaveSnapshotCodec.has_same_state(imported, data), "Round trip changed snapshot fields in " + name)
	assert(imported.chunks.world_seed == data.chunks.world_seed, "64-bit world seed lost precision in " + name)
	var raw: String = FileAccess.get_file_as_string(path)
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(raw.left(raw.length() - 6)), "Could not truncate snapshot in " + name)
	assert(SaveSnapshotCodec.read(path) == null, "Reader accepted truncated JSON snapshot in " + name)


func _test_player(player: PlayerSaveData, path: String) -> void:
	assert(player.unlocked_skills.is_empty(), "Legacy skill references left after migration: %s in %s" % [path, name])

	for skill_id: StringName in player.unlocked_skill_ids:
		assert(SKILL_CATALOGUE.find_by_id(skill_id) != null, "Unknown skill id '%s': %s in %s" % [skill_id, path, name])

	for egg: EasterEgg.Name in player.found_easter_egg_names:
		assert(egg != EasterEgg.Name.UNDEFINED and EasterEgg.Name.values().has(egg), "Invalid easter egg %d: %s in %s" % [egg, path, name])


func _test_chunks(chunks: ChunkSaveData, checkpoint: CheckpointSaveData, path: String) -> void:
	assert(chunks.generation_version == ChunkManager.GENERATION_VERSION, "Generation version mismatch: %s in %s" % [path, name])
	assert(not chunks.active_chunk_keys.is_empty(), "No active chunks: %s in %s" % [path, name])

	for chunk_key: int in chunks.active_chunk_keys:
		assert(chunk_key < chunks.next_chunk_key, "Chunk key %d >= next_chunk_key: %s in %s" % [chunk_key, path, name])
		assert(chunks.chunk_key_to_scene_uid.has(chunk_key), "No scene uid for chunk key %d: %s in %s" % [chunk_key, path, name])
		var scene_uid: String = chunks.chunk_key_to_scene_uid[chunk_key]
		assert(ChunkManager.get_chunk_data_by_uid(scene_uid) != null, "Unknown chunk scene uid '%s': %s in %s" % [scene_uid, path, name])

	for chunk_key: int in chunks.scored_chunk_keys:
		assert(chunks.active_chunk_keys.has(chunk_key), "Scored chunk key %d not active: %s in %s" % [chunk_key, path, name])

	assert(
		not checkpoint.has_checkpoint_position or checkpoint.checkpoint_chunk_index < chunks.active_chunk_keys.size(),
		"Checkpoint chunk index out of range: %s in %s" % [path, name],
	)
