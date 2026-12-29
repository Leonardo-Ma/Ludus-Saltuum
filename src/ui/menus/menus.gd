class_name MenusView
extends Control

## Shows MenuScreen child of Screens registered for current application state, hides the rest
## Owns one background shared by every screen so its scroll stays continuous between screens

var _screens: Dictionary[ApplicationStateManager.GameState, MenuScreen] = { }
var _active_screen: MenuScreen

@onready var _background: Control = %BackgroundParallax
@onready var _screens_root: Control = %Screens
@onready var _pause_menu: PauseMenuView = %PauseMenu
@onready var _cosmetics_menu: CosmeticsMenuView = %CosmeticsMenu
@onready var _settings_menu: SettingsMenuView = %SettingsMenu
@onready var _demo_end_menu: DemoEndMenuView = %DemoEndMenu


func _ready() -> void:
	# Typed loop variable errors on any child that is not MenuScreen
	for screen: MenuScreen in _screens_root.get_children():
		assert(not _screens.has(screen.state), "Duplicate menu state in " + name + ": " + screen.name)
		_screens[screen.state] = screen


func show_screen(state: ApplicationStateManager.GameState) -> void:
	_active_screen = _screens.get(state)
	for screen_state: ApplicationStateManager.GameState in _screens:
		_screens[screen_state].visible = screen_state == state
	visible = _active_screen != null
	# Hidden Parallax2D keeps autoscrolling otherwise
	_background.process_mode = Node.PROCESS_MODE_INHERIT if visible else Node.PROCESS_MODE_DISABLED


## Moves the active screen's selected pane by a fractional pixel distance
func scroll_vertical_by(distance: float) -> void:
	if _active_screen == null or not _active_screen.is_visible_in_tree():
		return
	var target: ScrollContainer = _active_screen.get_vertical_scroll_target(get_viewport().gui_get_focus_owner())
	if target != null:
		var scroll_bar: VScrollBar = target.get_v_scroll_bar()
		scroll_bar.value += distance


## Assigns player data to menus with account-specific controls
func bind_player_features(economy: EconomyController, cosmetics: CosmeticsController, skills: SkillsController) -> void:
	_pause_menu.bind_cosmetics(cosmetics)
	_cosmetics_menu.bind_player_features(economy, cosmetics)
	_settings_menu.bind_skills(skills)
	_demo_end_menu.bind_economy(economy)
