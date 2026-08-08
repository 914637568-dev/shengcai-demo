## 银河地图生成器：随机生成“分层星图”，并通过
##   随机重试 → 定向修复 → 安全兜底模板
## 三层保障，确保任何随机种子都不会产出必败 / 不合理的地图。
##
## 地图结构（Slay the Spire / FTL 混合风格）：
##   起点层 → 若干中间层（每层 3-5 个可选节点） → Boss 层
##   相邻层之间按“列差 ≤ max_span”连线，形成多分支 DAG。
##
## “不合理”由以下约束定义（防止必败地图）：
##   1. 结构合法：无孤立节点、无死路、起点可达全部、全部可达 Boss；
##   2. 每条路线至少 1 个休整/补给点（不会一路无恢复被耗死）；
##   3. 每条路线精英战数量 ≤ 上限（不会强制连打地狱精英）；
##   4. 每条路线难度和 ≤ 上限（不存在数值上过难的必败路线）；
##   5. 每条路线至少 1 场战斗（保证卡牌/资源成长来源）；
##   6. 起点至少 2 条路线、Boss 前一层必有恢复点（保底）。
class_name MapGenerator
extends RefCounted

## 随机重试上限
const MAX_RETRIES := 12
## 定向修复轮次上限
const MAX_REPAIR_ROUNDS := 8
## 路径枚举上限：超过即视为“路径过密”，保守失败并交给修复/兜底
const MAX_PATHS_TO_CHECK := 4000

## 三幕配置（对应设计文档 5.1）：
## - layers: 中间层数范围（不含起点/Boss 层）
## - columns: 每层槽位数范围
## - max_span: 相邻层连线的最大列差，防止路线乱跳
## - max_out_degree: 节点最大出边数，控制路径密度
## - extra_edge_probability: 随机补边概率
## - elite_max_per_path / rest_min_per_path / max_path_difficulty / min_distinct_paths
## - type_weights: 节点类型权重（按幕调整）
const ACT_CONFIG := {
	1: {
		"layers": [5, 6, 7],
		"columns": [3, 5],
		"max_span": 1,
		"max_out_degree": 3,
		"extra_edge_probability": 0.45,
		"elite_max_per_path": 1,
		"rest_min_per_path": 1,
		"max_path_difficulty": 11.0,
		"min_distinct_paths": 2,
		"type_weights": {
			MapNode.NodeType.COMBAT: 0.36,
			MapNode.NodeType.ELITE: 0.08,
			MapNode.NodeType.EVENT: 0.22,
			MapNode.NodeType.SURVEY: 0.12,
			MapNode.NodeType.INTERROGATION: 0.10,
			MapNode.NodeType.REST: 0.08,
			MapNode.NodeType.SUPPLY: 0.04,
		},
	},
	2: {
		"layers": [5, 6, 7],
		"columns": [3, 5],
		"max_span": 1,
		"max_out_degree": 3,
		"extra_edge_probability": 0.45,
		"elite_max_per_path": 1,
		"rest_min_per_path": 1,
		"max_path_difficulty": 12.5,
		"min_distinct_paths": 2,
		"type_weights": {
			MapNode.NodeType.COMBAT: 0.32,
			MapNode.NodeType.ELITE: 0.14,
			MapNode.NodeType.EVENT: 0.16,
			MapNode.NodeType.SURVEY: 0.10,
			MapNode.NodeType.INTERROGATION: 0.08,
			MapNode.NodeType.REST: 0.12,
			MapNode.NodeType.SUPPLY: 0.08,
		},
	},
	3: {
		"layers": [6, 7, 8],
		"columns": [3, 5],
		"max_span": 1,
		"max_out_degree": 3,
		"extra_edge_probability": 0.45,
		"elite_max_per_path": 1,
		"rest_min_per_path": 1,
		"max_path_difficulty": 13.5,
		"min_distinct_paths": 2,
		"type_weights": {
			MapNode.NodeType.COMBAT: 0.30,
			MapNode.NodeType.ELITE: 0.18,
			MapNode.NodeType.EVENT: 0.12,
			MapNode.NodeType.SURVEY: 0.08,
			MapNode.NodeType.INTERROGATION: 0.06,
			MapNode.NodeType.REST: 0.14,
			MapNode.NodeType.SUPPLY: 0.12,
		},
	},
}

## 最近一次生成是否走了兜底模板（供调试/统计）
var last_used_fallback: bool = false

## 生成一幕地图。seed 传 -1 时使用随机种子。
func generate_act(seed: int = -1, act_index: int = 1) -> MapData:
	last_used_fallback = false
	var cfg: Dictionary = ACT_CONFIG.get(act_index, ACT_CONFIG[1])
	var rng := RandomNumberGenerator.new()
	if seed == -1:
		seed = randi()
	rng.seed = seed

	var last_candidate: MapData = null
	for attempt in MAX_RETRIES:
		last_candidate = _generate_candidate(rng, act_index, cfg)
		if validate_map(last_candidate, act_index).is_empty():
			return last_candidate

	# 重试均失败：对最近一次候选做定向修复
	var repaired := _repair(last_candidate, act_index)
	if validate_map(repaired, act_index).is_empty():
		return repaired

	# 仍失败：返回安全兜底模板（人工验证过一定满足全部约束）
	last_used_fallback = true
	return generate_fallback(act_index)

## 生成安全兜底模板。
## 结构：8 层，每层 3 列全连接；第 2/4/6 层固定出现恢复点，
## 第 6 层（Boss 前）全部为休整，精英最多 1 个 → 任意路线必然合法。
func generate_fallback(act_index: int = 1) -> MapData:
	var map_data := MapData.new()
	var template: Array = []
	if act_index <= 1:
		template = [
			[MapNode.NodeType.START],
			[MapNode.NodeType.COMBAT, MapNode.NodeType.EVENT, MapNode.NodeType.COMBAT],
			[MapNode.NodeType.SURVEY, MapNode.NodeType.COMBAT, MapNode.NodeType.REST],
			[MapNode.NodeType.COMBAT, MapNode.NodeType.COMBAT, MapNode.NodeType.COMBAT],
			[MapNode.NodeType.REST, MapNode.NodeType.COMBAT, MapNode.NodeType.SURVEY],
			[MapNode.NodeType.COMBAT, MapNode.NodeType.COMBAT, MapNode.NodeType.EVENT],
			[MapNode.NodeType.REST, MapNode.NodeType.REST, MapNode.NodeType.REST],
			[MapNode.NodeType.BOSS],
		]
	else:
		template = [
			[MapNode.NodeType.START],
			[MapNode.NodeType.COMBAT, MapNode.NodeType.EVENT, MapNode.NodeType.COMBAT],
			[MapNode.NodeType.SURVEY, MapNode.NodeType.COMBAT, MapNode.NodeType.REST],
			[MapNode.NodeType.COMBAT, MapNode.NodeType.COMBAT, MapNode.NodeType.COMBAT],
			[MapNode.NodeType.REST, MapNode.NodeType.COMBAT, MapNode.NodeType.SURVEY],
			[MapNode.NodeType.COMBAT, MapNode.NodeType.ELITE, MapNode.NodeType.EVENT],
			[MapNode.NodeType.REST, MapNode.NodeType.REST, MapNode.NodeType.REST],
			[MapNode.NodeType.BOSS],
		]
	var next_id := 0
	for layer in template.size():
		for column in template[layer].size():
			var node := MapNode.new(next_id, layer, column, template[layer][column])
			map_data.add_node(node)
			next_id += 1
	# 相邻层按“列差 ≤ 1”全连接：连通、无死路、任意路径可选。
	# 起点层与 Boss 前一层是单列，放宽为全连接，避免端列节点连不上。
	for layer in template.size() - 1:
		var is_boundary := layer == 0 or layer == template.size() - 2
		for parent in _nodes_in_layer(map_data, layer):
			for child in _nodes_in_layer(map_data, layer + 1):
				if is_boundary or abs(child.column - parent.column) <= 1:
					map_data.add_edge(parent.id, child.id)
	return map_data

## 校验一张地图的全部约束，返回错误消息列表（空 = 合法）。
func validate_map(map_data: MapData, act_index: int = 1) -> Array[String]:
	var errors := map_data.validate_structure()
	if not errors.is_empty():
		return errors
	var cfg: Dictionary = ACT_CONFIG.get(act_index, ACT_CONFIG[1])
	# 用“聚合最坏情况”校验所有路径：
	# 对每个节点只统计【所有到达它的路径】中的最大值/最小值，
	# 因此 Boss 节点的聚合值就能代表“全图最差的路径”，无需枚举路径。
	var agg := _build_aggregate(map_data)
	var boss_stats: Dictionary = agg.get(map_data.boss_id, {})
	if int(boss_stats.get("min_rest", -1)) < int(cfg.rest_min_per_path):
		errors.append(
			"存在路线休整点不足（全局最差 %d < %d）：可能一路无恢复被耗死"
			% [int(boss_stats.get("min_rest", -1)), int(cfg.rest_min_per_path)]
		)
	if int(boss_stats.get("max_elite", 0)) > int(cfg.elite_max_per_path):
		errors.append(
			"存在路线精英过多（全局最差 %d > %d）：可能形成必败路线"
			% [int(boss_stats.get("max_elite", 0)), int(cfg.elite_max_per_path)]
		)
	if float(boss_stats.get("max_difficulty", 0.0)) > float(cfg.max_path_difficulty):
		errors.append(
			"存在路线难度过高（全局最差 %.1f > %.1f）"
			% [float(boss_stats.get("max_difficulty", 0.0)), float(cfg.max_path_difficulty)]
		)
	if int(boss_stats.get("min_combat", 1)) < 1:
		errors.append("存在路线没有任何战斗，缺少卡牌/资源成长来源")

	# 结构校验保证每个非 Boss 节点都有出边、每个节点都可达 Boss；
	# 起点出度 ≥ 2 即可严格推出至少 2 条不同路线。
	var start_out: Array = map_data.out_edges.get(map_data.start_id, [])
	if start_out.size() < 2:
		errors.append("开局可选路线过少（%d 条，至少 2 条）" % start_out.size())
	if start_out.size() < int(cfg.min_distinct_paths):
		errors.append("可选路线过少（起点出度 %d < %d）" % [start_out.size(), int(cfg.min_distinct_paths)])

	var boss_node := map_data.node_by_id(map_data.boss_id)
	if boss_node != null:
		var pre_boss_rest := 0
		for node in map_data.nodes:
			if node.layer == boss_node.layer - 1 and (
				node.type == MapNode.NodeType.REST or node.type == MapNode.NodeType.SUPPLY
			):
				pre_boss_rest += 1
		if pre_boss_rest < 1:
			errors.append("Boss 前一层缺少休整/补给点")
	return errors

## 生成一个随机候选（不保证合法，由 generate_act 负责校验/修复/兜底）
func _generate_candidate(
	rng: RandomNumberGenerator,
	act_index: int,
	cfg: Dictionary
) -> MapData:
	var map_data := MapData.new()
	var layer_count := rng.randi_range(cfg.layers[0], cfg.layers[1])
	# 结构保底层：所有路径必经的全战斗层 / 全恢复层（Boss 前一层）。
	# 它们从结构上保证“任何路线至少 1 场战斗、至少 1 个恢复点、Boss 前可恢复”。
	var forced_combat_layer := int(layer_count / 2)
	var forced_rest_layer := layer_count
	var next_id := 0
	# 起点层 + 中间层 + Boss 层
	for layer in layer_count + 2:
		var column_count := 1
		if layer > 0 and layer < layer_count + 1:
			column_count = rng.randi_range(cfg.columns[0], cfg.columns[1])
		for column in column_count:
			var node_type := _roll_node_type(rng, cfg.type_weights)
			if layer == 0:
				node_type = MapNode.NodeType.START
			elif layer == layer_count + 1:
				node_type = MapNode.NodeType.BOSS
			elif layer == forced_combat_layer:
				node_type = MapNode.NodeType.COMBAT
			elif layer == forced_rest_layer:
				# 恢复层混入补给点，保留“花资源买东西”的决策
				node_type = MapNode.NodeType.REST if column % 2 == 0 else MapNode.NodeType.SUPPLY
			map_data.add_node(MapNode.new(next_id, layer, column, node_type))
			next_id += 1
		if layer > 0 and layer < layer_count + 1:
			_adjust_layer(map_data, layer, forced_combat_layer, forced_rest_layer)
	# 层间连线
	for layer in layer_count + 1:
		_connect_layer(map_data, layer, layer_count, cfg, rng)
	return map_data

## 局部修正随机结果，让候选更容易通过全局约束：
## 首层禁精英、每层至少一战斗一软节点、中途与 Boss 前保恢复点。
func _adjust_layer(
	map_data: MapData,
	layer: int,
	forced_combat_layer: int,
	forced_rest_layer: int
) -> void:
	var layer_nodes: Array[MapNode] = _nodes_in_layer(map_data, layer)
	if layer_nodes.is_empty():
		return
	# 结构保底层不参与类型修正，避免破坏“任意路径必经”的保证
	if layer == forced_combat_layer or layer == forced_rest_layer:
		return
	# 第一层：禁精英（开局保护）
	if layer == 1:
		for node in layer_nodes:
			if node.type == MapNode.NodeType.ELITE:
				_set_type(node, MapNode.NodeType.COMBAT)
	# 每层最多 1 个精英：避免“路径连续撞多个精英”的地狱路线
	var elite_nodes := _nodes_of_type(layer_nodes, [MapNode.NodeType.ELITE])
	while elite_nodes.size() > 1:
		_set_type(elite_nodes[elite_nodes.size() - 1], MapNode.NodeType.COMBAT)
		elite_nodes = _nodes_of_type(layer_nodes, [MapNode.NodeType.ELITE])
	# 每层至少 1 个战斗/精英（卡牌与资源来源）
	if not _layer_has_type(layer_nodes, [MapNode.NodeType.COMBAT, MapNode.NodeType.ELITE]) \
			and layer_nodes.size() > 1:
		_set_type(layer_nodes[layer_nodes.size() - 1], MapNode.NodeType.COMBAT)
	# 每层至少 1 个非战斗节点（保证可选性）
	if not _layer_has_type(layer_nodes, [
		MapNode.NodeType.EVENT,
		MapNode.NodeType.SURVEY,
		MapNode.NodeType.INTERROGATION,
		MapNode.NodeType.REST,
		MapNode.NodeType.SUPPLY,
	]) and layer_nodes.size() > 1:
		var target := _find_node_of_types(layer_nodes, [
			MapNode.NodeType.COMBAT,
			MapNode.NodeType.ELITE,
		])
		if target != null:
			_set_type(target, MapNode.NodeType.EVENT)
	# 第二层：至少 1 个“软”节点，避免开局连续硬仗
	if layer == 2:
		if not _layer_has_type(layer_nodes, [
			MapNode.NodeType.EVENT,
			MapNode.NodeType.SURVEY,
			MapNode.NodeType.INTERROGATION,
			MapNode.NodeType.REST,
		]):
			var target := _find_node_of_types(layer_nodes, [
				MapNode.NodeType.COMBAT,
				MapNode.NodeType.ELITE,
			])
			if target != null:
				_set_type(target, MapNode.NodeType.EVENT)
## 层间连线。三阶段保证：
## 1) 每个子节点至少一个父节点 → 起点可达全部节点；
## 2) 每个父节点至少一条出边 → 全部节点可达 Boss；
## 3) 随机补边控制路径密度，并保证起点至少两条开局路线。
func _connect_layer(
	map_data: MapData,
	layer: int,
	layer_count: int,
	cfg: Dictionary,
	rng: RandomNumberGenerator
) -> void:
	var parents: Array[MapNode] = _nodes_in_layer(map_data, layer)
	var children: Array[MapNode] = _nodes_in_layer(map_data, layer + 1)
	if parents.is_empty() or children.is_empty():
		return
	var span: int = int(cfg.max_span)

	# 1) 每个子节点至少一个父节点
	for child in children:
		var candidates := _spanning_parents(child, parents, span)
		if candidates.is_empty():
			candidates = parents
		map_data.add_edge(candidates[rng.randi_range(0, candidates.size() - 1)].id, child.id)

	# 2) 每个父节点至少一条出边
	for parent in parents:
		if map_data.out_edges[parent.id].is_empty():
			var candidates := _spanning_children(parent, children, span)
			if candidates.is_empty():
				candidates = children
			map_data.add_edge(parent.id, candidates[rng.randi_range(0, candidates.size() - 1)].id)

	# 3) 起点至少两条开局路线
	var start_node := map_data.node_by_id(map_data.start_id)
	if start_node != null and start_node.layer == layer and parents.size() == 1:
		var tries := 0
		while map_data.out_edges[start_node.id].size() < 2 and tries < children.size() * 2:
			tries += 1
			var candidates := _spanning_children(start_node, children, span)
			if candidates.is_empty():
				candidates = children
			var picked := candidates[rng.randi_range(0, candidates.size() - 1)]
			if not map_data.out_edges[start_node.id].has(picked.id):
				map_data.add_edge(start_node.id, picked.id)

	# 4) 随机补边（控制密度，避免路径爆炸）
	var max_out_degree: int = int(cfg.max_out_degree)
	for parent in parents:
		if map_data.out_edges[parent.id].size() >= max_out_degree:
			continue
		if rng.randf() > float(cfg.extra_edge_probability):
			continue
		var candidates := _spanning_children(parent, children, span)
		if candidates.is_empty():
			candidates = children
		_shuffle_with(rng, candidates)
		for child in candidates:
			if map_data.out_edges[parent.id].size() >= max_out_degree:
				break
			if map_data.out_edges[parent.id].has(child.id):
				continue
			map_data.add_edge(parent.id, child.id)

## 定向修复：针对违规路线，把“被最多违规路线共享”的节点做类型修正。
func _repair(map_data: MapData, act_index: int) -> MapData:
	var cfg: Dictionary = ACT_CONFIG.get(act_index, ACT_CONFIG[1])
	for round in MAX_REPAIR_ROUNDS:
		if validate_map(map_data, act_index).is_empty():
			return map_data
		var agg := _build_aggregate(map_data)
		var boss_stats: Dictionary = agg.get(map_data.boss_id, {})
		var changed := false
		# 恢复缺失最致命：沿“休整最少”的最差路线回溯并补一个休整点
		if int(boss_stats.get("min_rest", -1)) < int(cfg.rest_min_per_path):
			var path := _trace_path(map_data, agg, "min_rest")
			var target := _first_node_of_types_on_path(map_data, path, [
				MapNode.NodeType.EVENT,
				MapNode.NodeType.SURVEY,
				MapNode.NodeType.INTERROGATION,
				MapNode.NodeType.COMBAT,
				MapNode.NodeType.ELITE,
			])
			if target != null:
				_set_type(target, MapNode.NodeType.REST)
				changed = true
		# 精英过多：沿“精英最多”的最差路线回溯并降级一个精英
		elif int(boss_stats.get("max_elite", 0)) > int(cfg.elite_max_per_path):
			var path := _trace_path(map_data, agg, "max_elite")
			var targets := _nodes_of_types_on_path(map_data, path, [MapNode.NodeType.ELITE], 2)
			for target in targets:
				_set_type(target, MapNode.NodeType.COMBAT)
				changed = true
			if not targets.is_empty():
				continue
			if not changed:
				break
		# 难度过高：降级最差路线上的精英，或把普通战斗降级为事件
		elif float(boss_stats.get("max_difficulty", 0.0)) > float(cfg.max_path_difficulty):
			var path := _trace_path(map_data, agg, "max_difficulty")
			var targets := _nodes_of_types_on_path(map_data, path, [MapNode.NodeType.ELITE], 1)
			for target in targets:
				_set_type(target, MapNode.NodeType.COMBAT)
				changed = true
			if targets.is_empty():
				var target := _first_node_of_types_on_path(map_data, path, [MapNode.NodeType.COMBAT])
				if target != null:
					_set_type(target, MapNode.NodeType.EVENT)
					changed = true
			if not changed:
				break
		# 缺少战斗：沿“战斗最少”的最差路线回溯并补一场战斗
		elif int(boss_stats.get("min_combat", 1)) < 1:
			var path := _trace_path(map_data, agg, "min_combat")
			var target := _first_node_of_types_on_path(map_data, path, [
				MapNode.NodeType.EVENT,
				MapNode.NodeType.SURVEY,
				MapNode.NodeType.INTERROGATION,
				MapNode.NodeType.REST,
				MapNode.NodeType.SUPPLY,
			])
			if target != null:
				_set_type(target, MapNode.NodeType.COMBAT)
				changed = true
		if not changed:
			break
	return map_data

## 聚合动态规划：对每个节点记录“从起点到它的所有路径”中的
## 最大精英数 / 最小休整数 / 最大难度和 / 最小战斗数。
func _build_aggregate(map_data: MapData) -> Dictionary:
	var agg := {}
	var start := map_data.node_by_id(map_data.start_id)
	agg[start.id] = {
		"max_elite": 0,
		"min_rest": 0,
		"max_difficulty": 0.0,
		"min_combat": 0,
	}
	var max_layer := 0
	for node in map_data.nodes:
		max_layer = max(max_layer, node.layer)
	# 层号从低到高即拓扑序（边只从低层指向高层）
	for layer in max_layer + 1:
		for node in map_data.nodes:
			if node.layer != layer or agg.has(node.id):
				continue
			var ins: Array = map_data.in_edges.get(node.id, [])
			if ins.is_empty():
				agg[node.id] = {
					"max_elite": 0,
					"min_rest": 0,
					"max_difficulty": 0.0,
					"min_combat": 0,
				}
				continue
			var max_elite := -1
			var min_rest := 2147483647
			var max_difficulty := -1.0
			var min_combat := 2147483647
			for parent_id in ins:
				var p: Dictionary = agg[parent_id]
				max_elite = max(max_elite, int(p.max_elite))
				min_rest = min(min_rest, int(p.min_rest))
				max_difficulty = max(max_difficulty, float(p.max_difficulty))
				min_combat = min(min_combat, int(p.min_combat))
			agg[node.id] = {
				"max_elite": max_elite + (1 if node.type == MapNode.NodeType.ELITE else 0),
				"min_rest": min_rest + (
					1 if node.type == MapNode.NodeType.REST or node.type == MapNode.NodeType.SUPPLY else 0
				),
				"max_difficulty": max_difficulty + node.difficulty,
				"min_combat": min_combat + (1 if node.type == MapNode.NodeType.COMBAT else 0),
			}
	return agg

## 从 Boss 回溯一条“最差路径”（按 mode 选择最差维度），返回节点 id 列表（含起点与 Boss）。
func _trace_path(map_data: MapData, agg: Dictionary, mode: String) -> Array[int]:
	var path: Array[int] = []
	var node := map_data.node_by_id(map_data.boss_id)
	path.append(node.id)
	while node.id != map_data.start_id:
		var parents: Array = map_data.in_edges.get(node.id, [])
		if parents.is_empty():
			break
		var best_parent := -1
		var best_value := 0.0
		var first := true
		for parent_id in parents:
			var p: Dictionary = agg[parent_id]
			var value := 0.0
			match mode:
				"min_rest":
					value = float(p.min_rest)
				"max_elite":
					value = float(p.max_elite)
				"max_difficulty":
					value = float(p.max_difficulty)
				"min_combat":
					value = float(p.min_combat)
			var better := false
			if mode == "min_rest" or mode == "min_combat":
				better = first or value < best_value
			else:
				better = first or value > best_value
			if better:
				best_value = value
				best_parent = int(parent_id)
				first = false
		if best_parent < 0:
			break
		node = map_data.node_by_id(best_parent)
		path.append(node.id)
	path.reverse()
	return path

## 在路径上找第一个属于指定类型的节点（跳过起点与 Boss）
func _first_node_of_types_on_path(map_data: MapData, path: Array, types: Array) -> MapNode:
	for raw_id in path:
		var node := map_data.node_by_id(int(raw_id))
		if node == null:
			continue
		if node.type == MapNode.NodeType.START or node.type == MapNode.NodeType.BOSS:
			continue
		if node.type in types:
			return node
	return null

## 在路径上取最多 max_count 个指定类型节点（跳过起点与 Boss）
func _nodes_of_types_on_path(
	map_data: MapData,
	path: Array,
	types: Array,
	max_count: int
) -> Array[MapNode]:
	var result: Array[MapNode] = []
	for raw_id in path:
		if result.size() >= max_count:
			break
		var node := map_data.node_by_id(int(raw_id))
		if node == null:
			continue
		if node.type == MapNode.NodeType.START or node.type == MapNode.NodeType.BOSS:
			continue
		if node.type in types:
			result.append(node)
	return result

## 返回层内所有指定类型的节点
func _nodes_of_type(layer_nodes: Array[MapNode], types: Array) -> Array[MapNode]:
	var result: Array[MapNode] = []
	for node in layer_nodes:
		if node.type in types:
			result.append(node)
	return result

func _nodes_in_layer(map_data: MapData, layer: int) -> Array[MapNode]:
	var result: Array[MapNode] = []
	for node in map_data.nodes:
		if node.layer == layer:
			result.append(node)
	return result

func _spanning_parents(
	child: MapNode,
	parents: Array[MapNode],
	span: int
) -> Array[MapNode]:
	var result: Array[MapNode] = []
	for parent in parents:
		if abs(parent.column - child.column) <= span:
			result.append(parent)
	return result

func _spanning_children(
	parent: MapNode,
	children: Array[MapNode],
	span: int
) -> Array[MapNode]:
	var result: Array[MapNode] = []
	for child in children:
		if abs(child.column - parent.column) <= span:
			result.append(child)
	return result

## 用指定 RNG 洗牌（Array.shuffle 不服从种子，这里手动实现以保证可复现）
func _shuffle_with(rng: RandomNumberGenerator, arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

## 按权重随机一个节点类型
func _roll_node_type(rng: RandomNumberGenerator, weights: Dictionary) -> int:
	var total := 0.0
	for key in weights:
		total += float(weights[key])
	var roll := rng.randf() * total
	for key in weights:
		roll -= float(weights[key])
		if roll <= 0.0:
			return int(key)
	return int(weights.keys()[-1])

func _set_type(node: MapNode, new_type: int) -> void:
	node.type = new_type
	node.difficulty = MapNode.TYPE_DIFFICULTY.get(new_type, 1.0)

func _layer_has_type(layer_nodes: Array[MapNode], types: Array) -> bool:
	for node in layer_nodes:
		if node.type in types:
			return true
	return false

func _find_node_of_types(layer_nodes: Array[MapNode], types: Array) -> MapNode:
	for node in layer_nodes:
		if node.type in types:
			return node
	return null

## 把地图打印为 ASCII 文本（调试用）。
## 字符：S=起点 C=战斗 E=精英 V=事件 U=调查 I=审讯 R=休整 P=补给 B=Boss
func to_ascii(map_data: MapData) -> String:
	var lines: Array[String] = []
	var max_layer := 0
	for node in map_data.nodes:
		max_layer = max(max_layer, node.layer)
	for layer in max_layer + 1:
		var layer_nodes := _nodes_in_layer(map_data, layer)
		layer_nodes.sort_custom(func(a: MapNode, b: MapNode) -> bool:
			return a.column < b.column
		)
		var parts: Array[String] = []
		for node in layer_nodes:
			parts.append("[%s:%d]" % [_type_char(node.type), node.id])
		lines.append("层 %02d  %s" % [layer, " ".join(parts)])
	for from_id in map_data.out_edges:
		for to_id in map_data.out_edges[from_id]:
			lines.append("边 %d -> %d" % [from_id, to_id])
	return "\n".join(lines)

func _type_char(type: int) -> String:
	match type:
		MapNode.NodeType.START: return "S"
		MapNode.NodeType.COMBAT: return "C"
		MapNode.NodeType.ELITE: return "E"
		MapNode.NodeType.EVENT: return "V"
		MapNode.NodeType.SURVEY: return "U"
		MapNode.NodeType.INTERROGATION: return "I"
		MapNode.NodeType.REST: return "R"
		MapNode.NodeType.SUPPLY: return "P"
		MapNode.NodeType.BOSS: return "B"
	return "?"
