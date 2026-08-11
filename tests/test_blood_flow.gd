## M9 战斗流新机制测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_blood_flow.gd
## 覆盖：血誓百分比支付（腐化减免）/ 撕裂叠加与受伤放大 / 裂伤逆转与伤口缝合转化 /
##       狂战翻倍回复 / 背水增伤回能 / 灵力溢散与满血回馈 / 辉光裁决易伤额外伤害 / 腐化联动。
extends SceneTree

const CardLoader := preload("res://scripts/data/card_loader.gd")
const CardData := preload("res://scripts/cards/card_data.gd")
const Combatant := preload("res://scripts/battle/combatant.gd")
const BattleController := preload("res://scripts/battle/battle_controller.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== M9 战斗流新机制测试 ==")
	_test_new_cards_load()
	_test_blood_oath_cost()
	_test_wound_and_reversal()
	_test_wound_mend_and_berserk()
	_test_last_stand_charge()
	_test_temp_energy_and_full_hp()
	_test_radiant_verdict()
	_test_corruption_scaling()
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

func _test_new_cards_load() -> void:
	print("-- 8 张新卡加载")
	for cid in [
		"blood_oath_contract", "last_stand_charge", "blood_blade_dance",
		"sinking_sacrifice", "wound_reversal", "wound_mend",
		"life_surge", "berserk_slaughter",
	]:
		_expect(CardLoader.load_from_file("res://data/cards/%s.json" % cid) != null, "加载 %s" % cid)

func _test_blood_oath_cost() -> void:
	print("-- 血誓契约：百分比支付 + 腐化减免 + 狂战")
	var player0 := Combatant.new("调查官", 100)
	var enemy0 := Combatant.new("虚潮信徒", 200, 0)
	var cards0: Array[CardData] = []
	for cid in ["volley_shot", "volley_shot", "volley_shot", "volley_shot", "blood_oath_contract"]:
		cards0.append(CardLoader.load_from_file("res://data/cards/%s.json" % cid))
	var ctrl0 := BattleController.new(player0, [enemy0], cards0, false)
	var oath0 := _find_card_by_id(ctrl0, "blood_oath_contract")
	_expect(oath0 >= 0 and ctrl0.play_card(oath0), "打出血誓契约")
	_expect(player0.hp == 70, "腐化 0：支付 30%% 生命（100 → 70，实际 %d）" % player0.hp)
	_expect(player0.berserk == 1, "获得狂战")
	_expect(player0.strength == 4, "力量 +4")
	var player1 := Combatant.new("调查官", 100)
	player1.corruption = 10
	var enemy1 := Combatant.new("虚潮信徒", 200, 0)
	var cards1: Array[CardData] = []
	for cid in ["volley_shot", "volley_shot", "volley_shot", "volley_shot", "blood_oath_contract"]:
		cards1.append(CardLoader.load_from_file("res://data/cards/%s.json" % cid))
	var ctrl1 := BattleController.new(player1, [enemy1], cards1, false)
	var oath1 := _find_card_by_id(ctrl1, "blood_oath_contract")
	_expect(oath1 >= 0 and ctrl1.play_card(oath1), "腐化 10 打出血誓契约")
	_expect(player1.hp == 80, "腐化 10：只付 20%% 生命（100 → 80，实际 %d）" % player1.hp)

func _test_wound_and_reversal() -> void:
	print("-- 撕裂叠加 / 受伤放大 / 裂伤逆转")
	var ctrl := _build([
		"volley_shot", "volley_shot", "volley_shot", "sinking_sacrifice", "wound_reversal",
	])
	var sink := _find_card_by_id(ctrl, "sinking_sacrifice")
	_expect(ctrl.play_card(sink), "打出沉沦献祭")
	_expect(ctrl.player.wound == 3, "撕裂 +3（实际 %d）" % ctrl.player.wound)
	_expect(ctrl.player.strength == 3, "力量 +3")
	var hp_before := ctrl.player.hp
	ctrl.end_player_turn()
	_expect(ctrl.player.hp == hp_before - 9, "撕裂 3 层：6 伤变 9 伤（%d → %d）" % [hp_before, ctrl.player.hp])
	var rev := _find_card_by_id(ctrl, "wound_reversal")
	_expect(rev >= 0 and ctrl.play_card(rev), "第 2 回合打出裂伤逆转")
	_expect(ctrl.player.wound == 0, "撕裂清空")
	_expect(ctrl.player.strength == 6, "3 层撕裂化为 3 力量（3+3=6，实际 %d）" % ctrl.player.strength)

func _test_wound_mend_and_berserk() -> void:
	print("-- 伤口缝合 + 狂战翻倍回复")
	var ctrl := _build([
		"volley_shot", "volley_shot", "volley_shot", "blood_oath_contract", "sinking_sacrifice", "wound_mend",
	])
	var oath := _find_card_by_id(ctrl, "blood_oath_contract")
	_expect(ctrl.play_card(oath), "打出血誓契约（获得狂战）")
	_expect(ctrl.player.berserk == 1, "狂战 1 层")
	var hp_after_oath := ctrl.player.hp
	var sink := _find_card_by_id(ctrl, "sinking_sacrifice")
	_expect(ctrl.play_card(sink), "打出沉沦献祭（撕裂 3）")
	var mend := _find_card_by_id(ctrl, "wound_mend")
	_expect(mend >= 0 and ctrl.play_card(mend), "打出伤口缝合（狂战翻倍回复）")
	_expect(ctrl.player.wound == 0, "撕裂清空")
	_expect(ctrl.player.block == 3, "3 层撕裂 → 3 格挡")
	_expect(ctrl.player.hp == hp_after_oath + 6, "狂战翻倍：3 回复变 6（%d → %d）" % [hp_after_oath, ctrl.player.hp])
	_expect(ctrl.player.berserk == 0, "狂战已消耗")

func _test_last_stand_charge() -> void:
	print("-- 背水冲锋：低血增伤回能 + 腐化放宽触发线")
	var ctrl_hi := _build(["volley_shot", "volley_shot", "volley_shot", "volley_shot", "last_stand_charge"])
	ctrl_hi.player.hp = 60
	var charge_hi := _find_card_by_id(ctrl_hi, "last_stand_charge")
	_expect(ctrl_hi.play_card(charge_hi), "高血打出背水冲锋")
	_expect(ctrl_hi.enemies[0].hp == 194, "高血只有 6 伤（200 → 194）")
	_expect(ctrl_hi.energy == 3, "高血不回能")
	var ctrl_lo := _build(["volley_shot", "volley_shot", "volley_shot", "volley_shot", "last_stand_charge"])
	ctrl_lo.player.hp = 20
	var charge_lo := _find_card_by_id(ctrl_lo, "last_stand_charge")
	_expect(ctrl_lo.play_card(charge_lo), "低血打出背水冲锋")
	_expect(ctrl_lo.enemies[0].hp == 182, "背水 18 伤（200 → 182）")
	_expect(ctrl_lo.energy == 4, "背水回 1 能量（3 → 4）")
	var ctrl_c := _build(["volley_shot", "volley_shot", "volley_shot", "volley_shot", "last_stand_charge"])
	ctrl_c.player.corruption = 10
	ctrl_c.player.hp = 32
	var charge_c := _find_card_by_id(ctrl_c, "last_stand_charge")
	_expect(ctrl_c.play_card(charge_c), "腐化 10、40% 血打出背水冲锋")
	_expect(ctrl_c.enemies[0].hp == 182, "腐化放宽触发线后 18 伤")

func _test_temp_energy_and_full_hp() -> void:
	print("-- 灵力溢散 + 满血回馈")
	var ctrl := _build(["volley_shot", "volley_shot", "volley_shot", "volley_shot", "life_surge"])
	ctrl.player.hp = 80
	var surge := _find_card_by_id(ctrl, "life_surge")
	_expect(ctrl.play_card(surge), "满血打出生命涌动")
	_expect(ctrl.player.strength == 2, "满血回馈力量 +2")
	_expect(ctrl.temp_energy == 1, "满血回馈灵力溢散 1")
	ctrl.end_player_turn()
	_expect(ctrl.temp_energy == 0, "新回合灵力溢散清零")

func _test_radiant_verdict() -> void:
	print("-- 辉光裁决：易伤目标额外 6 伤（非翻倍）")
	var ctrl := _build([
		"volley_shot", "volley_shot", "volley_shot", "volley_shot", "radiant_verdict",
	])
	ctrl.enemies[0].vulnerable = 2
	var verdict := _find_card_by_id(ctrl, "radiant_verdict")
	_expect(verdict >= 0 and ctrl.play_card(verdict), "打出辉光裁决（3 费）")
	_expect(ctrl.enemies[0].hp == 176, "12×1.5(易伤) + 6 = 24 伤（200 → 176，实际 %d）" % ctrl.enemies[0].hp)

func _test_corruption_scaling() -> void:
	print("-- 腐化联动：沉沦献祭力量 / 血刃狂舞撕裂减免 / 狂战屠戮加成")
	var ctrl_a := _build(["volley_shot", "volley_shot", "volley_shot", "volley_shot", "sinking_sacrifice"])
	ctrl_a.player.corruption = 10
	var sink := _find_card_by_id(ctrl_a, "sinking_sacrifice")
	_expect(ctrl_a.play_card(sink), "腐化 10 打出沉沦献祭")
	_expect(ctrl_a.player.strength == 5, "力量 3 + 2（腐化） = 5（实际 %d）" % ctrl_a.player.strength)
	var ctrl_b := _build(["volley_shot", "volley_shot", "volley_shot", "volley_shot", "blood_blade_dance"])
	ctrl_b.player.corruption = 10
	var dance := _find_card_by_id(ctrl_b, "blood_blade_dance")
	_expect(ctrl_b.play_card(dance), "腐化 10 打出血刃狂舞")
	_expect(ctrl_b.player.wound == 1, "撕裂减免为 1 层（实际 %d）" % ctrl_b.player.wound)
	var ctrl_c := _build(["volley_shot", "volley_shot", "volley_shot", "blood_oath_contract", "berserk_slaughter"])
	ctrl_c.player.corruption = 10
	var oath := _find_card_by_id(ctrl_c, "blood_oath_contract")
	_expect(ctrl_c.play_card(oath), "打出血誓契约（狂战）")
	var slaughter := _find_card_by_id(ctrl_c, "berserk_slaughter")
	_expect(slaughter >= 0 and ctrl_c.play_card(slaughter), "打出狂战屠戮")
	_expect(ctrl_c.enemies[0].hp == 172, "狂战屠戮 28 伤（含血誓 4 力量 + 狂战 3/段，200 → 172，实际 %d）" % ctrl_c.enemies[0].hp)
