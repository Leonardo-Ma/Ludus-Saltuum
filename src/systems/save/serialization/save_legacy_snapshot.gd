class_name SaveLegacySnapshot
extends RefCounted

## Imports text saves after restricting resource types, dependencies and value syntax

const SKILLS: SkillCatalogue = preload("uid://6ygr0ieawafb") # skill_catalogue.tres
const SCRIPT_PATHS: Array[String] = [
	"res://src/systems/save/save_data.gd",
	"res://src/systems/save/save_data/checkpoint_save_data.gd",
	"res://src/systems/save/save_data/chunk_save_data.gd",
	"res://src/systems/save/save_data/player_save_data.gd",
	"res://src/systems/save/save_data/world_save_data.gd",
	"res://src/entities/player/skills/skill_definition.gd",
]
const DATA_TYPES: Array[String] = [
	"true",
	"false",
	"null",
	"inf",
	"nan",
	"int",
	"float",
	"bool",
	"String",
	"StringName",
	"Variant",
	"Array",
	"Dictionary",
	"ExtResource",
	"SubResource",
	"Vector2",
	"Vector2i",
	"Vector3",
	"Vector3i",
	"Vector4",
	"Vector4i",
	"Color",
	"Quaternion",
	"Basis",
	"Transform2D",
	"Transform3D",
	"Rect2",
	"Rect2i",
	"AABB",
	"PackedByteArray",
	"PackedInt32Array",
	"PackedInt64Array",
	"PackedFloat32Array",
	"PackedFloat64Array",
	"PackedStringArray",
	"PackedVector2Array",
	"PackedVector3Array",
	"PackedVector4Array",
	"PackedColorArray",
]
const TOKEN_PATTERN: String = (
	"(?m)\\G(?:" + "(?<header>^\\[gd_resource type=\"Resource\"(?: script_class=\"SaveData\")?"
	+ "(?: load_steps=\\d+)? format=(?<format>[34])(?: uid=\"uid://[a-z0-9]+\")?\\][ \\t\\r]*$)"
	+ "|(?<external>^\\[ext_resource type=\"(?<type>Script|Resource)\"(?: uid=\"uid://[a-z0-9]+\")?"
	+ " path=\"(?<path>res://[a-zA-Z0-9_/.-]+)\" id=\"(?<id>[a-zA-Z0-9_]+)\"\\][ \\t\\r]*$)"
	+ "|^\\[(?:sub_resource type=\"Resource\" id=\"[a-zA-Z0-9_]+\"|resource)\\][ \\t\\r]*$"
	+ "|^[ \\t]*(?<field>[a-zA-Z_][a-zA-Z0-9_/]*)[ \\t]*=" + "|\"(?:[^\"\\\\]++|\\\\[\\s\\S])*\"" + "|;[^\\n]*"
	+ "|[+-]?(?:\\d+(?:\\.\\d*)?|\\.\\d+)(?:[eE][+-]?\\d+)?" + "|(?<word>[a-zA-Z_][a-zA-Z0-9_]*)" + "|[ \\t]+|\\r?\\n|[&+\\-\\[\\](){},:]+)"
)


static func read(source: String) -> SaveData:
	if not source.begins_with("[gd_resource "):
		return null
	var sanitized: String = _sanitize(source)
	if sanitized.is_empty():
		return null
	var directory: DirAccess = DirAccess.create_temp("ludus-save-read")
	if directory == null:
		return null
	var path: String = directory.get_current_dir().path_join("snapshot.tres")
	var staged: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if staged == null:
		return null
	var stored: bool = staged.store_string(sanitized)
	staged.flush()
	var error: Error = staged.get_error()
	staged.close()
	if not stored or error != OK:
		return null
	var resource: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	return resource if resource is SaveData else null


static func _sanitize(source: String) -> String:
	var tokens: RegEx = RegEx.create_from_string(TOKEN_PATTERN)
	var fields: Dictionary[String, bool] = _legacy_fields()
	var output: String = ""
	var offset: int = 0
	var copied: int = 0
	while offset < source.length():
		var token: RegExMatch = tokens.search(source, offset)
		if token == null or token.get_start() != offset:
			return ""
		offset = token.get_end()
		var word: String = token.get_string("word")
		var field: String = token.get_string("field")
		if (not word.is_empty() and not DATA_TYPES.has(word)) or (not field.is_empty() and not fields.has(field)):
			return ""
		if not token.get_string("header").is_empty():
			if token.get_start() != 0:
				return ""
			output = "[gd_resource type=\"Resource\" script_class=\"SaveData\" format=%s]" % token.get_string("format")
			copied = offset
		elif not token.get_string("external").is_empty():
			var path: String = token.get_string("path")
			var type: String = token.get_string("type")
			if not _is_known_dependency(type, path):
				return ""
			output += source.substr(copied, token.get_start() - copied)
			output += "[ext_resource type=\"%s\" path=\"%s\" id=\"%s\"]" % [type, path, token.get_string("id")]
			copied = offset
	return output + source.substr(copied) if copied > 0 else ""


static func _is_known_dependency(type: String, path: String) -> bool:
	if type == "Script":
		return SCRIPT_PATHS.has(path)
	for definition: SkillDefinition in SKILLS.definitions:
		if definition.resource_path == path:
			return true
	return false


static func _legacy_fields() -> Dictionary[String, bool]:
	var fields: Dictionary[String, bool] = { "script": true, "easter_eggs_found": true, "metadata/_custom_type_script": true }
	var data: SaveData = SaveData.new()
	var sections: Array[Resource] = [data, data.player, data.world, data.chunks, data.checkpoint]
	for section: Resource in sections:
		for property: Dictionary in section.get_property_list():
			if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and property["usage"] & PROPERTY_USAGE_STORAGE:
				fields[property["name"]] = true
	return fields
