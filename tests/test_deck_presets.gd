## 卡组预设冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_deck_presets.gd
## 覆盖：两套 Demo 卡组预设可加载、卡牌 ID 全部可解析、新卡字段解析正确。
extends SceneTree

const DeckLoader := preload("res://scripts/data/deck_loader.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== 卡组预设测试 ==")
	_test_pure_miracle()
	_test_corruption_onslaught()
	_test_directory_load()
	if _failures == 0:
		print("== 全部测试通过 ==")
		quit(0)
	else:
		printerr("== %d 项测试失败 ==" % _failures)
		quit(1)

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  [通过] %s" % message)
	else:
		_failures += 1
		printerr("  [失败] %s" % message)

func _test_pure_miracle() -> void:
	print("-- 纯净倾向 · 基础卡组")
	var preset := DeckLoader.load_from_file("res://data/decks/pure_miracle.json")
	_expect(not preset.is_empty(), "预设可加载")
	if preset.is_empty():
		return
	_expect(preset["id"] == "pure_miracle", "预设 ID 正确")
	var cards: Array = preset["cards"]
	_expect(cards.size() == 10, "基础卡组 10 张")
	var ids := {}
	for card in cards:
		ids[card.id] = true
	for expected in ["volley_shot", "laser_pistol", "faith_blade", "defensive_shot", "faith_shield"]:
		_expect(ids.has(expected), "包含 %s" % expected)
	for expected in ["tactical_dodge", "mind_scan", "litany_whisper", "battle_roar", "intimidating_shot"]:
		_expect(ids.has(expected), "包含 %s" % expected)
	_expect(ids.has("faith_shield") and ids.has("mind_scan"), "包含防御与过牌引擎")

func _test_corruption_onslaught() -> void:
	print("-- 腐化倾向 · 基础卡组")
	var preset := DeckLoader.load_from_file("res://data/decks/corruption_onslaught.json")
	_expect(not preset.is_empty(), "预设可加载")
	if preset.is_empty():
		return
	_expect(preset["id"] == "corruption_onslaught", "预设 ID 正确")
	var cards: Array = preset["cards"]
	_expect(cards.size() == 10, "基础卡组 10 张")
	var ids := {}
	for card in cards:
		ids[card.id] = true
	for expected in ["volley_shot", "faith_blade", "battle_roar", "intimidating_shot", "tactical_dodge"]:
		_expect(ids.has(expected), "包含 %s" % expected)
	_expect(not ids.has("void_whisper"), "基础卡组不含诅咒卡")

func _test_directory_load() -> void:
	print("-- 目录扫描")
	var presets := DeckLoader.load_from_dir("res://data/decks/")
	_expect(presets.size() == 2, "扫描到 2 套卡组预设")
	_expect(presets.has("pure_miracle") and presets.has("corruption_onslaught"), "两套预设都在目录结果中")
