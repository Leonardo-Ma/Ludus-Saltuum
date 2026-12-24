class_name SettingsMenuView
extends MenuScreen

## Commits slider edits once on close instead of on every drag step
## Hidden ancestor counts as close too, visibility_changed reaches this screen from ancestors

@onready var _key_bindings_panel: KeyBindingsPanel = %KeyBindingsPanel


func _ready() -> void:
	visibility_changed.connect(_on_visibility_changed)


func bind_skills(skills: SkillsController) -> void:
	_key_bindings_panel.bind_skills(skills)


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		SettingsManager.commit_changes()
