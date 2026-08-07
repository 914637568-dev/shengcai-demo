## 战斗控制器：纯逻辑状态机（PlayerTurn → EnemyTurn → Victory/Defeat）。
## 不依赖场景树与 Autoload，可在 headless 下完整模拟一局。
## M2：抽牌/弃牌/能量/格挡循环 + 单体出牌结算；
## M3：敌人意图序列；M4：状态系统（力量/信仰/中毒/燃烧/诅咒卡）。
class_name BattleController
extends RefCounted

signal card_played(card: CardData)
signal log_message(text: String)
signal state_changed(state: int)
signal hand_changed
signal player_changed
signal enemy_changed(enemy_index: int)
signal battle_finished(victory: bool)

enum State { PLAYER_TURN, ENEMY_TURN, VICTORY, DEFEAT }

const DEFAULT_MAX_ENERGY := 3
const DEFAULT_CARDS_PER_TURN := 5
## M4：状态伤害每回合固定值（设计文档：中毒 3 回合 ×3 伤，燃烧 3 回合 ×4 伤）
const POISON_DAMAGE_PER_TURN := 3
const BURN_DAMAGE_PER_TURN := 4

var player: Combatant
var enemies: Array[Combatant] = []
var deck: Deck
var state: int = State.PLAYER_TURN
var turn_number: int = 0
var energy: int = 0
var max_energy: int = DEFAULT_MAX_ENERGY
var cards_per_turn: int = DEFAULT_CARDS_PER_TURN

func _init(
	p_player: Combatant,
	p_enemies: Array[Combatant],
	starting_deck: Array[CardData],
	shuffle_deck: bool = true
) -> void:
	player = p_player
	enemies = p_enemies
	deck = Deck.new()
	deck.setup(starting_deck, shuffle_deck)
	_start_player_turn()

## 打出第 index 张手牌；返回是否成功（回合/能量/索引校验失败返回 false）
func play_card(hand_index: int) -> bool:
	if state != State.PLAYER_TURN:
		log_message.emit("现在不是玩家回合")
		return false
	if hand_index < 0 or hand_index >= deck.hand.size():
		return false

	var card: CardData = deck.hand[hand_index]
	if energy < card.cost:
		log_message.emit("能量不足：「%s」需要 %d 点" % [card.display_name, card.cost])
		return false

	energy -= card.cost

	var total_damage := 0
	if card.damage > 0:
		var target := _get_primary_enemy()
		if target != null:
			# M4：每段伤害 = 基础 + 力量 + 信仰加成（设计文档：力量=攻击卡伤害加成）
			var per_hit := card.damage + player.strength + card.damage_per_faith * player.faith
			# 歼灭射击：目标有易伤时伤害翻倍（不消耗易伤次数，卡牌自身效果）
			var doubled := false
			if card.double_damage_vs_vulnerable and target.vulnerable > 0:
				per_hit *= 2
				doubled = true
			# 多段攻击逐段结算，每段独立吃格挡
			for i in card.hits:
				var hit_damage := _apply_weak(per_hit, player)
				if not doubled:
					hit_damage = _apply_vulnerable(hit_damage, target)
				total_damage += target.take_damage(hit_damage)
			log_message.emit(
				"打出「%s」：对%s造成 %d 点伤害" % [card.display_name, target.display_name, total_damage]
			)
			enemy_changed.emit(enemies.find(target))
	if card.block > 0:
		# M4：信仰缩放格挡（如「玫瑰念珠」5 + 2×信仰）
		var block_gained := card.block + card.block_per_faith * player.faith
		player.gain_block(block_gained)
		log_message.emit("打出「%s」：获得 %d 点格挡" % [card.display_name, block_gained])
	for effect in card.effects:
		_apply_effect(card, effect)

	# 去向：消耗卡移出战斗，其余进弃牌堆
	if card.exhaust:
		deck.exhaust_from_hand(hand_index)
	else:
		deck.discard_card(hand_index)

	card_played.emit(card)
	hand_changed.emit()
	player_changed.emit()
	_check_player_defeat()
	if state != State.DEFEAT:
		_check_victory()
	return true

## 结束玩家回合：弃光手牌，进入敌人行动阶段
func end_player_turn() -> void:
	if state != State.PLAYER_TURN:
		return
	deck.discard_hand()
	hand_changed.emit()
	state = State.ENEMY_TURN
	state_changed.emit(state)
	_enemy_phase()

func _start_player_turn() -> void:
	turn_number += 1
	# M4：中毒/燃烧在拥有者回合开始结算（先于抽牌与行动）
	_tick_combatant_statuses(player)
	if player.is_dead():
		state = State.DEFEAT
		log_message.emit("战斗失败……")
		state_changed.emit(state)
		battle_finished.emit(false)
		return
	player.clear_block()
	energy = max_energy
	state = State.PLAYER_TURN
	deck.draw(cards_per_turn)
	# 新回合抽牌是手牌变化，必须通知 UI（否则第二回合起界面永远停在空手牌）
	hand_changed.emit()
	state_changed.emit(state)
	player_changed.emit()
	log_message.emit("第 %d 回合开始：手牌 %d 张，能量 %d 点" % [
		turn_number, deck.hand.size(), energy
	])

## 敌人阶段：每个存活敌人按当前意图行动，然后推进意图序列
func _enemy_phase() -> void:
	# M4：敌人状态在敌人行动前结算；状态伤害可能直接击杀
	for enemy in enemies:
		if enemy.is_dead():
			continue
		_tick_combatant_statuses(enemy)
	if _all_enemies_dead():
		_check_victory()
		return
	for enemy in enemies:
		if enemy.is_dead():
			continue
		_execute_enemy_intent(enemy)
	player_changed.emit()

	if player.is_dead():
		state = State.DEFEAT
		log_message.emit("战斗失败……")
		state_changed.emit(state)
		battle_finished.emit(false)
		return
	_start_player_turn()

func _execute_enemy_intent(enemy: Combatant) -> void:
	var intent := enemy.get_current_intent()
	if intent.is_empty():
		# 兼容旧数据：未配置意图序列时按基础攻击行动
		if enemy.base_damage > 0:
			var dealt := player.take_damage(enemy.base_damage + enemy.strength)
			log_message.emit("%s 攻击：对玩家造成 %d 点伤害" % [enemy.display_name, dealt])
		enemy.advance_intent()
		return

	var intent_type := str(intent.get("type", "attack"))
	var amount := int(intent.get("amount", 0))
	var intent_label := str(intent.get("label", intent_type))
	match intent_type:
		"attack":
			var damage := _apply_weak(amount + enemy.strength, enemy)
			damage = _apply_vulnerable(damage, player)
			var dealt := player.take_damage(damage)
			log_message.emit(
				"%s 使用「%s」：对玩家造成 %d 点伤害" % [enemy.display_name, intent_label, dealt]
			)
		"poison_attack":
			# M4：攻击并附加中毒；伤害同样吃力量加成
			var damage := _apply_weak(amount + enemy.strength, enemy)
			damage = _apply_vulnerable(damage, player)
			var dealt := player.take_damage(damage)
			var poison_amount := int(intent.get("poison", 0))
			player.add_status("poison", poison_amount)
			log_message.emit(
				"%s 使用「%s」：对玩家造成 %d 点伤害并施加 %d 层中毒" % [
					enemy.display_name, intent_label, dealt, poison_amount
				]
			)
		"vulnerable_attack":
			# M4 扩展：攻击并附加易伤——玩家下回合被攻击时受伤 +50%，形成"必须处理"的压力
			var damage := _apply_weak(amount + enemy.strength, enemy)
			damage = _apply_vulnerable(damage, player)
			var dealt := player.take_damage(damage)
			var vulnerable_amount := int(intent.get("vulnerable", 0))
			player.add_status("vulnerable", vulnerable_amount)
			log_message.emit(
				"%s 使用「%s」：对玩家造成 %d 点伤害并施加 %d 次易伤" % [
					enemy.display_name, intent_label, dealt, vulnerable_amount
				]
			)
		"weak_attack":
			# M4 扩展：攻击并附加虚弱——玩家接下来 2 次攻击伤害减半，逼玩家调整输出节奏
			var damage := _apply_weak(amount + enemy.strength, enemy)
			damage = _apply_vulnerable(damage, player)
			var dealt := player.take_damage(damage)
			var weak_amount := int(intent.get("weak", 0))
			player.add_status("weak", weak_amount)
			log_message.emit(
				"%s 使用「%s」：对玩家造成 %d 点伤害并施加 %d 次虚弱" % [
					enemy.display_name, intent_label, dealt, weak_amount
				]
			)
		"block":
			enemy.gain_block(amount)
			log_message.emit(
				"%s 使用「%s」：获得 %d 点格挡" % [enemy.display_name, intent_label, amount]
			)
		"charge":
			# 蓄力：本回合不动，下回合重击（amount 仅供 UI 提示下回合伤害）
			log_message.emit(
				"%s 使用「%s」：蓄力，下回合重击 %d 点" % [
					enemy.display_name, intent_label, amount
				]
			)
		"strength":
			# M4：力量与 attack_buff 统一为 strength（攻击加成整场叠加）
			enemy.gain_strength(amount)
			log_message.emit(
				"%s 使用「%s」：力量 +%d" % [enemy.display_name, intent_label, amount]
			)
		_:
			# 未知意图类型不崩局，留警告方便内容排查
			push_warning("敌人意图未实现：%s -> %s" % [enemy.display_name, intent_type])
	enemy.advance_intent()

func _check_victory() -> void:
	for enemy in enemies:
		if not enemy.is_dead():
			return
	state = State.VICTORY
	log_message.emit("战斗胜利！")
	state_changed.emit(state)
	battle_finished.emit(true)

## 出牌效果可能反噬玩家（如等离子射击自伤），需单独检查失败
func _check_player_defeat() -> void:
	if not player.is_dead() or state != State.PLAYER_TURN:
		return
	state = State.DEFEAT
	log_message.emit("战斗失败……")
	state_changed.emit(state)
	battle_finished.emit(false)

## 解析卡牌声明式效果；未实现的类型只告警，不影响整场战斗
func _apply_effect(card: CardData, effect: Dictionary) -> void:
	var effect_type := str(effect.get("type", ""))
	var amount := int(effect.get("amount", 0))
	match effect_type:
		"draw":
			deck.draw(amount)
			log_message.emit("「%s」：抽 %d 张牌" % [card.display_name, amount])
		"self_damage":
			player.take_damage(amount)
			log_message.emit("「%s」：自身受到 %d 点反噬伤害" % [card.display_name, amount])
		"heal":
			player.heal(amount)
			log_message.emit("「%s」：恢复 %d 点生命" % [card.display_name, amount])
		"gain_strength":
			player.gain_strength(amount)
			log_message.emit("「%s」：力量 +%d" % [card.display_name, amount])
		"gain_faith":
			player.gain_faith(amount)
			log_message.emit("「%s」：信仰 +%d" % [card.display_name, amount])
		"apply_poison", "apply_burn":
			# M4：单体状态卡只作用于当前主目标（多目标留到 M4 之后的扩展）
			var target := _get_primary_enemy()
			if target != null:
				var status_name := "poison" if effect_type == "apply_poison" else "burn"
				target.add_status(status_name, amount)
				log_message.emit("「%s」：对%s施加 %d 回合%s" % [
					card.display_name, target.display_name, amount,
					"中毒" if status_name == "poison" else "燃烧"
				])
				enemy_changed.emit(enemies.find(target))
		"faith_to_block":
			# M4：消耗全部信仰转化为格挡（1 : amount）
			var converted := player.consume_faith(player.faith) * amount
			player.gain_block(converted)
			log_message.emit("「%s」：消耗全部信仰，转化 %d 点格挡" % [card.display_name, converted])
		"apply_weak", "apply_vulnerable":
			# M4 扩展：对主目标施加虚弱/易伤（次数制，攻击结算时触发消耗）
			var target := _get_primary_enemy()
			if target != null:
				var status_name := "weak" if effect_type == "apply_weak" else "vulnerable"
				target.add_status(status_name, amount)
				log_message.emit("「%s」：对%s施加 %d 次%s" % [
					card.display_name, target.display_name, amount,
					"虚弱" if status_name == "weak" else "易伤"
				])
				enemy_changed.emit(enemies.find(target))
		_:
			push_warning("卡牌效果未实现：%s -> %s" % [card.id, effect_type])

## M4 扩展：虚弱——攻击方攻击伤害减半（向下取整），触发后消耗 1 次
func _apply_weak(damage: int, attacker: Combatant) -> int:
	if attacker.weak > 0:
		attacker.weak -= 1
		attacker.status_changed.emit(attacker)
		return floori(damage * 0.5)
	return damage

## M4 扩展：易伤——受击方受到攻击伤害 +50%（向下取整），触发后消耗 1 次
func _apply_vulnerable(damage: int, target: Combatant) -> int:
	if target.vulnerable > 0:
		target.vulnerable -= 1
		target.status_changed.emit(target)
		return floori(damage * 1.5)
	return damage

## M4：状态在拥有者回合开始结算——先扣血（无视格挡）再递减持续时间
func _tick_combatant_statuses(combatant: Combatant) -> void:
	var tick_damage := 0
	var tick_sources: Array[String] = []
	if combatant.poison > 0:
		tick_damage += POISON_DAMAGE_PER_TURN
		tick_sources.append("中毒")
		combatant.poison -= 1
	if combatant.burn > 0:
		tick_damage += BURN_DAMAGE_PER_TURN
		tick_sources.append("燃烧")
		combatant.burn -= 1
	if tick_damage > 0:
		combatant.status_changed.emit(combatant)
		_deal_unblockable_damage(combatant, tick_damage)
		log_message.emit(
			"%s 受到状态伤害 %d 点（%s）" % [
				combatant.display_name, tick_damage, " + ".join(tick_sources)
			]
		)

## 状态伤害无视格挡直接扣生命（中毒/燃烧是持续侵蚀，不消耗护甲）
func _deal_unblockable_damage(target: Combatant, amount: int) -> int:
	var lost := mini(amount, target.hp)
	target.hp = maxi(0, target.hp - amount)
	target.hp_changed.emit(target)
	return lost

func _all_enemies_dead() -> bool:
	for enemy in enemies:
		if not enemy.is_dead():
			return false
	return true

## M2 目标选择规则：单体卡自动打第一个存活敌人；M4 多目标时改为显式选择
func _get_primary_enemy() -> Combatant:
	for enemy in enemies:
		if not enemy.is_dead():
			return enemy
	return null
