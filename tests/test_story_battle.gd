## 故事战斗集成测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_story_battle.gd
## 覆盖：故事战斗节点 → 全部敌人阵亡 → 胜利信号 → 剧情节点推进；
## 以及战斗 UI 当前目标在敌人死亡后自动切换到下一只。
extends SceneTree

const StoryStateScript := preload("res://scripts/autoload/story_state.gd")
const RunStateScript := preload("res://scripts/autoload/run_state.gd")
const CardLoader := preload("res://scripts/data/card_loader.gd")
const Combatant := preload("res://scripts/battle/combatant.gd")
const BattleController := preload("res://scripts/battle/battle_controller.gd")
const EnemyLoader := preload("res://scripts/data/enemy_loader.gd")

var _failures: int = 0
var _story_state: Variant = null
var _run_state: Variant = null

func _initialize() -> void:
	print("== 故事战斗集成测试 ==")
	_run_state = RunStateScript.new()
	_story_state = StoryStateScript.new()
	_story_state._run_state = _run_state
	_test_full_chain()
	_test_ui_target_switching()
	_test_victory_rewards_config()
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

## M12：决战奖励配置——薇拉随从开场临时卡 / 合唱完成胜利奖励卡
func _test_victory_rewards_config() -> void:
	print("-- 决战奖励配置（镇定祷词 / 副歌回响）")
	_expect(CardLoader.load_from_file("res://data/cards/calm_prayer.json") != null, "镇定祷词可加载")
	_expect(CardLoader.load_from_file("res://data/cards/chorus_echo.json") != null, "副歌回响可加载")
	# 带她走（vila_trust）：决战开场发镇定祷词
	_expect(_story_state.start_story("judgement_chain"), "重新开始完整剧情")
	_story_state.flags["vila_trust"] = true
	_story_state.prepare_battle({"id": "lt_final_battle", "enemies": [], "next": "lt_epilogue"})
	var pending_v: Dictionary = _story_state.take_pending_battle()
	_expect(str(pending_v.get("opening_card", "")) == "calm_prayer", "决战开场配置镇定祷词")
	_expect(int(pending_v.get("opening_block", 0)) == 5, "薇拉随从：决战开场格挡 +5")
	# 让合唱完成（choir_let_continue）：决战胜利后获得副歌回响
	_story_state.flags["vila_trust"] = false
	_story_state.flags["choir_let_continue"] = true
	_story_state.flags["boss_buff"] = true
	_story_state.prepare_battle({"id": "lt_final_battle", "enemies": [], "next": "lt_epilogue"})
	var pending_c: Dictionary = _story_state.take_pending_battle()
	_expect(str(pending_c.get("victory_card", "")) == "chorus_echo", "决战胜利奖励副歌回响")
	_expect(bool(pending_c.get("boss_buff", false)), "合唱完成：Boss 强化保留")
	# 普通战斗不触发
	_story_state.flags["choir_let_continue"] = false
	_story_state.prepare_battle({"id": "lt_harbor", "enemies": [], "next": "x"})
	var pending_n: Dictionary = _story_state.take_pending_battle()
	_expect(
		str(pending_n.get("opening_card", "")) == "" and str(pending_n.get("victory_card", "")) == "",
		"普通战斗无开场/胜利卡"
	)

## 完整链路：故事战斗节点 → 击杀全部 → 胜利信号 → 剧情推进
func _test_full_chain() -> void:
	print("-- 战斗结束 → 剧情推进链路")
	_expect(_story_state.start_story("judgement_chain"), "开始完整剧情")
	_expect(_story_state.go_to("lt_requiem_battle"), "定位到第一场战斗节点")
	_story_state.prepare_battle(_story_state.get_current_node())
	var pending: Dictionary = _story_state.take_pending_battle()
	# 用待开配置构建真实敌人（与 battle.gd._build_story_battle 同路径）
	var enemies: Array[Combatant] = []
	for entry in pending.get("enemies", []):
		var enemy_data = EnemyLoader.load_from_file(
			"res://data/enemies/%s.json" % str(entry.get("id", ""))
		)
		_expect(enemy_data != null, "敌人 %s 可加载" % str(entry.get("id", "")))
		if enemy_data == null:
			continue
		var count := int(entry.get("count", 1))
		for i in count:
			enemies.append(Combatant.new(
				enemy_data.display_name, enemy_data.max_hp,
				enemy_data.base_damage, enemy_data.intents
			))
	_expect(enemies.size() == 2, "第一场战斗有 2 个敌人")
	if enemies.size() < 2:
		return
	var deck_cards: Array[CardData] = [
		CardLoader.load_from_file("res://data/cards/volley_shot.json"),
	]
	var controller := BattleController.new(
		Combatant.new("调查官", 80), enemies, deck_cards, false
	)
	# lambda 修改捕获的局部变量不生效：用引用容器（数组）计数
	var victory_counts := [0]
	controller.battle_finished.connect(func(victory: bool) -> void:
		if victory:
			victory_counts[0] += 1
	)
	enemies[0].take_damage(999)
	controller._check_victory()
	_expect(victory_counts[0] == 0, "第一只阵亡不触发胜利")
	enemies[1].take_damage(999)
	controller._check_victory()
	_expect(victory_counts[0] == 1, "全部阵亡触发胜利")
	_expect(controller.state == controller.State.VICTORY, "战斗进入胜利状态")
	# 战斗胜利后推进剧情（battle.gd._transition_story 调用的是同一方法）
	_expect(_story_state.advance_from_battle(), "战斗胜利后能推进剧情")
	_expect(
		_story_state.get_current_node().get("id", "") == "lt_survivor",
		"推进到幸存者事件"
	)

## 战斗 UI 当前目标切换：第一只阵亡后自动显示第二只
func _test_ui_target_switching() -> void:
	print("-- 当前目标切换")
	# 运行时加载（autoload 标识符在测试脚本启动编译时不可用）
	var battle_ui_script = load("res://scenes/battle/battle.gd")
	_expect(battle_ui_script != null, "战斗场景脚本可加载")
	if battle_ui_script == null:
		return
	var battle_ui: Variant = battle_ui_script.new()
	var enemy1 := Combatant.new("虚潮信徒甲", 20, 6)
	var enemy2 := Combatant.new("虚潮信徒乙", 20, 6)
	var deck_cards: Array[CardData] = [
		CardLoader.load_from_file("res://data/cards/volley_shot.json"),
	]
	var controller := BattleController.new(
		Combatant.new("调查官", 80), [enemy1, enemy2], deck_cards, false
	)
	battle_ui._controller = controller
	_expect(battle_ui._current_enemy() == enemy1, "初始目标为第一只")
	enemy1.take_damage(999)
	_expect(battle_ui._current_enemy() == enemy2, "第一只阵亡后切换到第二只")
	enemy2.take_damage(999)
	_expect(battle_ui._current_enemy() == null, "全部阵亡后无当前目标")
	battle_ui.free()
