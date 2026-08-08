## 地图生成器冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_map_generator.gd
## 覆盖：大量随机种子的结构/公平性校验、可复现性、随机性、兜底模板。
extends SceneTree

const MapNodeScript := preload("res://scripts/map/map_node.gd")
const MapDataScript := preload("res://scripts/map/map_data.gd")
const MapGeneratorScript := preload("res://scripts/map/map_generator.gd")

var _failures: int = 0
var _generator

func _initialize() -> void:
	print("== 地图生成器测试 ==")
	_generator = MapGeneratorScript.new()
	_test_many_seeds()
	_test_reproducible()
	_test_randomness()
	_test_fallback_template()
	if _failures == 0:
		print("== 全部测试通过 ==")
		quit(0)
	else:
		printerr("== %d 项测试失败 ==" % _failures)
		quit(1)

func _test_many_seeds() -> void:
	var total := 0
	var fallback_count := 0
	var total_paths := 0
	var total_nodes := 0
	for act in [1, 2, 3]:
		for seed in 120:
			total += 1
			var map_data = _generator.generate_act(seed, act)
			var errors: Array = _generator.validate_map(map_data, act)
			_expect(errors.is_empty(), "幕%d 种子%d 地图合法：%s" % [act, seed, "; ".join(errors)])
			if _generator.last_used_fallback:
				fallback_count += 1
			var path_result = map_data.paths_to_boss(4000)
			total_paths += path_result.paths.size()
			total_nodes += map_data.nodes.size()
	print("  共 %d 张地图：兜底模板 %.1f%%，平均节点 %.1f，平均可选路线 %.1f" % [
		total,
		100.0 * fallback_count / total,
		float(total_nodes) / total,
		float(total_paths) / total,
	])
	var sample = _generator.generate_act(7, 1)
	print("  —— 示例地图（种子 7，幕 1）——")
	print(_generator.to_ascii(sample))

func _test_reproducible() -> void:
	var a = _generator.generate_act(42, 1)
	var b = _generator.generate_act(42, 1)
	_expect(_signature(a) == _signature(b), "相同种子生成相同地图（可复现）")

func _test_randomness() -> void:
	var sigs := {}
	for seed in 20:
		var map_data = _generator.generate_act(9000 + seed, 2)
		sigs[_signature(map_data)] = true
	_expect(sigs.size() >= 18, "20 个不同种子至少产生 18 种不同地图（实际 %d 种）" % sigs.size())

func _test_fallback_template() -> void:
	for act in [1, 2, 3]:
		var map_data = _generator.generate_fallback(act)
		var errors: Array = _generator.validate_map(map_data, act)
		_expect(errors.is_empty(), "幕%d 兜底模板合法：%s" % [act, "; ".join(errors)])

func _signature(map_data) -> String:
	var parts: Array[String] = []
	for node in map_data.nodes:
		parts.append("%d:%d:%d" % [node.layer, node.column, node.type])
	for from_id in map_data.out_edges:
		for to_id in map_data.out_edges[from_id]:
			parts.append("e%d-%d" % [from_id, to_id])
	return ",".join(parts)

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  [通过] %s" % message)
	else:
		_failures += 1
		printerr("  [失败] %s" % message)
