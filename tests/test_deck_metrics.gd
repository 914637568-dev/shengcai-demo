## 卡组构筑验证工具冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_deck_metrics.gd
## 覆盖：连击达成率精确值 / 卡手率 / 可打出去 / 成型模拟可运行。
extends SceneTree

const Core := preload("res://tools/deck_metrics/deck_metrics_core.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== 卡组构筑验证工具测试 ==")
	_test_known_combo_rate()
	_test_missing_piece()
	_test_dead_hand()
	_test_playable_rate()
	_test_formation_smoke()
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

## 10 张卡（3 连击件 + 7 填充），起手 5 张包含全部 3 件的精确概率：
## C(7,2)/C(10,5) = 21/252
func _test_known_combo_rate() -> void:
	print("-- 连击达成率精确值")
	var sim = Core.new()
	var deck: Array = ["devout_prayer", "purify_storm", "final_echo"]
	for i in 7:
		deck.append("volley_shot")
	var rate: float = sim.combo_rate(deck, "faith_litany")
	_expect(absf(rate - 21.0 / 252.0) < 0.0001, "三件套在 10 张卡组中达成率 = 21/252（实测 %.4f）" % rate)

func _test_missing_piece() -> void:
	print("-- 缺件达成率")
	var sim = Core.new()
	var deck: Array = ["devout_prayer", "purify_storm"]
	for i in 8:
		deck.append("volley_shot")
	_expect(sim.combo_rate(deck, "faith_litany") == 0.0, "缺终焉回响时达成率为 0")

func _test_dead_hand() -> void:
	print("-- 卡手率")
	var sim = Core.new()
	var curse_deck: Array = []
	for i in 10:
		curse_deck.append("void_whisper")
	var detail: Dictionary = sim.deck_detail_stats(curse_deck, "faith_litany")
	_expect(detail["dead_rate"] == 1.0, "10 张 0 费诅咒卡卡手率 100%")
	_expect(detail["combo_rate"] == 0.0, "无连击件达成率 0")
	var block_deck: Array = []
	for i in 10:
		block_deck.append("defensive_shot")
	detail = sim.deck_detail_stats(block_deck, "faith_litany")
	_expect(detail["dead_rate"] == 0.0, "全 2 费卡无卡手")

func _test_playable_rate() -> void:
	print("-- 可打出去")
	var sim = Core.new()
	var deck: Array = ["devout_prayer", "purify_storm", "final_echo"]
	for i in 7:
		deck.append("volley_shot")
	var detail: Dictionary = sim.deck_detail_stats(deck, "faith_litany")
	_expect(
		absf(float(detail["playable_rate"]) - float(detail["combo_rate"])) < 0.0001,
		"三件套总费 3 ≤ 能量 3，可打出去 == 达成率（%.4f）" % detail["playable_rate"],
	)

func _test_formation_smoke() -> void:
	print("-- 成型模拟冒烟")
	var sim = Core.new()
	var r: Dictionary = sim.simulate_formation("faith_litany", 3, 0.25, 5)
	_expect(int(r["runs"]) == 3, "模拟 3 局")
	_expect(float(r["formation_rate"]) >= 0.0 and float(r["formation_rate"]) <= 1.0, "成型率在 0-1")
	_expect(
		float(r["formation_p50"]) >= 1.0 and float(r["formation_p50"]) <= 6.0,
		"P50 在合法区间（未成型按 6 计）：%.1f" % r["formation_p50"],
	)
	_expect(float(r["avg_playable_rate"]) >= 0.0 and float(r["avg_playable_rate"]) <= 1.0, "可打出去均值在 0-1")
