## 战斗循环冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_battle_loop.gd
## 覆盖 M2 验收：抽牌/弃牌/能量/格挡循环、出牌结算、回合流转、胜负判定。
extends SceneTree

const CardLoader := preload("res://scripts/data/card_loader.gd")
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
	var enemy_data := EnemyLoader.load_from_file("res://data/enemies/void_cultist.json")
	var enemy := Combatant.new(enemy_data.display_name, enemy_data.max_hp, enemy_data.base_damage)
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
