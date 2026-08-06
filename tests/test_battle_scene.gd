## 战斗场景冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_battle_scene.gd
## 验证场景可加载、关键 UI 信号已连接（防止再出现"按钮点了没反应"）。
extends SceneTree

var _failures: int = 0

func _initialize() -> void:
	print("== 战斗场景冒烟测试 ==")
	var scene: PackedScene = load("res://scenes/battle/battle.tscn")
	_expect(scene != null, "战斗场景可加载")
	if scene == null:
		quit(1)
		return

	var node := scene.instantiate()
	var end_turn_button := node.get_node("Margin/Root/TopBar/EndTurnButton") as Button
	_expect(end_turn_button != null, "结束回合按钮存在")
	_expect(
		not end_turn_button.get_signal_connection_list("pressed").is_empty(),
		"结束回合按钮已连接 pressed 信号"
	)
	node.free()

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
