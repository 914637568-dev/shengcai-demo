## 卡组预设加载器：把 data/decks/*.json 解析为 { id, display_name, description, cards }。
## 卡牌 ID 通过 CardLoader 按 "data/cards/<id>.json" 解析（不依赖 Autoload，
## 与 card_loader/enemy_loader 一致，保证 headless -s 下可编译可测）。
class_name DeckLoader
extends RefCounted

const CardLoader := preload("res://scripts/data/card_loader.gd")

## 必填字段：id 与 display_name 缺失视为无效预设，直接拒绝
const REQUIRED_FIELDS: Array[String] = ["id", "display_name"]

## 从单个 JSON 加载一套卡组预设；失败时 push_error 并返回空字典
static func load_from_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("卡组预设 JSON 不存在：%s" % path)
		return {}

	var json := JSON.new()
	var err := json.parse(FileAccess.get_file_as_string(path))
	if err != OK:
		push_error("卡组预设 JSON 解析失败：%s（行 %d：%s）" % [
			path, json.get_error_line(), json.get_error_message()
		])
		return {}

	var data: Variant = json.data
	if not data is Dictionary:
		push_error("卡组预设 JSON 顶层必须是对象：%s" % path)
		return {}

	for field in REQUIRED_FIELDS:
		if not data.has(field) or str(data[field]).strip_edges().is_empty():
			push_error("卡组预设缺少必填字段 %s：%s" % [field, path])
			return {}

	var cards: Array[CardData] = []
	for cid in data.get("cards", []):
		var card_id := str(cid).strip_edges()
		var card := CardLoader.load_from_file("res://data/cards/%s.json" % card_id)
		if card == null:
			push_warning("卡组预设引用了未知卡：%s -> %s" % [path, cid])
			continue
		cards.append(card)

	if cards.is_empty():
		push_error("卡组预设没有任何可用卡牌：%s" % path)
		return {}

	return {
		"id": str(data["id"]).strip_edges(),
		"display_name": str(data["display_name"]).strip_edges(),
		"description": str(data.get("description", "")).strip_edges(),
		"cards": cards,
	}

## 扫描目录下全部 *.json 加载为预设字典；id 冲突后加载的覆盖先加载的
static func load_from_dir(dir_path: String) -> Dictionary:
	var result := {}
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_error("无法打开卡组预设目录：%s" % dir_path)
		return result
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var preset := load_from_file(dir_path.path_join(file_name))
			if not preset.is_empty():
				result[preset["id"]] = preset
		file_name = dir.get_next()
	dir.list_dir_end()
	return result
