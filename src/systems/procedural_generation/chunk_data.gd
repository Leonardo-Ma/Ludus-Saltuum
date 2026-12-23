class_name ChunkData
extends RefCounted

## Helper definition to cache chunk layout data at startup without constantly instantiating

## Engine and LevelChunk property names as stored in scene files
const _SCRIPT: StringName = &"script"
const _TRANSFORM: StringName = &"transform"
const _MIN_SCORE: StringName = &"min_score"
const _COMPLETION_SCORE: StringName = &"completion_score"
const _FEATURES: StringName = &"features"
const _REQUIRED_SKILL: StringName = &"required_skill"
const _UNLOCKS_SKILL: StringName = &"unlocks_skill"

const _ENTRANCE_TRIGGER: StringName = &"EntranceTrigger"
const _EXIT_TRIGGER: StringName = &"ExitTrigger"
const _ROOT_INDEX: int = 0
const _ROOT_PATH: NodePath = ^"."
const _MIN_TURN_RADIANS: float = 0.1

## Already loaded by ChunkCatalog, instantiated directly
var scene: PackedScene
var scene_path: String
## Resource UID text, stable persistence key independent of _all_chunks ordering
var scene_uid: String = ""

var entrance_transform: Transform3D

var height_shift: float = 0.0
var is_turn: bool = false

var features: Array[ChunkFeature.Feature] = []

var required_skill: Array[SkillDefinition] = []
var unlocks_skill: SkillDefinition

var min_score: int = 0


## Reads metadata saved in chunk scene without instantiating it [br]
## Triggers must be direct children of LevelChunk root
static func from_scene(chunk_scene: PackedScene) -> ChunkData:
	var data: ChunkData = ChunkData.new()
	data.scene = chunk_scene
	data.scene_path = chunk_scene.resource_path

	var resource_uid: int = ResourceLoader.get_resource_uid(data.scene_path)
	assert(resource_uid != ResourceUID.INVALID_ID, "ChunkData: chunk scene has no UID in " + data.scene_path)
	data.scene_uid = ResourceUID.id_to_text(resource_uid)

	var state: SceneState = chunk_scene.get_state()
	var chunk_script: Script = _get_saved_value(state, _ROOT_INDEX, _SCRIPT, null)
	assert(chunk_script == LevelChunk, "ChunkData: catalog scene root is not a LevelChunk in " + data.scene_path)

	var completion_score: int = _get_chunk_value(state, chunk_script, _COMPLETION_SCORE)
	assert(completion_score > 0, "ChunkData: completion score must be positive in " + data.scene_path)
	data.min_score = _get_chunk_value(state, chunk_script, _MIN_SCORE)
	data.features.assign(_get_chunk_value(state, chunk_script, _FEATURES))
	data.required_skill.assign(_get_chunk_value(state, chunk_script, _REQUIRED_SKILL))
	data.unlocks_skill = _get_chunk_value(state, chunk_script, _UNLOCKS_SKILL)

	var entrance: Transform3D = _get_trigger_transform(state, _ENTRANCE_TRIGGER, data.scene_path)
	var exit: Transform3D = _get_trigger_transform(state, _EXIT_TRIGGER, data.scene_path)
	var root: Transform3D = _get_saved_value(state, _ROOT_INDEX, _TRANSFORM, Transform3D.IDENTITY)
	data.height_shift = exit.origin.y - entrance.origin.y
	data.entrance_transform = root.affine_inverse() * entrance
	data.is_turn = entrance.basis.z.normalized().angle_to(exit.basis.z.normalized()) > _MIN_TURN_RADIANS
	return data


#region Saved scene values
static func _get_trigger_transform(state: SceneState, trigger_name: StringName, path: String) -> Transform3D:
	for index: int in state.get_node_count():
		if state.get_node_name(index) == trigger_name and state.get_node_path(index, true) == _ROOT_PATH:
			return _get_saved_value(state, index, _TRANSFORM, Transform3D.IDENTITY)
	assert(false, "ChunkData: %s missing under root of %s" % [trigger_name, path])
	return Transform3D.IDENTITY


## Scenes omit exports left at their script default
static func _get_chunk_value(state: SceneState, chunk_script: Script, property: StringName) -> Variant:
	return _get_saved_value(state, _ROOT_INDEX, property, chunk_script.get_property_default_value(property))


static func _get_saved_value(state: SceneState, node_index: int, property: StringName, default_value: Variant) -> Variant:
	for index: int in state.get_node_property_count(node_index):
		if state.get_node_property_name(node_index, index) == property:
			return state.get_node_property_value(node_index, index)
	return default_value
#endregion
