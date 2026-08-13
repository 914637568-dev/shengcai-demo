## 新故事结构测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_new_stories.gd
## 覆盖：三个新故事（深渊序曲/第七牢房/静默哨站）可加载、所有节点可达、
##       选择指向的下一节点存在、战斗敌人可解析、结局变体完整；
##       旧故事线索（合唱遗物/圣像夹层）已接入结局变体。
extends SceneTree

const StoryStateScript := preload("res://scripts/autoload/story_state.gd")
const RunStateScript := preload("res://scripts/autoload/run_state.gd")
const StoryLoader := preload("res://scripts/data/story_loader.gd")
const EnemyLoader := preload("res://scripts/data/enemy_loader.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== 新故事结构测试 ==")
	for story_id in ["abyss_overture", "cell_seven", "silent_outpost", "grey_crown_archive"]:
		_test_story(story_id)
	_test_grey_crown_archive()
	_test_old_story_clues()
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

func _test_story(story_id: String) -> void:
	print("-- 《%s》" % story_id)
	var story := StoryLoader.load_from_file("res://data/events/%s.json" % story_id)
	_expect(not story.is_empty(), "故事可加载")
	if story.is_empty():
		return
	var nodes: Dictionary = story["nodes"]
	_expect(nodes.has(str(story["start_node"])), "起始节点存在")
	var battle_count := 0
	for nid in nodes:
		var node: Dictionary = nodes[nid]
		match str(node.get("type", "")):
			"event":
				for choice in node.get("choices", []):
					var next_id := str(choice.get("next", ""))
					_expect(nodes.has(next_id), "「%s」选项指向存在节点 %s" % [nid, next_id])
			"battle":
				battle_count += 1
				for entry in node.get("enemies", []):
					var enemy_data = EnemyLoader.load_from_file(
						"res://data/enemies/%s.json" % str(entry.get("id", ""))
					)
					_expect(enemy_data != null, "「%s」敌人 %s 可加载" % [nid, entry.get("id", "")])
				_expect(nodes.has(str(node.get("next", ""))), "「%s」战斗后节点存在" % nid)
			"ending":
				_expect(not node.get("variants", []).is_empty(), "「%s」有结局变体" % nid)
	print("  战斗节点数：%d" % battle_count)

func _test_old_story_clues() -> void:
	print("-- 旧故事线索")
	var run_state = RunStateScript.new()
	var story_state = StoryStateScript.new()
	story_state._run_state = run_state
	# 静默灯塔（独立版）：合唱完成 → 结局出现「合唱的遗物」
	_expect(story_state.start_story("lighthouse_story"), "独立版灯塔可加载")
	story_state.go_to("n7_ending")
	var ending: Dictionary = story_state.get_current_node()
	var variant_titles := []
	for variant in ending.get("variants", []):
		variant_titles.append(str(variant.get("title", "")))
	_expect(variant_titles.has("合唱的遗物"), "灯塔结局含「合唱的遗物」线索变体")
	# 双面圣像（独立版）：私藏圣像带夹层标记 → 结局出现「夹层」
	_expect(story_state.start_story("twin_icon_story"), "独立版圣像可加载")
	story_state.go_to("n3_icon")
	var icon_node: Dictionary = story_state.get_current_node()
	var option_b: Dictionary = icon_node["choices"][1]
	_expect(str(option_b["outcome"]["flags"]).contains("icon_lining"), "私藏圣像带夹层标记")
	story_state.go_to("n5_ending")
	var icon_ending: Dictionary = story_state.get_current_node()
	var icon_titles := []
	for variant in icon_ending.get("variants", []):
		icon_titles.append(str(variant.get("title", "")))
	_expect(icon_titles.has("夹层"), "圣像结局含「夹层」线索变体")
	# 合并版：战后检视选项 + 圣像夹层
	_expect(story_state.start_story("judgement_chain"), "合并剧情可加载")
	story_state.go_to("lt_epilogue")
	var epilogue: Dictionary = story_state.get_current_node()
	var choice_labels := []
	for choice in epilogue.get("choices", []):
		choice_labels.append(str(choice.get("label", "")))
	_expect(choice_labels.has("检视仪式残留"), "灯塔战后含「检视仪式残留」线索选项")
	story_state.go_to("icon_icon")
	var merged_icon: Dictionary = story_state.get_current_node()
	_expect(str(merged_icon["choices"][1]["outcome"]["flags"]).contains("icon_lining"), "合并剧情私藏圣像带夹层标记")

func _test_grey_crown_archive() -> void:
	print("-- 灰冠档案合集")
	var run_state = RunStateScript.new()
	var story_state = StoryStateScript.new()
	story_state._run_state = run_state
	_expect(story_state.start_story("grey_crown_archive"), "灰冠档案可加载")
	_expect(story_state.story_title == "灰冠档案", "标题正确")
	# 四段剧情节点都在
	for node_id in ["n0_deck_choice", "lt_choir", "icon_icon", "ovt_act3", "cel_choice", "out_commander"]:
		_expect(story_state.get_story_node(node_id) != {}, "包含「%s」节点" % node_id)
	# 转场串联
	_expect(story_state.go_to("gc_bridge_1"), "转场壹存在")
	_expect(story_state.go_to("gc_bridge_2"), "转场贰存在")
	_expect(story_state.go_to("gc_bridge_3"), "转场叁存在")
	# 线索证据加成：灯塔检视 +1、第七牢房听他说完 +1
	story_state.go_to("lt_epilogue")
	var epilogue: Dictionary = story_state.get_current_node()
	for choice in epilogue.get("choices", []):
		if str(choice.get("label", "")).begins_with("检视"):
			_expect(int(choice["outcome"].get("evidence", 0)) >= 1, "检视仪式残留提供证据")
	story_state.go_to("cel_night")
	var night: Dictionary = story_state.get_current_node()
	_expect(int(night["choices"][0]["outcome"].get("evidence", 0)) >= 1, "听卡恩说完（烙印）提供证据")
	# 终章变体
	story_state.go_to("gc_finale")
	var finale: Dictionary = story_state.get_current_node()
	var titles := []
	for variant in finale.get("variants", []):
		titles.append(str(variant.get("title", "")))
	_expect(titles.has("灰冠的轮廓") and titles.has("档案残缺") and titles.has("一页空白"),
		"终章按证据分层（灰冠的轮廓/档案残缺/一页空白）")
