## 故事 JSON 加载器：把 data/events/*.json 解析并校验为故事节点图。
## 与 CardLoader/EnemyLoader 同模式：数据驱动，只改 JSON 不碰代码。
class_name StoryLoader

const VALID_TYPES: Array[String] = ["event", "battle", "ending"]
const REQUIRED_FIELDS: Array[String] = ["id", "title", "start_node", "nodes"]

## 从单个 JSON 文件加载一个故事；失败时 push_error 并返回空字典。
## 返回结构：{ id, title, start_node, nodes: { 节点id: 节点字典 } }
static func load_from_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("故事 JSON 不存在：%s" % path)
		return {}

	var json := JSON.new()
	var err := json.parse(FileAccess.get_file_as_string(path))
	if err != OK:
		push_error("故事 JSON 解析失败：%s（行 %d：%s）" % [
			path, json.get_error_line(), json.get_error_message()
		])
		return {}

	var data: Variant = json.data
	if not data is Dictionary:
		push_error("故事 JSON 顶层必须是对象：%s" % path)
		return {}

	for field in REQUIRED_FIELDS:
		if not data.has(field) or str(data[field]).strip_edges().is_empty():
			push_error("故事缺少必填字段 %s：%s" % [field, path])
			return {}

	var nodes := _validate_nodes(data.get("nodes", []), path)
	if nodes.is_empty():
		return {}

	var start_node := str(data["start_node"]).strip_edges()
	if not nodes.has(start_node):
		push_error("故事的 start_node 不存在：%s（%s）" % [start_node, path])
		return {}

	return {
		"id": str(data["id"]).strip_edges(),
		"title": str(data["title"]).strip_edges(),
		"start_node": start_node,
		"nodes": nodes,
	}

## 校验全部节点并建立 id 索引；返回空字典表示存在致命错误
static func _validate_nodes(raw_nodes: Variant, path: String) -> Dictionary:
	if not raw_nodes is Array or raw_nodes.is_empty():
		push_error("故事的 nodes 必须是非空数组：%s" % path)
		return {}

	var nodes: Dictionary = {}
	var node_ids: Array[String] = []
	for raw in raw_nodes:
		if not raw is Dictionary:
			push_error("故事节点必须是对象：%s" % path)
			return {}
		var node_id := str(raw.get("id", "")).strip_edges()
		if node_id.is_empty():
			push_error("故事节点缺少 id：%s" % path)
			return {}
		if nodes.has(node_id):
			push_error("故事节点 id 重复：%s（%s）" % [node_id, path])
			return {}
		var node_type := str(raw.get("type", "")).strip_edges()
		if not VALID_TYPES.has(node_type):
			push_error("故事节点 %s 类型非法：%s（%s）" % [node_id, node_type, path])
			return {}
		if str(raw.get("title", "")).strip_edges().is_empty():
			push_error("故事节点 %s 缺少 title：%s" % [node_id, path])
			return {}
		nodes[node_id] = raw
		node_ids.append(node_id)

	# 引用校验：event 的 choice.next、battle 的 next 必须指向存在的节点
	for node_id in node_ids:
		var node: Dictionary = nodes[node_id]
		match str(node.get("type", "")):
			"event":
				var choices: Array = node.get("choices", [])
				if choices.is_empty():
					push_error("事件节点 %s 缺少 choices：%s" % [node_id, path])
					return {}
				for choice in choices:
					if not choice is Dictionary:
						push_error("事件节点 %s 的选项必须是对象：%s" % [node_id, path])
						return {}
					if str(choice.get("label", "")).strip_edges().is_empty():
						push_error("事件节点 %s 的选项缺少 label：%s" % [node_id, path])
						return {}
					var next_id := str(choice.get("next", "")).strip_edges()
					if not nodes.has(next_id):
						push_error("事件节点 %s 的选项指向不存在的节点：%s" % [node_id, next_id])
						return {}
			"battle":
				var enemies: Array = node.get("enemies", [])
				if enemies.is_empty():
					push_error("战斗节点 %s 缺少 enemies：%s" % [node_id, path])
					return {}
				for enemy in enemies:
					if not enemy is Dictionary or str(enemy.get("id", "")).strip_edges().is_empty():
						push_error("战斗节点 %s 的敌人配置非法：%s" % [node_id, path])
						return {}
				var battle_next := str(node.get("next", "")).strip_edges()
				if not nodes.has(battle_next):
					push_error("战斗节点 %s 指向不存在的节点：%s" % [node_id, battle_next])
					return {}
			"ending":
				if not node.get("variants", []) is Array or (node.get("variants", []) as Array).is_empty():
					push_error("结局节点 %s 缺少 variants：%s" % [node_id, path])
					return {}
	return nodes

## 扫描目录下全部 *.json 加载为故事数组（id -> 故事字典）
static func load_from_dir(dir_path: String) -> Dictionary:
	var stories := {}
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_error("无法打开故事目录：%s" % dir_path)
		return stories
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			var story := load_from_file(dir_path.path_join(file_name))
			if not story.is_empty():
				stories[story["id"]] = story
		file_name = dir.get_next()
	dir.list_dir_end()
	return stories
