## 敌人 JSON 加载器：与 CardLoader 同模式，把 data/enemies/*.json 解析为 EnemyData。
class_name EnemyLoader

const EnemyDataScript := preload("res://scripts/data/enemy_data.gd")

const REQUIRED_FIELDS: Array[String] = ["id", "display_name"]

static func load_from_file(path: String) -> EnemyData:
	if not FileAccess.file_exists(path):
		push_error("敌人 JSON 不存在：%s" % path)
		return null

	var json := JSON.new()
	var err := json.parse(FileAccess.get_file_as_string(path))
	if err != OK:
		push_error("敌人 JSON 解析失败：%s（行 %d：%s）" % [
			path, json.get_error_line(), json.get_error_message()
		])
		return null

	var data: Variant = json.data
	if not data is Dictionary:
		push_error("敌人 JSON 顶层必须是对象：%s" % path)
		return null

	for field in REQUIRED_FIELDS:
		if not data.has(field) or str(data[field]).strip_edges().is_empty():
			push_error("敌人缺少必填字段 %s：%s" % [field, path])
			return null

	var enemy := EnemyDataScript.new()
	enemy.id = str(data["id"]).strip_edges()
	enemy.display_name = str(data["display_name"]).strip_edges()
	enemy.max_hp = int(data.get("max_hp", 1))
	enemy.base_damage = int(data.get("base_damage", 0))
	enemy.description = str(data.get("description", "")).strip_edges()

	var raw_intents: Array = data.get("intents", [])
	for intent in raw_intents:
		if intent is Dictionary:
			enemy.intents.append(intent.duplicate())
		else:
			push_warning("敌人意图项必须是对象，已忽略：%s（%s）" % [path, intent])
	return enemy

static func load_from_dir(dir_path: String) -> Array[EnemyData]:
	var enemies: Array[EnemyData] = []
	var seen_ids := {}
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_error("无法打开敌人目录：%s" % dir_path)
		return enemies

	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var enemy := load_from_file(dir_path.path_join(file_name))
			if enemy != null:
				if seen_ids.has(enemy.id):
					push_error("敌人 ID 重复：%s（%s）" % [enemy.id, file_name])
				else:
					seen_ids[enemy.id] = true
					enemies.append(enemy)
		file_name = dir.get_next()
	dir.list_dir_end()
	return enemies
