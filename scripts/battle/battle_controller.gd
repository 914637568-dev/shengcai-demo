## 战斗控制器：纯逻辑状态机（PlayerTurn → EnemyTurn → Victory/Defeat）。
## 不依赖场景树与 Autoload，可在 headless 下完整模拟一局。
## M2 只实现：抽牌/弃牌/能量/格挡循环 + 单体出牌结算；
## 意图系统（M3）、多目标与状态（M4）在此扩展。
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
			# 多段攻击逐段结算，每段独立吃格挡
			for i in card.hits:
				total_damage += target.take_damage(card.damage)
			log_message.emit(
				"打出「%s」：对%s造成 %d 点伤害" % [card.display_name, target.display_name, total_damage]
			)
			enemy_changed.emit(enemies.find(target))
	if card.block > 0:
		player.gain_block(card.block)
		log_message.emit("打出「%s」：获得 %d 点格挡" % [card.display_name, card.block])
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
			var dealt := player.take_damage(enemy.base_damage)
			log_message.emit("%s 攻击：对玩家造成 %d 点伤害" % [enemy.display_name, dealt])
		enemy.advance_intent()
		return

	var intent_type := str(intent.get("type", "attack"))
	var amount := int(intent.get("amount", 0))
	var intent_label := str(intent.get("label", intent_type))
	match intent_type:
		"attack":
			var damage := amount + enemy.attack_buff
			var dealt := player.take_damage(damage)
			log_message.emit(
				"%s 使用「%s」：对玩家造成 %d 点伤害" % [enemy.display_name, intent_label, dealt]
			)
		"block":
			enemy.gain_block(amount)
			log_message.emit(
				"%s 使用「%s」：获得 %d 点格挡" % [enemy.display_name, intent_label, amount]
			)
		"attack_buff":
			enemy.attack_buff += amount
			log_message.emit(
				"%s 使用「%s」：攻击加成 +%d" % [enemy.display_name, intent_label, amount]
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
		_:
			push_warning("卡牌效果未实现：%s -> %s" % [card.id, effect_type])

## M2 目标选择规则：单体卡自动打第一个存活敌人；M4 多目标时改为显式选择
func _get_primary_enemy() -> Combatant:
	for enemy in enemies:
		if not enemy.is_dead():
			return enemy
	return null
