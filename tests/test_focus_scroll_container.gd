extends ProjectTest

## Exercises focus reveal and fractional analog scrolling

const MENUS_SCENE: PackedScene = preload("uid://ujv84xenekf7") # menus.tscn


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
	await _test_analog_scroll()


func _test_analog_scroll() -> void:
	var viewport: SubViewport = SubViewport.new()
	viewport.size = Vector2i(960, 250)
	add_child(viewport)
	var menus: MenusView = MENUS_SCENE.instantiate()
	viewport.add_child(menus)
	menus.show_screen(ApplicationStateManager.GameState.SETTINGS)
	await get_tree().process_frame
	var settings: MenuScreen = menus.get_node(^"%SettingsMenu")
	var scroll: ScrollContainer = settings.get_vertical_scroll_target(null)
	var bar: VScrollBar = scroll.get_v_scroll_bar()
	var bottom: float = bar.max_value - bar.page
	assert(bottom > 100.0, "Key Bindings fixture did not overflow in " + name)

	var speed: float = 97.5
	bar.value = 0.0
	for frame: int in 240:
		menus.scroll_vertical_by(speed / 240.0)
	assert(absf(bar.value - speed) < 1.0 and scroll.scroll_vertical > 0, "Sub-pixel updates did not accumulate in " + name)
	var scroll_at_240_fps: int = scroll.scroll_vertical
	bar.value = 0.0
	for frame: int in 30:
		menus.scroll_vertical_by(speed / 30.0)
	assert(absi(scroll.scroll_vertical - scroll_at_240_fps) <= 1, "Equal scroll durations diverged by more than a pixel in " + name)

	menus.scroll_vertical_by(bottom)
	assert(is_equal_approx(bar.value, bottom), "Scrollbar did not clamp at the bottom in " + name)
	menus.scroll_vertical_by(-0.5)
	assert(is_equal_approx(bar.value, bottom - 0.5), "Reversing at the bottom lost the first update in " + name)
	menus.scroll_vertical_by(-bottom)
	assert(is_zero_approx(bar.value), "Scrollbar did not clamp at the top in " + name)
	menus.scroll_vertical_by(0.5)
	assert(is_equal_approx(bar.value, 0.5), "Reversing at the top lost the first update in " + name)

	menus.show_screen(ApplicationStateManager.GameState.CREDITS_MENU)
	await get_tree().process_frame
	var credits: MenuScreen = menus.get_node(^"%CreditsMenu")
	var credits_scroll: ScrollContainer = credits.get_vertical_scroll_target(null)
	assert(credits_scroll != null and credits.is_ancestor_of(credits_scroll), "Screen switch did not route to Credits in " + name)
	menus.scroll_vertical_by(20.0)
	assert(credits_scroll.scroll_vertical > 0 and is_equal_approx(bar.value, 0.5), "Screen switch scrolled the hidden pane in " + name)
	menus.show_screen(ApplicationStateManager.GameState.SETTINGS)
	await get_tree().process_frame
	await _test_nested_analog_scroll(menus, settings)
	viewport.queue_free()


func _test_nested_analog_scroll(menus: MenusView, settings: MenuScreen) -> void:
	var outer: ScrollContainer = ScrollContainer.new()
	outer.size = Vector2(100, 80)
	settings.add_child(outer)
	var inner: ScrollContainer = ScrollContainer.new()
	inner.custom_minimum_size.y = 160.0
	inner.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	outer.add_child(inner)
	var button: Button = Button.new()
	button.custom_minimum_size.y = 320.0
	inner.add_child(button)
	button.grab_focus()
	await get_tree().process_frame

	menus.scroll_vertical_by(400.0)
	var inner_bar: VScrollBar = inner.get_v_scroll_bar()
	assert(
		inner.scroll_vertical > 0 and is_equal_approx(inner_bar.value, inner_bar.max_value - inner_bar.page),
		"Inner pane did not scroll to its limit in " + name,
	)
	menus.scroll_vertical_by(20.0)
	assert(outer.scroll_vertical == 0, "Scroll chained to the outer pane at the inner limit in " + name)

	inner.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	await get_tree().process_frame
	menus.scroll_vertical_by(20.0)
	assert(outer.scroll_vertical == 20 and button.has_focus(), "Focus did not route through the disabled inner pane in " + name)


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
