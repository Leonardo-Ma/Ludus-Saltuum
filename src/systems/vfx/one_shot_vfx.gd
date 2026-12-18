class_name OneShotVFX
extends Node3D

## Root of pooled effect scenes, restarts its one-shot emitters together and reports when all have finished for reuse [br]
## Emitter lifetimes alone decide effect length

signal finished

## Emitters making up whole effect, all one-shot
@export var emitters: Array[GPUParticles3D]

var _pending_emitters: int


func _ready() -> void:
	assert(not emitters.is_empty(), "No emitters in " + name)
	for emitter: GPUParticles3D in emitters:
		assert(emitter.one_shot, "Looping emitter never finishes in " + name)
		emitter.finished.connect(_on_emitter_finished)


## Restarts every emitter, clearing particles left from previous play
func play() -> void:
	_pending_emitters = emitters.size()
	for emitter: GPUParticles3D in emitters:
		emitter.restart()


func _on_emitter_finished() -> void:
	if _pending_emitters == 0:
		return
	_pending_emitters -= 1
	if _pending_emitters == 0:
		# Deferred, since emitter clears its active state after emitting finished, which would swallow finished of restart from same call
		_report_finished.call_deferred()


func _report_finished() -> void:
	# Play before this call started new cycle, which reports on its own
	if _pending_emitters == 0:
		finished.emit()
