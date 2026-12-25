class_name SaveSnapshotCodec
extends RefCounted

## Writes cloud-compatible JSON snapshots and decodes migrated documents into current data

const RIFF_MAGIC: int = 0x46464952 # RIFF
const WEBP_MAGIC: int = 0x50424557 # WEBP
const MAX_SNAPSHOT_BYTES: int = 100 * 1024 * 1024
const MAX_THUMBNAIL_BYTES: int = 256 * 1024
const MAX_BASE64_THUMBNAIL_CHARS: int = 349_528 # 4 * ceil(MAX_THUMBNAIL_BYTES / 3)
const TEXT_VERSION_KEY: String = "ludus_save_version"
const THUMBNAIL_KEY: String = "thumbnail_webp"
const MAX_EXACT_JSON_INT: int = 9_007_199_254_740_991
const ROOT_SECTION: StringName = &"snapshot"
## Mandatory gameplay sections; new independent sections can use defaults
const REQUIRED_SECTIONS: Array[StringName] = [ROOT_SECTION, &"player", &"world", &"chunks", &"checkpoint"]
## By section and property, original serialized name when preserving values across renames
const FIELD_SERIALIZED_NAMES: Dictionary[StringName, Dictionary] = { }
## Former serialized names with their section paths. Never reuse retired names
const RETIRED_FIELDS: Array[StringName] = []
const SAVED_SCRIPT_FIELD: int = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE

static var _thumbnail_base64_pattern: RegEx = RegEx.create_from_string("\\A[A-Za-z0-9+/]+={0,2}\\z")


#region Text snapshots
static func write(path: String, data: SaveData) -> Error:
	var document: Dictionary[String, Variant] = encode(data)
	if document.is_empty():
		return ERR_INVALID_DATA
	var bytes: PackedByteArray = (JSON.stringify(document, "\t", false, true) + "\n").to_utf8_buffer()
	if bytes.size() > MAX_SNAPSHOT_BYTES and document.erase(THUMBNAIL_KEY):
		bytes = (JSON.stringify(document, "\t", false, true) + "\n").to_utf8_buffer()
	if bytes.size() > MAX_SNAPSHOT_BYTES:
		return ERR_INVALID_DATA
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var stored: bool = file.store_buffer(bytes)
	file.flush()
	var error: Error = file.get_error()
	file.close()
	return ERR_FILE_CANT_WRITE if not stored and error == OK else error


## Encodes persisted data into a JSON document using the declared serialized names
static func encode(
	data: SaveData,
	names: Dictionary[StringName, Dictionary] = FIELD_SERIALIZED_NAMES,
	retired_fields: Array[StringName] = RETIRED_FIELDS,
) -> Dictionary[String, Variant]:
	if not _contains_only_data(data.unknown_fields):
		return { }
	var document: Dictionary[String, Variant] = { TEXT_VERSION_KEY: SaveSchemaMigration.CURRENT_VERSION }
	document.merge(data.unknown_fields.duplicate(true))
	_discard_retired_fields(document, retired_fields)
	var sections: Dictionary[StringName, Resource] = _snapshot_sections(data)
	if sections.is_empty():
		return { }
	for section: StringName in sections:
		var fields: Variant = document.get(String(section), { })
		if not fields is Dictionary:
			fields = { }
		if not _encode_resource(sections[section], section, names, retired_fields, fields):
			return { }
		document[String(section)] = fields
	document[String(ROOT_SECTION)]["slot_index"] = _encode_text_value(data.get_slot_index())
	document.erase(THUMBNAIL_KEY)
	# Keep optional preview with gameplay data for backup rotation and cloud sync
	if _is_webp(data.thumbnail_webp):
		document[THUMBNAIL_KEY] = Marshalls.raw_to_base64(data.thumbnail_webp)
	return document


static func _encode_resource(
	resource: Resource,
	section: StringName,
	names: Dictionary[StringName, Dictionary],
	retired_fields: Array[StringName],
	fields: Dictionary,
) -> bool:
	if resource == null:
		return false
	var properties: Dictionary[StringName, Dictionary] = _field_properties(section, resource, names, retired_fields)
	for key: StringName in properties:
		var property: Dictionary = properties[key]
		var value: Variant = resource.get(property["name"])
		if property["type"] == TYPE_OBJECT:
			var nested: Variant = fields.get(String(key), { })
			if not nested is Dictionary:
				nested = { }
			if not value is Resource or not _encode_resource(value, _nested_section(section, key), names, retired_fields, nested):
				return false
			fields[String(key)] = nested
			continue
		if not _contains_only_data(value):
			return false
		var encoded: Variant = _encode_text_value(value)
		# Native encoding exposes numeric components of transforms and vectors
		if not _contains_only_data(encoded):
			return false
		fields[String(key)] = encoded
	return true


static func _encode_text_value(value: Variant) -> Variant:
	if value is int:
		return str(value) if value < -MAX_EXACT_JSON_INT or value > MAX_EXACT_JSON_INT else value
	if value is float or value is bool or value is String:
		return value
	return JSON.from_native(value, false)


static func _decode_text_value(value: Variant, expected: Variant.Type) -> Variant:
	match expected:
		TYPE_INT:
			return _decode_text_int(value)
		TYPE_FLOAT:
			return float(value) if value is int else value
		TYPE_BOOL, TYPE_STRING:
			return value
		_:
			return JSON.to_native(value, false)


static func _decode_text_int(value: Variant) -> Variant:
	if value is int:
		return value
	if value is float and absf(value) <= MAX_EXACT_JSON_INT and floorf(value) == value:
		return int(value)
	if value is String and value.is_valid_int():
		var integer: int = value.to_int()
		if str(integer) == value:
			return integer
	return null


## Decodes a parsed JSON document and collects compatibility diagnostics. Migration and retirement may mutate document
static func decode(
	document: Variant,
	names: Dictionary[StringName, Dictionary] = FIELD_SERIALIZED_NAMES,
	retired_fields: Array[StringName] = RETIRED_FIELDS,
) -> SaveReadResult:
	var result: SaveReadResult = SaveReadResult.new()
	if not document is Dictionary:
		result.issues.append("Invalid JSON document, snapshot rejected")
		return result
	if not SaveSchemaMigration.upgrade(document, _get_text_version(document)):
		result.issues.append("Unsupported or invalid schema, snapshot rejected")
		return result
	_discard_retired_fields(document, retired_fields)
	if not _contains_only_data(document):
		result.issues.append("Invalid JSON document, snapshot rejected")
		return result
	result.data = _decode_snapshot(document, result.issues, names, retired_fields)
	if result.data != null:
		result.data.thumbnail_webp = _decode_thumbnail(document.get(THUMBNAIL_KEY))
		if document.has(THUMBNAIL_KEY) and result.data.thumbnail_webp.is_empty():
			result.issues.append("Invalid saved thumbnail, ignored")
	return result


static func _decode_thumbnail(value: Variant) -> PackedByteArray:
	if not (value is String) or value.is_empty() or value.length() > MAX_BASE64_THUMBNAIL_CHARS or value.length() % 4 != 0:
		return PackedByteArray()
	if _thumbnail_base64_pattern.search(value) == null:
		return PackedByteArray()
	var bytes: PackedByteArray = Marshalls.base64_to_raw(value)
	return bytes if _is_webp(bytes) else PackedByteArray()


static func _is_webp(bytes: PackedByteArray) -> bool:
	return (
		bytes.size() >= 20 and bytes.size() <= MAX_THUMBNAIL_BYTES and bytes.decode_u32(0) == RIFF_MAGIC
		and bytes.decode_u32(8) == WEBP_MAGIC and bytes.decode_u32(4) == bytes.size() - 8
	)


static func _parse_text(source: String) -> Variant:
	var json: JSON = JSON.new()
	return json.data if json.parse(source) == OK else null


static func _get_text_version(document: Variant) -> int:
	if not (document is Dictionary):
		return 0
	var version: Variant = _decode_text_int(document.get(TEXT_VERSION_KEY))
	return version if version != null else 0

#endregion


#region Snapshot loading
static func read(path: String) -> SaveData:
	return read_report(path).data


## Reads a snapshot without logging, including diagnostics when decoding fails
static func read_report(path: String) -> SaveReadResult:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	var result: SaveReadResult
	if file == null:
		result = SaveReadResult.new()
		result.path = path
		if FileAccess.file_exists(path):
			result.issues.append("%s - Could not open snapshot" % path)
		return result
	if file.get_length() < 4 or file.get_length() > MAX_SNAPSHOT_BYTES:
		result = SaveReadResult.new()
		result.path = path
		result.issues.append("%s - Invalid snapshot size, snapshot rejected" % path)
		return result
	result = decode(_parse_text(file.get_as_text()))
	result.path = path
	for index: int in range(result.issues.size()):
		result.issues[index] = "%s - %s" % [path, result.issues[index]]
	return result

#endregion


#region Snapshot fields

## Compares persisted gameplay fields while ignoring capture and commit timestamps
static func has_same_state(left: SaveData, right: SaveData) -> bool:
	var left_fields: Dictionary[StringName, Dictionary] = _snapshot_fields(left)
	var right_fields: Dictionary[StringName, Dictionary] = _snapshot_fields(right)
	if left_fields.is_empty() or right_fields.is_empty():
		return false
	for field: StringName in [&"save_timestamp", &"save_modified_at_usec"]:
		left_fields[ROOT_SECTION].erase(field)
		right_fields[ROOT_SECTION].erase(field)
	return left_fields.recursive_equal(right_fields, 0) and left.unknown_fields.recursive_equal(right.unknown_fields, 0)


static func _snapshot_fields(
	data: SaveData,
	names: Dictionary[StringName, Dictionary] = FIELD_SERIALIZED_NAMES,
) -> Dictionary[StringName, Dictionary]:
	var sections: Dictionary[StringName, Resource] = _snapshot_sections(data)
	var snapshot: Dictionary[StringName, Dictionary] = { }
	for section: StringName in sections:
		var resource: Resource = sections[section]
		if resource == null:
			return { }
		snapshot[section] = _field_values(resource, section, names)
	return snapshot


static func _snapshot_sections(data: SaveData) -> Dictionary[StringName, Resource]:
	var sections: Dictionary[StringName, Resource] = { ROOT_SECTION: data }
	for property: Dictionary in data.get_property_list():
		if (property["usage"] & SAVED_SCRIPT_FIELD) != SAVED_SCRIPT_FIELD or property["type"] != TYPE_OBJECT:
			continue
		var value: Variant = data.get(property["name"])
		if value != null and not value is Resource:
			return { }
		sections[property["name"]] = value
	return sections


static func _nested_section(section: StringName, key: StringName) -> StringName:
	return StringName("%s/%s" % [section, key])


## Maps serialized names to stored script properties shared by writing and reading
static func _field_properties(
	section: StringName,
	resource: Resource,
	names: Dictionary[StringName, Dictionary] = FIELD_SERIALIZED_NAMES,
	retired_fields: Array[StringName] = RETIRED_FIELDS,
) -> Dictionary[StringName, Dictionary]:
	var serialized_names: Dictionary = names.get(section, { })
	var properties: Dictionary[StringName, Dictionary] = { }
	for property: Dictionary in resource.get_property_list():
		if (property["usage"] & SAVED_SCRIPT_FIELD) != SAVED_SCRIPT_FIELD:
			continue
		var key: StringName = property["name"]
		if section == ROOT_SECTION and (property["type"] == TYPE_OBJECT or key in [StringName(THUMBNAIL_KEY), &"unknown_fields"]):
			continue
		var serialized_name: StringName = serialized_names.get(key, key)
		assert(not properties.has(serialized_name), "Duplicate serialized field %s/%s in SaveSnapshotCodec" % [section, serialized_name])
		assert(
			_nested_section(section, serialized_name) not in retired_fields,
			"Retired serialized field %s/%s reused in SaveSnapshotCodec" % [section, serialized_name],
		)
		properties[serialized_name] = property
	return properties


static func _field_values(resource: Resource, section: StringName, names: Dictionary[StringName, Dictionary]) -> Dictionary[StringName, Variant]:
	var fields: Dictionary[StringName, Variant] = { }
	var properties: Dictionary[StringName, Dictionary] = _field_properties(section, resource, names)
	for key: StringName in properties:
		var value: Variant = resource.get(properties[key]["name"])
		fields[key] = _field_values(value, _nested_section(section, key), names) if value is Resource else value
	return fields


## Expects document migrated to current schema version
static func _decode_snapshot(
	document: Dictionary,
	issues: Array[String],
	names: Dictionary[StringName, Dictionary],
	retired_fields: Array[StringName],
) -> SaveData:
	var data: SaveData = SaveData.new()
	var sections: Dictionary[StringName, Resource] = _snapshot_sections(data)
	if sections.is_empty():
		issues.append("Invalid save Resource schema, snapshot rejected")
		return null
	for section: StringName in sections:
		if sections[section] == null:
			issues.append("[%s] Uninitialized save Resource, snapshot rejected" % section)
			return null
		if not document.has(String(section)) and not REQUIRED_SECTIONS.has(section):
			issues.append("[%s] Missing saved section, using defaults" % section)
			continue
		var fields: Variant = document.get(String(section))
		if not (fields is Dictionary):
			issues.append("[%s] Missing or invalid section, snapshot rejected" % section)
			return null
		var unknown: Dictionary = { }
		if not _decode_resource(sections[section], fields, issues, section, names, retired_fields, unknown):
			return null
		if not unknown.is_empty():
			data.unknown_fields[String(section)] = unknown
	var slot: Variant = _decode_text_int(document[String(ROOT_SECTION)].get("slot_index"))
	if slot == null or slot != data.get_slot_index():
		issues.append("[snapshot] Invalid serialized slot identity, snapshot rejected")
		return null
	for section: String in document:
		if section != TEXT_VERSION_KEY and section != THUMBNAIL_KEY and not sections.has(StringName(section)):
			data.unknown_fields[section] = document[section]
			issues.append("Unknown saved section '%s', preserved" % section)
	data.unknown_fields = data.unknown_fields.duplicate(true)
	return data


static func _decode_resource(
	resource: Resource,
	fields: Dictionary,
	issues: Array[String],
	section: StringName,
	names: Dictionary[StringName, Dictionary],
	retired_fields: Array[StringName],
	unknown: Dictionary,
) -> bool:
	var properties: Dictionary[StringName, Dictionary] = _field_properties(section, resource, names, retired_fields)
	var defaults: Dictionary[StringName, Variant] = { }
	var values: Dictionary = { }
	for key: StringName in properties:
		var property: Dictionary = properties[key]
		var value: Variant = resource.get(property["name"])
		if property["type"] == TYPE_OBJECT:
			var nested_section: StringName = _nested_section(section, key)
			if not value is Resource:
				issues.append("[%s] Uninitialized save Resource, snapshot rejected" % nested_section)
				return false
			if not fields.has(String(key)):
				issues.append("[%s] Missing saved section, using defaults" % nested_section)
				continue
			var nested: Variant = fields[String(key)]
			var nested_unknown: Dictionary = { }
			if not nested is Dictionary:
				issues.append("[%s] Invalid saved section, snapshot rejected" % nested_section)
				return false
			if not _decode_resource(value, nested, issues, nested_section, names, retired_fields, nested_unknown):
				return false
			if not nested_unknown.is_empty():
				unknown[String(key)] = nested_unknown
		else:
			defaults[key] = value
			if fields.has(String(key)):
				values[String(key)] = fields[String(key)]
	if not _decode_fields(defaults, values, issues, section):
		return false
	for key: StringName in defaults:
		resource.set(properties[key]["name"], defaults[key])
	for field: String in fields:
		if not properties.has(StringName(field)) and not (section == ROOT_SECTION and field == "slot_index"):
			unknown[field] = fields[field]
			issues.append("[%s] Unknown saved field '%s', preserved" % [section, field])
	return true


## Validates decoded values and retains Resource defaults for missing fields in a data-only document
static func _decode_fields(defaults: Dictionary, fields: Dictionary, issues: Array[String], section: StringName = ROOT_SECTION) -> bool:
	for key: StringName in defaults:
		var field_key: String = String(key)
		if not fields.has(field_key):
			issues.append("[%s] Missing saved field '%s', using default %s" % [section, field_key, defaults[key]])
			continue
		var expected: Variant.Type = typeof(defaults[key]) as Variant.Type
		var encoded: Variant = fields[field_key]
		var value: Variant = _decode_text_value(encoded, expected)
		if typeof(value) != expected or not _matches_container_type(defaults[key], value) or not _contains_only_data(value):
			issues.append("[%s] Invalid saved field '%s', expected compatible %s, snapshot rejected" % [section, field_key, type_string(expected)])
			return false
		defaults[key] = value
	return true


static func _discard_retired_fields(document: Dictionary, retired_fields: Array[StringName]) -> void:
	for field: StringName in retired_fields:
		var path: PackedStringArray = String(field).split("/")
		var fields: Variant = document
		for index: int in range(path.size() - 1):
			if not fields is Dictionary:
				break
			fields = fields.get(path[index])
		if fields is Dictionary:
			fields.erase(path[-1])


static func _matches_container_type(default: Variant, value: Variant) -> bool:
	if value is Array:
		return value.is_same_typed(default)
	if value is Dictionary:
		return value.is_same_typed(default)
	return true


static func _contains_only_data(value: Variant) -> bool:
	match typeof(value):
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return false
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			for item: Variant in value:
				if not _contains_only_data(item):
					return false
		TYPE_DICTIONARY:
			for key: Variant in value:
				if not _contains_only_data(key) or not _contains_only_data(value[key]):
					return false
	return true

#endregion


#region Schema detection
static func has_future_version(path: String) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 4:
		return false
	return _read_text_version(file) > SaveSchemaMigration.CURRENT_VERSION


static func _read_text_version(file: FileAccess) -> int:
	var first_line: String = file.get_line().strip_edges()
	if first_line == "{":
		var header: String = file.get_line().strip_edges()
		if header.begins_with('"%s":' % TEXT_VERSION_KEY):
			var version: Variant = _decode_text_int(header.get_slice(":", 1).trim_suffix(",").strip_edges())
			if version != null:
				return version
	if file.get_length() > MAX_SNAPSHOT_BYTES or (not first_line.is_empty() and not first_line.begins_with("{")):
		return 0
	file.seek(0)
	return _get_text_version(_parse_text(file.get_as_text()))

#endregion
