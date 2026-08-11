## M10 遗物系统测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_relics.gd
## 覆盖：遗物加载 / 禁魔锁链（锁定保留、少摸 1 张、打出解锁、中途解锁、换锁）/
##       腐化香炉（献祭移除、腐化成长、每回合 1 次、上限 5、缩放生效）。
extends SceneTree

const CardLoader := preload("res://scripts/data/card_loader.gd")
const CardData := preload("res://scripts/cards/card_data.gd")
const RelicLoader := preload("res://scripts/data/relic_loader.gd")
const Combatant := preload("res://scripts/battle/combatant.gd")
const BattleController := preload("res://scripts/battle/battle_controller.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== M10 遗物系统测试 ==")
	_test_relic_load()
	_test_lock_requires_relic()
	_test_lock_keep_and_draw_penalty()
	_test_lock_release_on_play()
	_test_lock_unlock_and_switch()
	_test_sacrifice_requires_relic()
	_test_sacrifice_growth_and_limit()
	_test_sacrifice_turn_reset()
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

func _find_card_by_id(ctrl: BattleController, card_id: String) -> int:
	for i in ctrl.deck.hand.size():
		if ctrl.deck.hand[i].id == card_id:
			return i
	return -1

## 起手保证目标卡上手：目标卡放数组最后（pop_back 先抽）
func _build(card_ids: Array[String], enemy_hp: int = 200) -> BattleController:
	var player := Combatant.new("调查官", 80)
	var enemy := Combatant.new("虚潮信徒", enemy_hp, 6)
	var cards: Array[CardData] = []
	for cid in card_ids:
		var card := CardLoader.load_from_file("res://data/cards/%s.json" % cid)
		_expect(card != null, "卡牌可加载：%s" % cid)
		cards.append(card)
	return BattleController.new(player, [enemy], cards, false)

func _test_relic_load() -> void:
	print("-- 遗物加载")
	for rid in ["mana_lock_chain", "corruption_incense"]:
		var relic = RelicLoader.load_from_file("res://data/relics/%s.json" % rid)
		_expect(relic != null, "加载 %s" % rid)
		_expect(relic != null and not relic.display_name.is_empty(), "%s 有显示名" % rid)

func _test_lock_requires_relic() -> void:
	print("-- 无禁魔锁链时拒绝锁定")
	var ctrl := _build(["volley_shot", "volley_shot", "volley_shot", "volley_shot", "volley_shot"])
	_expect(not ctrl.toggle_lock_card(0), "无遗物时锁定被拒绝")

func _test_lock_keep_and_draw_penalty() -> void:
	print("-- 禁魔锁链：锁定保留 + 下回合少摸 1 张")
	var ctrl := _build([
		"volley_shot", "volley_shot", "volley_shot", "volley_shot", "volley_shot", "tactical_dodge",
	])
	ctrl.relics = ["mana_lock_chain"]
	var dodge_idx := _find_card_by_id(ctrl, "tactical_dodge")
	_expect(dodge_idx >= 0, "战术规避上手")
	_expect(ctrl.toggle_lock_card(dodge_idx), "锁定战术规避")
	_expect(ctrl.locked_card != null, "锁定生效")
	ctrl.end_player_turn()
	# 锁定卡保留：手牌 1（锁定）+ 抽 4 = 5
	_expect(ctrl.deck.hand.has(ctrl.locked_card), "锁定卡保留在手牌")
	_expect(ctrl.deck.hand.size() == 5, "手牌 5 张 = 1 锁定 + 4 新抽（实际 %d）" % ctrl.deck.hand.size())
	# 弃牌堆在抽牌时已洗回抽牌堆：验证 6 张总牌数守恒（5 手牌 + 1 牌库）
	_expect(ctrl.deck.draw_pile.size() + ctrl.deck.discard_pile.size() == 1,
		"卡数守恒：牌库剩余 1 张（实际 %d）" % (ctrl.deck.draw_pile.size() + ctrl.deck.discard_pile.size()))

func _test_lock_release_on_play() -> void:
	print("-- 打出锁定卡后锁定解除")
	var ctrl := _build([
		"volley_shot", "volley_shot", "volley_shot", "volley_shot", "volley_shot", "tactical_dodge",
	])
	ctrl.relics = ["mana_lock_chain"]
	var dodge_idx := _find_card_by_id(ctrl, "tactical_dodge")
	_expect(ctrl.toggle_lock_card(dodge_idx), "锁定战术规避")
	var played_idx := _find_card_by_id(ctrl, "tactical_dodge")
	_expect(ctrl.play_card(played_idx), "打出锁定卡")
	_expect(ctrl.locked_card == null, "锁定自然解除")

func _test_lock_unlock_and_switch() -> void:
	print("-- 中途解锁恢复抽牌 + 解锁后可立即锁另一张")
	var ctrl := _build([
		"volley_shot", "volley_shot", "volley_shot", "volley_shot", "volley_shot", "tactical_dodge",
	])
	ctrl.relics = ["mana_lock_chain"]
	var dodge_idx := _find_card_by_id(ctrl, "tactical_dodge")
	_expect(ctrl.toggle_lock_card(dodge_idx), "锁定战术规避")
	# 解锁后锁定另一张（换锁）
	var volley_idx := _find_card_by_id(ctrl, "volley_shot")
	_expect(ctrl.toggle_lock_card(volley_idx), "解锁旧锁定并锁定爆矢枪")
	_expect(ctrl.locked_card != null and ctrl.locked_card.id == "volley_shot", "锁定已切换到爆矢枪")
	# 再解锁：锁定完全解除
	_expect(ctrl.toggle_lock_card(_find_card_by_id(ctrl, "volley_shot")), "解锁爆矢枪")
	_expect(ctrl.locked_card == null, "无锁定状态")
	ctrl.end_player_turn()
	_expect(ctrl.deck.hand.size() == 5, "解锁后下回合正常抽 5 张（实际 %d）" % ctrl.deck.hand.size())

func _test_sacrifice_requires_relic() -> void:
	print("-- 无腐化香炉时拒绝献祭")
	var ctrl := _build(["volley_shot", "volley_shot", "volley_shot", "volley_shot", "volley_shot"])
	_expect(not ctrl.sacrifice_card(0), "无遗物时献祭被拒绝")

func _test_sacrifice_growth_and_limit() -> void:
	print("-- 腐化香炉：献祭移除 + 腐化成长 + 每回合 1 次 + 缩放生效")
	var ctrl := _build([
		"abyssal_gaze", "volley_shot", "volley_shot", "volley_shot", "volley_shot",
	])
	ctrl.relics = ["corruption_incense"]
	ctrl.player.corruption = 10
	var hand_before := ctrl.deck.hand.size()
	_expect(ctrl.sacrifice_card(0), "献祭 1 张手牌")
	_expect(ctrl.deck.hand.size() == hand_before - 1, "手牌减少 1 张")
	_expect(ctrl.corruption_bonus == 1, "本场腐化 +1")
	_expect(not ctrl.sacrifice_card(0), "本回合第二次献祭被拒绝")
	# 腐化缩放生效：深渊凝视 10 + 1×(10+1) = 21
	var gaze_idx := _find_card_by_id(ctrl, "abyssal_gaze")
	_expect(gaze_idx >= 0 and ctrl.play_card(gaze_idx), "打出深渊凝视（本场腐化 11）")
	_expect(ctrl.enemies[0].hp == 179, "深渊凝视 21 伤（200 → 179，实际 %d）" % ctrl.enemies[0].hp)
	# 上限 5
	ctrl.sacrifice_count = ctrl.MAX_SACRIFICE
	_expect(not ctrl.sacrifice_card(0), "本场上限 +5 后拒绝继续献祭")

func _test_sacrifice_turn_reset() -> void:
	print("-- 腐化香炉：每回合重置献祭次数")
	var ctrl := _build([
		"volley_shot", "volley_shot", "volley_shot", "volley_shot", "volley_shot", "tactical_dodge",
	])
	ctrl.relics = ["corruption_incense"]
	_expect(ctrl.sacrifice_card(0), "第 1 回合献祭")
	_expect(ctrl.sacrifice_count == 1 and ctrl.corruption_bonus == 1, "献祭计数 +1")
	ctrl.end_player_turn()
	_expect(ctrl.sacrifice_used_this_turn == false, "新回合献祭机会重置")
	_expect(ctrl.sacrifice_card(0), "第 2 回合可再次献祭")
	_expect(ctrl.sacrifice_count == 2 and ctrl.corruption_bonus == 2, "献祭计数累计到 2")
