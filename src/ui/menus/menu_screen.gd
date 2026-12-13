class_name MenuScreen
extends Control

## Root of full-screen menu, visible while ApplicationStateManager is in [member state]

@export var state: ApplicationStateManager.GameState
## Fallback pane for screens with multiple visible lists
@export var _primary_scroll_container: ScrollContainer


## Returns the pane that receives analog scrolling for the current GUI focus
## Uses the configured primary pane or first visible scrollable list when focus is outside all panes
func get_vertical_scroll_target(focus_owner: Control) -> ScrollContainer:
	if focus_owner != null and focus_owner != self and not is_ancestor_of(focus_owner):
		return null

	var inside_scroll_pane: bool = false
	var control: Control = focus_owner
	while control != null and control != self:
		if control is ScrollContainer:
			inside_scroll_pane = true
			var scroll: ScrollContainer = control
			if _can_scroll_vertically(scroll):
				return scroll
		control = control.get_parent_control()

	if inside_scroll_pane:
		return null
	if _primary_scroll_container != null:
		return _primary_scroll_container if _can_scroll_vertically(_primary_scroll_container) else null
	return _find_visible_scroll_pane(self)


func _find_visible_scroll_pane(parent: Control) -> ScrollContainer:
	for child: Node in parent.get_children():
		if child is not Control:
			continue
		var control: Control = child
		if not control.visible:
			continue
		if control is ScrollContainer and _can_scroll_vertically(control):
			return control
		var nested: ScrollContainer = _find_visible_scroll_pane(control)
		if nested != null:
			return nested
	return null


func _can_scroll_vertically(scroll: ScrollContainer) -> bool:
	if not scroll.is_visible_in_tree() or scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
		return false
	var bar: VScrollBar = scroll.get_v_scroll_bar()
	return bar.max_value - bar.page > bar.min_value
