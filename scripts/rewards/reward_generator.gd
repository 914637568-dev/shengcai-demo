## 卡牌奖励生成器（组合包版）：30 张奖励卡两两组合成 15 组，
## 每个事件随机展示 3 组候选，玩家选择 1 组（2 张卡一起入组）。
## 规则：
##  - 按所选卡组倾向加权（纯净偏 pure 组合，腐化偏 corruption 组合）；
##  - 优先展示未出现过的组合，已出现过的组合作为候补（可重复出现）；
##  - 含已拿卡的组合权重降低（拿过的尽量别出现）。
## 纯 id 逻辑，不解析卡牌内容。
class_name RewardGenerator
extends RefCounted

const RewardLoaderScript := preload("res://scripts/rewards/reward_loader.gd")
const OFFER_COUNT := 3

## 生成最多 3 个组合候选；每个组合为 { id, cards: [卡A, 卡B], theme }
static func generate_offer(
	theme_id: String = "",
	deck: Array[String] = [],
	shown_combo_ids: Array[String] = []
) -> Array[Dictionary]:
	var config := RewardLoaderScript.load_config()
	if config.is_empty():
		return []
	var combos: Array = config.get("combos", [])
	var theme_weights: Dictionary = config.get("theme_weights", {}).get(theme_id, {})

	# 分组：未展示过的组合优先，已展示过的组合作为候补（满足"可重复出现"）
	var unseen: Array = []
	var seen: Array = []
	for combo in combos:
		if shown_combo_ids.has(str(combo.get("id", ""))):
			seen.append(combo)
		else:
			unseen.append(combo)

	var offer: Array[Dictionary] = []
	offer.append_array(_pick_combos(unseen, theme_weights, deck, OFFER_COUNT))
	if offer.size() < OFFER_COUNT:
		offer.append_array(_pick_combos(seen, theme_weights, deck, OFFER_COUNT - offer.size()))
	return offer

## 从组合池加权抽取 count 个不同组合
static func _pick_combos(pool: Array, theme_weights: Dictionary, deck: Array[String], count: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var pool_copy := pool.duplicate()
	while result.size() < count and not pool_copy.is_empty():
		var combo := _weighted_pick_combo(pool_copy, theme_weights, deck)
		pool_copy.erase(combo)
		result.append(combo)
	return result

## 加权随机抽取一个组合
static func _weighted_pick_combo(pool: Array, theme_weights: Dictionary, deck: Array[String]) -> Dictionary:
	var total := 0.0
	for combo in pool:
		total += _combo_weight(combo, theme_weights, deck)
	var roll := randf() * total
	for combo in pool:
		roll -= _combo_weight(combo, theme_weights, deck)
		if roll <= 0.0:
			return combo
	return pool[pool.size() - 1]

## 组合权重：主题加权 + 已拿卡惩罚（每张已拿 -1，最低 0.2 保证仍可能出现）
static func _combo_weight(combo: Dictionary, theme_weights: Dictionary, deck: Array[String]) -> float:
	var w := 1.0
	var theme := str(combo.get("theme", "neutral"))
	w += float(theme_weights.get(theme, 0))
	var taken := 0
	for cid in combo.get("cards", []):
		if deck.has(str(cid)):
			taken += 1
	w -= float(taken)
	return maxf(0.2, w)
