class_name GoapKeys

## Blackboard keys shared by GOAP memories, goals and actions

enum Fact {
	# Agent state
	POSITION = 0,
	LOW_HEALTH = 1,
	IN_COMBAT = 2,
	IS_WANDERING = 3,
	NEEDS_TO_FLEE = 4,
	FLEE_THREAT_POSITIONS = 5,
	# Enemy state
	ENEMY_POSITION = 6,
	ENEMY_ALIVE = 7,
	ENEMY_NEARBY = 8,
	ENEMY_REACHABLE = 9,
	ENEMY_IN_MELEE_RANGE = 10,
	ENEMY_IN_RANGED_RANGE = 11,
	# Investigation state
	HAS_INVESTIGATION_POINT = 12,
	INVESTIGATION_POSITION = 13,
	IS_INVESTIGATING = 14,
}


## Fact name for debug messages, raw value when outside enum
static func describe(fact: Fact) -> String:
	var fact_name: Variant = Fact.find_key(fact)
	return str(fact) if fact_name == null else str(fact_name)
