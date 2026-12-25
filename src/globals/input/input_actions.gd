class_name InputActions

## Centralizes all input action names from Project Settings and used built-in UI actions

# UI
const UI_ACCEPT: StringName = &"ui_accept"
const UI_SELECT: StringName = &"ui_select"
const UI_CANCEL: StringName = &"ui_cancel"
const UI_FOCUS_NEXT: StringName = &"ui_focus_next"
const UI_FOCUS_PREV: StringName = &"ui_focus_prev"
const UI_LEFT: StringName = &"ui_left"
const UI_RIGHT: StringName = &"ui_right"
const UI_UP: StringName = &"ui_up"
const UI_DOWN: StringName = &"ui_down"
const UI_TEXT_SUBMIT: StringName = &"ui_text_submit"
const MENU_SCROLL_UP: StringName = &"menu_scroll_up"
const MENU_SCROLL_DOWN: StringName = &"menu_scroll_down"
const TOGGLE_HUD: StringName = &"toggle_hud"
const PAUSE: StringName = &"pause"

# Movement
const MOVE_LEFT: StringName = &"move_left"
const MOVE_RIGHT: StringName = &"move_right"
const MOVE_FORWARD: StringName = &"move_forward"
const MOVE_BACKWARD: StringName = &"move_backward"
const JUMP: StringName = &"jump"
const CROUCH: StringName = &"crouch"

# Camera
const LOOK_LEFT: StringName = &"look_left"
const LOOK_RIGHT: StringName = &"look_right"
const LOOK_UP: StringName = &"look_up"
const LOOK_DOWN: StringName = &"look_down"
const ZOOM_IN: StringName = &"zoom_in"
const ZOOM_OUT: StringName = &"zoom_out"

# Combat and interaction
const ATTACK: StringName = &"attack"
const GUARD: StringName = &"guard"
const INTERACT: StringName = &"interact"
const RETURN_TO_CHECKPOINT: StringName = &"return_to_checkpoint"

# Skills
const DASH: StringName = &"dash"
const DOUBLE_JUMP: StringName = &"double_jump"
const FEATHER_FALL: StringName = &"feather_fall"
const FIREBALL: StringName = &"fireball"
const TELEPORT: StringName = &"teleport"

# Vehicles
const VEHICLE_ACCELERATE: StringName = &"vehicle_accelerate"
const VEHICLE_BRAKE: StringName = &"vehicle_brake"

# Debug
const DEBUG_CHUNK_HISTORY: StringName = &"debug_chunk_history"
const SKIP_LEVEL: StringName = &"skip_level"


## True once per press for any bindable input, held analog inputs keep sending pressed events [br]
## Engine check never matches mouse buttons, see https://github.com/godotengine/godot/issues/113472
static func is_just_pressed_by_event(action: StringName, event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.is_action_pressed(action)
	return Input.is_action_just_pressed_by_event(action, event)
