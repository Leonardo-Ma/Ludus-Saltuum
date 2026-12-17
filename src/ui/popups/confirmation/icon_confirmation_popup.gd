class_name IconConfirmationPopup
extends ConfirmationPopup

## Confirmation showing icons chosen by caller at runtime

@export var icon_view_scene: PackedScene

@onready var _icon_container: HBoxContainer = %IconContainer


func set_icons(icons: Array[CompressedTexture2D]) -> void:
	for index: int in range(_icon_container.get_child_count(), icons.size()):
		var icon_view: TextureRect = icon_view_scene.instantiate()
		_icon_container.add_child(icon_view)

	for index: int in _icon_container.get_child_count():
		var icon_view: TextureRect = _icon_container.get_child(index)
		icon_view.texture = icons[index] if index < icons.size() else null
		icon_view.visible = index < icons.size()
