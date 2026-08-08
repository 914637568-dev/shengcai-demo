## 一幕地图的数据模型：节点 + 层间有向边（DAG），纯逻辑、可 headless 测试。
class_name MapData
extends RefCounted

## 所有节点（id 即数组下标）
var nodes: Array[MapNode] = []
## 出边表：from_id -> Array[int]（目标 id）
var out_edges: Dictionary = {}
## 入边表：to_id -> Array[int]（来源 id）
var in_edges: Dictionary = {}
## 起点 / Boss 节点 id
var start_id: int = -1
var boss_id: int = -1

## 注册一个节点（自动分配 id、维护起点/Boss 引用）
func add_node(node: MapNode) -> void:
	node.id = nodes.size()
	nodes.append(node)
	if node.type == MapNode.NodeType.START:
		start_id = node.id
	elif node.type == MapNode.NodeType.BOSS:
		boss_id = node.id
	out_edges[node.id] = out_edges.get(node.id, [])
	in_edges[node.id] = in_edges.get(node.id, [])

## 加一条有向边（去重、禁自环）
func add_edge(from_id: int, to_id: int) -> void:
	if from_id == to_id:
		return
	var outs: Array = out_edges.get(from_id, [])
	if to_id in outs:
		return
	outs.append(to_id)
	out_edges[from_id] = outs
	var ins: Array = in_edges.get(to_id, [])
	ins.append(from_id)
	in_edges[to_id] = ins

func node_by_id(node_id: int) -> MapNode:
	if node_id < 0 or node_id >= nodes.size():
		return null
	return nodes[node_id]

## 枚举起点 → Boss 的全部路径（DFS）。
## 返回 { "paths": Array[Array[int]], "truncated": bool }
func paths_to_boss(max_paths: int = 4000) -> Dictionary:
	var result := { "paths": [], "truncated": false }
	if start_id < 0 or boss_id < 0:
		return result
	var current: Array[int] = [start_id]
	_dfs_paths(start_id, current, result, max_paths)
	if result.paths.size() > max_paths:
		result.truncated = true
		result.paths.resize(max_paths)
	return result

func _dfs_paths(
	node_id: int,
	current: Array[int],
	result: Dictionary,
	max_paths: int
) -> void:
	if result.paths.size() > max_paths:
		result.truncated = true
		return
	if node_id == boss_id:
		result.paths.append(current.duplicate())
		return
	for next_id in out_edges.get(node_id, []):
		current.append(next_id)
		_dfs_paths(next_id, current, result, max_paths)
		current.pop_back()

## 结构性自检：返回错误消息列表（空 = 无错误）。
## 保证“地图可用”：无孤立节点、无死路、起点可达一切、一切可达 Boss。
func validate_structure() -> Array[String]:
	var errors: Array[String] = []
	if start_id < 0:
		errors.append("缺少起点节点")
	if boss_id < 0:
		errors.append("缺少 Boss 节点")
	if nodes.is_empty():
		errors.append("地图为空")
		return errors

	var boss_count := 0
	for node in nodes:
		if node.layer < 0:
			errors.append("节点 %d 层号非法" % node.id)
		if node.type == MapNode.NodeType.BOSS:
			boss_count += 1
	if boss_count != 1:
		errors.append("Boss 节点数量必须为 1，实际 %d" % boss_count)

	# 无孤立节点 / 无死路
	for node in nodes:
		if node.type != MapNode.NodeType.BOSS and out_edges.get(node.id, []).is_empty():
			errors.append("节点 %d（层 %d）没有出边，存在死路" % [node.id, node.layer])
		if node.id != start_id and in_edges.get(node.id, []).is_empty():
			errors.append("节点 %d（层 %d）没有入边，不可达" % [node.id, node.layer])

	# 起点可达所有节点（BFS）
	var reachable := _bfs(start_id)
	for node in nodes:
		if not reachable.has(node.id):
			errors.append("节点 %d 从起点不可达" % node.id)

	# 所有节点都能到达 Boss（反向 BFS）
	var can_reach_boss := _bfs_reverse(boss_id)
	for node in nodes:
		if not can_reach_boss.has(node.id):
			errors.append("节点 %d 无法到达 Boss" % node.id)
	return errors

func _bfs(from_id: int) -> Dictionary:
	var seen := { from_id: true }
	var queue: Array[int] = [from_id]
	while not queue.is_empty():
		var current_id: int = queue.pop_front()
		for next_id in out_edges.get(current_id, []):
			if not seen.has(next_id):
				seen[next_id] = true
				queue.append(next_id)
	return seen

func _bfs_reverse(from_id: int) -> Dictionary:
	var seen := { from_id: true }
	var queue: Array[int] = [from_id]
	while not queue.is_empty():
		var current_id: int = queue.pop_front()
		for prev_id in in_edges.get(current_id, []):
			if not seen.has(prev_id):
				seen[prev_id] = true
				queue.append(prev_id)
	return seen
