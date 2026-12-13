class_name MenusView
extends Control

## Shows MenuScreen child registered for current application state, hides the rest

var _screens: Dictionary[ApplicationStateManager.GameState, MenuScreen] = { }
var _active_screen: MenuScreen

@onready var _pause_menu: PauseMenuView = %PauseMenu
@onready var _cosmetics_menu: CosmeticsMenuView = %CosmeticsMenu


func _ready() -> void:
	for child: Node in get_children():
		var screen: MenuScreen = child as MenuScreen
		assert(screen != null, "Child is not a MenuScreen in " + name + ": " + child.name)
		assert(not _screens.has(screen.state), "Duplicate menu state in " + name + ": " + child.name)
		_screens[screen.state] = screen


func show_screen(state: ApplicationStateManager.GameState) -> void:
	_active_screen = _screens.get(state)
	for screen_state: ApplicationStateManager.GameState in _screens:
		_screens[screen_state].visible = screen_state == state
	visible = _active_screen != null


## Moves the active screen's selected pane by a fractional pixel distance
func scroll_vertical_by(distance: float) -> void:
	if _active_screen == null or not _active_screen.is_visible_in_tree():
		return
	var target: ScrollContainer = _active_screen.get_vertical_scroll_target(get_viewport().gui_get_focus_owner())
	if target != null:
		var scroll_bar: VScrollBar = target.get_v_scroll_bar()
		scroll_bar.value += distance


## Assigns player data to menus with account-specific controls
func bind_player_features(economy: EconomyController, cosmetics: CosmeticsController) -> void:
	_pause_menu.bind_cosmetics(cosmetics)
	_cosmetics_menu.bind_player_features(economy, cosmetics)
