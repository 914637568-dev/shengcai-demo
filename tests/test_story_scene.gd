## 故事事件场景冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_story_scene.gd
## 覆盖：场景加载、后果弹窗节点存在、继续按钮信号连接、后果描述文本生成。
extends SceneTree

var _failures: int = 0

func _initialize() -> void:
	print("== 故事事件场景测试 ==")
	_test_scene_nodes()
	_test_outcome_description()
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

func _test_scene_nodes() -> void:
	print("-- 场景节点与信号")
	var scene: PackedScene = load("res://scenes/encounter/story_event.tscn")
	_expect(scene != null, "事件场景可加载")
	if scene == null:
		return
	var node: Variant = scene.instantiate()
	_expect(node.get_node("%OutcomeOverlay") != null, "后果弹窗覆盖层存在")
	_expect(node.get_node("%OutcomeTextLabel") != null, "后果文本标签存在")
	_expect(node.get_node("%OutcomeContinueButton") != null, "后果继续按钮存在")
	var continue_button: Button = node.get_node("%OutcomeContinueButton")
	_expect(
		not continue_button.get_signal_connection_list("pressed").is_empty(),
		"后果继续按钮已连接 pressed 信号"
	)
	_expect(not node.get_node("%OutcomeOverlay").visible, "后果弹窗默认隐藏")
	node.free()

func _test_outcome_description() -> void:
	print("-- 后果描述文本")
	var scene: PackedScene = load("res://scenes/encounter/story_event.tscn")
	if scene == null:
		return
	var node: Variant = scene.instantiate()
	var full_outcome := {
		"corruption_delta": 3,
		"evidence": 2,
		"intel": 15,
		"influence": 20,
		"faith": 15,
		"opening_block": 8,
		"reveal_intent": true,
		"flags": ["vila_trust", "boss_buff"],
	}
	var lines: Array = node._describe_outcome(full_outcome)
	_expect(not lines.is_empty(), "有后果时生成描述")
	_expect(lines.has("腐化 +3"), "描述包含腐化变化")
	_expect(lines.has("证据 +2"), "描述包含证据变化")
	_expect(lines.has("情报 +15"), "描述包含情报变化")
	_expect(lines.has("影响力 +20"), "描述包含影响力变化")
	_expect(lines.has("信仰 +15"), "描述包含信仰变化")
	_expect(lines.has("下一场战斗开局格挡 +8"), "描述包含开场格挡")
	_expect(lines.has("获得敌方意图情报"), "描述包含意图情报")
	_expect(lines.has("薇拉信任你：决战开场格挡 +5"), "描述包含叙事标记")
	_expect(lines.has("最终 Boss 获得强化"), "描述包含 Boss 强化")
	# 负向后果与卡组选择
	var negative := {
		"corruption_delta": -2,
		"evidence": -2,
		"deck_id": "pure_miracle",
	}
	var neg_lines: Array = node._describe_outcome(negative)
	_expect(neg_lines.has("腐化 -2"), "负向腐化正确显示")
	_expect(neg_lines.has("证据 -2"), "负向证据正确显示")
	_expect(neg_lines.has("卡组：「基础卡组 · 纯净倾向」"), "卡组选择显示名称")
	# 空后果直接返回空（无弹窗直接前进）
	_expect(node._describe_outcome({}).is_empty(), "空后果返回空描述")
	node.free()
