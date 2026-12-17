class_name StatModifier
extends Resource

## Changes one stat of entity owning StatsComponent [br]
## Shared definition data, never mutated at runtime

enum Stat {
	MOVE_SPEED = 0,
	JUMP_VELOCITY = 1,
	BODY_SCALE = 2,
}

## Applied as (base + ADD sum) * (1 + ADD_PERCENT sum) * MULTIPLY product
enum Operation {
	ADD = 0,
	ADD_PERCENT = 1,
	MULTIPLY = 2,
}

@export var stat: Stat = Stat.MOVE_SPEED
@export var operation: Operation = Operation.ADD
## ADD_PERCENT uses fractions (0.2 = +20%), MULTIPLY 0 allows root or freeze effects
@export var value: float = 0.0
## Repeats modifier once per status stack
@export var scales_with_stacks: bool = false


static func create(modifier_stat: Stat, modifier_operation: Operation, modifier_value: float) -> StatModifier:
	var modifier: StatModifier = StatModifier.new()
	modifier.stat = modifier_stat
	modifier.operation = modifier_operation
	modifier.value = modifier_value
	return modifier


## ADD and ADD_PERCENT scale linearly with stacks, MULTIPLY compounds
func get_stacked_value(stacks: int) -> float:
	var count: int = stacks if scales_with_stacks else 1
	if operation == Operation.MULTIPLY:
		return pow(value, count)
	return value * count
