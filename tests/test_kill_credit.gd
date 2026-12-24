extends ProjectTest

## Verifies kill rewards reach only credited killer and world kills credit nobody

const PLAYER_SCENE: PackedScene = preload("uid://dwxbechemu2kl") # player.tscn
const ENEMY_SCENE: PackedScene = preload("uid://cq301lp0jblvc") # enemy_template.tscn
const BARBARIAN_DEFINITION: HumanoidEnemyDefinition = preload("uid://kve6fdd5jbes") # barbarian_definition.tres
const BREAKABLE_BARREL: PackedScene = preload("uid://52vfalpro4du") # breakable_barrel.tscn
const SLIME: PackedScene = preload("uid://51ce6tr85aff") # slime.tscn
## Differs from EnemyDefinition default, so payouts prove definition reward reached entity
const DEFINITION_GOLD_REWARD: int = 7

var _credited_killers: Array[Node3D] = []
var _definition: HumanoidEnemyDefinition


func run_tests() -> void:
	_definition = BARBARIAN_DEFINITION.duplicate()
	_definition.gold_reward = DEFINITION_GOLD_REWARD
	var player: PlayerEntity = PLAYER_SCENE.instantiate()
	player.position = Vector3(40.0, 30.0, 0.0)
	add_child(player)
	var rival: Node3D = Node3D.new()
	rival.position = Vector3(-40.0, 30.0, 0.0)
	add_child(rival)
	var rival_economy: EconomyController = EconomyController.new()
	rival.add_child(rival_economy)
	rival_economy.owner = rival

	CombatEvents.enemy_killed.connect(_record_kill)
	_test_enemy_kill_credit(player, rival, rival_economy)
	_test_freed_killer()
	_test_monster_kill_reward(player)
	_test_barrel_kill_credit(player, rival, rival_economy)
	CombatEvents.enemy_killed.disconnect(_record_kill)

	rival.free()
	player.free()


#region Enemies
func _test_enemy_kill_credit(player: PlayerEntity, rival: Node3D, rival_economy: EconomyController) -> void:
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var player_gold: int = economy.gold
	var rival_gold: int = rival_economy.gold
	var enemy: NPCEntity = _add_enemy()

	_strike(enemy.hurtbox, player)
	assert(_credited_killers.size() == 1 and _credited_killers[0] == player, "Player kill was not reported in " + name)
	assert(enemy.health.get_killer() == player, "Player kill was not recorded in " + name)
	assert(economy.gold == player_gold + DEFINITION_GOLD_REWARD, "Player kill missed its definition gold in " + name)
	assert(rival_economy.gold == rival_gold, "Player kill paid another economy in " + name)
	player_gold = economy.gold

	enemy.revive()
	assert(enemy.health.get_killer() == null, "Revive kept previous killer in " + name)
	_credited_killers.clear()
	_strike(enemy.hurtbox, rival)
	assert(_credited_killers.size() == 1 and _credited_killers[0] == rival, "Rival kill was not reported in " + name)
	assert(rival_economy.gold == rival_gold + DEFINITION_GOLD_REWARD, "Rival kill missed its definition gold in " + name)
	assert(economy.gold == player_gold, "Rival kill paid player in " + name)
	rival_gold = rival_economy.gold

	enemy.revive()
	_credited_killers.clear()
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	enemy.health.take_damage(lethal)
	assert(_credited_killers.size() == 1 and _credited_killers[0] == null, "World kill credited an entity in " + name)
	assert(economy.gold == player_gold and rival_economy.gold == rival_gold, "World kill paid an economy in " + name)
	enemy.free()


func _test_freed_killer() -> void:
	var enemy: NPCEntity = _add_enemy()
	var killer: Node3D = Node3D.new()
	add_child(killer)
	_strike(enemy.hurtbox, killer)
	assert(enemy.health.get_killer() == killer, "Killer was not recorded in " + name)
	killer.free()
	assert(enemy.health.get_killer() == null, "Freed killer was still reported in " + name)
	enemy.free()


## Monster scenes pay from their EnemyDefinition like humanoids
func _test_monster_kill_reward(player: PlayerEntity) -> void:
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var player_gold: int = economy.gold
	var monster: MonsterEnemy = SLIME.instantiate()
	var monster_definition: MonsterEnemyDefinition = monster.definition.duplicate()
	monster_definition.gold_reward = DEFINITION_GOLD_REWARD
	monster.definition = monster_definition
	add_child(monster)
	monster.set_physics_process(false)

	_strike(monster.hurtbox, player)
	assert(economy.gold == player_gold + DEFINITION_GOLD_REWARD, "Monster kill missed its definition gold in " + name)
	monster.free()
#endregion


#region Breakable props
func _test_barrel_kill_credit(player: PlayerEntity, rival: Node3D, rival_economy: EconomyController) -> void:
	var economy: EconomyController = player.get_node(^"%EconomyController")
	var player_gold: int = economy.gold
	var rival_gold: int = rival_economy.gold

	var player_barrel: BreakableProp = _add_barrel(Vector3(0.0, 30.0, 6.0))
	var reward: BreakablePropReward = player_barrel.get_node(^"BreakReward")
	var player_barrel_hurtbox: Hurtbox = player_barrel.get_node(^"%Hurtbox")
	_strike(player_barrel_hurtbox, player)
	assert(player_barrel.is_broken() and economy.gold == player_gold + reward.gold_reward, "Player break missed its gold in " + name)
	assert(rival_economy.gold == rival_gold, "Player break paid another economy in " + name)
	player_gold = economy.gold

	var rival_barrel: BreakableProp = _add_barrel(Vector3(0.0, 30.0, 12.0))
	var rival_barrel_hurtbox: Hurtbox = rival_barrel.get_node(^"%Hurtbox")
	_strike(rival_barrel_hurtbox, rival)
	assert(rival_barrel.is_broken() and economy.gold == player_gold, "Rival break paid player in " + name)
	assert(rival_economy.gold == rival_gold + reward.gold_reward, "Rival break missed its gold in " + name)
	rival_gold = rival_economy.gold

	var world_barrel: BreakableProp = _add_barrel(Vector3(0.0, 30.0, 18.0))
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	world_barrel.health.take_damage(lethal)
	assert(world_barrel.is_broken() and economy.gold == player_gold, "World break paid player in " + name)
	assert(rival_economy.gold == rival_gold, "World break paid another economy in " + name)

	player_barrel.free()
	rival_barrel.free()
	world_barrel.free()
#endregion


#region Helpers
func _add_enemy() -> NPCEntity:
	var enemy: HumanoidEnemy = ENEMY_SCENE.instantiate()
	enemy.definition = _definition
	add_child(enemy)
	enemy.set_physics_process(false)
	return enemy


func _add_barrel(at: Vector3) -> BreakableProp:
	var barrel: BreakableProp = BREAKABLE_BARREL.instantiate()
	barrel.position = at
	barrel.gravity_scale = 0.0
	add_child(barrel)
	return barrel


## Delivers lethal contact attributed to [param attacker], bypassing guard
func _strike(hurtbox: Hurtbox, attacker: Node3D) -> void:
	var lethal: Attack = Attack.new()
	lethal.hitkill = true
	lethal.unblockable = true
	var contact: Hitbox = create_contact_probe(attacker)
	contact.attack = lethal
	hurtbox.area_entered.emit(contact)
	contact.free()


func _record_kill(_entity_id: StringName, killer: Node3D, _gold_reward: int) -> void:
	_credited_killers.append(killer)
#endregion
