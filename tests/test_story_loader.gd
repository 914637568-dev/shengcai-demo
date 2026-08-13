## 故事系统冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_story_loader.gd
## 覆盖：两个故事加载、节点引用完整性、敌人数据存在性、StoryState 流程推进、结局条件匹配。
extends SceneTree

const StoryLoaderScript := preload("res://scripts/data/story_loader.gd")
const StoryStateScript := preload("res://scripts/autoload/story_state.gd")
const RunStateScript := preload("res://scripts/autoload/run_state.gd")
const EnemyLoaderScript := preload("res://scripts/data/enemy_loader.gd")

const STORY_IDS := ["lighthouse_story", "twin_icon_story", "judgement_chain"]

var _failures: int = 0
var _story_state: Variant = null
var _run_state: Variant = null

func _initialize() -> void:
	print("== 故事系统测试 ==")
	# 测试脚本启动编译时 autoload 全局标识符不可用：用实例注入替代
	_run_state = RunStateScript.new()
	_story_state = StoryStateScript.new()
	_story_state._run_state = _run_state

	_test_story_loading()
	_test_reference_integrity()
	_test_enemy_existence()
	_test_flow_lighthouse()
	_test_flow_twin_icon()
	_test_deck_choice()
	_test_ending_variants()
	_test_merged_ending()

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

func _load_story(id: String) -> Dictionary:
	return StoryLoaderScript.load_from_file("res://data/events/%s.json" % id)

func _test_story_loading() -> void:
	print("-- 故事加载")
	for id in STORY_IDS:
		var story := _load_story(id)
		_expect(not story.is_empty(), "%s 能加载" % id)
		if story.is_empty():
			continue
		_expect(story["id"] == id, "%s 的 id 正确" % id)
		_expect(not str(story["title"]).is_empty(), "%s 有标题" % id)
		_expect(story["nodes"].has(story["start_node"]), "%s 的起始节点存在" % id)

func _test_reference_integrity() -> void:
	print("-- 节点引用完整性")
	for id in STORY_IDS:
		var story := _load_story(id)
		if story.is_empty():
			continue
		var nodes: Dictionary = story["nodes"]
		for node_id in nodes:
			var node: Dictionary = nodes[node_id]
			match str(node.get("type", "")):
				"event":
					for choice in node.get("choices", []):
						_expect(
							nodes.has(str(choice.get("next", ""))),
							"%s/%s 选项指向的节点存在" % [id, node_id]
						)
				"battle":
					_expect(
						nodes.has(str(node.get("next", ""))),
						"%s/%s 战斗后续节点存在" % [id, node_id]
					)
				"ending":
					_expect(
						not (node.get("variants", []) as Array).is_empty(),
						"%s/%s 结局有变体" % [id, node_id]
					)

func _test_enemy_existence() -> void:
	print("-- 战斗节点敌人数据存在")
	for id in STORY_IDS:
		var story := _load_story(id)
		if story.is_empty():
			continue
		for node_id in story["nodes"]:
			var node: Dictionary = story["nodes"][node_id]
			if str(node.get("type", "")) != "battle":
				continue
			for enemy in node.get("enemies", []):
				var enemy_data = EnemyLoaderScript.load_from_file(
					"res://data/enemies/%s.json" % str(enemy.get("id", ""))
				)
				_expect(enemy_data != null, "%s/%s 敌人 %s 存在" % [id, node_id, enemy.get("id", "")])

func _test_flow_lighthouse() -> void:
	print("-- 《静默灯塔》流程推进")
	_expect(_story_state.start_story("lighthouse_story"), "开始故事成功")
	_expect(_story_state.get_current_node().get("id", "") == "n0_briefing", "定位到开场简报")
	_expect(_story_state.go_to("n1_harbor"), "跳转到港务局")
	# 模拟选择 A：查阅港务日志
	var choice_a: Dictionary = _story_state.get_current_node()["choices"][0]
	_story_state.apply_outcome(choice_a.get("outcome", {}))
	_expect(_story_state.intel == 15, "情报 +15")
	_expect(_story_state.flags.get("reveal_intent", false), "记录揭示意图标记")
	# 战斗节点准备与推进
	_expect(_story_state.go_to("n2_requiem"), "进入第一场战斗节点")
	var node: Dictionary = _story_state.get_current_node()
	_story_state.prepare_battle(node)
	var pending: Dictionary = _story_state.take_pending_battle()
	_expect(pending.get("enemies", []).size() == 1, "待开战斗有敌人配置")
	_expect(int(pending["enemies"][0].get("count", 0)) == 2, "虚潮信徒 ×2")
	_expect(not pending.has("next_node"), "下一节点独立保存，不随待开配置清空")
	_expect(_story_state.advance_from_battle(), "战斗胜利后能推进")
	_expect(_story_state.get_current_node().get("id", "") == "n3_survivor", "战斗后定位到幸存者")

func _test_flow_twin_icon() -> void:
	print("-- 《双面圣像》流程与结局")
	_expect(_story_state.start_story("twin_icon_story"), "开始故事成功")
	_expect(_story_state.go_to("n1_fork"), "跳转到岔路")
	# 模拟选择 A：先审执法记录（证据+1，腐化-2）
	var choice_a: Dictionary = _story_state.get_current_node()["choices"][0]
	_story_state.apply_outcome(choice_a.get("outcome", {}))
	_expect(_story_state.evidence == 1, "执法记录 +1 证据")
	# 私藏圣像：证据+3，腐化+8
	_expect(_story_state.go_to("n3_icon"), "跳转到圣像事件")
	var icon_b: Dictionary = _story_state.get_current_node()["choices"][1]
	_story_state.apply_outcome(icon_b.get("outcome", {}))
	_expect(_story_state.evidence == 4, "私藏后证据为 4")
	_expect(_run_state.corruption == 6, "私藏后腐化为 6（-2 +8）")
	_expect(_story_state.flags.get("village_alive", false), "村民存活标记")
	# 走到结局：先审执法记录 + 私藏 → 发现圣像夹层（隐藏线索结局）
	_expect(_story_state.go_to("n5_ending"), "跳转到结局节点")
	var variant: Dictionary = _story_state.pick_variant(_story_state.get_current_node())
	_expect(str(variant.get("title", "")) == "夹层", "私藏圣像进入「夹层」隐藏线索结局")

func _test_ending_variants() -> void:
	print("-- 结局条件匹配")
	_expect(_story_state.start_story("lighthouse_story"), "重新开始《静默灯塔》")
	_expect(_story_state.go_to("n7_ending"), "跳转到结局节点")
	var ending: Dictionary = _story_state.get_current_node()
	# 组合 1：证据 5 + 腐化 0 → 静默
	_story_state.evidence = 5
	_run_state.corruption = 0
	var v1: Dictionary = _story_state.pick_variant(ending)
	_expect(str(v1.get("title", "")) == "静默", "证据足且腐化低 → 「静默」")
	# 组合 2：腐化 8 → 合唱继续
	_story_state.evidence = 2
	_run_state.corruption = 8
	var v2: Dictionary = _story_state.pick_variant(ending)
	_expect(str(v2.get("title", "")) == "合唱继续", "腐化高 → 「合唱继续」")
	# 组合 3：默认 → 两种报告
	_story_state.evidence = 3
	_run_state.corruption = 0
	var v3: Dictionary = _story_state.pick_variant(ending)
	_expect(str(v3.get("title", "")) == "两种报告", "其余情况 → 「两种报告」")

func _test_deck_choice() -> void:
	print("-- 完整剧情卡组选择")
	_expect(_story_state.start_story("judgement_chain"), "完整剧情能加载")
	_expect(_story_state.get_current_node().get("id", "") == "n0_prologue", "完整剧情从序章开始")
	_expect(_story_state.go_to("n0_deck_choice"), "序章推进到卡组选择")
	_expect(_story_state.get_current_node().get("id", "") == "n0_deck_choice", "完整剧情从卡组选择开始")
	var node: Dictionary = _story_state.get_current_node()
	var choices: Array = node.get("choices", [])
	# 纯净流
	_story_state.apply_outcome(choices[0].get("outcome", {}))
	_expect(_run_state.selected_deck_id == "pure_miracle", "纯净流卡组生效")
	_expect(_run_state.corruption == 0, "纯净流初始腐化 0")
	# 腐化流（重新开始后再选）
	_expect(_story_state.start_story("judgement_chain"), "重新开始完整剧情")
	_expect(_story_state.go_to("n0_deck_choice"), "重新开始后推进到卡组选择")
	choices = _story_state.get_current_node().get("choices", [])
	_story_state.apply_outcome(choices[1].get("outcome", {}))
	_expect(_run_state.selected_deck_id == "corruption_onslaught", "腐化流卡组生效")
	_expect(_run_state.corruption == 10, "腐化流初始腐化 10")

func _test_merged_ending() -> void:
	print("-- 完整剧情融合结局")
	_expect(_story_state.start_story("judgement_chain"), "重新开始完整剧情")
	_expect(_story_state.go_to("icon_ending"), "定位到最终结局节点")
	var ending: Dictionary = _story_state.get_current_node()
	# 组合 1：合唱完成 → 深夜（感染力优先）
	_story_state.evidence = 4
	_run_state.corruption = 13
	_story_state.flags["choir_let_continue"] = true
	var v1: Dictionary = _story_state.pick_variant(ending)
	_expect(str(v1.get("title", "")) == "深夜", "合唱完成 → 「深夜」")
	# 组合 2：高证据 + 私藏保村民 → 真相与废墟
	_story_state.flags.clear()
	_story_state.evidence = 6
	_run_state.corruption = 3
	_story_state.flags["village_alive"] = true
	var v2: Dictionary = _story_state.pick_variant(ending)
	_expect(str(v2.get("title", "")) == "真相与废墟", "证据足且村民存活 → 「真相与废墟」")
	# 组合 3：转交 → 升迁
	_story_state.flags.clear()
	_story_state.evidence = 4
	_run_state.corruption = 0
	_story_state.flags["icon_turned_in"] = true
	var v3: Dictionary = _story_state.pick_variant(ending)
	_expect(str(v3.get("title", "")) == "升迁", "转交圣像 → 「升迁」")
	# 组合 4：默认 → 灰烬中的审判
	_story_state.flags.clear()
	_story_state.evidence = 2
	_run_state.corruption = 0
	var v4: Dictionary = _story_state.pick_variant(ending)
	_expect(str(v4.get("title", "")) == "灰烬中的审判", "其余情况 → 「灰烬中的审判」")
