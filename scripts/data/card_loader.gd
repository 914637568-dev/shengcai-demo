## 卡牌 JSON 加载器：把 data/cards/*.json 解析并校验为 CardData Resource。
## 数据驱动核心：所有卡牌只改 JSON，不碰代码。
class_name CardLoader

const CardDataScript := preload("res://scripts/cards/card_data.gd")

## 必填字段：缺失或空白视为无效卡，直接拒绝加载
const REQUIRED_FIELDS: Array[String] = ["id", "display_name"]

## 从单个 JSON 文件加载一张卡；失败时 push_error 并返回 null
static func load_from_file(path: String) -> CardData:
	if not FileAccess.file_exists(path):
		push_error("卡牌 JSON 不存在：%s" % path)
		return null

	var json := JSON.new()
	var err := json.parse(FileAccess.get_file_as_string(path))
	if err != OK:
		push_error("卡牌 JSON 解析失败：%s（行 %d：%s）" % [
			path, json.get_error_line(), json.get_error_message()
		])
		return null

	var data: Variant = json.data
	if not data is Dictionary:
		push_error("卡牌 JSON 顶层必须是对象：%s" % path)
		return null

	# 必填校验放在最前，避免半成品数据进入卡库
	for field in REQUIRED_FIELDS:
		if not data.has(field) or str(data[field]).strip_edges().is_empty():
			push_error("卡牌缺少必填字段 %s：%s" % [field, path])
			return null

	var card := CardDataScript.new()
	card.id = str(data["id"]).strip_edges()
	card.display_name = str(data["display_name"]).strip_edges()
	card.cost = int(data.get("cost", 1))
	card.rarity = str(data.get("rarity", "common")).strip_edges()
	card.type = str(data.get("type", "attack")).strip_edges()
	card.damage = int(data.get("damage", 0))
	card.block = int(data.get("block", 0))
	card.hits = int(data.get("hits", 1))
	card.damage_per_faith = int(data.get("damage_per_faith", 0))
	card.block_per_faith = int(data.get("block_per_faith", 0))
	card.damage_per_corruption = int(data.get("damage_per_corruption", 0))
	card.lifesteal_percent = int(data.get("lifesteal_percent", 0))
	card.double_damage_vs_vulnerable = bool(data.get("double_damage_vs_vulnerable", false))
	card.hp_cost_percent = int(data.get("hp_cost_percent", 0))
	card.hp_cost_percent_every = int(data.get("hp_cost_percent_every", 0))
	card.hp_cost_percent_amount = int(data.get("hp_cost_percent_amount", 0))
	card.low_hp_damage_bonus = int(data.get("low_hp_damage_bonus", 0))
	card.low_hp_threshold_base = int(data.get("low_hp_threshold_base", 0))
	card.low_hp_threshold_every = int(data.get("low_hp_threshold_every", 0))
	card.low_hp_threshold_amount = int(data.get("low_hp_threshold_amount", 0))
	card.exhaust = bool(data.get("exhaust", false))
	card.description = str(data.get("description", "")).strip_edges()
	# 卡面配图：优先显式 art 字段；缺失时按显示名自动推断（如「爆矢枪」→ res://assets/art/cards/爆矢枪.png）
	card.art_path = str(data.get("art", "")).strip_edges()
	if card.art_path.is_empty():
		var fallback := "res://assets/art/cards/%s.png" % card.display_name
		if ResourceLoader.exists(fallback):
			card.art_path = fallback

	var raw_tags: Array = data.get("tags", [])
	for tag in raw_tags:
		card.tags.append(str(tag).strip_edges())

	var raw_effects: Array = data.get("effects", [])
	for effect in raw_effects:
		if effect is Dictionary:
			# 复制一份，避免 JSON 解析的字典被外部意外修改
			card.effects.append(effect.duplicate())
		else:
			push_warning("卡牌效果项必须是对象，已忽略：%s（%s）" % [path, effect])

	return card

## 扫描目录下全部 *.json 加载为卡牌数组；ID 重复的卡会被拒绝
static func load_from_dir(dir_path: String) -> Array[CardData]:
	var cards: Array[CardData] = []
	var seen_ids := {}
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_error("无法打开卡牌目录：%s" % dir_path)
		return cards

	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var card := load_from_file(dir_path.path_join(file_name))
			if card != null:
				if seen_ids.has(card.id):
					# ID 冲突会让引用失效，宁缺勿滥
					push_error("卡牌 ID 重复：%s（%s）" % [card.id, file_name])
				else:
					seen_ids[card.id] = true
					cards.append(card)
		file_name = dir.get_next()
	dir.list_dir_end()

	return cards
