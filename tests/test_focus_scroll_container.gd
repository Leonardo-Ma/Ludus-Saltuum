extends ProjectTest

## Exercises focus scrolling when a row is oversized, reused, or removed


func run_tests() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(180, 120)
	get_tree().root.add_child(viewport)
	var scroll: FocusScrollContainer = FocusScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	viewport.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	var first: Button = _add_row(scroll, rows)
	var second: Button = _add_row(scroll, rows)
	var third: Button = _add_row(scroll, rows)
	await get_tree().process_frame

	viewport.size.y = 60
	await get_tree().process_frame
	first.grab_focus()
	_press_down(viewport)
	var native_scroll: int = scroll.scroll_vertical
	await get_tree().process_frame
	assert(viewport.gui_get_focus_owner() == second, "Compact viewport did not navigate to the second button in " + name)
	assert(scroll.get_global_rect().encloses(second.get_global_rect()), "Focused button was clipped in the compact viewport in " + name)
	assert(scroll.scroll_vertical == native_scroll and native_scroll > 0, "Oversized row displaced native focus scrolling in " + name)

	viewport.size.y = 120
	first.grab_focus()
	scroll.scroll_vertical = 0
	await get_tree().process_frame
	var second_row: Control = second.get_parent()
	assert(not scroll.get_global_rect().encloses(second_row.get_global_rect()), "Removal fixture did not need whole-row reveal in " + name)
	_press_down(viewport)
	assert(viewport.gui_get_focus_owner() == second and scroll.scroll_vertical == 0, "Removal fixture did not reach the target button in " + name)
	second_row.queue_free()
	await get_tree().process_frame
	assert(not is_instance_valid(second_row) and scroll.scroll_vertical == 0, "Removed row changed scroll position in " + name)
	await _test_reused_control(viewport, scroll, rows, first, third)
	viewport.queue_free()


func _test_reused_control(viewport: SubViewport, scroll: FocusScrollContainer, rows: VBoxContainer, first: Button, reused: Button) -> void:
	var previous_item: Control = reused.get_parent()
	var current_item: Control = Control.new()
	current_item.custom_minimum_size = previous_item.custom_minimum_size
	rows.add_child(current_item)
	reused.reparent(current_item, false)
	scroll.register_item(current_item, [reused])
	assert(reused.focus_entered.get_connections().size() == 1, "Reused button kept a callback for its previous row in " + name)
	scroll.register_item(current_item, [reused])
	assert(reused.focus_entered.get_connections().size() == 1, "Repeated registration added a focus callback in " + name)
	previous_item.free()

	var other_scroll: FocusScrollContainer = FocusScrollContainer.new()
	other_scroll.follow_focus = true
	viewport.add_child(other_scroll)
	current_item.reparent(other_scroll, false)
	other_scroll.register_item(current_item, [reused])
	assert(reused.focus_entered.get_connections().size() == 1, "Reused button kept a callback from its previous container in " + name)
	current_item.reparent(rows, false)
	scroll.register_item(current_item, [reused])
	other_scroll.free()
	await get_tree().process_frame

	first.grab_focus()
	_press_down(viewport)
	await get_tree().process_frame
	assert(viewport.gui_get_focus_owner() == reused, "Navigation did not reach the reused button in " + name)
	assert(scroll.get_global_rect().encloses(current_item.get_global_rect()), "Reused button did not reveal its current row in " + name)

	first.grab_focus()
	scroll.scroll_vertical = 0
	await get_tree().process_frame
	_press_down(viewport)
	assert(viewport.gui_get_focus_owner() == reused, "Immediate removal fixture did not focus the reused button in " + name)
	current_item.free()
	await get_tree().process_frame
	assert(not is_instance_valid(reused) and scroll.scroll_vertical == 0, "Freed row changed scroll position in " + name)


func _add_row(scroll: FocusScrollContainer, rows: VBoxContainer) -> Button:
	var row: Control = Control.new()
	row.custom_minimum_size.y = 80
	rows.add_child(row)
	var button: Button = Button.new()
	button.position = Vector2(8, 8)
	button.size = Vector2(32, 24)
	row.add_child(button)
	scroll.register_item(row, [button])
	return button


func _press_down(viewport: SubViewport) -> void:
	var event: InputEventKey = InputEventKey.new()
	event.keycode = KEY_DOWN
	event.pressed = true
	viewport.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	viewport.push_input(event, true)
