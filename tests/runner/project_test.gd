@abstract class_name ProjectTest
extends Node


@abstract func run_tests() -> void


## Restores boot pause state after suite returns to main menu [br]
## Boot MAIN_MENU holds no pause while re-entered MAIN_MENU holds ApplicationStateManager's GAMEPLAY pause,
## so this is only place tests release pause they do not own
func release_main_menu_pause() -> void:
	PauseManager.release_pause(PauseManager.Source.GAMEPLAY, ApplicationStateManager)
