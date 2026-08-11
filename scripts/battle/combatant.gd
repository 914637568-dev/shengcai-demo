## 战斗实体：玩家与敌人都用它，统一生命/格挡/受击结算。
## 玩家没有基础攻击力（攻击来自卡牌），敌人用 base_damage 每回合行动。
class_name Combatant
extends RefCounted

signal hp_changed(combatant: Combatant)
signal block_changed(combatant: Combatant)
signal status_changed(combatant: Combatant)

var display_name: String
var max_hp: int
var hp: int
var block: int = 0
var base_damage: int = 0
## M3：数据驱动意图序列（循环播放）；空数组时回退 base_damage 攻击
var intents: Array[Dictionary] = []
var intent_index: int = 0
## M4：力量。整场战斗叠加不清零，攻击结算时计入（玩家加在攻击卡上，敌人加在意图攻击上）
var strength: int = 0
## M4：信仰。玩家特殊资源（敌人不使用），用于奇迹机制与信仰系卡牌加成
var faith: int = 0
## M7：腐化。整局概念（不是战斗内叠加资源）：由 RunState 在开局时写入固定值，
## 腐化卡按该固定值缩放伤害（如「深渊凝视」8 + 1×腐化）
var corruption: int = 0
## M4：中毒 / 燃烧。回合开始结算伤害后递减；层数叠加不清零
var poison: int = 0
var burn: int = 0
## M4 扩展：虚弱 / 易伤（次数制）。攻击结算时触发并消耗：
##   虚弱   —— 拥有者发起的攻击伤害减半
##   易伤   —— 拥有者受到的攻击伤害 +50%
## 次数制让玩家可以"对着敌人下回合意图精准上状态"，直接参与决策
var weak: int = 0
var vulnerable: int = 0
## 本回合临时吸血百分比（0-100）：由「血契献祭」等卡提供，
## 玩家本回合打出的所有伤害牌按此比例吸血；新回合开始清零
var temp_lifesteal: int = 0
## M9：撕裂。玩家专属风险资源：每层使自身受到的伤害 +1，上限 MAX_WOUND（10）。
## 由高数值牌/自伤卡叠加，回复与转化卡清空变现（裂伤逆转/伤口缝合）
var wound: int = 0
## M9：狂战。下次治疗效果翻倍并消耗（血誓契约等卡提供）
var berserk: int = 0

const MAX_WOUND := 10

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
	# M9：撕裂放大自身受到的所有伤害（格挡先吸收，再扣生命）
	var total := amount + wound
	var absorbed := mini(block, total)
	block -= absorbed
	hp = maxi(0, hp - (total - absorbed))
	hp_changed.emit(self)
	block_changed.emit(self)
	return total - absorbed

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

## 叠加力量；状态变化必须发信号，否则 UI 不刷新（见 Bug 台账共性根因）
func gain_strength(amount: int) -> void:
	strength += amount
	status_changed.emit(self)

func gain_faith(amount: int) -> void:
	faith += amount
	status_changed.emit(self)

## 消耗信仰（如信仰壁垒转化），返回实际消耗量
func consume_faith(amount: int) -> int:
	var spent := mini(faith, amount)
	faith -= spent
	status_changed.emit(self)
	return spent

## 叠加持续状态（poison/burn 共用）；duration 是"再触发几个回合"
func add_status(status_name: String, duration: int) -> void:
	match status_name:
		"poison":
			poison += duration
		"burn":
			burn += duration
		"weak":
			weak += duration
		"vulnerable":
			vulnerable += duration
		_:
			push_warning("未知状态：%s" % status_name)
			return
	status_changed.emit(self)

## M9：叠加撕裂，上限 10 层
func add_wound(amount: int) -> void:
	wound = mini(MAX_WOUND, wound + amount)
	status_changed.emit(self)

## M9：清空撕裂（转化卡用），返回清空的层数
func clear_wound() -> int:
	var cleared := wound
	wound = 0
	status_changed.emit(self)
	return cleared

## M9：叠加狂战
func add_berserk(amount: int) -> void:
	berserk += amount
	status_changed.emit(self)

## M9：消耗狂战（回复翻倍触发后清零）
func consume_berserk() -> void:
	berserk = 0
	status_changed.emit(self)
