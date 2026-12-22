extends ProjectTest

## Verifies schema migrations, schema rejection, persistent save IDs and JSON snapshots

## Every persistent ID ever shipped, append only. Removing a member moves its ID to matching retired list
const SHIPPED_EASTER_EGG_IDS: Dictionary[StringName, EasterEgg.Name] = { &"forty_two": EasterEgg.Name.FORTY_TWO }
const RETIRED_EASTER_EGG_IDS: Array[StringName] = []


func run_tests() -> void:
	_test_unsupported_snapshots()
	_test_compatible_fields()
	_test_serialized_names()
	_test_retired_fields()
	_test_migration_steps()
	var easter_eggs: Array = EasterEgg.Name.values()
	easter_eggs.erase(EasterEgg.Name.UNDEFINED)
	_test_persistent_ids("Easter egg", EasterEgg.NAME_PERSISTENT_IDS, easter_eggs, SHIPPED_EASTER_EGG_IDS, RETIRED_EASTER_EGG_IDS)
	_test_persistent_id_conversion()
	_test_frozen_snapshots()
	_test_frozen_v5_snapshot()
	_test_all_persisted_fields()
	_test_text_snapshot()
	_test_chunk_selector_fields()
	_test_thumbnail_snapshots()
	_test_non_finite_text_snapshot()
	_test_resource_snapshot()
	print("Save schema test completed.")


func _test_unsupported_snapshots() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-unsupported-save")
	assert(directory != null, "Could not create unsupported snapshot fixture in " + name)
	var path: String = directory.get_current_dir().path_join("snapshot.sav")
	var data: SaveData = SaveData.new()
	data.player.score = 17
	assert(SaveSnapshotCodec.write(path, data) == OK, "Could not write current snapshot in " + name)
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	document[SaveSnapshotCodec.TEXT_VERSION_KEY] = SaveSchemaMigration.MIN_SUPPORTED_VERSION - 1
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not stage unsupported JSON in " + name)
	assert(not LocalSaveStore.has_future_version(path), "Unsupported JSON schema was treated as future data in " + name)
	assert(SaveSnapshotCodec.read(path) == null, "Unsupported JSON schema was readable in " + name)
	document[SaveSnapshotCodec.TEXT_VERSION_KEY] = SaveSchemaMigration.CURRENT_VERSION
	document.erase("player")
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not stage incomplete current JSON in " + name)
	assert(SaveSnapshotCodec.read(path) == null, "Current schema accepted a missing section in " + name)
	var text_resource: String = "[gd_resource type=\"Resource\" format=3]\n[resource]\nslot_index = 0\n"
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(text_resource), "Could not stage text resource in " + name)
	assert(SaveSnapshotCodec.read(path) == null, "Text resource save was readable in " + name)


func _test_compatible_fields() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-compatible-fields")
	assert(directory != null, "Could not isolate compatible fields in " + name)
	var path: String = directory.get_current_dir().path_join("snapshot.sav")
	var data: SaveData = SaveFixtures.autosave(80, 1, 120)
	data.player.score = 17
	assert(SaveSnapshotCodec.write(path, data) == OK, "Could not write compatible snapshot in " + name)
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	document["player"].erase("gold")
	document["player"]["obsolete"] = true
	document["obsolete_section"] = { "value": true }
	document["chunks"]["selector"]["future_counter"] = 42
	var source: String = JSON.stringify(document)
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(source), "Could not stage compatible fields in " + name)
	var report: SaveReadResult = SaveSnapshotCodec.read_report(path)
	var restored: SaveData = report.data
	assert(restored != null, "Compatible fields prevented loading in " + name)
	assert(restored.player.gold == PlayerSaveData.new().gold and restored.player.score == 17, "Defaults or existing values changed in " + name)
	assert(report.issues.has("%s - [player] Missing saved field 'gold', using default 0" % path), "Missing field diagnostic lost in " + name)
	assert(report.issues.has("%s - [player] Unknown saved field 'obsolete', preserved" % path), "Obsolete field diagnostic lost in " + name)
	assert(report.issues.has("%s - Unknown saved section 'obsolete_section', preserved" % path), "Obsolete section diagnostic lost in " + name)
	assert(FileAccess.get_file_as_string(path) == source, "Loading compatible fields rewrote save in " + name)
	assert(SaveSnapshotCodec.write(path, restored) == OK, "Could not rewrite compatible snapshot in " + name)
	var current: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert(
		current[SaveSnapshotCodec.TEXT_VERSION_KEY] == document[SaveSnapshotCodec.TEXT_VERSION_KEY],
		"Compatible fields changed schema version in " + name,
	)
	assert(current["player"].has("gold") and current["player"]["obsolete"] == true, "Compatible fields were not serialized in " + name)
	assert(current["obsolete_section"] == document["obsolete_section"], "Unknown section was lost in " + name)
	assert(current["chunks"]["selector"]["future_counter"] == 42, "Unknown nested field was lost in " + name)
	var copied: SaveData = restored.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	assert(SaveSnapshotCodec.has_same_state(restored, copied), "Snapshot copy lost unknown fields in " + name)
	copied.unknown_fields.clear()
	assert(not SaveSnapshotCodec.has_same_state(restored, copied), "Unknown fields were ignored when comparing snapshots in " + name)
	current["player"]["gold"] = "invalid"
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(current)), "Could not stage mistyped field in " + name)
	report = SaveSnapshotCodec.read_report(path)
	assert(report.data == null, "Mistyped value was accepted in " + name)
	assert(
		report.issues.has("%s - [player] Invalid saved field 'gold', expected compatible int, snapshot rejected" % path),
		"Rejection diagnostic lost in " + name,
	)
	current["player"]["gold"] = 120
	current["snapshot"]["slot_index"] = data.get_slot_index() + 1
	assert(SaveSnapshotCodec.decode(current).data == null, "Inconsistent serialized slot identity was accepted in " + name)


func _test_serialized_names() -> void:
	var data: SaveData = SaveData.new()
	data.player.gold = 120
	var names: Dictionary[StringName, Dictionary] = { &"player": { &"gold": &"money" } }
	var document: Dictionary = SaveSnapshotCodec.encode(data, names)
	assert(document["player"]["money"] == 120 and not document["player"].has("gold"), "Renamed property changed serialized name in " + name)
	var report: SaveReadResult = SaveSnapshotCodec.decode(JSON.parse_string(JSON.stringify(document)), names)
	assert(report.data != null and report.issues.is_empty(), "Original serialized name did not decode in " + name)
	assert(
		report.data.player.gold == 120 and report.data.player.score == PlayerSaveData.new().score,
		"Renamed property or unrelated defaults changed in " + name,
	)
	var unmapped: SaveReadResult = SaveSnapshotCodec.decode(JSON.parse_string(JSON.stringify(document)))
	assert(unmapped.data != null and unmapped.data.player.gold == PlayerSaveData.new().gold, "Unmapped field unexpectedly restored in " + name)
	assert(not unmapped.data.unknown_fields.is_empty(), "Unmapped rename was not detectable by frozen fixture check in " + name)


func _test_retired_fields() -> void:
	var retired: Array[StringName] = [&"player/retired_test", &"chunks/selector/retired_nested_test"]
	var document: Dictionary = SaveSnapshotCodec.encode(SaveData.new())
	document["player"]["retired_test"] = 42
	document["player"]["future_test"] = true
	document["chunks"]["selector"]["retired_nested_test"] = 17
	var before_retirement: SaveReadResult = SaveSnapshotCodec.decode(document.duplicate(true))
	assert(before_retirement.data != null and not before_retirement.data.unknown_fields.is_empty(), "Could not stage retained fields in " + name)
	var encoded: Dictionary = SaveSnapshotCodec.encode(before_retirement.data, SaveSnapshotCodec.FIELD_SERIALIZED_NAMES, retired)
	assert(not encoded["player"].has("retired_test"), "Retired field was serialized again in " + name)
	assert(not encoded["chunks"]["selector"].has("retired_nested_test"), "Retired nested field was serialized again in " + name)
	assert(encoded["player"]["future_test"] == true, "Retirement removed unrelated unknown field in " + name)
	var decoded: SaveReadResult = SaveSnapshotCodec.decode(document, SaveSnapshotCodec.FIELD_SERIALIZED_NAMES, retired)
	assert(decoded.data != null, "Retirement rejected snapshot in " + name)
	assert(decoded.data.unknown_fields == { "player": { "future_test": true } }, "Retired fields survived decoding in " + name)


func _test_migration_steps() -> void:
	var registered_steps: Dictionary[int, Callable] = SaveSchemaMigration._steps()
	assert(
		registered_steps.size() == SaveSchemaMigration.CURRENT_VERSION - SaveSchemaMigration.MIN_SUPPORTED_VERSION,
		"Wrong migration step count in " + name,
	)
	for version: int in range(SaveSchemaMigration.MIN_SUPPORTED_VERSION, SaveSchemaMigration.CURRENT_VERSION):
		assert(registered_steps.has(version) and registered_steps[version].is_valid(), "Missing migration from v%d in %s" % [version, name])

	# Simulate a compatible field addition followed by a rename, transformation and removal in a later schema
	var original: Dictionary = { "money": 120.0, "score": 17.0, "obsolete": true }
	var add_field: Callable = func(document: Dictionary) -> bool:
		document["bonus"] = 50
		return true
	var transform_fields: Callable = func(document: Dictionary) -> bool:
		document["gold"] = int(document["money"]) + int(document["bonus"])
		document["play_time_seconds"] = 3
		document.erase("money")
		document.erase("bonus")
		document.erase("obsolete")
		return true
	var steps: Dictionary[int, Callable] = { 2: transform_fields, 1: add_field }
	var migrated: Dictionary = original.duplicate(true)
	assert(SaveSchemaMigration._apply_steps(migrated, 1, 3, steps), "Ordered migration failed in " + name)
	assert(migrated == { "gold": 170, "score": 17.0, "play_time_seconds": 3 }, "Migration changed unrelated data or used wrong values in " + name)

	var restored: Dictionary[StringName, Variant] = { &"gold": 0, &"score": 0, &"play_time_seconds": 0.0 }
	assert(SaveSnapshotCodec._decode_fields(restored, migrated, []), "Migrated values failed typed decoding in " + name)
	assert(restored == { &"gold": 170, &"score": 17, &"play_time_seconds": 3.0 }, "Migrated integer or float values changed in " + name)
	migrated["gold"] = 1.5
	assert(not SaveSnapshotCodec._decode_fields(restored, migrated, []), "Mistyped migrated integer was accepted in " + name)

	var missing_steps: Dictionary[int, Callable] = { 2: transform_fields }
	var unchanged: Dictionary = original.duplicate(true)
	assert(not SaveSchemaMigration._apply_steps(unchanged, 1, 3, missing_steps), "Missing migration step was accepted in " + name)
	assert(unchanged == original, "Migration ran out of order in " + name)
	steps[1] = func(_document: Dictionary) -> bool:
		return false
	assert(not SaveSchemaMigration._apply_steps(unchanged, 1, 3, steps), "Failed migration step was accepted in " + name)
	assert(unchanged == original, "Migration continued after failure in " + name)
	assert(SaveSchemaMigration.upgrade(unchanged, SaveSchemaMigration.CURRENT_VERSION), "Current schema required a migration in " + name)
	assert(unchanged == original, "Current schema was modified in " + name)


## Enum values are passed as int when validating persistent IDs
func _test_persistent_ids(label: String, table: Dictionary, members: Array, shipped: Dictionary, retired: Array[StringName]) -> void:
	var seen: Dictionary[StringName, bool] = { }
	for member: int in members:
		assert(table.has(member), "%s %d has no persistent ID in %s" % [label, member, name])
	for member: int in table:
		var persistent_id: StringName = table[member]
		assert(not seen.has(persistent_id), "%s ID '%s' is used twice in %s" % [label, persistent_id, name])
		seen[persistent_id] = true
		assert(shipped.get(persistent_id) == member, "%s ID '%s' changed meaning or is not in shipped list in %s" % [label, persistent_id, name])
		assert(not retired.has(persistent_id), "%s ID '%s' reuses a retired ID in %s" % [label, persistent_id, name])
	for persistent_id: StringName in shipped:
		assert(seen.has(persistent_id), "%s ID '%s' was removed without retiring it in %s" % [label, persistent_id, name])


func _test_persistent_id_conversion() -> void:
	var eggs: Array[EasterEgg.Name] = EasterEgg.decode_easter_eggs([&"forty_two", &"easter_egg.unknown_test"])
	assert(eggs.size() == 1 and eggs[0] == EasterEgg.Name.FORTY_TWO, "Easter egg IDs did not decode or skip unknown IDs in " + name)
	var found: Dictionary[EasterEgg.Name, bool] = { EasterEgg.Name.FORTY_TWO: true }
	var egg_ids: Array[StringName] = EasterEgg.encode_easter_eggs(found)
	assert(egg_ids.size() == 1 and egg_ids[0] == &"forty_two", "Easter egg did not encode to its persistent ID in " + name)


func _test_frozen_snapshots() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-frozen-saves")
	assert(directory != null, "Could not isolate frozen snapshot round trips in " + name)
	for version: int in range(SaveSchemaMigration.MIN_SUPPORTED_VERSION, SaveSchemaMigration.CURRENT_VERSION + 1):
		var fixture_path: String = "res://tests/saves/v%d.sav" % version
		assert(FileAccess.file_exists(fixture_path), "Missing frozen snapshot %s in %s" % [fixture_path, name])
		var frozen_document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(fixture_path))
		assert(
			frozen_document.get(SaveSnapshotCodec.TEXT_VERSION_KEY) == version,
			"Frozen snapshot header differs from version %d in %s" % [version, name],
		)
		var data: SaveData = SaveSnapshotCodec.read(fixture_path)
		assert(data != null, "Could not upgrade frozen v%d snapshot in %s" % [version, name])
		assert(
			data.unknown_fields.is_empty(),
			"Frozen v%d snapshot contains unmapped or unretired fields %s in %s" % [version, data.unknown_fields, name],
		)
		var path: String = directory.get_current_dir().path_join("v%d.sav" % version)
		assert(SaveSnapshotCodec.write(path, data) == OK, "Could not rewrite frozen v%d data in %s" % [version, name])
		var restored: SaveData = SaveSnapshotCodec.read(path)
		assert(restored != null and SaveSnapshotCodec.has_same_state(restored, data), "Frozen v%d round trip changed data in %s" % [version, name])
		var current_document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		_assert_frozen_schema(data, frozen_document, current_document, version)


## Preserves frozen serialized fields after declared migrations unless explicitly retired
func _assert_frozen_schema(data: SaveData, frozen_document: Dictionary, current_document: Dictionary, version: int) -> void:
	assert(
		current_document.get(SaveSnapshotCodec.TEXT_VERSION_KEY) == SaveSchemaMigration.CURRENT_VERSION,
		"Writer used the wrong schema version in " + name,
	)
	assert(SaveSchemaMigration.upgrade(frozen_document, version), "Frozen v%d migration failed in %s" % [version, name])
	frozen_document[SaveSnapshotCodec.TEXT_VERSION_KEY] = current_document[SaveSnapshotCodec.TEXT_VERSION_KEY]
	var migrated_document: Dictionary = JSON.parse_string(JSON.stringify(frozen_document, "", false, true))
	for retired: StringName in SaveSnapshotCodec.RETIRED_FIELDS:
		var path: PackedStringArray = String(retired).split("/")
		var current_fields: Variant = current_document
		for index: int in range(path.size() - 1):
			if not current_fields is Dictionary:
				break
			current_fields = current_fields.get(path[index])
		if current_fields is Dictionary:
			assert(not current_fields.has(path[-1]), "Retired serialized field %s was reused in %s" % [retired, name])
	for section: String in migrated_document:
		assert(current_document.has(section), "Frozen v%d section %s disappeared in %s" % [version, section, name])
		var previous: Variant = migrated_document[section]
		var current: Variant = current_document[section]
		if previous is Dictionary and current is Dictionary:
			var resource: Resource = data if StringName(section) == SaveSnapshotCodec.ROOT_SECTION else data.get(section)
			assert(resource != null, "Frozen v%d section %s has no Resource in %s" % [version, section, name])
			_assert_frozen_fields(resource, previous, current, StringName(section), version)
		else:
			assert(previous == current, "Writer changed frozen v%d field %s in %s" % [version, section, name])


func _assert_frozen_fields(resource: Resource, previous: Dictionary, current: Dictionary, section: StringName, version: int) -> void:
	var serialized_names: Dictionary = SaveSnapshotCodec.FIELD_SERIALIZED_NAMES.get(section, { })
	for field: String in previous:
		if StringName("%s/%s" % [section, field]) in SaveSnapshotCodec.RETIRED_FIELDS:
			assert(not current.has(field), "Retired serialized field %s/%s was reused in %s" % [section, field, name])
			continue
		assert(current.has(field), "Frozen v%d field %s/%s was removed without retiring it in %s" % [version, section, field, name])
		var mapped: Variant = serialized_names.find_key(StringName(field))
		var property: StringName = StringName(field) if mapped == null else mapped
		var child: Variant = resource.get(property) if section != SaveSnapshotCodec.ROOT_SECTION or field != "slot_index" else null
		if child is Resource:
			assert(previous[field] is Dictionary and current[field] is Dictionary, "Invalid nested section %s/%s in %s" % [section, field, name])
			_assert_frozen_fields(child, previous[field], current[field], StringName("%s/%s" % [section, field]), version)
		else:
			assert(previous[field] == current[field], "Writer changed frozen v%d field %s/%s in %s" % [version, section, field, name])


func _test_frozen_v5_snapshot() -> void:
	var snapshot: SaveReadResult = LocalSaveStore.read_snapshot(SaveFixtures.V5_SNAPSHOT_PATH, SaveFixtures.V5_SLOT_INDEX)
	assert(snapshot != null, "Frozen v5 snapshot could not be read in " + name)
	var data: SaveData = snapshot.data
	assert(data.playthrough_id == 320 and data.auto_save_number == 1, "Frozen v5 slot identity changed in " + name)
	assert(data.save_timestamp == 1_797_811_200 and data.play_time_seconds == 187.25, "Frozen v5 time changed in " + name)
	assert(data.display_name == "São / 日本語", "Frozen v5 display name changed in " + name)
	assert(data.save_modified_at_usec == 1_797_811_200_000_000, "Frozen v5 gameplay revision changed in " + name)
	assert(data.display_name_modified_at_usec == 1_797_811_200_000_001, "Frozen v5 name revision changed in " + name)
	assert(not data.thumbnail_webp.is_empty(), "Frozen v5 thumbnail was lost in " + name)


func _test_all_persisted_fields() -> void:
	var data: SaveData = SaveSnapshotCodec.read(SaveFixtures.V5_SNAPSHOT_PATH)
	assert(data != null, "Could not read field coverage fixture in " + name)
	# Add nondefault samples by serialized name for fields absent or default-valued in v5
	var samples: Dictionary[StringName, Dictionary] = {
		SaveSnapshotCodec.ROOT_SECTION: { &"cloud_conflict_source": "schema coverage".sha256_text() },
	}
	for section: StringName in samples:
		var resource: Resource = data if section == SaveSnapshotCodec.ROOT_SECTION else data.get(section)
		var serialized_names: Dictionary = SaveSnapshotCodec.FIELD_SERIALIZED_NAMES.get(section, { })
		for field: StringName in samples[section]:
			if StringName("%s/%s" % [section, field]) in SaveSnapshotCodec.RETIRED_FIELDS:
				continue
			var mapped: Variant = serialized_names.find_key(field)
			var property: StringName = field if mapped == null else mapped
			assert(
				resource.get(property) != null,
				"Sample field %s/%s was removed without retirement or renaming mapping in %s" % [section, field, name],
			)
			resource.set(property, samples[section][field])
			assert(resource.get(property) == samples[section][field], "Could not assign sample field %s/%s in %s" % [section, field, name])

	var directory: DirAccess = DirAccess.create_temp("ludus-save-field-coverage")
	assert(directory != null, "Could not create save field coverage fixture in " + name)
	var path: String = directory.get_current_dir().path_join("snapshot.sav")
	assert(SaveSnapshotCodec.write(path, data) == OK, "Could not write save field coverage fixture in " + name)
	var restored: SaveData = SaveSnapshotCodec.read(path)
	assert(restored != null, "Could not decode save field coverage fixture in " + name)
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for section: StringName in samples:
		for field: StringName in samples[section]:
			if StringName("%s/%s" % [section, field]) not in SaveSnapshotCodec.RETIRED_FIELDS:
				assert(document[String(section)].has(String(field)), "Sample field %s/%s was no longer serialized in %s" % [section, field, name])
	_assert_persisted_fields(data, restored, SaveData.new(), document, SaveSnapshotCodec.ROOT_SECTION)


## Inspect saved Resource properties independently of codec property discovery and gameplay equality
func _assert_persisted_fields(expected: Resource, actual: Resource, defaults: Resource, document: Dictionary, section: StringName) -> void:
	const SAVED_SCRIPT_FIELD: int = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE
	var fields: Dictionary = document[String(section)] if section == SaveSnapshotCodec.ROOT_SECTION else document
	var serialized_names: Dictionary = SaveSnapshotCodec.FIELD_SERIALIZED_NAMES.get(section, { })
	for property: Dictionary in expected.get_property_list():
		if (property["usage"] & SAVED_SCRIPT_FIELD) != SAVED_SCRIPT_FIELD:
			continue
		var key: StringName = property["name"]
		if section == SaveSnapshotCodec.ROOT_SECTION and key == &"unknown_fields":
			continue
		var field_name: String = "%s.%s" % [expected.get_script().get_global_name(), key]
		var expected_value: Variant = expected.get(key)
		var actual_value: Variant = actual.get(key)
		var default_value: Variant = defaults.get(key)
		if expected_value is Resource:
			var parent_fields: Dictionary = document if section == SaveSnapshotCodec.ROOT_SECTION else fields
			var child_key: String = String(serialized_names.get(key, key))
			assert(
				actual_value is Resource and default_value is Resource and parent_fields.has(child_key),
				"Missing saved section %s in %s" % [field_name, name],
			)
			var child_section: StringName = key if section == SaveSnapshotCodec.ROOT_SECTION else StringName("%s/%s" % [section, child_key])
			_assert_persisted_fields(expected_value, actual_value, default_value, parent_fields[child_key], child_section)
			continue
		# All saved fields must appear in the document even when they have default values, schema header is verified separately
		if section == SaveSnapshotCodec.ROOT_SECTION and key == StringName(SaveSnapshotCodec.THUMBNAIL_KEY):
			assert(document.has(SaveSnapshotCodec.THUMBNAIL_KEY), "Missing saved preview in " + name)
		else:
			assert(fields.has(String(serialized_names.get(key, key))), "Missing saved property %s in %s" % [field_name, name])
		assert(expected_value != default_value, "Missing nondefault sample for %s in %s" % [field_name, name])
		assert(actual_value == expected_value, "Save round trip lost %s in %s" % [field_name, name])


func _test_text_snapshot() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-text-save")
	assert(directory != null, "Could not create text snapshot fixture in " + name)
	var data: SaveData = SaveFixtures.autosave(SaveCatalog.FIRST_PLAYTHROUGH_ID, 1)
	var path: String = directory.get_current_dir().path_join(LocalSaveStore.slot_filename(data.get_slot_index()))
	data.display_name = "São / 日本語"
	data.player.gold = 120
	data.player.unlocked_skill_ids.append(&"dash")
	data.player.found_easter_egg_ids.append(EasterEgg.NAME_PERSISTENT_IDS[EasterEgg.Name.FORTY_TWO])
	data.player.equipped_ids.append(&"weapon.iron_sword")
	data.world.entity_states[&"switch"] = { &"enabled": true }
	data.chunks.world_seed = 9_223_372_036_854_775_807
	data.chunks.chunk_key_to_scene_uid[3] = "uid://example"
	data.chunks.selector.recent_chunk_scene_uids = ["uid://example", "uid://other", "uid://example"]
	data.chunks.selector.chunk_scene_recency = ["uid://other", "uid://example"]
	data.chunks.selector.chunks_since_turn = 4
	data.chunks.selector.chunks_since_skill_unlock = 2
	data.chunks.selector.last_skill_score_threshold = 50
	data.checkpoint.checkpoint_local_transform.origin = Vector3(1.25, -2.5, 3.125)
	assert(SaveSnapshotCodec.write(path, data) == OK, "Could not write editable text snapshot in " + name)
	var source: String = FileAccess.get_file_as_string(path)
	assert(source.contains('"gold": 120') and source.contains(data.display_name), "Common save fields were not editable text in " + name)
	assert(source.contains("forty_two") and source.contains("weapon.iron_sword"), "Persistent IDs were not readable text in " + name)
	var edited: String = source.replace('"gold": 120', '"gold": 135')
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(edited), "Could not edit the text snapshot in " + name)
	var snapshot: SaveReadResult = LocalSaveStore.read_snapshot(path, data.get_slot_index())
	assert(snapshot != null and snapshot.data.player.gold == 135, "Text edit did not load in " + name)
	assert(snapshot.data.thumbnail_webp.is_empty(), "Original JSON snapshot unexpectedly had a preview in " + name)
	assert(snapshot.data.world.entity_states.has(&"switch"), "StringName key did not round trip in " + name)
	assert(snapshot.data.chunks.chunk_key_to_scene_uid.has(3), "Integer key did not round trip in " + name)
	assert(snapshot.data.player.unlocked_skill_ids.is_same_typed(data.player.unlocked_skill_ids), "Skill array lost its type in " + name)
	assert(snapshot.data.player.equipped_ids.is_same_typed(data.player.equipped_ids), "Equipped IDs lost their type in " + name)
	assert(
		snapshot.data.chunks.selector.recent_chunk_scene_uids.is_same_typed(data.chunks.selector.recent_chunk_scene_uids),
		"Recent picks lost their type in " + name,
	)
	assert(
		snapshot.data.chunks.selector.chunk_scene_recency.is_same_typed(data.chunks.selector.chunk_scene_recency),
		"Scene recency lost its type in " + name,
	)
	data.player.gold = 135
	assert(SaveSnapshotCodec.has_same_state(snapshot.data, data), "Text round trip changed other snapshot fields in " + name)
	assert(not LocalSaveStore.has_future_version(path), "Current text snapshot was treated as future data in " + name)
	assert(
		FileAccess.open(path, FileAccess.WRITE).store_string(edited.replace('"gold": 135', '"gold": 1.5')),
		"Could not stage invalid edit in " + name,
	)
	assert(SaveSnapshotCodec.read(path) == null, "Text reader silently rounded an integer field in " + name)
	var document: Dictionary = JSON.parse_string(edited)
	document[SaveSnapshotCodec.TEXT_VERSION_KEY] = SaveSchemaMigration.CURRENT_VERSION + 1
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not stage compact future text in " + name)
	assert(LocalSaveStore.has_future_version(path), "Future text snapshot was not protected in " + name)
	assert(SaveSnapshotCodec.read(path) == null, "Future text snapshot was readable in " + name)


func _test_chunk_selector_fields() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-selector-save")
	assert(directory != null, "Could not create selector snapshot fixture in " + name)
	var path: String = directory.get_current_dir().path_join("snapshot.sav")
	assert(SaveSnapshotCodec.write(path, SaveData.new()) == OK, "Could not write selector snapshot in " + name)
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var chunks: Dictionary = document["chunks"]["selector"]
	document["chunks"].erase("selector")
	var report: SaveReadResult = SaveSnapshotCodec.decode(document)
	assert(report.data != null, "Missing nested section prevented load in " + name)
	assert(report.issues == ["[chunks/selector] Missing saved section, using defaults"], "Missing section produced incorrect diagnostics in " + name)
	assert(report.data.chunks.selector != null, "Missing nested section did not retain defaults in " + name)
	document["chunks"]["selector"] = null
	report = SaveSnapshotCodec.decode(document)
	assert(
		report.data == null and report.issues.has("[chunks/selector] Invalid saved section, snapshot rejected"),
		"Null section accepted in " + name,
	)
	document["chunks"]["selector"] = chunks
	var invalid_data: SaveData = SaveData.new()
	invalid_data.chunks.selector = null
	assert(SaveSnapshotCodec.encode(invalid_data).is_empty(), "Encoded null nested Resource in " + name)
	invalid_data.chunks = null
	assert(SaveSnapshotCodec.encode(invalid_data).is_empty(), "Encoded null root Resource in " + name)
	var recency: Variant = chunks["chunk_scene_recency"]
	chunks.erase("chunk_scene_recency")
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not stage missing recency in " + name)
	var restored: SaveData = SaveSnapshotCodec.read(path)
	assert(
		restored != null and restored.chunks.selector.chunk_scene_recency == ChunkSelectorSaveData.new().chunk_scene_recency,
		"Missing recency did not use defaults in " + name,
	)
	chunks["chunk_scene_recency"] = recency
	chunks["chunks_since_turn"] = "invalid"
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not stage mistyped turn counter in " + name)
	assert(SaveSnapshotCodec.read(path) == null, "Accepted mistyped turn counter in " + name)
	chunks["chunks_since_turn"] = 0
	var wrong_type: Array[int] = [1]
	chunks["recent_chunk_scene_uids"] = JSON.from_native(wrong_type, false)
	assert(FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(document)), "Could not stage mistyped recent picks in " + name)
	assert(SaveSnapshotCodec.read(path) == null, "Accepted mistyped recent picks in " + name)


func _test_thumbnail_snapshots() -> void:
	var directory: DirAccess = DirAccess.create_temp("ludus-thumbnail-save")
	assert(directory != null, "Could not create thumbnail snapshot fixture in " + name)
	var path: String = directory.get_current_dir().path_join("snapshot.sav")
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
	var path: String = directory.get_current_dir().path_join("snapshot.sav")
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
	var path: String = directory.get_current_dir().path_join("snapshot.sav")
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
