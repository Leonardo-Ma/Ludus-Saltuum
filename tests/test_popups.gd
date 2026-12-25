extends ProjectTest

## Guards confirmation popup registry and async choice results of PopupsManager

const UI_SCENE: PackedScene = preload("uid://cwgqh61gpa36j") # ui.tscn


func run_tests() -> void:
	var ui: UIView = UI_SCENE.instantiate()
	add_child(ui)
	var popups: PopupsManager = ui.get_node(^"%Popups")
	_test_every_kind_has_popup(popups)
	await _test_kind_confirmed(popups)
	await _test_icons_cancelled(popups)
	ui.queue_free()
	await get_tree().process_frame


func _test_every_kind_has_popup(popups: PopupsManager) -> void:
	for kind: ConfirmationPopup.Kind in ConfirmationPopup.Kind.values():
		assert(popups._confirmations.has(kind), "No popup for confirmation kind " + ConfirmationPopup.Kind.find_key(kind) + " in " + name)


func _test_kind_confirmed(popups: PopupsManager) -> void:
	var results: Array[bool] = []
	@warning_ignore("missing_await")
	_record_confirmation(popups, ConfirmationPopup.Kind.SKIP_LEVEL, results)
	var popup: ConfirmationPopup = popups._confirmations[ConfirmationPopup.Kind.SKIP_LEVEL]
	assert(popup.visible and popups.has_open_popup(), "Skip level confirmation did not open in " + name)

	var blocked_results: Array[bool] = []
	@warning_ignore("missing_await")
	_record_icon_confirmation(popups, [Icons.TRASH], blocked_results)
	assert(blocked_results == [false], "Second confirmation opened over active one in " + name)

	var yes_button: Button = popup.get_node(^"%YesButton")
	yes_button.pressed.emit()
	await get_tree().process_frame
	assert(results == [true], "Yes did not confirm in " + name)
	assert(not popup.visible and not popups.has_open_popup(), "Confirmed popup stayed open in " + name)


func _test_icons_cancelled(popups: PopupsManager) -> void:
	var results: Array[bool] = []
	@warning_ignore("missing_await")
	_record_icon_confirmation(popups, [Icons.TRASH], results)
	assert(popups.confirmation_popup.visible, "Icon confirmation did not open in " + name)
	popups.close_open_popup()
	await get_tree().process_frame
	assert(results == [false], "Closing confirmation did not report cancel in " + name)
	assert(not popups.has_open_popup(), "Cancelled popup stayed open in " + name)


func _record_confirmation(popups: PopupsManager, kind: ConfirmationPopup.Kind, results: Array[bool]) -> void:
	results.append(await popups.request_confirmation(kind))


func _record_icon_confirmation(popups: PopupsManager, icons: Array[CompressedTexture2D], results: Array[bool]) -> void:
	results.append(await popups.request_icon_confirmation(icons))
