## 剧情 × 卡牌奖励全链路测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_story_reward_flow.gd
## 覆盖：完整《灯塔与圣像》剧情中，每个事件后奖励入组、每场战斗前牌组持续成长、
##       战斗胜利后剧情正常推进到结局。
extends SceneTree

const StoryStateScript := preload("res://scripts/autoload/story_state.gd")
const RunStateScript := preload("res://scripts/autoload/run_state.gd")
const RewardGenerator := preload("res://scripts/rewards/reward_generator.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== 剧情 × 卡牌奖励全链路测试 ==")
	_test_full_story_reward_flow()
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

func _test_full_story_reward_flow() -> void:
	print("-- 完整剧情：事件奖励 → 战斗 → 推进")
	var run_state = RunStateScript.new()
	var story_state = StoryStateScript.new()
	story_state._run_state = run_state

	_expect(story_state.start_story("judgement_chain"), "完整剧情可加载")
	if not story_state.is_story_active():
		return

	# 开局序章 → 卡组选择：选择纯净卡组
	var prologue: Dictionary = story_state.get_current_node()
	_expect(prologue.get("id") == "n0_prologue", "起点为序章")
	var prologue_choice: Dictionary = prologue["choices"][0]
	story_state.apply_outcome(prologue_choice.get("outcome", {}))
	_expect(story_state.go_to(str(prologue_choice.get("next", ""))), "序章推进到卡组选择")
	var start_node: Dictionary = story_state.get_current_node()
	_expect(start_node.get("id") == "n0_deck_choice", "起点为卡组选择节点")
	var deck_choice: Dictionary = start_node["choices"][0]
	story_state.apply_outcome(deck_choice.get("outcome", {}))
	_expect(run_state.current_deck.size() == 10, "卡组选择后初始牌组 10 张")

	var battle_deck_sizes: Array[int] = []
	var event_rewards := 0
	var safety := 0
	while story_state.is_story_active() and safety < 60:
		safety += 1
		var node: Dictionary = story_state.get_current_node()
		match str(node.get("type", "")):
			"event":
				var choice: Dictionary = node["choices"][0]
				story_state.apply_outcome(choice.get("outcome", {}))
				# 序章/卡组选择等流程节点声明 skip_reward，不弹奖励；其余事件触发三选一 + 搭配赠送
				if not bool(node.get("skip_reward", false)):
					var offer := RewardGenerator.generate_offer(
						run_state.selected_deck_id, run_state.current_deck, run_state.shown_combo_ids
					)
					_expect(offer.size() == 3, "「%s」事件后生成三组候选（实际 %d）" % [
						node.get("title", ""), offer.size()
					])
					if offer.size() == 3:
						var combo: Dictionary = offer[0]
						run_state.mark_combo_shown(str(combo.get("id", "")))
						var added: Array[String] = []
						for cid in combo.get("cards", []):
							added.append(str(cid))
						run_state.add_cards_to_deck(added)
						event_rewards += 1
				_expect(story_state.go_to(str(choice.get("next", ""))), "「%s」推进成功" % node.get("title", ""))
			"battle":
				battle_deck_sizes.append(run_state.current_deck.size())
				story_state.prepare_battle(node)
				var pending: Dictionary = story_state.take_pending_battle()
				_expect(not pending.is_empty(), "「%s」战斗配置就绪" % node.get("title", ""))
				_expect(story_state.advance_from_battle(), "「%s」胜利后剧情推进" % node.get("title", ""))
			"ending":
				story_state.finish_story()

	_expect(event_rewards == 8, "8 个事件各触发一次奖励（实际 %d）" % event_rewards)
	# 剧情含 6 个战斗节点，但「岔路/圣像」是二选一分支，单次流程实际打 5 场
	_expect(battle_deck_sizes.size() == 5, "单次流程共 5 场战斗（实际 %d）" % battle_deck_sizes.size())
	if battle_deck_sizes.size() >= 2:
		_expect(
			battle_deck_sizes[battle_deck_sizes.size() - 1] > battle_deck_sizes[0],
			"最终战牌组大于首战牌组（%d → %d）" % [battle_deck_sizes[0], battle_deck_sizes[battle_deck_sizes.size() - 1]]
		)
	_expect(battle_deck_sizes.is_empty() or battle_deck_sizes[battle_deck_sizes.size() - 1] == 26,
		"最终战前牌组 26 张（10 基础 + 8 事件 × 2，实际 %d）" % (
			battle_deck_sizes[battle_deck_sizes.size() - 1] if not battle_deck_sizes.is_empty() else 0
		))
	print("  牌组成长轨迹：%s" % str(battle_deck_sizes))
