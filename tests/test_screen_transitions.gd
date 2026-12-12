extends ProjectTest

## Exercises transition playback and respawn wiring through the production UI scene

const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn
const PLAYBACK_DURATION: float = 0.12
const RESPAWN_SAMPLES: int = 48
const TEST_SEED: int = 21

var _covers_completed: int = 0
var _reveals_completed: int = 0


func run_tests() -> void:
	var was_paused: bool = get_tree().paused
	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	var transitions: ScreenTransitions = ui.get_node(^"%ScreenTransitions")
	var transition: ScreenTransitionView = transitions.get_node(^"%ScreenTransitionOverlay")
	transition.transition_covered.connect(
		func() -> void:
			_covers_completed += 1,
	)
	transition.transition_finished.connect(
		func() -> void:
			_reveals_completed += 1,
	)

	assert(not transition.visible, "Transition started visible in " + name)
	ApplicationStateManager.request_play_from_save()
	await _test_playback(transition)
	_test_respawn_selection(transition, transitions)
	_test_requester_isolation(transition, transitions)
	await _test_menu_visibility(transition, transitions)
	if not was_paused:
		PauseManager.release_pause("gameplay")
	ui.queue_free()
	await get_tree().process_frame


func _test_playback(transition: ScreenTransitionView) -> void:
	var preset: ScreenTransitionPreset = transition.preview_preset
	var material: ShaderMaterial = transition.material
	transition.cover(preset, 0.0)
	assert(transition.is_visible_in_tree() and _covers_completed == 1, "Instant cover failed in " + name)
	assert(is_equal_approx(material.get_shader_parameter(&"factor"), 1.0), "Cover did not reach full opacity in " + name)
	assert(transition.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Transition intercepts pointer input in " + name)

	transition.reveal(preset, PLAYBACK_DURATION)
	await transition.transition_finished
	assert(not transition.visible and _reveals_completed == 1, "Reveal did not finish in " + name)
	assert(is_zero_approx(material.get_shader_parameter(&"factor")), "Reveal did not reach zero coverage in " + name)

	transition.cover(preset, PLAYBACK_DURATION)
	transition.reset_immediate()
	await get_tree().create_timer(PLAYBACK_DURATION * 2.0).timeout
	assert(not transition.visible and _covers_completed == 1, "Cancelled cover completed in " + name)


func _test_respawn_selection(transition: ScreenTransitionView, transitions: ScreenTransitions) -> void:
	var material: ShaderMaterial = transition.material
	var shapes_seen: Array[ScreenTransitionPreset.Shape] = []
	var diamond_directions_seen: Array[bool] = []
	transitions._random.seed = TEST_SEED

	for attempt: int in RESPAWN_SAMPLES:
		ControlledEntityEvents.player_respawning.emit(0.0)
		assert(transition.is_visible_in_tree(), "Respawn did not start a transition in " + name)
		var cover_color: Color = material.get_shader_parameter(&"base_color")
		var shape: ScreenTransitionPreset.Shape = material.get_shader_parameter(&"shape")
		var cover_inverted: bool = material.get_shader_parameter(&"invert")
		if not shapes_seen.has(shape):
			shapes_seen.append(shape)
		if shape == ScreenTransitionPreset.Shape.DIAMOND and not diamond_directions_seen.has(cover_inverted):
			diamond_directions_seen.append(cover_inverted)

		ControlledEntityEvents.player_respawn_arrived.emit()
		assert(material.get_shader_parameter(&"shape") == shape, "Reveal selected a different shape in " + name)
		assert(material.get_shader_parameter(&"base_color") == cover_color, "Reveal selected a different preset in " + name)
		var expected_inverted: bool = not cover_inverted if shape != ScreenTransitionPreset.Shape.TEXTURE else cover_inverted
		assert(material.get_shader_parameter(&"invert") == expected_inverted, "Reveal changed sweep unexpectedly in " + name)
		assert(is_equal_approx(material.get_shader_parameter(&"factor"), 1.0), "Respawn arrival was not covered in " + name)

		ControlledEntityEvents.player_finished_respawning.emit()
		assert(not transition.visible and is_zero_approx(material.get_shader_parameter(&"factor")), "Respawn cleanup failed in " + name)

	assert(shapes_seen.size() == ScreenTransitionPreset.Shape.size(), "Respawn pool did not use all four presets in " + name)
	assert(diamond_directions_seen.size() == 2, "Diamond sweep did not use both directions in " + name)
	ControlledEntityEvents.player_respawn_arrived.emit()
	assert(not transition.visible, "Arrival restarted a finished transition in " + name)


func _test_requester_isolation(transition: ScreenTransitionView, transitions: ScreenTransitions) -> void:
	ControlledEntityEvents.player_respawning.emit(0.0)
	transitions.cover([transition.preview_preset], 0.0)
	var material: ShaderMaterial = transition.material
	var cover_inverted: bool = material.get_shader_parameter(&"invert")
	ApplicationStateManager.request_pause()
	assert(transition.is_visible_in_tree(), "Respawn visibility changed a separate transition in " + name)
	ControlledEntityEvents.player_respawn_arrived.emit()
	assert(material.get_shader_parameter(&"invert") == cover_inverted, "Respawn arrival revealed a separate transition in " + name)
	ControlledEntityEvents.player_finished_respawning.emit()
	assert(transition.is_visible_in_tree(), "Respawn cleanup cancelled a separate transition in " + name)
	transitions.reset_immediate()
	ApplicationStateManager.request_resume()


func _test_menu_visibility(transition: ScreenTransitionView, transitions: ScreenTransitions) -> void:
	ControlledEntityEvents.player_respawning.emit(0.0)
	ApplicationStateManager.request_pause()
	assert(not transition.is_visible_in_tree(), "Active cover obscured pause menu in " + name)
	ApplicationStateManager.request_resume()
	assert(transition.is_visible_in_tree(), "Active cover did not return on resume in " + name)
	ControlledEntityEvents.player_finished_respawning.emit()
	ApplicationStateManager.request_main_menu()
	assert(not transition.visible, "Opening main menu started a transition in " + name)
	transitions.cover([transition.preview_preset], 0.0)
	assert(transition.is_visible_in_tree(), "Standalone transition could not cover outside gameplay in " + name)
	transitions.reveal(PLAYBACK_DURATION)
	await transitions.transition_finished
	assert(not transition.visible, "Standalone transition could not reveal outside gameplay in " + name)
