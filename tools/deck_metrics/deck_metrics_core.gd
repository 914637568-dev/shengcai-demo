## 卡组构筑验证工具核心（无 UI，headless 可运行）。
## 对应《审判之锤_细化设计文档.md》3.4.5 验证方法：
##   连击达成率 / 卡手率 / 成型速度 / 方差 / 废卡率
## 连击达成率用精确组合计数（容斥原理）而非抽样，无随机误差；
## 随机性只出现在"奖励抽取"的成型模拟中（每局用独立种子）。
extends RefCounted

const CardLoader := preload("res://scripts/data/card_loader.gd")

const DEFAULT_CONFIG_PATH := "res://tools/deck_metrics/run_config.json"
const DEFAULT_COMBO_DEFS_PATH := "res://tools/deck_metrics/combo_defs.json"
const DEFAULT_DEMO_CARDS_DIR := "res://tools/deck_metrics/demo_cards"

## 全局卡池：正式卡 data/cards/ + 演示卡 demo_cards/（隔离，不污染正式卡池）
var cards_by_id: Dictionary = {}
## 连击定义：id -> { id, name, anchor, groups }
var combo_defs: Dictionary = {}

var config: Dictionary = {}

var _combo_rate_memo: Dictionary = {}
var _detail_memo: Dictionary = {}
var _detail: Dictionary = {}

func _init(config_path := DEFAULT_CONFIG_PATH, combo_defs_path := DEFAULT_COMBO_DEFS_PATH) -> void:
	config = _load_json(config_path)
	combo_defs = _load_combos(combo_defs_path)
	_load_cards()
	_validate_combos()

## ---------- 加载 ----------

static func _load_json(path: String) -> Dictionary:
	var json := JSON.new()
	var err := json.parse(FileAccess.get_file_as_string(path))
	if err != OK:
		push_error("JSON 解析失败：%s（行 %d：%s）" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	if json.data is Dictionary:
		return json.data
	push_error("JSON 顶层必须是对象：%s" % path)
	return {}

func _load_cards() -> void:
	for card in CardLoader.load_from_dir("res://data/cards/"):
		cards_by_id[card.id] = card
	if bool(config.get("load_demo_cards", true)):
		for card in CardLoader.load_from_dir(DEFAULT_DEMO_CARDS_DIR):
			if cards_by_id.has(card.id):
				push_warning("演示卡与正式卡 ID 冲突，已跳过：%s" % card.id)
			else:
				cards_by_id[card.id] = card

func _load_combos(path: String) -> Dictionary:
	var raw := _load_json(path)
	var result := {}
	for combo in raw.get("combos", []):
		if not combo is Dictionary:
			continue
		var id := str(combo.get("id", "")).strip_edges()
		if id.is_empty():
			continue
		var groups: Array[Dictionary] = []
		for cid in combo.get("required_ids", []):
			groups.append({"type": "id", "value": str(cid)})
		var tags: Dictionary = combo.get("required_tags", {})
		for tag in tags:
			var count := int(tags[tag])
			if count != 1:
				# 当前容斥模型支持"每组至少 1 张"；多张同标签需求需扩展模型
				push_warning("连击 %s 的标签 %s 要求 %d 张，暂只支持 1 张，已忽略" % [id, tag, count])
				continue
			groups.append({"type": "tag", "value": str(tag)})
		result[id] = {
			"id": id,
			"name": str(combo.get("name", id)),
			"anchor": str(combo.get("anchor", id)),
			"groups": groups,
		}
	return result

func _validate_combos() -> void:
	for combo_id in combo_defs.keys():
		var combo: Dictionary = combo_defs[combo_id]
		for group in combo.get("groups", []):
			if group["type"] == "id" and not cards_by_id.has(group["value"]):
				push_warning("连击 %s 引用了卡池中不存在的卡：%s" % [combo_id, group["value"]])
			if group["type"] == "tag":
				var found := false
				for card in cards_by_id.values():
					if card.tags.has(group["value"]):
						found = true
						break
				if not found:
					push_warning("连击 %s 的标签没有任何卡携带：%s" % [combo_id, group["value"]])

## ---------- 卡组工具 ----------

func starter_deck() -> Array:
	var result: Array = []
	var spec: Dictionary = config.get("starter_deck", {})
	for cid in spec.keys():
		if not cards_by_id.has(cid):
			push_warning("起始卡组引用了未知卡：%s" % cid)
			continue
		for i in int(spec[cid]):
			result.append(str(cid))
	return result

static func _deck_key(deck: Array) -> String:
	var counts := {}
	for cid in deck:
		counts[cid] = int(counts.get(cid, 0)) + 1
	var parts: Array[String] = []
	for cid in counts.keys():
		parts.append("%s:%d" % [cid, counts[cid]])
	parts.sort()
	return ",".join(parts)

static func _nCk(n: int, k: int) -> int:
	if k < 0 or n < 0 or k > n:
		return 0
	if k > n - k:
		k = n - k
	var result := 1
	for i in range(k):
		result = result * (n - i) / (i + 1)
	return result

static func _popcount(x: int) -> int:
	var c := 0
	while x > 0:
		x &= x - 1
		c += 1
	return c

static func _ratio(num: int, den: int) -> float:
	return float(num) / float(den) if den > 0 else 0.0

static func percentile(values: Array, p: float) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	if sorted.is_empty():
		return 0.0
	var idx := int(ceil(p / 100.0 * sorted.size())) - 1
	idx = clampi(idx, 0, sorted.size() - 1)
	return float(sorted[idx])

func _card_in_group(card, group: Dictionary) -> bool:
	if card == null:
		return false
	if group["type"] == "id":
		return card.id == group["value"]
	return card.tags.has(group["value"])

## ---------- 指标：连击达成率（精确组合计数） ----------

## 起手 hand_size 张中至少包含每组 1 张（无能量约束）的概率。
func combo_rate(deck: Array, combo_id: String) -> float:
	if not combo_defs.has(combo_id):
		push_error("未知连击：%s" % combo_id)
		return 0.0
	var combo: Dictionary = combo_defs[combo_id]
	var key := "%s|%s" % [combo_id, _deck_key(deck)]
	if _combo_rate_memo.has(key):
		return _combo_rate_memo[key]
	var groups: Array = combo.get("groups", [])
	var n := deck.size()
	var h := mini(int(config.get("hand_size", 5)), n)
	if groups.is_empty():
		_combo_rate_memo[key] = 1.0
		return 1.0
	# 每张卡属于哪些组（位掩码）
	var card_masks: Array[int] = []
	for cid in deck:
		var card = cards_by_id.get(cid)
		var mask := 0
		for gi in groups.size():
			if _card_in_group(card, groups[gi]):
				mask |= 1 << gi
		card_masks.append(mask)
	var g := groups.size()
	var ok_hands := 0.0
	var total := float(_nCk(n, h))
	# 容斥：ok = Σ_S (-1)^|S| × C(n - |union(S)|, h)
	for subset in range(1 << g):
		var union_count := 0
		for i in n:
			if card_masks[i] & subset != 0:
				union_count += 1
		var remaining := n - union_count
		var term := float(_nCk(remaining, h)) if remaining >= h else 0.0
		if _popcount(subset) % 2 == 0:
			ok_hands += term
		else:
			ok_hands -= term
	var rate := ok_hands / total if total > 0.0 else 0.0
	_combo_rate_memo[key] = rate
	return rate

## ---------- 指标：可打出达成率 / 卡手率（手牌枚举，精确） ----------

## 返回 { combo_rate, playable_rate, dead_rate }
## playable_rate：起手满足连击且能量足够按序打出的比例（总费用 ≤ 能量，牌序可行）。
## dead_rate：起手"最多只能花出 < dead_energy_floor 能量"的比例（无事可做 / 能量打不满）。
func deck_detail_stats(deck: Array, combo_id: String) -> Dictionary:
	var key := "%s|%s" % [combo_id, _deck_key(deck)]
	if _detail_memo.has(key):
		return _detail_memo[key]
	var combo: Dictionary = combo_defs.get(combo_id, {})
	var groups: Array = combo.get("groups", [])
	var n := deck.size()
	var h := mini(int(config.get("hand_size", 5)), n)
	_detail = {
		"deck": deck,
		"groups": groups,
		"full_mask": (1 << groups.size()) - 1,
		"energy": int(config.get("energy", 3)),
		"dead_floor": float(config.get("dead_energy_floor", 1.0)),
		"total": 0,
		"combo_hits": 0,
		"playable_hits": 0,
		"dead_hits": 0,
	}
	_comb_detail(0, h, [])
	var result := {
		"combo_rate": _ratio(_detail["combo_hits"], _detail["total"]),
		"playable_rate": _ratio(_detail["playable_hits"], _detail["total"]),
		"dead_rate": _ratio(_detail["dead_hits"], _detail["total"]),
	}
	_detail_memo[key] = result
	return result

func _comb_detail(start: int, need: int, chosen: Array) -> void:
	if need == 0:
		_eval_hand(chosen)
		return
	var deck: Array = _detail["deck"]
	var n := deck.size()
	for i in range(start, n - need + 1):
		chosen.append(i)
		_comb_detail(i + 1, need - 1, chosen)
		chosen.pop_back()

func _eval_hand(chosen: Array) -> void:
	var deck: Array = _detail["deck"]
	var groups: Array = _detail["groups"]
	var full_mask: int = _detail["full_mask"]
	var group_mask := 0
	var costs: Array[int] = []
	var chosen_masks: Array[int] = []
	for idx in chosen:
		var card = cards_by_id.get(deck[idx])
		costs.append(int(card.cost))
		var cmask := 0
		for gi in groups.size():
			if _card_in_group(card, groups[gi]):
				cmask |= 1 << gi
		chosen_masks.append(cmask)
		group_mask |= cmask
	_detail["total"] = int(_detail["total"]) + 1
	if group_mask == full_mask:
		_detail["combo_hits"] = int(_detail["combo_hits"]) + 1
		if _min_combo_cost(chosen_masks, costs, full_mask) <= int(_detail["energy"]):
			_detail["playable_hits"] = int(_detail["playable_hits"]) + 1
	if _max_spend(costs, int(_detail["energy"])) < float(_detail["dead_floor"]):
		_detail["dead_hits"] = int(_detail["dead_hits"]) + 1

static func _min_combo_cost(masks: Array, costs: Array, full_mask: int) -> int:
	var best := 1 << 30
	var m := masks.size()
	for subset in range(1 << m):
		var smask := 0
		var scost := 0
		for i in m:
			if subset & (1 << i) != 0:
				smask |= int(masks[i])
				scost += int(costs[i])
		if smask == full_mask and scost < best:
			best = scost
	return best

static func _max_spend(costs: Array, capacity: int) -> int:
	var best := 0
	var m := costs.size()
	for subset in range(1 << m):
		var s := 0
		for i in m:
			if subset & (1 << i) != 0:
				s += int(costs[i])
		if s <= capacity and s > best:
			best = s
	return best

## ---------- 奖励池 ----------

func _pool(anchor_cfg: Dictionary, key: String) -> Array:
	var explicit: Array = anchor_cfg.get(key, [])
	var result: Array = []
	for cid in explicit:
		if cards_by_id.has(cid):
			result.append(str(cid))
		else:
			push_warning("奖励池引用了未知卡：%s" % cid)
	return result

func _general_pool(anchor_id: String) -> Array:
	var anchor_cfg: Dictionary = config.get("anchors", {}).get(anchor_id, {})
	var explicit: Array = anchor_cfg.get("general_pool", [])
	if explicit.size() > 0:
		return _pool(anchor_cfg, "general_pool")
	var excluded := {}
	for cid in _pool(anchor_cfg, "pool"):
		excluded[cid] = true
	var result: Array = []
	for cid in cards_by_id.keys():
		if excluded.has(cid):
			continue
		var card = cards_by_id[cid]
		if card.rarity == "starter" or card.rarity == "curse":
			continue
		result.append(cid)
	return result

func _roll_rewards(rng: RandomNumberGenerator, anchor_pool: Array, general_pool: Array, count: int, ratio: float) -> Array:
	var offers: Array = []
	for k in count:
		var use_anchor := anchor_pool.size() > 0 and rng.randf() < ratio
		var pool := anchor_pool if use_anchor else general_pool
		if pool.is_empty():
			pool = general_pool if not general_pool.is_empty() else anchor_pool
		if pool.is_empty():
			break
		offers.append(pool[rng.randi_range(0, pool.size() - 1)])
	return offers

## 套件保底（设计文档 3.4.2/3.4.3）：卡组缺某核心件时，把本场第一个奖励替换为缺失件。
func _inject_missing_piece(offers: Array, deck: Array, combo: Dictionary, anchor_pool: Array, general_pool: Array) -> Array:
	if offers.is_empty():
		return offers
	for group in combo.get("groups", []):
		if _deck_has_group(deck, group):
			continue
		var piece := _find_piece(anchor_pool, group)
		if piece.is_empty():
			piece = _find_piece(general_pool, group)
		if not piece.is_empty():
			offers[0] = piece
			break
	return offers

func _deck_has_group(deck: Array, group: Dictionary) -> bool:
	for cid in deck:
		if _card_in_group(cards_by_id.get(cid), group):
			return true
	return false

func _find_piece(pool: Array, group: Dictionary) -> String:
	for cid in pool:
		if _card_in_group(cards_by_id.get(cid), group):
			return str(cid)
	return ""

## ---------- 指标：成型速度 / 方差 / 废卡率 ----------

func _is_combo_piece(card_id: String, combo: Dictionary) -> bool:
	var card = cards_by_id.get(card_id)
	for group in combo.get("groups", []):
		if group["type"] == "id" and group["value"] == card_id:
			return true
		if group["type"] == "tag" and card != null and card.tags.has(group["value"]):
			return true
	return false

func _better(a: String, b: String, combo: Dictionary) -> bool:
	if b.is_empty():
		return true
	var pa := _is_combo_piece(a, combo)
	var pb := _is_combo_piece(b, combo)
	if pa != pb:
		return pa
	var ca := int(cards_by_id[a].cost)
	var cb := int(cards_by_id[b].cost)
	if ca != cb:
		return ca < cb
	return a < b

## 成型模拟：每局从起始卡组出发，每场战斗后按锚点规则抽 3 选 1 奖励
## （60% 锚点池 + 40% 全池），贪心选"连击达成率提升最大"的卡。
## 返回成型战斗序号分布（未成型按 max_battles+1 计）、成型率、
## 方差（P90-P10）、废卡率等。run_count/threshold/max_battles 传 -1 时用配置默认值。
func simulate_formation(combo_id: String, run_count: int = -1, threshold: float = -1.0, max_battles: int = -1) -> Dictionary:
	var combo: Dictionary = combo_defs.get(combo_id, {})
	if combo.is_empty():
		push_error("未知连击：%s" % combo_id)
		return {}
	var anchor_id: String = combo.get("anchor", combo_id)
	var anchor_cfg: Dictionary = config.get("anchors", {}).get(anchor_id, {})
	if run_count < 0:
		run_count = int(config.get("runs", 100))
	if threshold < 0.0:
		threshold = float(config.get("formation_threshold", 0.25))
	if max_battles < 0:
		max_battles = int(config.get("max_battles", 8))

	var starter := starter_deck()
	var anchor_pool := _pool(anchor_cfg, "pool")
	var general_pool := _general_pool(anchor_id)
	var rewardable := {}
	for cid in anchor_pool:
		rewardable[cid] = true
	for cid in general_pool:
		rewardable[cid] = true

	var rng := RandomNumberGenerator.new()
	var base_seed := int(config.get("seed", 20260808))
	var offers_count := int(config.get("reward_offers", 3))
	var ratio := float(config.get("anchor_reward_ratio", 0.6))

	var formations: Array[int] = []
	var pieces_complete_battles: Array[int] = []
	var final_rates: Array[float] = []
	var final_decks: Array = []
	var pick_counts := {}
	var offer_counts := {}
	var formed_count := 0
	var deck_size_sum := 0

	for run in run_count:
		rng.seed = base_seed + run
		var deck: Array = starter.duplicate()
		var formed_at := 0
		var pieces_at := 0
		for battle in range(1, max_battles + 1):
			if combo_rate(deck, combo_id) >= threshold:
				formed_at = battle
				break
			var offers := _roll_rewards(rng, anchor_pool, general_pool, offers_count, ratio)
			if bool(config.get("guarantee_missing_piece", true)):
				offers = _inject_missing_piece(offers, deck, combo, anchor_pool, general_pool)
			for offer_id in offers:
				offer_counts[offer_id] = int(offer_counts.get(offer_id, 0)) + 1
			var best := ""
			var best_score := -1.0
			for offer_id in offers:
				var cand: Array = deck.duplicate()
				cand.append(offer_id)
				var score := combo_rate(cand, combo_id)
				if score > best_score + 0.000001 or (
					absf(score - best_score) <= 0.000001 and _better(offer_id, best, combo)
				):
					best_score = score
					best = offer_id
			if best.is_empty():
				break
			deck.append(best)
			pick_counts[best] = int(pick_counts.get(best, 0)) + 1
			if pieces_at == 0 and _pieces_complete(deck, combo):
				pieces_at = battle
		if formed_at > 0:
			formed_count += 1
		if pieces_at == 0 and _pieces_complete(deck, combo):
			pieces_at = 1
		formations.append(formed_at if formed_at > 0 else max_battles + 1)
		pieces_complete_battles.append(pieces_at if pieces_at > 0 else max_battles + 1)
		final_rates.append(combo_rate(deck, combo_id))
		final_decks.append(deck)
		deck_size_sum += deck.size()

	# 成型后卡组细节：局数多时抽样 20 局求均值（枚举手牌，控制耗时）
	var detail_sample_count := mini(20, run_count)
	var playable_sum := 0.0
	var dead_sum := 0.0
	for i in range(detail_sample_count):
		var run_idx := int(round(float(i) * float(run_count - 1) / float(maxi(detail_sample_count - 1, 1))))
		var detail := deck_detail_stats(final_decks[run_idx], combo_id)
		playable_sum += detail["playable_rate"]
		dead_sum += detail["dead_rate"]

	var waste_list: Array = []
	for cid in rewardable.keys():
		var pick_rate := float(pick_counts.get(cid, 0)) / float(maxi(run_count, 1))
		var offer_rate := float(offer_counts.get(cid, 0)) / float(maxi(run_count, 1))
		# 只在"被发到过足够多次却几乎不被选"时才算废卡，排除根本没露面的卡
		if offer_rate >= 0.2 and pick_rate < 0.1:
			waste_list.append(cid)
	waste_list.sort()

	return {
		"combo_id": combo_id,
		"name": combo["name"],
		"runs": run_count,
		"max_battles": max_battles,
		"threshold": threshold,
		"formed_count": formed_count,
		"formation_rate": float(formed_count) / float(maxi(run_count, 1)),
		"formation_p10": percentile(formations, 10.0),
		"formation_p50": percentile(formations, 50.0),
		"formation_p90": percentile(formations, 90.0),
		"variance_spread": percentile(formations, 90.0) - percentile(formations, 10.0),
		"pieces_p50": percentile(pieces_complete_battles, 50.0),
		"pieces_p90": percentile(pieces_complete_battles, 90.0),
		"final_rate_p50": percentile(final_rates, 50.0),
		"avg_playable_rate": playable_sum / float(maxi(detail_sample_count, 1)),
		"avg_dead_rate": dead_sum / float(maxi(detail_sample_count, 1)),
		"avg_final_deck_size": float(deck_size_sum) / float(maxi(run_count, 1)),
		"waste_ratio": float(waste_list.size()) / float(maxi(rewardable.size(), 1)),
		"waste_cards": waste_list,
		"rewardable_pool_size": rewardable.size(),
	}

func _pieces_complete(deck: Array, combo: Dictionary) -> bool:
	for group in combo.get("groups", []):
		if not _deck_has_group(deck, group):
			return false
	return true
