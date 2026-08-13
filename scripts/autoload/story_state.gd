## 故事运行状态：承载当前故事、节点定位、叙事变量（证据/情报/影响力/信仰/标记）
## 与待开战斗配置。腐化复用 RunState.corruption（战斗读取同源），避免双份状态。
extends Node

signal story_started(story_id: String)
signal node_changed(node_id: String)
signal story_finished

const StoryLoaderScript := preload("res://scripts/data/story_loader.gd")
const DeckLoaderScript := preload("res://scripts/data/deck_loader.gd")
## M12：决战节点 id（完整剧情决战 / 单章决战），随从与胜利奖励在此生效
const FINAL_BATTLE_IDS: Array[String] = ["lt_final_battle", "n6_final"]

## RunState 节点引用（动态解析：测试 headless 模式不加载 autoload，需手动挂载）
var _run_state: Variant = null

var story_id: String = ""
var story_title: String = ""
var node_id: String = ""
var evidence: int = 0
var intel: int = 0
var influence: int = 0
var faith: int = 0
## 叙事标记：结局判定与跨节点联动（如 vila_trust / boss_buff / village_alive）
var flags: Dictionary = {}

var _nodes: Dictionary = {}
var _pending_battle: Dictionary = {}
## 待开战斗胜利后的下一节点（独立于 pending_battle，避免 take 清空后丢失）
var _battle_next_node: String = ""
## 卡牌奖励界面完成后要前往的节点（story_event 在弹出奖励前写入）
var pending_next_node: String = ""
## 事件奖励节流计数：每隔一个事件给一次卡牌奖励，避免每个事件都弹奖励。
var _events_since_reward: int = 0

## 重置全部故事状态（回到主菜单 / 开始新故事时调用）
func reset() -> void:
	story_id = ""
	story_title = ""
	node_id = ""
	_nodes.clear()
	_pending_battle.clear()
	_battle_next_node = ""
	pending_next_node = ""
	_events_since_reward = 0
	evidence = 0
	intel = 0
	influence = 0
	faith = 0
	flags.clear()
	# 新故事是新整局：清空局内牌组，第一场战斗再从预设写入
	var run_state: Variant = _resolve_run_state()
	if run_state != null:
		run_state.reset_deck()

func _ready() -> void:
	_resolve_run_state()

func _resolve_run_state() -> Variant:
	if _run_state == null:
		# 相对路径：autoload 单例均为 /root 的直接子节点（测试手动挂载时同层级）
		_run_state = get_node_or_null("../RunState")
	return _run_state

func _get_corruption() -> int:
	var run_state: Variant = _resolve_run_state()
	return int(run_state.corruption) if run_state != null else 0

func _set_corruption(value: int) -> void:
	var run_state: Variant = _resolve_run_state()
	if run_state != null:
		run_state.corruption = value

## 按 id 加载故事并定位到起始节点；失败返回 false（保持原状态）
func start_story(p_story_id: String) -> bool:
	var story := StoryLoaderScript.load_from_file("res://data/events/%s.json" % p_story_id)
	if story.is_empty():
		return false
	reset()
	# 新故事是新的整局：腐化归零，后续由卡组选择/事件后果决定走向
	_set_corruption(0)
	story_id = str(story["id"])
	story_title = str(story["title"])
	_nodes = story["nodes"]
	node_id = str(story["start_node"])
	story_started.emit(story_id)
	node_changed.emit(node_id)
	return true

func is_story_active() -> bool:
	return not story_id.is_empty()

## 记录卡牌奖励完成后要前往的节点（story_event 切换奖励场景前写入）
func set_pending_next(nid: String) -> void:
	pending_next_node = nid

## 取出并清空奖励后的目标节点；无记录时返回空字符串
func take_pending_next() -> String:
	var nid := pending_next_node
	pending_next_node = ""
	return nid

## 事件奖励节流：非 skip_reward 事件每两个给一次奖励。
func should_offer_reward(is_eligible: bool) -> bool:
	if not is_eligible:
		return false
	_events_since_reward += 1
	if _events_since_reward >= 2:
		_events_since_reward = 0
		return true
	return false

## 当前节点；无活动故事时返回空字典
func get_current_node() -> Dictionary:
	if not is_story_active():
		return {}
	return get_story_node(node_id)

func get_story_node(nid: String) -> Dictionary:
	return _nodes.get(nid, {})

## 跳转到指定节点；节点不存在时返回 false
func go_to(nid: String) -> bool:
	if not _nodes.has(nid):
		push_error("故事跳转到不存在的节点：%s（%s）" % [nid, story_id])
		return false
	node_id = nid
	node_changed.emit(nid)
	return true

## 应用选项后果：腐化写回 RunState（战斗同源），其余叙事变量累加。
## 腐化允许负值缓冲（如"先审执法记录 -2"抵消后续 +8），战斗读取与界面显示时再取非负。
func apply_outcome(outcome: Dictionary) -> void:
	if outcome.is_empty():
		return
	_set_corruption(_get_corruption() + int(outcome.get("corruption_delta", 0)))
	# 高腐化路线附带诅咒卡：直接塞入局内牌组（如「私藏圣像」→ 虚潮低语）
	if outcome.has("add_curse"):
		var run_state: Variant = _resolve_run_state()
		if run_state != null:
			run_state.add_card_to_deck(str(outcome["add_curse"]))
	# 事件特殊奖励：把指定卡直接加入局内牌组（如「私藏圣像」→ 传奇血誓契约）
	if outcome.has("add_card"):
		var run_state: Variant = _resolve_run_state()
		if run_state != null:
			run_state.add_card_to_deck(str(outcome["add_card"]))
	evidence = maxi(0, evidence + int(outcome.get("evidence", 0)))
	intel = maxi(0, intel + int(outcome.get("intel", 0)))
	influence = maxi(0, influence + int(outcome.get("influence", 0)))
	faith = maxi(0, faith + int(outcome.get("faith", 0)))
	if outcome.has("opening_block"):
		flags["opening_block_bonus"] = int(flags.get("opening_block_bonus", 0)) + int(outcome["opening_block"])
	if outcome.has("deck_id"):
		# 卡组选择：写入 RunState，并立即初始化局内牌组，
		# 这样卡组选择之后的事件奖励会追加到初始牌组之上
		var run_state: Variant = _resolve_run_state()
		if run_state != null:
			run_state.selected_deck_id = str(outcome["deck_id"])
			run_state.current_deck = _load_deck_ids(str(outcome["deck_id"]))
			# M10：按流派给予起始遗物（纯净 → 禁魔锁链，腐化 → 腐化香炉）
			match str(outcome["deck_id"]):
				"pure_miracle":
					run_state.add_relic("mana_lock_chain")
				"corruption_onslaught":
					run_state.add_relic("corruption_incense")
	if outcome.get("reveal_intent", false):
		flags["reveal_intent"] = true
	if outcome.get("boss_buff", false):
		flags["boss_buff"] = true
	for flag_name in outcome.get("flags", []):
		flags[str(flag_name)] = true

## 按卡组预设 id 加载卡牌 id 列表（初始化局内累积牌组用）
func _load_deck_ids(deck_id: String) -> Array[String]:
	var preset := DeckLoaderScript.load_from_file("res://data/decks/%s.json" % deck_id)
	var ids: Array[String] = []
	if preset.is_empty():
		return ids
	for card in preset["cards"]:
		ids.append(str(card.id))
	return ids

## 从战斗节点构造待开战斗配置（供战斗场景读取）；含故事标记修正
func prepare_battle(node: Dictionary) -> void:
	var enemies: Array[Dictionary] = []
	for enemy in node.get("enemies", []):
		enemies.append({
			"id": str(enemy.get("id", "")),
			"count": int(enemy.get("count", 1)),
		})
	var opening_block := int(flags.get("opening_block_bonus", 0))
	# 带上薇拉：她在决战中稳住你的阵脚（+5 开场格挡）
	if flags.get("vila_trust", false):
		opening_block += 5
	# M12：货舱孤女（薇拉随从）——决战开场给 1 张临时「镇定祷词」
	var opening_card := ""
	if flags.get("vila_trust", false) and FINAL_BATTLE_IDS.has(str(node.get("id", ""))):
		opening_card = "calm_prayer"
	# M12：让合唱完成——决战胜利后获得腐化质变卡「副歌回响」
	var victory_card := ""
	if flags.get("choir_let_continue", false) and FINAL_BATTLE_IDS.has(str(node.get("id", ""))):
		victory_card = "chorus_echo"
	_battle_next_node = str(node.get("next", ""))
	_pending_battle = {
		"enemies": enemies,
		"opening_block": opening_block,
		"reveal_intent": bool(flags.get("reveal_intent", false)),
		"boss_buff": bool(flags.get("boss_buff", false)),
		"opening_card": opening_card,
		"victory_card": victory_card,
	}

## 取出并清空待开战斗配置；战斗场景构建完成后调用
func take_pending_battle() -> Dictionary:
	# 必须返回副本：Dictionary 是引用类型，直接 clear 会连返回值一起清空
	var battle: Dictionary = _pending_battle.duplicate()
	_pending_battle.clear()
	return battle

## 战斗胜利后推进到下一节点；返回是否成功
func advance_from_battle() -> bool:
	var next_node := _battle_next_node
	_battle_next_node = ""
	if next_node.is_empty():
		return false
	return go_to(next_node)

## 剧情测试：跳过当前待开战斗，按胜利推进（胜利奖励卡照常入组）。
func skip_battle() -> bool:
	var next_node := _battle_next_node
	_battle_next_node = ""
	var victory_card := str(_pending_battle.get("victory_card", ""))
	_pending_battle.clear()
	if next_node.is_empty():
		return false
	if not victory_card.is_empty():
		var run_state: Variant = _resolve_run_state()
		if run_state != null:
			run_state.add_card_to_deck(victory_card)
	return go_to(next_node)

## 按条件选择结局变体：先匹配非 default，全部不匹配时回退 default
func pick_variant(node: Dictionary) -> Dictionary:
	var fallback: Dictionary = {}
	for variant in node.get("variants", []):
		if not variant is Dictionary:
			continue
		if variant.get("default", false):
			fallback = variant
			continue
		if _variant_matches(variant):
			return variant
	if not fallback.is_empty():
		return fallback
	# 没有 default 时退回第一个变体，保证界面不空白
	var variants: Array = node.get("variants", [])
	if not variants.is_empty():
		return variants[0]
	return {}

func _variant_matches(variant: Dictionary) -> bool:
	if variant.has("evidence_min") and evidence < int(variant["evidence_min"]):
		return false
	if variant.has("evidence_max") and evidence > int(variant["evidence_max"]):
		return false
	if variant.has("corruption_min") and _get_corruption() < int(variant["corruption_min"]):
		return false
	if variant.has("corruption_max") and _get_corruption() > int(variant["corruption_max"]):
		return false
	if variant.has("flag") and not flags.get(str(variant["flag"]), false):
		return false
	if variant.has("not_flag") and flags.get(str(variant["not_flag"]), false):
		return false
	return true

## 结束故事（战斗失败或返回主菜单时调用）
func finish_story() -> void:
	story_finished.emit()
	reset()
