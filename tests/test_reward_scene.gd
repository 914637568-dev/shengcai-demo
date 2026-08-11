## 奖励场景与累积牌组集成测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_reward_scene.gd
## 覆盖：奖励场景可加载且生成三张候选、战斗读取局内累积牌组、
##       破防意图（armor_break）击破格挡后造成伤害。
extends SceneTree

const CardDataScript := preload("res://scripts/cards/card_data.gd")
const Combatant := preload("res://scripts/battle/combatant.gd")
const BattleController := preload("res://scripts/battle/battle_controller.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== 奖励场景与累积牌组集成测试 ==")
	await _run()

func _run() -> void:
	# SceneTree 测试在 _initialize 阶段 add_child 后 _ready 尚未执行（onready 未赋值），
	# 等一帧让 root 正常化后再执行场景断言。
	await process_frame
	await _test_reward_scene_nodes()
	await _test_battle_uses_accumulated_deck()
	_test_armor_break_intent()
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

func _test_reward_scene_nodes() -> void:
	print("-- 奖励场景加载")
	var scene: PackedScene = load("res://scenes/reward/card_reward.tscn")
	_expect(scene != null, "奖励场景可加载")
	if scene == null:
		return
	var node: Control = scene.instantiate()
	root.add_child(node)
	await process_frame
	var cards_box := node.get_node("%CardsBox") as HBoxContainer
	_expect(cards_box != null, "候选卡容器存在")
	_expect(cards_box.get_child_count() == 3, "默认生成三张候选（实际 %d）" % cards_box.get_child_count())
	var skip_button := node.get_node("%SkipButton") as Button
	_expect(
		skip_button != null and not skip_button.get_signal_connection_list("pressed").is_empty(),
		"跳过按钮已连接"
	)
	_expect(not node.get_node("%GiftOverlay").visible, "搭配弹窗默认隐藏")
	node.queue_free()

func _test_battle_uses_accumulated_deck() -> void:
	print("-- 战斗读取局内累积牌组")
	var run_state: Node = root.get_node("RunState")
	run_state.current_deck.assign(["volley_shot", "faith_blade", "battle_roar"])
	var scene: PackedScene = load("res://scenes/battle/battle.tscn")
	_expect(scene != null, "战斗场景可加载")
	if scene == null:
		return
	var node: Control = scene.instantiate()
	root.add_child(node)
	await process_frame
	var controller: RefCounted = node.get("_controller")
	_expect(controller != null, "战斗控制器已构建")
	if controller != null:
		var deck_size: int = controller.deck.draw_pile.size() + controller.deck.hand.size()
		_expect(deck_size == 3, "牌组来自累积状态（3 张，实际 %d）" % deck_size)
	run_state.current_deck.clear()
	node.queue_free()

func _test_armor_break_intent() -> void:
	print("-- 破防处决意图")
	var player := Combatant.new("测试调查官", 80)
	var enemy := Combatant.new("铁面执刑官", 30, 0, [
		{ "type": "armor_break", "amount": 10, "label": "破防处决" }
	])
	var card := CardDataScript.new()
	card.id = "placeholder"
	card.display_name = "占位"
	card.cost = 0
	var controller := BattleController.new(player, [enemy], [card])
	player.gain_block(20)
	controller.end_player_turn()
	_expect(player.block == 0, "玩家格挡被击破")
	_expect(player.hp < 80, "破防后造成伤害（剩余 %d）" % player.hp)
