@abstract class_name GamepadMap

## Template for brand gamepad icon maps


## Returns icon for digital [JoyButton], or null if unmapped
@abstract func get_button_icon(button: JoyButton) -> Texture2D


## Returns icon for [JoyAxis] and direction (-1 or 1), or null if unmapped
@abstract func get_axis_icon(axis: JoyAxis, direction: int) -> Texture2D


## Returns icon for whole stick or trigger [param axis] belongs to, or null if unmapped
@abstract func get_whole_axis_icon(axis: JoyAxis) -> Texture2D
