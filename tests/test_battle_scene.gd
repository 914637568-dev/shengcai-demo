## 战斗场景冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_battle_scene.gd
## 验证场景可加载、关键 UI 信号已连接（防止再出现"按钮点了没反应"）。
extends SceneTree

var _failures: int = 0

func _initialize() -> void:
	print("== 战斗场景冒烟测试 ==")
	await _test_scene_signals()
	await _test_end_turn_deals_new_hand()
	if _failures == 0:
		print("== 全部测试通过 ==")
		quit(0)
	else:
		printerr("== %d 项测试失败 ==" % _failures)
		quit(1)

func _test_scene_signals() -> void:
	print("-- 场景加载与信号连接")
	var scene: PackedScene = load("res://scenes/battle/battle.tscn")
	_expect(scene != null, "战斗场景可加载")
	if scene == null:
		return

	var node := scene.instantiate()
	var end_turn_button := node.get_node("Margin/Root/TopBar/EndTurnButton") as Button
	_expect(end_turn_button != null, "结束回合按钮存在")
	_expect(
		not end_turn_button.get_signal_connection_list("pressed").is_empty(),
		"结束回合按钮已连接 pressed 信号"
	)
	node.free()

## 复现用户反馈：第一回合结束回合后，新回合 UI 必须有手牌
func _test_end_turn_deals_new_hand() -> void:
	print("-- 结束回合后新回合手牌刷新")
	var scene: PackedScene = load("res://scenes/battle/battle.tscn")
	var node := scene.instantiate()
	root.add_child(node)
	await process_frame

	var hand_box := node.get_node("%HandBox") as HBoxContainer
	_expect(hand_box.get_child_count() == 5, "第 1 回合 UI 显示 5 张手牌")

	var end_turn_button := node.get_node("%EndTurnButton") as Button
	end_turn_button.pressed.emit()
	await process_frame

	_expect(node.get_node("%TurnLabel").text.contains("第 2 回合"), "点击结束后已进入第 2 回合")
	_expect(hand_box.get_child_count() == 5, "第 2 回合 UI 重新显示 5 张手牌")

	node.queue_free()
	await process_frame

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  [通过] %s" % message)
	else:
		_failures += 1
		printerr("  [失败] %s" % message)
