## 战斗循环冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_battle_loop.gd
## 覆盖 M2 验收：抽牌/弃牌/能量/格挡循环、出牌结算、回合流转、胜负判定。
extends SceneTree

const CardLoader := preload("res://scripts/data/card_loader.gd")
const CardDataScript := preload("res://scripts/cards/card_data.gd")
const EnemyLoader := preload("res://scripts/data/enemy_loader.gd")
const Combatant := preload("res://scripts/battle/combatant.gd")
const Deck := preload("res://scripts/battle/deck.gd")
const BattleController := preload("res://scripts/battle/battle_controller.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== 战斗循环测试 ==")
	_test_full_battle_loop()
	_test_out_of_turn_play_rejected()
	_test_deck_reshuffle()
	_test_defeat()
	_test_multi_hit_and_draw()
	_test_heal_and_self_damage()
	_test_heal_per_faith()
	_test_temp_lifesteal()
	_test_exhaust()
	_test_enemy_intents()
	_test_strength_and_faith()
	_test_faith_bulwark()
	_test_poison_and_burn()
	_test_poison_ignores_block()
	_test_player_poison_from_enemy()
	_test_curse_card()
	_test_weak_reduces_enemy_attack()
	_test_vulnerable_increases_player_damage()
	_test_charge_intent_no_attack()
	_test_annihilate_double_damage()
	_test_weak_attack_weakens_player()
	_test_boss_enemy_data()
	_test_corruption_fixed_and_rewards()
	_test_multi_enemy_victory()
	if _failures == 0:
		print("== 全部测试通过 ==")
		quit(0)
	else:
		printerr("== %d 项测试失败 ==" % _failures)
		quit(1)

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  [通过] %s" % message)
	else:
		_failures += 1
		printerr("  [失败] %s" % message)

## 固定顺序卡组（不洗牌）：爆矢枪、防御性射击、战术规避 ×2
## 起手 5 张 = 爆矢枪、防御性射击、战术规避、爆矢枪、防御性射击
func _build_battle() -> BattleController:
	var player := Combatant.new("调查官", 80)
	# 测试专用敌人固定 20 HP：机制测试与内容数据解耦。
	# 真实敌人血量在 data/enemies/*.json 里调，不影响规则测试。
	var enemy := Combatant.new("虚潮信徒", 20, 6)
	var deck_cards: Array[CardData] = []
	for card_id in [
		"volley_shot", "defensive_shot", "tactical_dodge",
		"volley_shot", "defensive_shot", "tactical_dodge",
	]:
		deck_cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	return BattleController.new(player, [enemy], deck_cards, false)

func _find_attack_index(ctrl: BattleController) -> int:
	for i in ctrl.deck.hand.size():
		if ctrl.deck.hand[i].damage > 0:
			return i
	return -1

func _find_card_index(ctrl: BattleController, damage: int, block: int) -> int:
	for i in ctrl.deck.hand.size():
		var card: CardData = ctrl.deck.hand[i]
		if card.damage == damage and card.block == block:
			return i
	return -1

func _find_card_by_type(ctrl: BattleController, card_type: String) -> int:
	for i in ctrl.deck.hand.size():
		if ctrl.deck.hand[i].type == card_type:
			return i
	return -1

func _find_card_by_id(ctrl: BattleController, card_id: String) -> int:
	for i in ctrl.deck.hand.size():
		if ctrl.deck.hand[i].id == card_id:
			return i
	return -1

func _test_full_battle_loop() -> void:
	print("-- 完整战斗循环（回合 1 防御+攻击 → 敌人行动 → 回合 2 击杀）")
	var ctrl := _build_battle()
	_expect(ctrl.state == ctrl.State.PLAYER_TURN, "开局为玩家回合")
	_expect(ctrl.turn_number == 1, "当前第 1 回合")
	_expect(ctrl.energy == 3, "初始能量 3 点")
	_expect(ctrl.deck.hand.size() == 5, "起手抽 5 张")

	var dodge := _find_card_index(ctrl, 0, 6)
	_expect(dodge >= 0, "起手有防御卡（战术规避）")
	_expect(ctrl.play_card(dodge), "打出战术规避（1 费）")
	_expect(ctrl.player.block == 6, "获得 6 格挡")

	var shot := _find_card_index(ctrl, 8, 0)
	_expect(shot >= 0, "起手有爆矢枪")
	_expect(ctrl.play_card(shot), "打出爆矢枪（1 费）")
	_expect(ctrl.enemies[0].hp == 12, "敌人 20 → 12")

	var expensive := _find_card_index(ctrl, 6, 6)
	_expect(expensive >= 0 and not ctrl.play_card(expensive), "能量不足时拒绝出牌")

	# end_player_turn 同步结算敌人阶段，返回时已进入第 2 回合
	ctrl.end_player_turn()
	_expect(ctrl.player.hp == 80, "6 格挡挡下敌人 6 点伤害，HP 不变")
	_expect(ctrl.state == ctrl.State.PLAYER_TURN, "敌人行动后回到玩家回合")
	_expect(ctrl.turn_number == 2, "进入第 2 回合")
	_expect(ctrl.energy == 3, "能量恢复 3 点")
	_expect(ctrl.player.block == 0, "新回合开始格挡清零")
	_expect(ctrl.deck.hand.size() == 5, "第 2 回合抽 5 张")

	# 第 2 回合连续输出：12 HP 需要两张攻击卡（8+8 或 8+6 或 6+6）
	var kill_index := _find_attack_index(ctrl)
	_expect(kill_index >= 0, "第 2 回合手牌有攻击卡")
	while kill_index >= 0 and not ctrl.enemies[0].is_dead():
		# 先取引用再打出：出牌后手牌索引会变，消息不能再按旧索引取卡
		var card := ctrl.deck.hand[kill_index]
		_expect(ctrl.play_card(kill_index), "打出攻击卡（%d 伤）" % card.damage)
		kill_index = _find_attack_index(ctrl)
	_expect(ctrl.enemies[0].is_dead(), "敌人 HP 归零")
	_expect(ctrl.state == ctrl.State.VICTORY, "战斗进入胜利状态")

func _test_out_of_turn_play_rejected() -> void:
	print("-- 非玩家回合禁止出牌")
	var ctrl := _build_battle()
	ctrl.state = ctrl.State.ENEMY_TURN
	_expect(not ctrl.play_card(0), "敌人回合出牌被拒绝")

func _test_deck_reshuffle() -> void:
	print("-- 抽牌堆耗尽自动洗回弃牌堆")
	var deck := Deck.new()
	var cards: Array[CardData] = []
	for i in 6:
		cards.append(CardLoader.load_from_file("res://data/cards/volley_shot.json"))
	deck.setup(cards, false)
	deck.draw(5)
	_expect(deck.draw_pile.size() == 1 and deck.hand.size() == 5, "第一轮抽 5 张")
	deck.discard_hand()
	deck.draw(3)
	_expect(deck.hand.size() == 3, "弃牌堆洗回后补齐 3 张")
	_expect(deck.draw_pile.size() == 3, "洗回后抽牌堆剩余 3 张")

func _test_defeat() -> void:
	print("-- 玩家阵亡判定")
	var player := Combatant.new("调查官", 3)
	var enemy_data := EnemyLoader.load_from_file("res://data/enemies/void_cultist.json")
	var enemy := Combatant.new(enemy_data.display_name, enemy_data.max_hp, enemy_data.base_damage)
	var cards: Array[CardData] = [CardLoader.load_from_file("res://data/cards/tactical_dodge.json")]
	var ctrl := BattleController.new(player, [enemy], cards, false)
	ctrl.end_player_turn()
	_expect(ctrl.state == ctrl.State.DEFEAT, "战斗进入失败状态")
	_expect(player.is_dead(), "玩家 HP 归零")

func _test_multi_hit_and_draw() -> void:
	print("-- 多段攻击与抽牌效果")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 20, 6)
	var cards: Array[CardData] = []
	for card_id in [
		"chain_fang", "mind_scan",
		"volley_shot", "volley_shot", "volley_shot", "volley_shot",
	]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)
	# 起手 5 张（pop_back 抽取），牌库只剩链齿狂斩
	_expect(ctrl.deck.hand.size() == 5, "起手抽 5 张")
	var scan_idx := _find_card_index(ctrl, 0, 0)
	_expect(scan_idx >= 0, "念力感应上手")
	_expect(ctrl.play_card(scan_idx), "打出念力感应（0 费抽 3）")
	_expect(ctrl.deck.hand.size() == 5, "抽牌堆只剩 1 张时实际只补 1 张")
	var fang_idx := _find_card_index(ctrl, 5, 0)
	_expect(fang_idx >= 0, "链齿狂斩被抽上手")
	_expect(ctrl.play_card(fang_idx), "打出链齿狂斩（5×2）")
	_expect(enemy.hp == 10, "敌人 20 → 10（两段各 5 点伤害）")

func _test_heal_and_self_damage() -> void:
	print("-- 回血与自伤效果")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 20, 6)
	var cards: Array[CardData] = []
	for card_id in [
		"volley_shot", "field_first_aid", "chaos_blade",
		"volley_shot", "volley_shot", "volley_shot",
	]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)
	var plasma_idx := _find_card_index(ctrl, 16, 0)
	_expect(plasma_idx >= 0, "混沌之刃上手")
	_expect(ctrl.play_card(plasma_idx), "打出混沌之刃（2 费）")
	_expect(enemy.hp == 4, "敌人 20 → 4")
	_expect(player.hp == 76, "玩家 80 → 76（自伤 4 点）")
	var heal_idx := _find_card_index(ctrl, 0, 0)
	_expect(heal_idx >= 0, "战场急救上手")
	_expect(ctrl.play_card(heal_idx), "打出战场急救（1 费）")
	_expect(player.hp == 80, "恢复 8 点生命，回到上限")

func _test_heal_per_faith() -> void:
	print("-- 信仰回血：圣愈之光按信仰值回复（不消耗信仰）")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 20, 6)
	var cards: Array[CardData] = []
	for card_id in ["holy_light_heal", "volley_shot"]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)
	player.hp = 60
	player.faith = 5
	var heal_idx := _find_card_by_id(ctrl, "holy_light_heal")
	_expect(heal_idx >= 0, "圣愈之光上手")
	_expect(ctrl.play_card(heal_idx), "打出圣愈之光（1 费）")
	_expect(player.hp == 70, "60 + 2×5 信仰 = 70（实际 %d）" % player.hp)
	_expect(player.faith == 5, "信仰未被消耗")

func _test_temp_lifesteal() -> void:
	print("-- 血契献祭：本回合伤害牌吸血 30%")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 50, 6)
	var cards: Array[CardData] = []
	for card_id in ["blood_offering", "volley_shot", "volley_shot", "volley_shot", "volley_shot"]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)
	player.hp = 70
	var offering_idx := _find_card_by_id(ctrl, "blood_offering")
	_expect(ctrl.play_card(offering_idx), "打出血契献祭（0 费）")
	_expect(player.hp == 67, "自伤 3 点（70 → 67）")
	_expect(player.temp_lifesteal == 30, "获得 30% 本回合吸血")
	var attack_idx := _find_card_by_id(ctrl, "volley_shot")
	var before := player.hp
	ctrl.play_card(attack_idx)
	_expect(enemy.hp == 42, "爆矢枪 8 伤（50 → 42）")
	_expect(player.hp == before + 2, "8 伤吸血 2 点（%d → %d）" % [before, player.hp])

func _test_exhaust() -> void:
	print("-- 消耗卡去向")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 20, 6)
	var exhaust_card := CardDataScript.new()
	exhaust_card.id = "test_exhaust"
	exhaust_card.display_name = "测试消耗"
	exhaust_card.cost = 0
	exhaust_card.damage = 3
	exhaust_card.exhaust = true
	var filler := CardLoader.load_from_file("res://data/cards/volley_shot.json")
	var ctrl := BattleController.new(player, [enemy], [exhaust_card, filler], false)
	_expect(ctrl.deck.hand.size() == 2, "起手 2 张")
	var ex_idx := _find_card_index(ctrl, 3, 0)
	_expect(ex_idx >= 0, "消耗卡上手")
	_expect(ctrl.play_card(ex_idx), "打出消耗卡")
	_expect(enemy.hp == 17, "敌人 20 → 17")
	_expect(ctrl.deck.exhausted.size() == 1, "消耗卡进入消耗堆")
	_expect(ctrl.deck.discard_pile.is_empty(), "消耗卡不进弃牌堆")

func _test_enemy_intents() -> void:
	print("-- 敌人意图序列（数据驱动 + 玩家预判）")
	var enemy_data := EnemyLoader.load_from_file("res://data/enemies/void_cultist.json")
	_expect(enemy_data != null and enemy_data.intents.size() == 5, "虚潮信徒配置 5 步意图序列（含蓄力重击）")

	var player := Combatant.new("调查官", 80)
	var intents: Array[Dictionary] = [
		{"type": "attack", "amount": 6, "label": "测试射击"},
		{"type": "block", "amount": 8, "label": "测试祈祷"},
		{"type": "strength", "amount": 3, "label": "测试狂暴"},
		{"type": "attack", "amount": 10, "label": "测试重击"},
	]
	var enemy := Combatant.new("测试敌人", 60, 0, intents)
	var cards: Array[CardData] = [CardLoader.load_from_file("res://data/cards/tactical_dodge.json")]
	var ctrl := BattleController.new(player, [enemy], cards, false)

	# 玩家回合可见意图 = 预判
	_expect(enemy.get_current_intent().get("label", "") == "测试射击", "第 1 回合预判为攻击")
	ctrl.end_player_turn()
	_expect(player.hp == 74, "回合 1：敌人攻击 6，玩家 80 → 74")
	_expect(enemy.get_current_intent().get("label", "") == "测试祈祷", "第 2 回合预判为防御")

	ctrl.end_player_turn()
	_expect(enemy.block == 8, "回合 2：敌人获得 8 格挡")
	_expect(player.hp == 74, "回合 2：玩家未受伤")
	_expect(enemy.get_current_intent().get("label", "") == "测试狂暴", "第 3 回合预判为强化")

	ctrl.end_player_turn()
	_expect(enemy.strength == 3, "回合 3：敌人力量 +3")
	_expect(enemy.get_current_intent().get("label", "") == "测试重击", "第 4 回合预判为重击")

	ctrl.end_player_turn()
	_expect(player.hp == 61, "回合 4：重击 10 + 加成 3 = 13，玩家 74 → 61")
	_expect(enemy.get_current_intent().get("label", "") == "测试射击", "意图序列循环回起点")

func _test_strength_and_faith() -> void:
	print("-- 玩家力量与信仰（战斗怒吼 / 信仰之盾 / 信仰之刃 / 玫瑰念珠）")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 20, 6)
	var cards: Array[CardData] = []
	# 恰好 5 张：第一轮全部上手，打完弃光后第二轮整副洗回，断言不依赖抽牌顺序
	for card_id in ["volley_shot", "battle_roar", "faith_blade", "faith_shield", "rose_beads"]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)

	var roar_idx := _find_card_by_type(ctrl, "skill")
	_expect(roar_idx >= 0, "战斗怒吼上手")
	_expect(ctrl.play_card(roar_idx), "打出战斗怒吼（1 费）")
	_expect(player.strength == 2, "力量 +2")

	var blade_idx := _find_card_index(ctrl, 8, 0)
	_expect(blade_idx >= 0, "信仰之刃上手")
	_expect(ctrl.play_card(blade_idx), "打出信仰之刃（2 费，无信仰时 8 伤）")
	_expect(enemy.hp == 10, "敌人 20 → 10（8 伤 + 2 力量）")

	ctrl.end_player_turn()
	_expect(player.hp == 74, "回合 1 敌人攻击 6，玩家无格挡，80 → 74")

	var shield_idx := _find_card_index(ctrl, 0, 10)
	_expect(shield_idx >= 0, "第 2 回合信仰之盾上手")
	_expect(ctrl.play_card(shield_idx), "打出信仰之盾（2 费）")
	_expect(player.faith == 1, "信仰 +1")
	_expect(player.block == 10, "获得 10 格挡")

	var beads_idx := _find_card_index(ctrl, 0, 5)
	_expect(beads_idx >= 0, "玫瑰念珠上手")
	_expect(ctrl.play_card(beads_idx), "打出玫瑰念珠（1 费，信仰 1）")
	_expect(player.block == 17, "格挡 10 + (5 + 2×1) = 17")

	ctrl.end_player_turn()
	_expect(player.hp == 74, "回合 2 敌人攻击 6 被 17 格挡完全吸收")

	var blade2_idx := _find_card_index(ctrl, 8, 0)
	_expect(blade2_idx >= 0, "第 3 回合信仰之刃上手")
	_expect(ctrl.play_card(blade2_idx), "打出信仰之刃（信仰 1 时 8 + 3 + 2 力量 = 13 伤）")
	_expect(enemy.is_dead(), "敌人 HP 归零")
	_expect(ctrl.state == ctrl.State.VICTORY, "战斗胜利")
	_expect(player.faith == 1, "信仰是持续资源，出牌后不消失")

func _test_faith_bulwark() -> void:
	print("-- 信仰壁垒：消耗全部信仰转化格挡")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 20, 6)
	var cards: Array[CardData] = []
	# 恰好 5 张：第二轮洗回后信仰壁垒必然上手
	for card_id in ["volley_shot", "volley_shot", "volley_shot", "faith_bulwark", "faith_shield"]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)

	var shield_idx := _find_card_index(ctrl, 0, 10)
	_expect(shield_idx >= 0, "信仰之盾上手")
	_expect(ctrl.play_card(shield_idx), "打出信仰之盾（2 费）")
	_expect(player.faith == 1 and player.block == 10, "信仰 1，格挡 10")

	ctrl.end_player_turn()
	_expect(player.hp == 80, "10 格挡挡下敌人 6 点攻击")

	var bulwark_idx := _find_card_by_id(ctrl, "faith_bulwark")
	_expect(bulwark_idx >= 0, "第 2 回合信仰壁垒上手")
	_expect(ctrl.play_card(bulwark_idx), "打出信仰壁垒（3 费，1 信仰 × 3 = 3 格挡）")
	_expect(player.block == 3, "新回合格挡清零，壁垒转化 3 点")
	_expect(player.faith == 0, "信仰被全部消耗")

func _test_poison_and_burn() -> void:
	print("-- 中毒/燃烧：回合开始结算、持续递减、状态伤害致死")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 15, 6)
	var cards: Array[CardData] = []
	# 恰好 5 张：第二轮洗回后毒气弹必然上手
	for card_id in ["gas_grenade", "dragon_breath", "volley_shot", "volley_shot", "volley_shot"]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)

	var breath_idx := _find_card_index(ctrl, 4, 0)
	_expect(breath_idx >= 0, "龙息火焰上手")
	_expect(ctrl.play_card(breath_idx), "打出龙息火焰（2 费）")
	_expect(enemy.hp == 11, "敌人 15 → 11")
	_expect(enemy.burn == 3, "燃烧 3 回合")

	ctrl.end_player_turn()
	_expect(enemy.hp == 7, "敌人回合开始燃烧结算：11 → 7")
	_expect(enemy.burn == 2, "燃烧剩余 2 回合")
	_expect(player.hp == 74, "敌人随后攻击 6，玩家 80 → 74")

	var grenade_idx := _find_card_by_id(ctrl, "gas_grenade")
	_expect(grenade_idx >= 0, "第 2 回合毒气弹上手")
	_expect(ctrl.play_card(grenade_idx), "打出毒气弹（2 费）")
	_expect(enemy.hp == 3 and enemy.poison == 3, "敌人 7 → 3，中毒 3 回合")

	ctrl.end_player_turn()
	_expect(enemy.is_dead(), "中毒 3 + 燃烧 4 = 7 伤害击杀敌人")
	_expect(ctrl.state == ctrl.State.VICTORY, "状态伤害击杀触发胜利")

func _test_poison_ignores_block() -> void:
	print("-- 中毒伤害无视格挡")
	var player := Combatant.new("调查官", 80)
	var intents: Array[Dictionary] = [
		{"type": "block", "amount": 8, "label": "测试防御"},
		{"type": "attack", "amount": 4, "label": "测试攻击"},
	]
	var enemy := Combatant.new("测试敌人", 20, 0, intents)
	var cards: Array[CardData] = [CardLoader.load_from_file("res://data/cards/gas_grenade.json")]
	var ctrl := BattleController.new(player, [enemy], cards, false)

	ctrl.end_player_turn()
	_expect(enemy.block == 8, "第 1 回合敌人获得 8 格挡")

	ctrl.play_card(0)
	_expect(enemy.hp == 20, "毒气弹 4 点伤害被 8 格挡完全吸收")
	_expect(enemy.block == 4, "格挡 8 → 4")

	ctrl.end_player_turn()
	_expect(enemy.hp == 17, "中毒 3 点无视 4 格挡直接扣血，20 → 17")
	_expect(enemy.block == 4, "格挡未被状态伤害消耗")

func _test_player_poison_from_enemy() -> void:
	print("-- 敌人毒刃意图：攻击附加中毒，玩家回合开始结算")
	var enemy_data := EnemyLoader.load_from_file("res://data/enemies/poison_blade_hunter.json")
	_expect(enemy_data != null and enemy_data.intents.size() == 6, "暗渊猎手配置 6 步意图序列（含易伤攻击）")
	if enemy_data == null:
		return

	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new(
		enemy_data.display_name, enemy_data.max_hp, enemy_data.base_damage, enemy_data.intents
	)
	var cards: Array[CardData] = [CardLoader.load_from_file("res://data/cards/tactical_dodge.json")]
	var ctrl := BattleController.new(player, [enemy], cards, false)

	ctrl.end_player_turn()
	_expect(player.hp == 75, "回合 1：毒刃突刺 5 伤，80 → 75")
	_expect(enemy.get_current_intent().get("label", "") == "淬毒刀刃", "第 2 回合预判为淬毒刀刃")

	# end_player_turn 同步结算：敌人行动 + 玩家新回合开始（中毒先结算）一次跑完
	ctrl.end_player_turn()
	_expect(player.hp == 68, "回合 3 开始：中毒 3 伤，71 → 68")
	_expect(player.poison == 2, "中毒剩余 2 回合")

func _test_curse_card() -> void:
	print("-- 诅咒卡：可打出但无任何效果，占用抽牌与手牌")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 20, 6)
	var cards: Array[CardData] = []
	for card_id in ["void_whisper", "volley_shot"]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)

	var curse_idx := _find_card_by_type(ctrl, "curse")
	_expect(curse_idx >= 0, "虚潮低语上手")
	_expect(ctrl.play_card(curse_idx), "诅咒卡可打出（0 费）")
	_expect(enemy.hp == 20, "诅咒卡不造成伤害")
	_expect(player.block == 0 and player.strength == 0 and player.faith == 0, "诅咒卡不产生任何状态")
	_expect(ctrl.deck.discard_pile.size() == 1, "诅咒卡进入弃牌堆")

func _test_weak_reduces_enemy_attack() -> void:
	print("-- 虚弱：敌人攻击减半（意图决策：看到重击先上威吓）")
	var player := Combatant.new("调查官", 80)
	var intents: Array[Dictionary] = [{"type": "attack", "amount": 6, "label": "测试攻击"}]
	var enemy := Combatant.new("测试敌人", 60, 0, intents)
	var cards: Array[CardData] = [CardLoader.load_from_file("res://data/cards/intimidating_shot.json")]
	var ctrl := BattleController.new(player, [enemy], cards, false)

	_expect(ctrl.play_card(0), "打出威吓射击（1 费）")
	_expect(enemy.hp == 56, "威吓射击造成 4 点伤害，60 → 56")
	_expect(enemy.weak == 2, "虚弱 2 次")

	ctrl.end_player_turn()
	_expect(player.hp == 77, "敌人攻击 6 被虚弱减半为 3，80 → 77")
	_expect(enemy.weak == 1, "虚弱消耗 1 次，还剩 1 次")

func _test_vulnerable_increases_player_damage() -> void:
	print("-- 易伤：玩家攻击 +50%（意图决策：易伤留给输出回合）")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 60, 0)
	var cards: Array[CardData] = []
	for card_id in ["volley_shot", "armor_piercing_sting"]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)

	var sting_idx := _find_card_index(ctrl, 4, 0)
	_expect(sting_idx >= 0, "破甲钉刺上手")
	_expect(ctrl.play_card(sting_idx), "打出破甲钉刺（1 费）")
	_expect(enemy.hp == 56 and enemy.vulnerable == 2, "敌人 60 → 56，易伤 2 次")

	var shot_idx := _find_card_index(ctrl, 8, 0)
	_expect(shot_idx >= 0, "爆矢枪上手")
	_expect(ctrl.play_card(shot_idx), "打出爆矢枪（易伤目标）")
	_expect(enemy.hp == 44, "爆矢枪 8 → 12（+50%），敌人 56 → 44")
	_expect(enemy.vulnerable == 1, "易伤消耗 1 次，还剩 1 次")

func _test_charge_intent_no_attack() -> void:
	print("-- 蓄力意图：本回合不攻击，下回合重击（玩家获得一回合输出窗口）")
	var player := Combatant.new("调查官", 80)
	var intents: Array[Dictionary] = [{"type": "charge", "amount": 12, "label": "测试蓄力"}]
	var enemy := Combatant.new("测试敌人", 60, 0, intents)
	var cards: Array[CardData] = [CardLoader.load_from_file("res://data/cards/tactical_dodge.json")]
	var ctrl := BattleController.new(player, [enemy], cards, false)

	_expect(enemy.get_current_intent().get("type", "") == "charge", "第 1 回合意图为蓄力")
	ctrl.end_player_turn()
	_expect(player.hp == 80, "蓄力回合敌人不攻击")
	_expect(enemy.get_current_intent().get("type", "") == "charge", "意图循环回蓄力")

func _test_annihilate_double_damage() -> void:
	print("-- 歼灭射击：易伤目标伤害翻倍，且不消耗易伤次数")
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", 60, 0)
	var cards: Array[CardData] = []
	for card_id in ["armor_piercing_sting", "annihilate_shot"]:
		cards.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl := BattleController.new(player, [enemy], cards, false)

	var sting_idx := _find_card_index(ctrl, 4, 0)
	_expect(sting_idx >= 0, "破甲钉刺上手")
	_expect(ctrl.play_card(sting_idx), "打出破甲钉刺")
	_expect(enemy.hp == 56 and enemy.vulnerable == 2, "敌人 56，易伤 2 次")

	var ann_idx := _find_card_index(ctrl, 10, 0)
	_expect(ann_idx >= 0, "歼灭射击上手")
	_expect(ctrl.play_card(ann_idx), "打出歼灭射击（易伤目标）")
	_expect(enemy.hp == 36, "歼灭射击 10 → 20，敌人 56 → 36")
	_expect(enemy.vulnerable == 2, "歼灭射击不消耗易伤次数")

func _test_weak_attack_weakens_player() -> void:
	print("-- 虚弱攻击：敌人攻击并压制玩家输出")
	var player := Combatant.new("调查官", 80)
	var intents: Array[Dictionary] = [
		{"type": "weak_attack", "amount": 4, "weak": 2, "label": "测试压制"}
	]
	var enemy := Combatant.new("测试敌人", 60, 0, intents)
	var cards: Array[CardData] = [CardLoader.load_from_file("res://data/cards/volley_shot.json")]
	var ctrl := BattleController.new(player, [enemy], cards, false)

	ctrl.end_player_turn()
	_expect(player.hp == 76, "虚弱攻击 4 伤，80 → 76")
	_expect(player.weak == 2, "玩家被施加 2 次虚弱")

	var shot_idx := _find_card_index(ctrl, 8, 0)
	_expect(shot_idx >= 0, "第 2 回合爆矢枪上手")
	_expect(ctrl.play_card(shot_idx), "打出爆矢枪（被虚弱）")
	_expect(enemy.hp == 56, "虚弱减半：爆矢枪 8 伤 → 4，敌人 60 → 56")
	_expect(player.weak == 1, "虚弱消耗 1 次，还剩 1 次")

func _test_boss_enemy_data() -> void:
	print("-- 小 Boss 虚潮主教数据")
	var boss := EnemyLoader.load_from_file("res://data/enemies/void_tide_bishop.json")
	_expect(boss != null and boss.max_hp == 105, "虚潮主教 105 血")
	_expect(boss != null and boss.intents.size() == 10, "虚潮主教 10 步意图循环")
	if boss == null:
		return
	_expect(str(boss.intents[1].get("type", "")) == "charge", "第 2 步为蓄力")
	_expect(str(boss.intents[4].get("type", "")) == "vulnerable_attack", "第 5 步为易伤攻击")
	_expect(str(boss.intents[7].get("type", "")) == "weak_attack", "第 8 步为虚弱攻击")

## M7/M8：整局腐化固定值缩放 / 吸血 / 能量上限 / 目标状态条件奖励
func _test_corruption_fixed_and_rewards() -> void:
	print("-- 腐化固定值 / 吸血 / 能量上限 / 条件奖励")
	# A：腐化是整局固定值——开局写入 10，深渊凝视 10 + 1×10 = 20，战斗中不变化
	var player_a := Combatant.new("调查官", 80)
	player_a.corruption = 10
	var enemy_a := Combatant.new("虚潮信徒", 200, 0)
	var deck_a: Array[CardData] = []
	for card_id in [
		"volley_shot", "volley_shot", "volley_shot",
		"volley_shot", "volley_shot", "abyssal_gaze",
	]:
		deck_a.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl_a := BattleController.new(player_a, [enemy_a], deck_a, false)
	var gaze_a := _find_card_by_id(ctrl_a, "abyssal_gaze")
	_expect(gaze_a >= 0, "起手有深渊凝视")
	_expect(ctrl_a.play_card(gaze_a), "打出深渊凝视（2 费）")
	_expect(enemy_a.hp == 180, "固定腐化 10：深渊凝视 10 + 1×10 = 20 伤害，200 → 180")
	_expect(player_a.corruption == 10, "战斗内腐化不变化（整局固定）")
	# B：吸血——先扣血再打嗜血狂袭（7×2=14 伤，吸血 50% 回 7）
	var player_b := Combatant.new("调查官", 80)
	player_b.take_damage(20)
	var enemy_b := Combatant.new("虚潮信徒", 200, 0)
	var deck_b: Array[CardData] = []
	for card_id in [
		"volley_shot", "volley_shot", "volley_shot",
		"volley_shot", "volley_shot", "vampiric_strike",
	]:
		deck_b.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl_b := BattleController.new(player_b, [enemy_b], deck_b, false)
	var vamp_b := _find_card_by_id(ctrl_b, "vampiric_strike")
	_expect(vamp_b >= 0 and ctrl_b.play_card(vamp_b), "打出嗜血狂袭（2 费）")
	_expect(enemy_b.hp == 186, "嗜血狂袭 7×2 = 14 伤害，200 → 186")
	_expect(player_b.hp == 67, "吸血回复 7 点（60 → 67）")
	# C：能量上限——圣灵灌注后 max_energy 3 → 4，并立即回 1 能量
	var player_c := Combatant.new("调查官", 80)
	var enemy_c := Combatant.new("虚潮信徒", 200, 0)
	var deck_c: Array[CardData] = []
	for card_id in [
		"volley_shot", "volley_shot", "volley_shot",
		"volley_shot", "volley_shot", "holy_infusion",
	]:
		deck_c.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl_c := BattleController.new(player_c, [enemy_c], deck_c, false)
	var infusion_c := _find_card_by_id(ctrl_c, "holy_infusion")
	_expect(infusion_c >= 0 and ctrl_c.play_card(infusion_c), "打出圣灵灌注（2 费）")
	_expect(ctrl_c.max_energy == 4, "能量上限 3 → 4")
	_expect(ctrl_c.energy == 2, "圣灵灌注立即回 1 能量（3-2+1=2）")
	# D：易伤条件回能——破甲钉刺(易伤) → 圣裁追击(回能)
	var player_d := Combatant.new("调查官", 80)
	var enemy_d := Combatant.new("虚潮信徒", 200, 0)
	var deck_d: Array[CardData] = []
	for card_id in [
		"volley_shot", "volley_shot", "volley_shot", "volley_shot",
		"armor_piercing_sting", "judgement_chase",
	]:
		deck_d.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl_d := BattleController.new(player_d, [enemy_d], deck_d, false)
	var sting_d := _find_card_by_id(ctrl_d, "armor_piercing_sting")
	var chase_d := _find_card_by_id(ctrl_d, "judgement_chase")
	_expect(sting_d >= 0 and chase_d >= 0, "起手有破甲钉刺与圣裁追击")
	_expect(ctrl_d.play_card(sting_d), "打出破甲钉刺（1 费，易伤 2）")
	_expect(enemy_d.vulnerable == 2, "目标带 2 次易伤")
	_expect(ctrl_d.play_card(chase_d), "打出圣裁追击（1 费）")
	_expect(ctrl_d.energy == 2, "圣裁追击对易伤目标回 1 能量（3-1-1+1=2）")
	# E：虚弱条件奖励——威吓射击(虚弱) → 信仰洞察(抽 1 + 力量 1)
	var player_e := Combatant.new("调查官", 80)
	var enemy_e := Combatant.new("虚潮信徒", 200, 0)
	var deck_e: Array[CardData] = []
	for card_id in [
		"volley_shot", "volley_shot", "volley_shot", "volley_shot",
		"intimidating_shot", "faith_insight",
	]:
		deck_e.append(CardLoader.load_from_file("res://data/cards/%s.json" % card_id))
	var ctrl_e := BattleController.new(player_e, [enemy_e], deck_e, false)
	var ints_e := _find_card_by_id(ctrl_e, "intimidating_shot")
	var insight_e := _find_card_by_id(ctrl_e, "faith_insight")
	_expect(ints_e >= 0 and insight_e >= 0, "起手有威吓射击与信仰洞察")
	_expect(ctrl_e.play_card(ints_e), "打出威吓射击（1 费，虚弱 2）")
	_expect(enemy_e.weak == 2, "目标带 2 次虚弱")
	var hand_before := ctrl_e.deck.hand.size()
	_expect(ctrl_e.play_card(insight_e), "打出信仰洞察（1 费）")
	_expect(player_e.strength == 1, "信仰洞察对虚弱目标力量 +1")
	_expect(ctrl_e.deck.hand.size() == hand_before, "信仰洞察抽 1 张牌补回打出位")
	_expect(ctrl_e.deck.draw_pile.is_empty(), "信仰洞察确实从牌堆抽走了最后 1 张")

## 多敌人战斗：必须全部阵亡才触发胜利；单只阵亡不提前结束
func _test_multi_enemy_victory() -> void:
	print("-- 多敌人战斗胜利判定")
	var player := Combatant.new("调查官", 80)
	var enemy1 := Combatant.new("虚潮信徒甲", 20, 6)
	var enemy2 := Combatant.new("虚潮信徒乙", 20, 6)
	var deck_cards: Array[CardData] = [
		CardLoader.load_from_file("res://data/cards/volley_shot.json"),
	]
	var controller := BattleController.new(player, [enemy1, enemy2], deck_cards, false)
	# lambda 修改捕获的局部变量不生效：用引用容器（数组）计数
	var victory_counts := [0]
	controller.battle_finished.connect(func(victory: bool) -> void:
		if victory:
			victory_counts[0] += 1
	)
	_expect(controller.state == controller.State.PLAYER_TURN, "开局为玩家回合")
	# 打死第一只：不应触发胜利，战斗继续
	enemy1.take_damage(999)
	controller._check_victory()
	_expect(victory_counts[0] == 0, "仅一只阵亡不触发胜利")
	_expect(controller.state == controller.State.PLAYER_TURN, "单只阵亡后战斗继续")
	# 打死第二只：触发且只触发一次胜利
	enemy2.take_damage(999)
	controller._check_victory()
	_expect(victory_counts[0] == 1, "全部阵亡触发一次胜利")
	_expect(controller.state == controller.State.VICTORY, "战斗进入胜利状态")
