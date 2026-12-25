extends Node

## Tracks achievement unlock state, uses Steam as source when running, else local save

signal achievement_unlocked(id: AchievementDefinition.Id)

const ACHIEVEMENT_REGISTRY_DATA: AchievementRegistryData = preload("uid://rvm76nrub6ue")
const _SAVE_FILENAME: String = "achievements.cfg"
const _SECTION: String = "unlocked"

const _SKILL_CATALOGUE: SkillCatalogue = preload("uid://6ygr0ieawafb")
const _ALL_SKILLS: Array[SkillDefinition] = _SKILL_CATALOGUE.definitions

var _definitions: Dictionary[AchievementDefinition.Id, AchievementDefinition] = { }
var _unlocked: Dictionary[AchievementDefinition.Id, bool] = { }
var _score: int = 0
var _economy: EconomyController
var _skills: SkillsController
var _discoveries: EasterEggController

var _backend: AchievementBackend
## Per account, so one Steam account's unlocks are never pushed to another on same machine
var _save_path: String


func _ready() -> void:
	if OS.has_feature("demo"):
		return

	_save_path = LocalSaveStore.directory_for_account(SteamWorks.get_user_id()).path_join(_SAVE_FILENAME)

	var data: AchievementRegistryData = ACHIEVEMENT_REGISTRY_DATA
	assert(data != null, "Achievements: achievement_registry_data.tres not found in " + name)

	for definition: AchievementDefinition in data.definitions:
		assert(definition.id != AchievementDefinition.Id.UNDEFINED, "Achievements: a definition has UNDEFINED id in " + name)
		assert(not _definitions.has(definition.id), "Achievements: duplicate id " + _id_to_key(definition.id) + " in " + name)
		_definitions[definition.id] = definition

	_load()
	# After _load so local unlocks can be merged with backend
	configure_achievement_backend(SteamAchievementBackend.new())
	PlayerEvents.player_finished_spawning.connect(_on_player_finished_spawning)


func configure_achievement_backend(backend: AchievementBackend) -> void:
	_backend = backend
	if _backend.is_available():
		_sync_with_backend()


## Pushes local unlocks that never reached backend (failed unlock call) and pulls backend ones [br]
## Pulling keeps unlock() from replaying toasts for achievements already earned on another machine
func _sync_with_backend() -> void:
	var pulled: bool = false
	for id: AchievementDefinition.Id in _definitions:
		var definition: AchievementDefinition = _definitions[id]
		var local_unlocked: bool = _unlocked.get(id, false)
		var backend_unlocked: bool = _backend.is_unlocked(definition)
		if local_unlocked and not backend_unlocked:
			_backend.unlock(definition)
			print_debug("Pushed missing " + _id_to_key(id) + " achievement to " + str(_backend))
		elif backend_unlocked and not local_unlocked:
			_unlocked[id] = true
			pulled = true
	if pulled:
		_save()


func unlock(id: AchievementDefinition.Id) -> void:
	if not _unlocked.get(id, false):
		print_debug("Trying to unlock " + _id_to_key(id) + " achievement")
		_unlocked[id] = true
		_save()
		achievement_unlocked.emit(id)
		print_debug("Unlocked " + _id_to_key(id) + " achievement")
		if _backend.is_available():
			var definition: AchievementDefinition = _get_definition(id)
			_backend.unlock(definition)
			print_debug("Also unlocked " + _id_to_key(id) + " achievement in " + str(_backend))


#region Getters

func is_unlocked(id: AchievementDefinition.Id) -> bool:
	var definition: AchievementDefinition = _get_definition(id)

	if _backend.is_available():
		return _backend.is_unlocked(definition)
	return _unlocked.get(id, false)


func get_display_name(id: AchievementDefinition.Id) -> String:
	var definition: AchievementDefinition = _get_definition(id)

	if _backend.is_available():
		return _backend.get_display_name(definition)

	return definition.display_name


func get_description(id: AchievementDefinition.Id) -> String:
	var definition: AchievementDefinition = _get_definition(id)

	if _backend.is_available():
		return _backend.get_description(definition)

	return definition.description


func get_icon(id: AchievementDefinition.Id, unlocked: bool) -> Texture2D:
	var definition: AchievementDefinition = _get_definition(id)

	if _backend.is_available():
		return _backend.get_icon(definition)

	return definition.icon_unlocked if unlocked else definition.icon_locked


func get_all_ids() -> Array[AchievementDefinition.Id]:
	var ids: Array[AchievementDefinition.Id] = []

	for id: AchievementDefinition.Id in _definitions:
		ids.append(id)

	return ids


func get_progress_ratio(id: AchievementDefinition.Id) -> float:
	var definition: AchievementDefinition = _get_definition(id)

	if definition.unlock_threshold <= 0:
		return 0.0

	return clampf(float(_score) / float(definition.unlock_threshold), 0.0, 1.0)


## Sorted unlocked first, locked ordered closest to unlock second
func get_sorted_ids() -> Array[AchievementDefinition.Id]:
	var ids: Array[AchievementDefinition.Id] = get_all_ids()
	ids.sort_custom(_compare_unlock_priority)
	return ids


func _compare_unlock_priority(a: AchievementDefinition.Id, b: AchievementDefinition.Id) -> bool:
	var a_unlocked: bool = is_unlocked(a)
	var b_unlocked: bool = is_unlocked(b)

	if a_unlocked != b_unlocked:
		return a_unlocked

	return not a_unlocked and get_progress_ratio(a) > get_progress_ratio(b)


func _get_definition(id: AchievementDefinition.Id) -> AchievementDefinition:
	assert(_definitions.has(id), "Achievements: unknown id '%s' in %s. Check AchievementRegistryData list" % [_id_to_key(id), name])

	return _definitions[id]

#endregion


#region Unlocks
# TODO Improve this garbage
## Unlocks belong to local account, so only player owned by this peer feeds them
func _on_player_finished_spawning(player: PlayerEntity) -> void:
	if not player.is_multiplayer_authority():
		return
	var economy: EconomyController = player.get_node(^"%EconomyController")
	if economy == _economy:
		return
	if is_instance_valid(_economy):
		_economy.score_changed.disconnect(record_score)
	if is_instance_valid(_skills):
		_skills.skill_unlocked.disconnect(_on_skill_unlocked)
	if is_instance_valid(_discoveries):
		_discoveries.found.disconnect(_on_discovery)
	_economy = economy
	_skills = player.get_node(^"%SkillsController")
	_discoveries = player.get_node(^"%EasterEggController")
	assert(_economy and _skills and _discoveries, "Achievement sources missing in " + name)
	_economy.score_changed.connect(record_score)
	_skills.skill_unlocked.connect(_on_skill_unlocked)
	_discoveries.found.connect(_on_discovery)
	record_score(_economy.score)
	record_skills(_skills.get_unlocked_skills())
	record_discoveries(_discoveries.found_easter_eggs.size())


func _on_skill_unlocked(_definition: SkillDefinition) -> void:
	record_skills(_skills.get_unlocked_skills())


func _on_discovery(_discovery: EasterEgg.Name) -> void:
	record_discoveries(_discoveries.found_easter_eggs.size())


func record_score(score: int) -> void:
	if OS.has_feature("demo"):
		return
	_score = score
	if score >= 1:
		unlock(AchievementDefinition.Id.FIRST_RUN)
	if score >= 100:
		unlock(AchievementDefinition.Id.SCORE_100)
	if score >= 500:
		unlock(AchievementDefinition.Id.SCORE_500)
	if score >= 2000:
		unlock(AchievementDefinition.Id.SCORE_2000)
	#if score >= 5000:
	#	unlock(&"score_5000")
	if score >= 10000:
		unlock(AchievementDefinition.Id.SCORE_10000)


func record_skills(skills: Array[SkillDefinition]) -> void:
	if OS.has_feature("demo"):
		return

	if _ALL_SKILLS.all(
		func(skill: SkillDefinition) -> bool:
			return skills.has(skill),
	):
		unlock(AchievementDefinition.Id.ALL_SKILLS)


func record_discoveries(easter_eggs_found: int) -> void:
	if OS.has_feature("demo"):
		return
	if easter_eggs_found >= 1:
		unlock(AchievementDefinition.Id.FIRST_EASTER_EGG)

	#if easter_eggs_found >= 2:
	#unlock(&"second_easter_egg")
	#if easter_eggs_found >= 3:
	#unlock(&"third_easter_egg")

#endregion


#region Save and Load

func _save() -> void:
	var config: ConfigFile = ConfigFile.new()

	for id: AchievementDefinition.Id in _unlocked:
		config.set_value(_SECTION, _id_to_key(id), _unlocked[id])

	var directory_error: Error = DirAccess.make_dir_recursive_absolute(_save_path.get_base_dir())
	if directory_error != OK:
		push_error("Achievements could not create directory for %s (%d) in %s" % [_save_path, directory_error, name])
		return
	config.save(_save_path)


func _load() -> void:
	var config: ConfigFile = ConfigFile.new()

	if config.load(_save_path) != OK:
		return

	for key: String in config.get_section_keys(_SECTION):
		var member: String = key.to_upper()
		if not AchievementDefinition.Id.has(member):
			continue
		var id: AchievementDefinition.Id = AchievementDefinition.Id[member] as AchievementDefinition.Id
		_unlocked[id] = config.get_value(_SECTION, key, false)


func _id_to_key(id: AchievementDefinition.Id) -> String:
	return str(AchievementDefinition.Id.find_key(id)).to_lower()

# TODO Add a reset achievements that is tied to save and doesn't impact steam / backend
#endregion
