extends ProjectTest

## Verifies ChunkSelector required-skill filtering, turn cooldown, and forced skill unlock

const DASH: SkillDefinition = preload("uid://dq338q84ai7to") # dash.tres


func _make_chunk(
	path: String,
	required: Array[SkillDefinition] = [],
	unlocks: SkillDefinition = null,
	is_turn: bool = false,
	min_score: int = 0,
) -> ChunkData:
	var data: ChunkData = ChunkData.new()
	data.scene_path = path
	data.scene_uid = path
	data.required_skill = required
	data.unlocks_skill = unlocks
	data.is_turn = is_turn
	data.min_score = min_score
	return data


func run_tests() -> void:
	_test_filters_by_required_skills()
	_test_turn_cooldown()
	_test_forced_skill_unlock()
	_test_filters_by_min_score()
	_test_fallback_preserves_requirements()
	_test_relaxes_unlock_scheduling_last()
	_test_empty_pool_keeps_state()
	_test_deterministic_picks()
	_test_large_pool_repeat_spacing()
	_test_recency_with_changing_pool()
	_test_save_data_isolation()
	_test_decision_recording()
	_test_loaded_chunk_history()
	print("ChunkSelector test completed.")


func _capture_save_data(selector: ChunkSelector) -> SaveData:
	var data: SaveData = SaveData.new()
	selector.build_save_data(data.chunks.selector)
	return data


func _test_filters_by_required_skills() -> void:
	var basic: ChunkData = _make_chunk("res://basic.tscn")
	var dash_only: ChunkData = _make_chunk("res://dash.tscn", [DASH])
	var selector: ChunkSelector = ChunkSelector.new([basic, dash_only])

	for i: int in 10:
		var chosen: ChunkData = selector.select_deterministic_chunk_data(0, [], 0)
		assert(chosen.scene_path == "res://basic.tscn", "ChunkSelector: selected chunk requiring unowned skill 'dash'")


func _test_turn_cooldown() -> void:
	var turn: ChunkData = _make_chunk("res://turn.tscn", [], null, true)
	var straight: ChunkData = _make_chunk("res://straight.tscn", [], null, false)
	var selector: ChunkSelector = ChunkSelector.new([turn, straight])
	selector._chunks_since_turn = 0 # simulate a turn was just selected

	var chosen: ChunkData = selector.select_deterministic_chunk_data(0, [], 0)
	assert(chosen.scene_path == "res://straight.tscn", "ChunkSelector: turn chunk selected immediately after a previous turn")
	assert(selector._chunks_since_turn == 1, "ChunkSelector: _chunks_since_turn not incremented after straight chunk selection")


func _test_forced_skill_unlock() -> void:
	var basic: ChunkData = _make_chunk("res://basic.tscn")
	var unlock_dash: ChunkData = _make_chunk("res://unlock_dash.tscn", [], DASH)
	var selector: ChunkSelector = ChunkSelector.new([basic, unlock_dash])
	selector._chunks_since_skill_unlock = ChunkSelector.MIN_CHUNKS_BETWEEN_SKILLS

	var chosen: ChunkData = selector.select_deterministic_chunk_data(0, [], ChunkSelector.SKILL_UNLOCK_SCORE_STEP)
	assert(chosen.scene_path == "res://unlock_dash.tscn", "ChunkSelector: expected forced skill unlock chunk once score threshold reached")
	assert(selector._chunks_since_skill_unlock == 0, "ChunkSelector: _chunks_since_skill_unlock not reset after skill unlock chunk chosen")


func _test_filters_by_min_score() -> void:
	var basic: ChunkData = _make_chunk("res://basic.tscn")
	var gated: ChunkData = _make_chunk("res://gated.tscn", [], null, false, 100)
	var selector: ChunkSelector = ChunkSelector.new([basic, gated])

	for i: int in 10:
		var chosen: ChunkData = selector.select_deterministic_chunk_data(i, [], 99)
		assert(chosen.scene_path == "res://basic.tscn", "ChunkSelector: selected chunk below min_score")

	var first: ChunkData = selector.select_deterministic_chunk_data(0, [], 100)
	var second: ChunkData = selector.select_deterministic_chunk_data(1, [], 100)
	assert(first == gated or second == gated, "ChunkSelector: chunk at min_score never selectable")


func _test_fallback_preserves_requirements() -> void:
	var features: Array[ChunkFeature.Feature] = [ChunkFeature.Feature.CAR, ChunkFeature.Feature.PORTAL]
	var turn: ChunkData = _make_chunk("res://turn.tscn", [], null, true)
	turn.features = features.duplicate()
	var wrong_feature: ChunkData = _make_chunk("res://car_only.tscn")
	wrong_feature.features = [ChunkFeature.Feature.CAR]
	var gated: ChunkData = _make_chunk("res://gated.tscn", [], null, false, 51)
	gated.features = features.duplicate()
	var skill_only: ChunkData = _make_chunk("res://skill_only.tscn", [DASH])
	skill_only.features = features.duplicate()
	var locked_unlock: ChunkData = _make_chunk("res://locked_unlock.tscn", [], DASH, false, 51)
	locked_unlock.features = features.duplicate()
	var selector: ChunkSelector = ChunkSelector.new([turn, wrong_feature, gated, skill_only, locked_unlock])

	for i: int in 3:
		var chosen: ChunkData = selector.select_deterministic_chunk_data(i, [], 50, features)
		assert(chosen == turn, "Fallback selected a chunk missing mandatory requirements in " + name)
	assert(selector.get_last_skill_score_threshold() == 0, "Unavailable unlock consumed a score threshold in " + name)


func _test_relaxes_unlock_scheduling_last() -> void:
	var straight: ChunkData = _make_chunk("res://straight.tscn")
	var turn: ChunkData = _make_chunk("res://turn.tscn", [], null, true)
	var unlock: ChunkData = _make_chunk("res://unlock.tscn", [], DASH, true)
	unlock.features = [ChunkFeature.Feature.CAR]
	var selector: ChunkSelector = ChunkSelector.new([straight, turn, unlock])
	var data: ChunkSelectorSaveData = _capture_save_data(selector).chunks.selector
	data.recent_chunk_scene_uids = [straight.scene_uid]
	data.chunk_scene_recency = [straight.scene_uid]
	data.chunks_since_turn = 0
	selector.apply_save_data(data)
	var chosen: ChunkData = selector.select_deterministic_chunk_data(0, [], 0)
	assert(chosen == straight, "Recency took priority over turn spacing in " + name)
	chosen = selector.select_deterministic_chunk_data(0, [], ChunkSelector.SKILL_UNLOCK_SCORE_STEP)
	assert(chosen == unlock, "Turn spacing took priority over a scheduled unlock in " + name)

	selector.reset()
	chosen = selector.select_deterministic_chunk_data(0, [], 0, unlock.features)
	assert(chosen == unlock, "Unlock scheduling blocked the only eligible route in " + name)
	assert(selector.get_last_skill_score_threshold() == 0, "Early unlock consumed an unreached score threshold in " + name)

	chosen = selector.select_deterministic_chunk_data(0, [DASH], 0, unlock.features)
	assert(chosen == unlock, "Previously unlocked route could not satisfy requested features in " + name)
	assert(_capture_save_data(selector).chunks.selector.chunks_since_skill_unlock == 1, "Owned skill counted as a new unlock in " + name)


func _test_empty_pool_keeps_state() -> void:
	var gated: ChunkData = _make_chunk("res://gated.tscn", [DASH], null, false, 50)
	var selector: ChunkSelector = ChunkSelector.new([gated])
	var initial_state: SaveData = _capture_save_data(selector)
	assert(selector.select_deterministic_chunk_data(0, [], 0) == null, "Empty eligible pool produced a route in " + name)
	assert(
		selector.select_deterministic_chunk_data(0, [DASH], 50, [ChunkFeature.Feature.CAR]) == null,
		"Missing requested feature produced a route in " + name,
	)
	assert(SaveSnapshotCodec.has_same_state(_capture_save_data(selector), initial_state), "An unsuccessful selection changed state in " + name)
	var empty_selector: ChunkSelector = ChunkSelector.new([])
	assert(empty_selector.select_deterministic_chunk_data(0, [], 0) == null, "Empty catalog produced a route in " + name)


func _test_deterministic_picks() -> void:
	var chunks: Array[ChunkData] = [
		_make_chunk("res://straight_a.tscn"),
		_make_chunk("res://straight_b.tscn"),
		_make_chunk("res://turn.tscn", [], null, true),
	]
	var first: ChunkSelector = ChunkSelector.new(chunks)
	var second: ChunkSelector = ChunkSelector.new(chunks)
	var next_key: Array[int] = [0]
	var history: ChunkDecisionHistory = ChunkDecisionHistory.new(
		second,
		func() -> int:
			return next_key[0],
	)
	history.set_recording(true)
	for seed_value: int in 20:
		var first_pick: ChunkData = first.select_deterministic_chunk_data(seed_value, [], 0)
		var second_pick: ChunkData = second.select_deterministic_chunk_data(seed_value, [], 0)
		next_key[0] += 1
		assert(first_pick == second_pick and first_pick != null, "Identical seeds and state selected different routes in " + name)
	assert(
		SaveSnapshotCodec.has_same_state(_capture_save_data(first), _capture_save_data(second)),
		"Identical picks produced different selector state in " + name,
	)


func _test_large_pool_repeat_spacing() -> void:
	var chunk_count: int = 80
	var chunks: Array[ChunkData] = []
	for index: int in chunk_count:
		chunks.append(_make_chunk("res://chunk_%d.tscn" % index))
	var selector: ChunkSelector = ChunkSelector.new(chunks)
	var resumed: ChunkSelector = ChunkSelector.new(chunks)
	var last_pick_keys: Dictionary[String, int] = { }
	for chunk_key: int in chunk_count * 3:
		if chunk_key == chunk_count:
			resumed.apply_save_data(_capture_save_data(selector).chunks.selector)
		var chosen: ChunkData = selector.select_deterministic_chunk_data(chunk_key, [], 0)
		if chunk_key < chunk_count:
			assert(not last_pick_keys.has(chosen.scene_uid), "Repeated a scene before exhausting eligible scenes in " + name)
		else:
			var repeat_gap: int = chunk_key - last_pick_keys[chosen.scene_uid]
			assert(repeat_gap >= chunk_count - 1, "Repeated a scene too soon in " + name)
			assert(resumed.select_deterministic_chunk_data(chunk_key, [], 0) == chosen, "Save changed future picks in " + name)
		last_pick_keys[chosen.scene_uid] = chunk_key
	assert(SaveSnapshotCodec.has_same_state(_capture_save_data(selector), _capture_save_data(resumed)), "Resumed recency diverged in " + name)
	assert(_capture_save_data(selector).chunks.selector.chunk_scene_recency.size() == chunk_count, "Recency gained duplicate scenes in " + name)


func _test_recency_with_changing_pool() -> void:
	var first: ChunkData = _make_chunk("res://first.tscn")
	var second: ChunkData = _make_chunk("res://second.tscn")
	var gated: ChunkData = _make_chunk("res://gated.tscn", [], null, false, 50)
	var unseen: ChunkData = _make_chunk("res://unseen.tscn", [], null, false, 50)
	var selector: ChunkSelector = ChunkSelector.new([first, second, gated, unseen])
	var data: ChunkSelectorSaveData = _capture_save_data(selector).chunks.selector
	data.chunk_scene_recency = [first.scene_uid, second.scene_uid, gated.scene_uid, first.scene_uid, "res://removed.tscn"]
	assert(ChunkSelector.can_apply_save_data(data), "Selector state was rejected in " + name)
	var invalid_data: ChunkSelectorSaveData = ChunkSelectorSaveData.new()
	invalid_data.chunks_since_turn = -1
	assert(not ChunkSelector.can_apply_save_data(invalid_data), "Negative turn counter was accepted in " + name)
	invalid_data.chunks_since_turn = 0
	invalid_data.chunks_since_skill_unlock = -1
	assert(not ChunkSelector.can_apply_save_data(invalid_data), "Negative skill unlock counter was accepted in " + name)
	invalid_data.chunks_since_skill_unlock = 0
	invalid_data.last_skill_score_threshold = -1
	assert(not ChunkSelector.can_apply_save_data(invalid_data), "Negative skill score threshold was accepted in " + name)
	selector.apply_save_data(data)
	assert(
		_capture_save_data(selector).chunks.selector.chunk_scene_recency == [second.scene_uid, gated.scene_uid, first.scene_uid],
		"Saved recency did not keep last occurrences of catalog scenes in " + name,
	)
	assert(selector.select_deterministic_chunk_data(0, [], 0) == second, "Tight pool repeated its newest scene in " + name)
	assert(selector.select_deterministic_chunk_data(1, [], 0) == first, "Tight pool did not alternate in " + name)
	assert(selector.select_deterministic_chunk_data(2, [], 50) == unseen, "Newly eligible unseen scene did not take priority in " + name)
	selector.reset()
	assert(_capture_save_data(selector).chunks.selector.chunk_scene_recency.is_empty(), "Reset retained scene recency in " + name)


func _test_save_data_isolation() -> void:
	var chunk: ChunkData = _make_chunk("res://chunk.tscn")
	var selector: ChunkSelector = ChunkSelector.new([chunk])
	selector.select_deterministic_chunk_data(0, [], 0)
	var data: ChunkSelectorSaveData = _capture_save_data(selector).chunks.selector
	selector.reset()
	assert(data.recent_chunk_scene_uids == [chunk.scene_uid], "Reset changed saved picks in " + name)
	assert(data.chunk_scene_recency == [chunk.scene_uid], "Reset changed saved recency in " + name)
	selector.apply_save_data(data)
	data.recent_chunk_scene_uids.clear()
	data.chunk_scene_recency.clear()
	var recent_picks: Array[String] = selector.get_recent_chunk_scene_uids()
	recent_picks.clear()
	assert(selector.get_recent_chunk_scene_uids() == [chunk.scene_uid], "External history mutation changed live picks in " + name)
	assert(
		_capture_save_data(selector).chunks.selector.chunk_scene_recency == [chunk.scene_uid],
		"External save mutation changed live recency in " + name,
	)


func _test_decision_recording() -> void:
	var turn: ChunkData = _make_chunk("res://turn.tscn", [], DASH, true)
	var selector: ChunkSelector = ChunkSelector.new([turn])
	var next_key: Array[int] = [0]
	var history: ChunkDecisionHistory = ChunkDecisionHistory.new(
		selector,
		func() -> int:
			return next_key[0],
	)
	selector.select_deterministic_chunk_data(6, [], 9)
	next_key[0] += 1
	assert(not history.is_recording() and history.get_decision(0) == null, "Recording started by default in " + name)

	history.set_recording(true)
	var chosen: ChunkData = selector.select_deterministic_chunk_data(7, [], 9)
	next_key[0] += 1
	assert(chosen == turn, "Recording changed selected chunk in " + name)
	var recorded: ChunkSelectionDetails = history.get_decision(1)
	assert(recorded != null and recorded.chunk_seed == 7 and recorded.score == 9, "Incorrect decision inputs in " + name)
	assert(recorded.chunks_since_turn == 0, "Wrong generation context in " + name)
	assert(
		recorded.eligible_count == 1 and recorded.scheduled_count == 0 and recorded.turn_spaced_count == 0
		and recorded.unseen_count == 0 and recorded.final_count == 1,
		"Recorded counts did not reflect relaxed rules in " + name,
	)

	history.set_recording(false)
	selector.select_deterministic_chunk_data(8, [], 9)
	next_key[0] += 1
	assert(history.get_decision(2) == null and history.get_decision(1) == recorded, "Details drifted across repeated picks in " + name)

	history.set_recording(true)
	var history_size: int = ChunkSelector.RECENT_CHUNK_HISTORY_SIZE
	for chunk_key: int in range(3, history_size + 5):
		selector.select_deterministic_chunk_data(chunk_key, [], 9)
		next_key[0] += 1
	var saved_history: Array[String] = selector.get_recent_chunk_scene_uids()
	assert(saved_history.size() == history_size, "Recent picks exceeded history limit in " + name)
	assert(history.get_decision(5).chunk_seed == 5, "Wrong oldest recorded pick in " + name)
	assert(history.get_decision(4) == null, "Recorded details exceeded history limit in " + name)

	selector.apply_save_data(_capture_save_data(selector).chunks.selector)
	assert(selector.get_recent_chunk_scene_uids() == saved_history, "Restore lost recent picks in " + name)
	assert(history.get_decision(next_key[0] - 1) == null, "Restore retained stale decisions in " + name)
	selector.reset()
	assert(selector.get_recent_chunk_scene_uids().is_empty(), "Reset retained picks in " + name)


func _test_loaded_chunk_history() -> void:
	var turn: ChunkData = _make_chunk("res://turn.tscn", [], null, true)
	var selector: ChunkSelector = ChunkSelector.new([turn])
	var data: ChunkSaveData = ChunkSaveData.new()
	data.world_seed = 180
	data.next_chunk_key = 12
	data.active_chunk_keys = [5, 11]
	data.chunk_key_to_scene_uid = { 5: turn.scene_uid, 11: turn.scene_uid }
	selector.build_save_data(data.selector)
	var history: ChunkDecisionHistory = ChunkDecisionHistory.new(
		selector,
		func() -> int:
			return data.next_chunk_key,
	)

	selector.apply_save_data(data.selector)
	history.record_loaded_chunks(data)
	assert(history.get_recent_scenes() == data.chunk_key_to_scene_uid, "Loaded chunks disappeared without recorded picks in " + name)
	var restored: ChunkSelectionDetails = history.get_decision(11)
	assert(restored != null and restored.restored_scene_uid == turn.scene_uid, "Loaded chunk lost its identity in " + name)
	assert(restored.chunk_seed == ProceduralId.chunk_seed(data.world_seed, 11), "Loaded chunk has wrong seed in " + name)

	data.selector.recent_chunk_scene_uids = [turn.scene_uid]
	selector.apply_save_data(data.selector)
	history.record_loaded_chunks(data)
	assert(history.get_recent_scenes() == data.chunk_key_to_scene_uid, "Loaded chunk was duplicated in saved history in " + name)
	history.set_recording(true)
	selector.select_deterministic_chunk_data(20, [], 0)
	data.next_chunk_key += 1
	assert(history.get_decision(12).restored_scene_uid.is_empty(), "Newly generated chunk was marked as loaded in " + name)
	assert(history.get_recent_scenes().keys() == [5, 11, 12], "New pick did not follow loaded chunks in " + name)

	data.next_chunk_key = 40
	var saved_picks: Array[String] = []
	saved_picks.resize(ChunkSelector.RECENT_CHUNK_HISTORY_SIZE)
	saved_picks.fill(turn.scene_uid)
	data.selector.recent_chunk_scene_uids = saved_picks
	selector.apply_save_data(data.selector)
	history.record_loaded_chunks(data)
	assert(history.get_recent_scenes().keys().slice(-2) == [5, 11], "Sparse restored chunks were hidden behind old picks in " + name)
	selector.reset()
	assert(history.get_recent_scenes().is_empty(), "Loaded chunks survived a level reset in " + name)
