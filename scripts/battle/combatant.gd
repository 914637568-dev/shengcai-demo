## 战斗实体：玩家与敌人都用它，统一生命/格挡/受击结算。
## 玩家没有基础攻击力（攻击来自卡牌），敌人用 base_damage 每回合行动。
class_name Combatant
extends RefCounted

signal hp_changed(combatant: Combatant)
signal block_changed(combatant: Combatant)

var display_name: String
var max_hp: int
var hp: int
var block: int = 0
var base_damage: int = 0
## M3：数据驱动意图序列（循环播放）；空数组时回退 base_damage 攻击
var intents: Array[Dictionary] = []
var intent_index: int = 0
## 攻击加成（由 attack_buff 意图叠加，attack 结算时计入）
var attack_buff: int = 0

func _init(
	p_display_name: String,
	p_max_hp: int,
	p_base_damage: int = 0,
	p_intents: Array[Dictionary] = []
) -> void:
	display_name = p_display_name
	max_hp = p_max_hp
	hp = p_max_hp
	base_damage = p_base_damage
	intents = p_intents

## 当前意图：玩家回合调用即"预判"；无意图配置返回空字典
func get_current_intent() -> Dictionary:
	if intents.is_empty():
		return {}
	return intents[intent_index % intents.size()]

func advance_intent() -> void:
	if not intents.is_empty():
		intent_index += 1

## 受到伤害：先吃格挡，再扣生命；返回实际造成 HP 损失的数值
func take_damage(amount: int) -> int:
	var absorbed := mini(block, amount)
	block -= absorbed
	hp = maxi(0, hp - (amount - absorbed))
	hp_changed.emit(self)
	block_changed.emit(self)
	return amount - absorbed

func gain_block(amount: int) -> void:
	block += amount
	block_changed.emit(self)

func heal(amount: int) -> void:
	hp = mini(max_hp, hp + amount)
	hp_changed.emit(self)

## 格挡在自己下一回合开始时清零（挡完敌人当回合的攻击后自然失效）
func clear_block() -> void:
	block = 0
	block_changed.emit(self)

func is_dead() -> bool:
	return hp <= 0
