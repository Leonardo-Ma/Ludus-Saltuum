class_name FocusScrollContainer
extends ScrollContainer

## Reveals a complete item after native focus following reveals its focused control

const _REVEAL_CALLABLE_META: StringName = &"focus_scroll_reveal_callable"


func _ready() -> void:
	assert(follow_focus, "Missing follow focus for " + name)


## Registers an item and its focusable descendants after adding them to this container
## Replaces each control's previous reveal registration
func register_item(item: Control, focus_controls: Array[Control]) -> void:
	for control: Control in focus_controls:
		if control.has_meta(_REVEAL_CALLABLE_META):
			var previous: Callable = control.get_meta(_REVEAL_CALLABLE_META)
			if control.focus_entered.is_connected(previous):
				control.focus_entered.disconnect(previous)
		var reveal: Callable = _reveal_item.bind(item.get_instance_id(), control.get_instance_id())
		# Let ScrollContainer apply its focus scroll before measuring item visibility
		control.focus_entered.connect(reveal, CONNECT_DEFERRED)
		control.set_meta(_REVEAL_CALLABLE_META, reveal)


func _reveal_item(item_id: int, control_id: int) -> void:
	var control: Control = instance_from_id(control_id)
	if control == null or control.is_queued_for_deletion() or not control.has_focus():
		return
	var item: Control = instance_from_id(item_id)
	if item == null or item.is_queued_for_deletion() or not is_ancestor_of(item) or not item.is_ancestor_of(control):
		return

	var item_transform: Transform2D = get_global_transform().affine_inverse() * item.get_global_transform()
	var item_rect: Rect2 = item_transform * Rect2(Vector2.ZERO, item.size)
	var visible_size: Vector2 = size
	var vertical_bar: VScrollBar = get_v_scroll_bar()
	var horizontal_bar: HScrollBar = get_h_scroll_bar()
	if vertical_bar.visible:
		visible_size.x -= vertical_bar.size.x
	if horizontal_bar.visible:
		visible_size.y -= horizontal_bar.size.y
	if item_rect.size.x <= visible_size.x and item_rect.size.y <= visible_size.y:
		ensure_control_visible(item)
