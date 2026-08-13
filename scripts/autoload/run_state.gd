extends Node
## Demo 阶段临时状态：主菜单选择卡组 → 战斗场景读取预设。
## selected_deck_id 为空时使用战斗场景内置的机制演示卡组（原有 STARTING_DECK_IDS）。
## 阶段 3 接入正式 RunState（调查官选择/腐化/局内进度）后替换。
var selected_deck_id: String = ""
## 整局腐化值：Demo 阶段由主菜单固定给定（腐化流入口 = 10，纯净流 = 0），
## 战斗中不变化，腐化卡按该值缩放（如「深渊凝视」8 + 1×腐化）。
var corruption: int = 0
## 剧情测试模式：为 true 时跳过所有战斗节点，直接按胜利推进剧情。
var skip_battles: bool = false
## 局内牌组（跨战斗累积）：新故事开始时清空，第一场战斗从所选预设写入，
## 之后每次卡牌奖励把新卡追加进来。为空时战斗回退到按预设加载。
var current_deck: Array[String] = []
## 已展示过的奖励组合 id（跨事件记录）：已出现的组合后续可再次出现，
## 但优先展示未出现过的组合，保证八个回合的奖励多样。
var shown_combo_ids: Array[String] = []
## 整局遗物（卡组选择时按流派给予）：纯净 → 禁魔锁链，腐化 → 腐化香炉
var relics: Array[String] = []

## 把一张卡加入局内牌组（卡牌奖励追加用）
func add_card_to_deck(card_id: String) -> void:
	current_deck.append(card_id)

## 把一组卡加入局内牌组（三选一 + 搭配赠送统一入口）
func add_cards_to_deck(card_ids: Array) -> void:
	for card_id in card_ids:
		current_deck.append(str(card_id))

## 统计某张卡在局内牌组中的数量（奖励池去重用）
func count_card_in_deck(card_id: String) -> int:
	var count := 0
	for cid in current_deck:
		if cid == card_id:
			count += 1
	return count

## 局内牌组是否包含某张卡
func deck_contains(card_id: String) -> bool:
	return current_deck.has(card_id)

## 清空局内牌组（新故事开始时调用）
func reset_deck() -> void:
	current_deck.clear()
	shown_combo_ids.clear()
	# 新整局同时清空遗物，由卡组选择重新给予
	relics.clear()

## 把遗物加入整局（卡组选择时调用）
func add_relic(relic_id: String) -> void:
	if not relics.has(relic_id):
		relics.append(relic_id)

## 记录一组已展示的奖励组合
func mark_combo_shown(combo_id: String) -> void:
	if not shown_combo_ids.has(combo_id):
		shown_combo_ids.append(combo_id)
