extends UIButton

## Resets settings for the currently visible tab's section back to default

@export var tabs_controller: TabController

var _current_tab: SettingsTabButton


func _button_ready() -> void:
	assert(tabs_controller != null, "ResetSettingsButton: tabs_controller not assigned in " + name)
	tabs_controller.tab_changed.connect(_on_tab_changed)


func _on_tab_changed(tab: TabButton) -> void:
	_current_tab = tab
	disabled = _current_tab == null or _current_tab.section == SettingsManager.SettingsSection.NONE


func _button_pressed() -> void:
	SettingsManager.reset_to_default(_current_tab.get_active_section())
