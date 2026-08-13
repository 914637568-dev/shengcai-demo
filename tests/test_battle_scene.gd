## 战斗场景冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_battle_scene.gd
## 验证场景可加载、关键 UI 信号已连接（防止再出现"按钮点了没反应"）。
extends SceneTree

var _failures: int = 0

func _initialize() -> void:
	print("== 战斗场景冒烟测试 ==")
	await _test_scene_signals()
	await _test_end_turn_deals_new_hand()
	await _test_attack_visual_feedback()
	await _test_input_lock_prevents_double_play()
	await _test_log_does_not_push_hand_out()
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
	_expect(node.get_node("%PlayerStatusLabel") != null, "玩家状态标签存在")
	_expect(node.get_node("%EnemyStatusLabel") != null, "敌人状态标签存在")
	_expect(node.get_node("%PlayerHpBarFill") != null, "玩家血条存在")
	_expect(node.get_node("%EnemyHpBarFill") != null, "敌人血条存在")
	# 防回归：战斗只从初始卡组抽牌，M4 状态卡必须进初始卡组才能被抽到
	var starting_deck: Array = node.STARTING_DECK_IDS
	_expect(starting_deck.has("battle_roar") and starting_deck.has("rose_beads"), "初始卡组包含力量/信仰卡")
	_expect(
		starting_deck.has("faith_blade") and starting_deck.has("rose_beads"),
		"初始卡组包含信仰缩放卡"
	)
	_expect(
		starting_deck.has("gas_grenade") and starting_deck.has("dragon_breath"),
		"初始卡组包含中毒/燃烧卡"
	)
	_expect(
		starting_deck.has("intimidating_shot")
		and starting_deck.has("armor_piercing_sting")
		and starting_deck.has("annihilate_shot"),
		"初始卡组包含虚弱/易伤/歼灭卡"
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
	var player_status := node.get_node("%PlayerStatusLabel") as Label
	var enemy_status := node.get_node("%EnemyStatusLabel") as Label
	_expect(
		player_status.text == "状态：—" and enemy_status.text == "状态：—",
		"开局双方无状态"
	)
	# M4 扩展：意图显示数值，玩家能对着数字决策
	var enemy_intent := node.get_node("%EnemyIntentLabel") as Label
	_expect(
		enemy_intent.text.contains("亵渎之雷") and enemy_intent.text.contains("10"),
		"敌人意图显示攻击数值"
	)
	# 防回归：满血时血条必须满宽（背景条拉伸不得让填充显得不满）
	var enemy_bar := node.get_node("%EnemyHpBarFill") as ColorRect
	_expect(absf(enemy_bar.size.x - 200.0) < 0.5, "Boss 满血时血条满宽")

	var end_turn_button := node.get_node("%EndTurnButton") as Button
	end_turn_button.pressed.emit()
	# 结束回合现在有 0.45 秒"敌人行动中"过程，等它完成再断言
	await create_timer(0.6).timeout

	_expect(node.get_node("%TurnLabel").text.contains("第 2 回合"), "点击结束后已进入第 2 回合")
	_expect(hand_box.get_child_count() == 5, "第 2 回合 UI 重新显示 5 张手牌")
	# 修复防回归：意图必须在新回合开始立即切换（不等玩家出牌）
	var next_intent := node.get_node("%EnemyIntentLabel") as Label
	_expect(next_intent.text.contains("深渊蓄力"), "新回合开始即显示下一意图（蓄力）")
	# 防回归：回合结束后按钮必须解锁（_is_animating 复位后再刷新状态）
	_expect(not end_turn_button.disabled, "第 2 回合结束回合按钮可用")

	node.queue_free()
	await process_frame

## 防回归：日志过长时（多回合后）不得把卡牌/按钮挤出屏幕
func _test_log_does_not_push_hand_out() -> void:
	print("-- 日志过长不挤出手牌区")
	var scene: PackedScene = load("res://scenes/battle/battle.tscn")
	var node := scene.instantiate()
	root.add_child(node)
	await process_frame

	var log_scroll := node.get_node("%LogScroll") as ScrollContainer
	_expect(log_scroll != null, "日志滚动容器存在")

	var hand_box := node.get_node("%HandBox") as HBoxContainer
	var end_turn_button := node.get_node("%EndTurnButton") as Button
	end_turn_button.pressed.emit()
	await create_timer(0.6).timeout
	var height_after_1 := log_scroll.size.y
	for i in 3:
		end_turn_button.pressed.emit()
		await create_timer(0.6).timeout

	var viewport_h := node.get_viewport().get_visible_rect().size.y
	_expect(
		hand_box.global_position.y + hand_box.size.y <= viewport_h + 1.0,
		"4 个回合后手牌区仍在屏幕内"
	)
	# 修复本质：滚动区高度由布局分配，不随日志行数增长
	_expect(absf(log_scroll.size.y - height_after_1) < 1.0, "日志区高度不随日志增长")

	node.queue_free()
	await process_frame

## M6 防回归：出牌动画期间连点第二下应被输入锁拒绝（敌人只受一次伤害）
func _test_input_lock_prevents_double_play() -> void:
	print("-- M6 输入锁：动画期间连点不出第二张")
	var scene: PackedScene = load("res://scenes/battle/battle.tscn")
	var node := scene.instantiate()
	root.add_child(node)
	await process_frame

	var ctrl: BattleController = node._controller
	var hand_box := node.get_node("%HandBox") as HBoxContainer
	var attack_idx := -1
	for i in ctrl.deck.hand.size():
		if ctrl.deck.hand[i].damage > 0:
			attack_idx = i
			break
	_expect(attack_idx >= 0, "手牌有攻击卡")
	if attack_idx < 0:
		node.queue_free()
		await process_frame
		return

	var card := ctrl.deck.hand[attack_idx]
	var hp_before := ctrl.enemies[0].hp
	var attack_widget := hand_box.get_child(attack_idx) as Control
	var attack_button := attack_widget.get_child(0) as Button
	# 同一按钮连点两次：第二次必须被输入锁吞掉
	attack_button.pressed.emit()
	attack_button.pressed.emit()
	await process_frame
	_expect(
		ctrl.enemies[0].hp == hp_before - card.damage,
		"连点第二下被拒绝，敌人只受到一次伤害"
	)

	node.queue_free()
	await process_frame

## M5 防回归：出牌要有可见反馈（飘字/横幅），血条要随伤害变短
func _test_attack_visual_feedback() -> void:
	print("-- M5 出牌/受伤反馈（飘字 + 血条）")
	var scene: PackedScene = load("res://scenes/battle/battle.tscn")
	var node := scene.instantiate()
	root.add_child(node)
	await process_frame

	var hand_box := node.get_node("%HandBox") as HBoxContainer
	var ctrl: BattleController = node._controller
	var attack_idx := -1
	for i in ctrl.deck.hand.size():
		if ctrl.deck.hand[i].damage > 0:
			attack_idx = i
			break
	_expect(attack_idx >= 0, "第 1 回合手牌有攻击卡")
	var attack_widget := hand_box.get_child(attack_idx) as Control
	var attack_button: Button = null
	if attack_widget != null and attack_widget.get_child_count() > 0:
		attack_button = attack_widget.get_child(0) as Button
	_expect(attack_button != null, "第 1 回合手牌有攻击卡按钮")
	if attack_button == null:
		node.queue_free()
		await process_frame
		return

	attack_button.pressed.emit()
	await process_frame
	_expect(node.get_node_or_null("DamagePopup") != null, "攻击后出现伤害飘字")
	_expect(node.get_node_or_null("CardBanner") != null, "出牌后出现卡名横幅")

	# 血条是 0.25 秒平滑动画，等动画跑完再断言宽度变短
	await create_timer(0.35).timeout
	var enemy_bar := node.get_node("%EnemyHpBarFill") as ColorRect
	_expect(enemy_bar.size.x < 200.0, "敌人血条随伤害变短")

	node.queue_free()
	await process_frame

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  [通过] %s" % message)
	else:
		_failures += 1
		printerr("  [失败] %s" % message)
