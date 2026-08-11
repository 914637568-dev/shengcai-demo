## 遗物 JSON 加载器：把 data/relics/*.json 解析并校验为 RelicData Resource。
## 与 CardLoader 同模式：只改 JSON，不碰代码。
class_name RelicLoader

const RelicDataScript := preload("res://scripts/data/relic_data.gd")

## 必填字段：缺失或空白视为无效遗物
const REQUIRED_FIELDS: Array[String] = ["id", "display_name"]

## 从单个 JSON 文件加载一个遗物；失败时 push_error 并返回 null
static func load_from_file(path: String):
	if not FileAccess.file_exists(path):
		push_error("遗物 JSON 不存在：%s" % path)
		return null

	var json := JSON.new()
	var err := json.parse(FileAccess.get_file_as_string(path))
	if err != OK:
		push_error("遗物 JSON 解析失败：%s（行 %d：%s）" % [
			path, json.get_error_line(), json.get_error_message()
		])
		return null

	var data: Variant = json.data
	if not data is Dictionary:
		push_error("遗物 JSON 顶层必须是对象：%s" % path)
		return null

	for field in REQUIRED_FIELDS:
		if not data.has(field) or str(data[field]).strip_edges().is_empty():
			push_error("遗物缺少必填字段 %s：%s" % [field, path])
			return null

	var relic = RelicDataScript.new()
	relic.id = str(data["id"]).strip_edges()
	relic.display_name = str(data["display_name"]).strip_edges()
	relic.rarity = str(data.get("rarity", "starter")).strip_edges()
	relic.type = str(data.get("type", "relic")).strip_edges()
	relic.description = str(data.get("description", "")).strip_edges()
	relic.image = str(data.get("image", "")).strip_edges()
	relic.flavor = str(data.get("flavor", "")).strip_edges()
	for tag in data.get("tags", []):
		relic.tags.append(str(tag).strip_edges())
	return relic

## 扫描目录下全部 *.json 加载为遗物数组；ID 重复的遗物会被拒绝
static func load_from_dir(dir_path: String) -> Array:
	var relics: Array = []
	var seen_ids := {}
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_error("无法打开遗物目录：%s" % dir_path)
		return relics

	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var relic = load_from_file(dir_path.path_join(file_name))
			if relic != null:
				if seen_ids.has(relic.id):
					push_error("遗物 ID 重复：%s（%s）" % [relic.id, file_name])
				else:
					seen_ids[relic.id] = true
					relics.append(relic)
		file_name = dir.get_next()
	dir.list_dir_end()

	return relics
