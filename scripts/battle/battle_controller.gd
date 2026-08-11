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
## M9：灵力溢散——本回合临时能量，打牌优先消耗，回合结束清零
var temp_energy: int = 0
## M10：本场临时腐化（腐化香炉献祭获得），只影响本场缩放，不写入整局
var corruption_bonus: int = 0
## M10：遗物列表（由战斗场景从 RunState 写入）
var relics: Array[String] = []
## M10：禁魔锁链——当前锁定的卡（跨回合保留，直到打出或解锁）
var locked_card: CardData = null
## M10：腐化香炉——本回合是否已献祭、本场已献祭次数
var sacrifice_used_this_turn: bool = false
var sacrifice_count: int = 0
## M10：腐化香炉本场献祭上限
const MAX_SACRIFICE := 5
## M8：条件效果用的目标状态快照（攻击结算前记录，易伤/虚弱会被本次攻击消耗）
var _last_target_status: Dictionary = {}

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
	# M10：禁魔锁链——打出锁定卡后锁定自然解除
	if card == locked_card:
		locked_card = null
	# M9：灵力溢散——临时能量优先消耗，不够再扣常规能量
	var temp_used := mini(card.cost, temp_energy)
	var energy_needed := card.cost - temp_used
	if energy < energy_needed:
		log_message.emit("能量不足：「%s」需要 %d 点" % [card.display_name, card.cost])
		return false

	temp_energy -= temp_used
	energy -= energy_needed

	# M9：血誓——按当前生命百分比支付代价（腐化越高支付越少）
	if card.hp_cost_percent > 0:
		var pay_pct := card.hp_cost_percent
		if card.hp_cost_percent_every > 0:
			pay_pct -= (_corruption() / card.hp_cost_percent_every) * card.hp_cost_percent_amount
		pay_pct = maxi(0, pay_pct)
		var pay := maxi(1, ceili(player.hp * pay_pct / 100.0))
		player.hp = maxi(0, player.hp - pay)
		player.hp_changed.emit(player)
		log_message.emit("「%s」：割舍 %d 点生命（%d%%）" % [card.display_name, pay, pay_pct])

	var total_damage := 0
	# M8：条件效果（对易伤/虚弱目标回能/抽牌等）在伤害结算前记录目标状态快照，
	# 因为本次攻击本身会消耗易伤/虚弱次数
	_last_target_status.clear()
	if card.damage > 0:
		var target := _get_primary_enemy()
		if target != null:
			_last_target_status = {
				"vulnerable": target.vulnerable > 0,
				"weak": target.weak > 0,
				"poison": target.poison > 0,
				"burn": target.burn > 0,
			}
			# M4/M7：每段伤害 = 基础 + 力量 + 信仰加成 + 腐化加成（力量/信仰/腐化均为攻击缩放资源）
			var per_hit := (
				card.damage
				+ player.strength
				+ card.damage_per_faith * player.faith
				+ card.damage_per_corruption * _corruption()
			)
			# M9：背水——低血时增伤（触发线随腐化放宽）
			if card.low_hp_damage_bonus > 0:
				var threshold := card.low_hp_threshold_base
				if card.low_hp_threshold_every > 0:
					threshold += (_corruption() / card.low_hp_threshold_every) * card.low_hp_threshold_amount
				if player.hp <= ceili(player.max_hp * threshold / 100.0):
					per_hit += card.low_hp_damage_bonus
			# M9：狂战——狂战状态下攻击段伤害加成（随腐化档位增强）
			if player.berserk > 0:
				for emp_effect in card.effects:
					if str(emp_effect.get("type", "")) == "berserk_empower":
						var empower := int(emp_effect.get("per_hit", 0))
						var emp_every := int(emp_effect.get("per_corruption_every", 0))
						if emp_every > 0:
							empower += (_corruption() / emp_every) * int(emp_effect.get("per_corruption_amount", 0))
						per_hit += empower
						break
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
	# M8：吸血——按本卡造成总伤害的百分比回复生命（如 50 = 回复一半）；
	# 卡牌自带吸血 + 本回合临时吸血（「血契献祭」等）叠加
	var lifesteal_total := card.lifesteal_percent + player.temp_lifesteal
	if lifesteal_total > 0 and total_damage > 0:
		var healed := floori(total_damage * lifesteal_total / 100.0)
		if healed > 0:
			player.heal(healed)
			log_message.emit("「%s」：吸血回复 %d 点生命" % [card.display_name, healed])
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
	# M10：禁魔锁链——锁定卡保留在手牌，其余正常弃牌
	deck.discard_hand(locked_card)
	hand_changed.emit()
	state = State.ENEMY_TURN
	state_changed.emit(state)
	_enemy_phase()

func _start_player_turn() -> void:
	turn_number += 1
	# 回合内临时吸血（血契献祭等）在新回合开始时清零
	player.temp_lifesteal = 0
	# M9：灵力溢散只在当前回合有效，回合开始清零
	temp_energy = 0
	# M10：腐化香炉——每回合重新获得 1 次献祭机会
	sacrifice_used_this_turn = false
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
	# M10：禁魔锁链——锁定期间每回合少摸 1 张
	var draw_count := cards_per_turn
	if locked_card != null:
		draw_count -= 1
	deck.draw(draw_count)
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
		"armor_break":
			# 破防处决：先击破玩家格挡再造成伤害，逼玩家不能纯龟缩防御
			player.clear_block()
			player_changed.emit()
			var break_damage := _apply_weak(amount + enemy.strength, enemy)
			break_damage = _apply_vulnerable(break_damage, player)
			var break_dealt := player.take_damage(break_damage)
			log_message.emit(
				"%s 使用「%s」：击破格挡，对玩家造成 %d 点伤害" % [
					enemy.display_name, intent_label, break_dealt
				]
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
			# M9：腐化增幅——每 N 点腐化额外回复
			var heal_amount := amount
			var heal_every := int(effect.get("per_corruption_every", 0))
			if heal_every > 0:
				heal_amount += (_corruption() / heal_every) * int(effect.get("per_corruption_amount", 0))
			var heal_total := _apply_heal(player, heal_amount)
			log_message.emit("「%s」：恢复 %d 点生命" % [card.display_name, heal_total])
		"gain_strength":
			# M9：腐化增幅——每 N 点腐化额外力量
			var strength_amount := amount
			var str_every := int(effect.get("per_corruption_every", 0))
			if str_every > 0:
				strength_amount += (_corruption() / str_every) * int(effect.get("per_corruption_amount", 0))
			player.gain_strength(strength_amount)
			log_message.emit("「%s」：力量 +%d" % [card.display_name, strength_amount])
		"gain_faith":
			player.gain_faith(amount)
			log_message.emit("「%s」：信仰 +%d" % [card.display_name, amount])
		"heal_per_faith":
			# 纯净流回复：按当前信仰值回复（不消耗信仰），信仰越高回得越多
			var heal_amount := player.faith * amount
			var heal_faith_total := _apply_heal(player, heal_amount)
			log_message.emit("「%s」：信仰 %d 化作 %d 点生命" % [card.display_name, player.faith, heal_faith_total])
		"temp_lifesteal":
			# 腐化流辅助：本回合内所有伤害牌获得额外吸血百分比（新回合清零）
			player.temp_lifesteal += amount
			log_message.emit("「%s」：本回合伤害牌获得 %d%% 吸血" % [card.display_name, amount])
		"gain_corruption":
			push_warning("腐化已改为整局概念（见 RunState.corruption），卡牌效果 gain_corruption 不再生效：%s" % card.id)
		"energy_cap_up":
			# M8：本场战斗能量上限 +1，并立即补充等量能量（卡牌打出即有即时收益）
			max_energy += amount
			energy += amount
			log_message.emit("「%s」：能量上限 +%d，回复 %d 点能量" % [card.display_name, amount, amount])
		"target_status_reward":
			# M8：目标带指定状态时触发奖励（回能/抽牌/加力量/回血）
			var status := str(effect.get("status", ""))
			if _last_target_status.get(status, false):
				var energy_gain := int(effect.get("energy", 0))
				if energy_gain > 0:
					energy += energy_gain
					log_message.emit("「%s」：目标带%s，回复 %d 点能量" % [
						card.display_name, _status_label(status), energy_gain,
					])
				var draw_amount := int(effect.get("draw", 0))
				if draw_amount > 0:
					deck.draw(draw_amount)
					log_message.emit("「%s」：目标带%s，抽 %d 张牌" % [
						card.display_name, _status_label(status), draw_amount,
					])
				var strength_gain := int(effect.get("gain_strength", 0))
				if strength_gain > 0:
					player.gain_strength(strength_gain)
					log_message.emit("「%s」：目标带%s，力量 +%d" % [
						card.display_name, _status_label(status), strength_gain,
					])
				var heal_amount := int(effect.get("heal", 0))
				if heal_amount > 0:
					_apply_heal(player, heal_amount)
					log_message.emit("「%s」：目标带%s，回复 %d 点生命" % [
						card.display_name, _status_label(status), heal_amount,
					])
				var bonus_damage := int(effect.get("bonus_damage", 0))
				if bonus_damage > 0:
					var status_target := _get_primary_enemy()
					if status_target != null:
						var bonus_dealt := status_target.take_damage(bonus_damage)
						log_message.emit("「%s」：目标带%s，额外造成 %d 点伤害" % [
							card.display_name, _status_label(status), bonus_dealt,
						])
						enemy_changed.emit(enemies.find(status_target))
			else:
				log_message.emit("「%s」：目标不带%s，条件未触发" % [
					card.display_name, _status_label(status),
				])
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
		"gain_temp_energy":
			# M9：灵力溢散——本回合临时能量，回合结束清零
			temp_energy += amount
			log_message.emit("「%s」：灵力溢散 %d（本回合可用）" % [card.display_name, amount])
		"gain_berserk":
			# M9：狂战——下次回复效果翻倍
			player.add_berserk(amount)
			log_message.emit("「%s」：获得狂战（下次回复翻倍）" % card.display_name)
		"gain_wound":
			# M9：撕裂——风险代价，随腐化减免层数
			var wound_amount := amount
			var red_every := int(effect.get("reduction_every", 0))
			if red_every > 0:
				wound_amount -= (_corruption() / red_every) * int(effect.get("reduction_amount", 0))
			wound_amount = maxi(int(effect.get("min", 0)), wound_amount)
			player.add_wound(wound_amount)
			log_message.emit("「%s」：撕裂 +%d（每层使受伤 +1）" % [card.display_name, wound_amount])
		"wound_to_strength":
			# M9：裂伤逆转——撕裂全部化为力量，腐化越高额外越多
			var wts_bonus := 0
			var wts_every := int(effect.get("bonus_every", 0))
			if wts_every > 0:
				wts_bonus = (_corruption() / wts_every) * int(effect.get("bonus_amount", 0))
			var wts_gain := player.wound * int(effect.get("rate", 1)) + wts_bonus
			player.clear_wound()
			player.gain_strength(wts_gain)
			log_message.emit("「%s」：撕裂化作 %d 点力量" % [card.display_name, wts_gain])
		"wound_to_block_heal":
			# M9：伤口缝合——撕裂化为格挡与生命，腐化越高额外越多
			var wtb_bonus := 0
			var wtb_every := int(effect.get("bonus_every", 0))
			if wtb_every > 0:
				wtb_bonus = (_corruption() / wtb_every) * int(effect.get("bonus_amount", 0))
			var wtb_block := player.wound * int(effect.get("block_rate", 1)) + wtb_bonus
			var wtb_heal := player.wound * int(effect.get("heal_rate", 1)) + wtb_bonus
			player.clear_wound()
			player.gain_block(wtb_block)
			_apply_heal(player, wtb_heal)
			log_message.emit("「%s」：撕裂化作 %d 格挡与 %d 生命" % [card.display_name, wtb_block, wtb_heal])
		"full_hp_bonus":
			# M9：满血回馈——回复到满血后获得力量与临时能量
			if player.hp >= player.max_hp:
				var fhb_strength := int(effect.get("strength", 0))
				if fhb_strength > 0:
					player.gain_strength(fhb_strength)
				var fhb_temp := int(effect.get("temp_energy", 0))
				if fhb_temp > 0:
					temp_energy += fhb_temp
				log_message.emit("「%s」：满血回馈——力量 +%d，灵力溢散 %d" % [card.display_name, fhb_strength, fhb_temp])
			else:
				log_message.emit("「%s」：生命未满，满血回馈未触发" % card.display_name)
		"low_hp_reward":
			# M9：背水奖励——生命低于触发线时回能（触发线随腐化放宽）
			var lhr_threshold := int(effect.get("threshold_base", 0))
			var lhr_every := int(effect.get("threshold_every", 0))
			if lhr_every > 0:
				lhr_threshold += (_corruption() / lhr_every) * int(effect.get("threshold_amount", 0))
			if player.hp <= ceili(player.max_hp * lhr_threshold / 100.0):
				var lhr_energy := int(effect.get("energy", 0))
				if lhr_energy > 0:
					energy += lhr_energy
					log_message.emit("「%s」：背水——回复 %d 点能量" % [card.display_name, lhr_energy])
			else:
				log_message.emit("「%s」：未进入背水，条件未触发" % card.display_name)
		"berserk_empower":
			# M9：狂战段加成已在 play_card 伤害结算中应用，这里仅占位避免未知效果告警
			pass
		_:
			push_warning("卡牌效果未实现：%s -> %s" % [card.id, effect_type])

## M9：治疗统一入口——狂战状态下回复翻倍并消耗狂战
func _apply_heal(target: Combatant, amount: int) -> int:
	var actual := amount
	if target.berserk > 0:
		actual *= 2
		target.consume_berserk()
	target.heal(actual)
	return actual

## M10：腐化缩放统一入口——整局腐化 + 本场临时腐化（腐化香炉）
func _corruption() -> int:
	return player.corruption + corruption_bonus

## 判断是否持有某遗物（由战斗场景从 RunState 写入 relics）
func has_relic(relic_id: String) -> bool:
	return relics.has(relic_id)

## M10：禁魔锁链——锁定/解锁/换锁手牌中一张卡
func toggle_lock_card(hand_index: int) -> bool:
	if not has_relic("mana_lock_chain"):
		log_message.emit("没有「禁魔锁链」，无法锁定手牌")
		return false
	if state != State.PLAYER_TURN:
		log_message.emit("现在不是玩家回合")
		return false
	if hand_index < 0 or hand_index >= deck.hand.size():
		return false
	var card: CardData = deck.hand[hand_index]
	if locked_card == card:
		locked_card = null
		log_message.emit("「禁魔锁链」：解锁「%s」，下回合恢复抽 5 张" % card.display_name)
	elif locked_card == null:
		locked_card = card
		log_message.emit("「禁魔锁链」：锁定「%s」——回合结束保留，锁定期间每回合少摸 1 张" % card.display_name)
	else:
		log_message.emit("「禁魔锁链」：解锁「%s」，改为锁定「%s」" % [locked_card.display_name, card.display_name])
		locked_card = card
	hand_changed.emit()
	return true

## M10：腐化香炉——献祭手牌中一张卡，本场腐化 +1（每回合 1 次，上限 +5）
func sacrifice_card(hand_index: int) -> bool:
	if not has_relic("corruption_incense"):
		log_message.emit("没有「腐化香炉」，无法献祭手牌")
		return false
	if state != State.PLAYER_TURN:
		log_message.emit("现在不是玩家回合")
		return false
	if sacrifice_used_this_turn:
		log_message.emit("「腐化香炉」：本回合已献祭过")
		return false
	if sacrifice_count >= MAX_SACRIFICE:
		log_message.emit("「腐化香炉」：本场腐化已达上限（+%d）" % MAX_SACRIFICE)
		return false
	if hand_index < 0 or hand_index >= deck.hand.size():
		return false
	var card: CardData = deck.hand[hand_index]
	deck.remove_from_hand(hand_index)
	corruption_bonus += 1
	sacrifice_count += 1
	sacrifice_used_this_turn = true
	log_message.emit("「腐化香炉」：献祭「%s」，本场腐化 +1（当前 +%d）" % [card.display_name, corruption_bonus])
	hand_changed.emit()
	player_changed.emit()
	return true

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

## M8：状态英文键 → 中文显示名（条件效果日志用）
static func _status_label(status: String) -> String:
	match status:
		"vulnerable":
			return "易伤"
		"weak":
			return "虚弱"
		"poison":
			return "中毒"
		"burn":
			return "燃烧"
	return status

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
