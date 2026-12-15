class_name SaveSnapshotCodec
extends RefCounted

## Writes cloud-compatible JSON snapshots and reads JSON and legacy text resources

const LEGACY_MAGIC: int = 0x5f64675b # [gd_
const RIFF_MAGIC: int = 0x46464952 # RIFF
const WEBP_MAGIC: int = 0x50424557 # WEBP
const MAX_SNAPSHOT_BYTES: int = 100 * 1024 * 1024
const MAX_THUMBNAIL_BYTES: int = 256 * 1024
const MAX_BASE64_THUMBNAIL_CHARS: int = 349_528 # 4 * ceil(MAX_THUMBNAIL_BYTES / 3)
const TEXT_VERSION_KEY: String = "ludus_save_version"
const THUMBNAIL_KEY: String = "thumbnail_webp"
const FIRST_TEXT_VERSION: int = 4
const MAX_EXACT_JSON_INT: int = 9_007_199_254_740_991

static var _thumbnail_base64_pattern: RegEx = RegEx.create_from_string("\\A[A-Za-z0-9+/]+={0,2}\\z")


#region Text snapshots
static func write(path: String, data: SaveData) -> Error:
	var snapshot: SaveData = data
	if data.save_version < SaveData.CURRENT_VERSION:
		snapshot = data.duplicate_deep()
		if not SaveMigration.upgrade(snapshot):
			return ERR_INVALID_DATA
	elif data.save_version > SaveData.CURRENT_VERSION:
		return ERR_INVALID_DATA
	var payload_fields: Dictionary[StringName, Dictionary] = _snapshot_fields(snapshot)
	if not _contains_only_data(payload_fields):
		return ERR_INVALID_DATA
	var document: Dictionary[String, Variant] = { TEXT_VERSION_KEY: snapshot.save_version }
	for section: StringName in payload_fields:
		var fields: Dictionary[String, Variant] = { }
		for key: StringName in payload_fields[section]:
			if section != &"snapshot" or key != &"save_version":
				fields[String(key)] = _encode_text_value(payload_fields[section][key])
		document[String(section)] = fields
	# Native encoding exposes numeric components of transforms and vectors
	if not _contains_only_data(document):
		return ERR_INVALID_DATA
	# Keep optional preview with gameplay data for backup rotation and cloud sync
	if _is_webp(snapshot.thumbnail_webp):
		document[THUMBNAIL_KEY] = Marshalls.raw_to_base64(snapshot.thumbnail_webp)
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
		TYPE_FLOAT, TYPE_BOOL, TYPE_STRING:
			return value
		_:
			return JSON.to_native(value, false)


static func _decode_text_int(value: Variant) -> Variant:
	if value is float and absf(value) <= MAX_EXACT_JSON_INT and floorf(value) == value:
		return int(value)
	if value is String and value.is_valid_int():
		var integer: int = value.to_int()
		if str(integer) == value:
			return integer
	return null


static func _read_text(source: String) -> SaveData:
	var document: Variant = _parse_text(source)
	var version: int = _get_text_version(document)
	if version < FIRST_TEXT_VERSION or version > SaveData.CURRENT_VERSION:
		return null
	var data: SaveData = _decode_snapshot(document, version)
	if data != null:
		data.thumbnail_webp = _decode_thumbnail(document.get(THUMBNAIL_KEY))
	return data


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
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 4 or file.get_length() > MAX_SNAPSHOT_BYTES:
		return null
	var magic: int = file.get_32()
	file.seek(0)
	if magic != LEGACY_MAGIC:
		var first_line: String = file.get_line().strip_edges()
		return _read_text(file.get_as_text()) if first_line.is_empty() or first_line.begins_with("{") else null
	var version: int = _read_legacy_version(file)
	if version < 1 or version > SaveData.CURRENT_VERSION:
		return null
	file.seek(0)
	var source: String = file.get_as_text()
	file.close()
	var data: SaveData = SaveLegacySnapshot.read(source)
	if data != null:
		data.save_version = version
	return data

#endregion


#region Snapshot fields

## Compares persisted gameplay fields while ignoring capture and commit timestamps
static func has_same_state(left: SaveData, right: SaveData) -> bool:
	var left_fields: Dictionary[StringName, Dictionary] = _snapshot_fields(left)
	var right_fields: Dictionary[StringName, Dictionary] = _snapshot_fields(right)
	for field: StringName in [&"save_timestamp", &"save_modified_at_usec"]:
		left_fields[&"snapshot"].erase(field)
		right_fields[&"snapshot"].erase(field)
	return left_fields.recursive_equal(right_fields, 0)


static func _snapshot_fields(data: SaveData) -> Dictionary[StringName, Dictionary]:
	var fields: Dictionary[StringName, Dictionary] = { }
	var sections: Dictionary[StringName, Resource] = _sections(data)
	for key: StringName in sections:
		fields[key] = _encode_fields(sections[key])
	return fields


static func _sections(data: SaveData) -> Dictionary[StringName, Resource]:
	return { &"snapshot": data, &"player": data.player, &"world": data.world, &"chunks": data.chunks, &"checkpoint": data.checkpoint }


static func _encode_fields(section: Resource) -> Dictionary[StringName, Variant]:
	var fields: Dictionary[StringName, Variant] = { }
	for property: Dictionary in section.get_property_list():
		if _is_data_field(property):
			var key: StringName = property["name"]
			fields[key] = section.get(key)
	return fields


static func _decode_snapshot(document: Dictionary, version: int) -> SaveData:
	var data: SaveData = SaveData.new()
	var sections: Dictionary[StringName, Resource] = _sections(data)
	for key: StringName in sections:
		var fields: Variant = document.get(String(key))
		if not (fields is Dictionary) or not _decode_fields(sections[key], fields):
			return null
	data.save_version = version
	return data


static func _decode_fields(section: Resource, fields: Dictionary) -> bool:
	for property: Dictionary in section.get_property_list():
		var key: StringName = property["name"]
		var field_key: String = String(key)
		if not _is_data_field(property) or not fields.has(field_key):
			continue
		var expected: Variant.Type = property["type"]
		var encoded: Variant = fields[field_key]
		if not _contains_only_data(encoded):
			return false
		var value: Variant = _decode_text_value(encoded, expected)
		if typeof(value) != expected or not _matches_container_type(section.get(key), value) or not _contains_only_data(value):
			return false
		section.set(key, value)
	return true


static func _is_data_field(property: Dictionary) -> bool:
	const SAVED_SCRIPT_FIELD: int = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE
	return (
		(property["usage"] & SAVED_SCRIPT_FIELD) == SAVED_SCRIPT_FIELD and property["type"] != TYPE_OBJECT
		and property["name"] != &"unlocked_skills" and property["name"] != &"thumbnail_webp"
	)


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
	var magic: int = file.get_32()
	file.seek(0)
	var version: int = _read_legacy_version(file) if magic == LEGACY_MAGIC else _read_text_version(file)
	return version > SaveData.CURRENT_VERSION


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


static func _read_legacy_version(file: FileAccess) -> int:
	var in_resource: bool = false
	while not file.eof_reached():
		var line: String = file.get_line().strip_edges()
		if line.begins_with("["):
			if in_resource:
				break
			in_resource = line == "[resource]"
		elif in_resource and line.get_slice("=", 0).strip_edges() == "save_version":
			var version: String = line.get_slice("=", 1).strip_edges()
			return version.to_int() if version.is_valid_int() else 0
	return SaveData.LEGACY_IMPLICIT_VERSION

#endregion
