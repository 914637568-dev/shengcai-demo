## 卡牌奖励系统测试（组合包版，headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_reward_generator.gd
## 覆盖：18 组组合完整性（36 张卡不重不漏）、三组候选生成、主题倾向、
##       已展示组合可重复出现、已拿卡降权、卡组选择初始化 10 张基础卡。
extends SceneTree

const RewardLoader := preload("res://scripts/rewards/reward_loader.gd")
const RewardGenerator := preload("res://scripts/rewards/reward_generator.gd")
const StoryStateScript := preload("res://scripts/autoload/story_state.gd")
const RunStateScript := preload("res://scripts/autoload/run_state.gd")
const CardLoader := preload("res://scripts/data/card_loader.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== 卡牌奖励系统测试（组合包版） ==")
	RewardLoader.clear_cache()
	_test_config_integrity()
	_test_generate_offer()
	_test_theme_distribution()
	_test_seen_combo_repeat()
	_test_taken_penalty()
	_test_deck_init()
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

func _test_config_integrity() -> void:
	print("-- 配置完整性：18 组 × 2 张 = 36 张，不重不漏")
	var config := RewardLoader.load_config()
	_expect(not config.is_empty(), "奖励配置可加载")
	var combos: Array = config.get("combos", [])
	_expect(combos.size() == 18, "共 18 组组合（实际 %d）" % combos.size())
	var pool := RewardLoader.all_pool_cards()
	_expect(pool.size() == 36, "奖励池 36 张（实际 %d）" % pool.size())
	var unknown := 0
	for cid in pool:
		if CardLoader.load_from_file("res://data/cards/%s.json" % cid) == null:
			unknown += 1
	_expect(unknown == 0, "奖励池全部可解析（未知 %d）" % unknown)

func _test_generate_offer() -> void:
	print("-- 三组候选生成")
	var offer := RewardGenerator.generate_offer("pure_miracle", [], [])
	_expect(offer.size() == 3, "返回 3 组候选（实际 %d）" % offer.size())
	if offer.size() != 3:
		return
	var ids := {}
	for combo in offer:
		ids[str(combo.get("id", ""))] = true
	_expect(ids.size() == 3, "三组组合互不重复")
	for combo in offer:
		var cards: Array = combo.get("cards", [])
		_expect(cards.size() == 2, "组合「%s」含 2 张卡（实际 %d）" % [combo.get("id", ""), cards.size()])

func _test_theme_distribution() -> void:
	print("-- 主题倾向：腐化流组合以 corruption 为主")
	var corruption_hits := 0
	var pure_hits := 0
	for i in 200:
		var offer := RewardGenerator.generate_offer("corruption_onslaught", [], [])
		for combo in offer:
			match str(combo.get("theme", "")):
				"corruption":
					corruption_hits += 1
				"pure":
					pure_hits += 1
	_expect(corruption_hits > pure_hits,
		"腐化组合 %d 次 > 纯净组合 %d 次" % [corruption_hits, pure_hits])

func _test_seen_combo_repeat() -> void:
	print("-- 已展示组合可重复出现（候补机制）")
	var config := RewardLoader.load_config()
	var all_ids: Array[String] = []
	for combo in config.get("combos", []):
		all_ids.append(str(combo.get("id", "")))
	# 所有组合都已展示过：仍能生成 3 组候补
	var offer := RewardGenerator.generate_offer("pure_miracle", [], all_ids)
	_expect(offer.size() == 3, "全部展示过后仍能生成 3 组（实际 %d）" % offer.size())

func _test_taken_penalty() -> void:
	print("-- 已拿卡降权")
	var config := RewardLoader.load_config()
	var combo: Dictionary = config["combos"][0]
	var cards: Array = combo.get("cards", [])
	var empty_deck: Array[String] = []
	var taken_deck: Array[String] = [str(cards[0]), str(cards[1])]
	var w_empty := RewardGenerator._combo_weight(combo, {}, empty_deck)
	var w_taken := RewardGenerator._combo_weight(combo, {}, taken_deck)
	_expect(w_taken < w_empty, "含已拿卡的组合权重降低（%.1f → %.1f）" % [w_empty, w_taken])

func _test_deck_init() -> void:
	print("-- 卡组选择初始化 10 张基础卡")
	var run_state = RunStateScript.new()
	var story_state = StoryStateScript.new()
	story_state._run_state = run_state
	story_state.apply_outcome({ "deck_id": "pure_miracle" })
	_expect(run_state.current_deck.size() == 10, "纯净初始牌组 10 张（实际 %d）" % run_state.current_deck.size())
	_expect(run_state.current_deck.has("volley_shot"), "包含基础攻击卡")
	story_state.apply_outcome({ "deck_id": "corruption_onslaught" })
	_expect(run_state.current_deck.size() == 10, "腐化初始牌组同为 10 张（实际 %d）" % run_state.current_deck.size())
