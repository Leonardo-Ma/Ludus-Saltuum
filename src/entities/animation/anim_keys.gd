class_name AnimKeys

## Animation ids of this game shared by definitions, bridges and gameplay, each game writes its own

enum Action {
	UNDEFINED = 0,
	MELEE = 1,
	MAGIC = 2,
	HIT = 3,
	DODGE = 4,
	GUARD = 5,
	BLOCK_ATTACK = 6,
	BLOCK_HIT = 7,
}

enum Stance {
	STANDING = 0,
	CROUCHING = 1,
}

## What body is doing, action rules refer to these instead of other actions
enum Tag {
	AIRBORNE = 0, ## Supplied by AnimationController
	RESPAWNING = 1, ## Supplied by AnimationController
	GUARD = 2,
	ATTACK = 3,
	CAST = 4,
	EVADE = 5,
}
