class_name CreditsMenu
extends MenuScreen

## Presents ordered credits data inside scrollable predefined UI scenes

@export var credits: CreditsData
@export var section_scene: PackedScene

@onready var sections_container: VBoxContainer = %SectionsContainer
@onready var _scroll: FocusScrollContainer = %ScrollContainer


func _ready() -> void:
	_populate()


func _populate() -> void:
	for section: CreditSection in credits.sections:
		var section_view: CreditSectionView = section_scene.instantiate()
		sections_container.add_child(section_view)
		for asset_view: CreditAssetView in section_view.setup(section):
			_scroll.register_item(asset_view, asset_view.get_focus_controls())
