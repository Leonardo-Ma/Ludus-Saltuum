class_name SaveSnapshotCodec
extends RefCounted

## Encodes save fields as data-only Variants and reads earlier text saves

const MAGIC: int = 0x44554c3b # ;LUD
const LEGACY_MAGIC: int = 0x5f64675b # [gd_
## Text header makes earlier builds preserve binary snapshots as future saves
const FORMAT_HEADER: String = ";LUDS\n[resource]\nsave_version = 5\n"
## Distinguishes checksummed envelopes from the original layout, which starts with a schema version
const CHECKSUM_FORMAT: int = 0x32444f43 # COD2
const CHECKSUM_BYTES: int = 32
const HEADER_FIELDS_BYTES: int = 8
const MAX_SNAPSHOT_BYTES: int = 100 * 1024 * 1024


#region Binary snapshots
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
	var payload: PackedByteArray = var_to_bytes(payload_fields)
	if payload.is_empty() or payload.size() > MAX_SNAPSHOT_BYTES:
		return ERR_INVALID_DATA
	var compressed: PackedByteArray = payload.compress(FileAccess.COMPRESSION_ZSTD)
	if compressed.is_empty() or compressed.size() > MAX_SNAPSHOT_BYTES - FORMAT_HEADER.length() - 4 - HEADER_FIELDS_BYTES - CHECKSUM_BYTES:
		return ERR_INVALID_DATA
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(FORMAT_HEADER)
	file.store_32(CHECKSUM_FORMAT)
	file.store_32(snapshot.save_version)
	file.store_32(payload.size())
	file.store_buffer(_checksum(compressed))
	var stored: bool = file.store_buffer(compressed)
	file.flush()
	var error: Error = file.get_error()
	file.close()
	return ERR_FILE_CANT_WRITE if not stored and error == OK else error


static func read(path: String) -> SaveData:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 4 or file.get_length() > MAX_SNAPSHOT_BYTES:
		return null
	var magic: int = file.get_32()
	if magic == MAGIC:
		if not _read_binary_header(file):
			return null
		return _read_binary(file)
	if magic != LEGACY_MAGIC:
		return null
	file.seek(0)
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


static func _read_binary(file: FileAccess) -> SaveData:
	if file.get_length() - file.get_position() < HEADER_FIELDS_BYTES:
		return null
	var marker: int = file.get_32()
	var checksummed: bool = marker == CHECKSUM_FORMAT
	if checksummed and file.get_length() - file.get_position() <= HEADER_FIELDS_BYTES + CHECKSUM_BYTES:
		return null
	var version: int = file.get_32() if checksummed else marker
	var size: int = file.get_32()
	if version < 2 or version > SaveData.CURRENT_VERSION or size < 1 or size > MAX_SNAPSHOT_BYTES:
		return null
	var expected: PackedByteArray = file.get_buffer(CHECKSUM_BYTES) if checksummed else PackedByteArray()
	var compressed: PackedByteArray = file.get_buffer(file.get_length() - file.get_position())
	if compressed.is_empty() or (checksummed and _checksum(compressed) != expected):
		return null
	var bytes: PackedByteArray = compressed.decompress(size, FileAccess.COMPRESSION_ZSTD)
	if bytes.size() != size:
		return null
	var decoded: Variant = bytes_to_var(bytes)
	if not (decoded is Dictionary) or not _contains_only_data(decoded):
		return null
	var data: SaveData = SaveData.new()
	var sections: Dictionary[StringName, Resource] = _sections(data)
	for key: StringName in sections:
		if not decoded.has(key) or not (decoded[key] is Dictionary) or not _decode_fields(sections[key], decoded[key]):
			return null
	return data if decoded[&"snapshot"].get(&"save_version") == version else null


static func _read_binary_header(file: FileAccess) -> bool:
	if file.get_length() < FORMAT_HEADER.length():
		return false
	file.seek(0)
	return file.get_buffer(FORMAT_HEADER.length()) == FORMAT_HEADER.to_utf8_buffer()


static func _checksum(bytes: PackedByteArray) -> PackedByteArray:
	var hashing: HashingContext = HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(bytes)
	return hashing.finish()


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


static func _decode_fields(section: Resource, fields: Dictionary) -> bool:
	for property: Dictionary in section.get_property_list():
		var key: StringName = property["name"]
		if not _is_data_field(property) or not fields.has(key):
			continue
		var value: Variant = fields[key]
		if typeof(value) != property["type"] or not _matches_container_type(section.get(key), value):
			return false
		section.set(key, value)
	return true


static func _is_data_field(property: Dictionary) -> bool:
	const SAVED_SCRIPT_FIELD: int = PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_SCRIPT_VARIABLE
	return (
		(property["usage"] & SAVED_SCRIPT_FIELD) == SAVED_SCRIPT_FIELD and property["type"] != TYPE_OBJECT and property["name"] != &"unlocked_skills"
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
static func has_future_version(path: String, protect_unknown_header: bool = true) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() == 0:
		return false
	var prefix: PackedByteArray = file.get_buffer(4)
	if prefix.size() < 4:
		return protect_unknown_header and FORMAT_HEADER.to_utf8_buffer().slice(0, prefix.size()) == prefix
	if prefix.decode_u32(0) == MAGIC:
		if not _read_binary_header(file) or file.get_length() - file.get_position() < 4:
			return protect_unknown_header
		var version: int = file.get_32()
		if version == CHECKSUM_FORMAT:
			if file.get_length() - file.get_position() < 4:
				return protect_unknown_header
			version = file.get_32()
			if file.get_length() - file.get_position() < 4 + CHECKSUM_BYTES:
				return version > SaveData.CURRENT_VERSION or protect_unknown_header
		if file.get_length() - file.get_position() < 4:
			return version > SaveData.CURRENT_VERSION or protect_unknown_header
		var size: int = file.get_32()
		return version > SaveData.CURRENT_VERSION or (protect_unknown_header and (version < 2 or size < 1 or size > MAX_SNAPSHOT_BYTES))
	file.seek(0)
	return _read_legacy_version(file) > SaveData.CURRENT_VERSION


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
