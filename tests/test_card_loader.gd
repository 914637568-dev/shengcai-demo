## 卡牌加载器冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_card_loader.gd
## 通过退出码判断结果：0=全部通过，1=存在失败项。
extends SceneTree

const CardLoader := preload("res://scripts/data/card_loader.gd")
const CardDB := preload("res://scripts/autoload/card_db.gd")

var _failures: int = 0

func _initialize() -> void:
	print("== 卡牌加载器测试 ==")
	_test_single_file()
	_test_directory()
	_test_invalid_json_returns_null()
	_test_card_db()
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

func _test_single_file() -> void:
	print("-- 单文件加载（volley_shot.json）")
	var card := CardLoader.load_from_file("res://data/cards/volley_shot.json")
	_expect(card != null, "能加载爆矢枪")
	if card == null:
		return
	_expect(card.id == "volley_shot", "ID 正确")
	_expect(card.display_name == "爆矢枪", "显示名正确")
	_expect(card.cost == 1, "费用为 1")
	_expect(card.rarity == "starter", "稀有度为 starter")
	_expect(card.type == "attack", "类型为 attack")
	_expect(card.damage == 8, "伤害为 8")
	_expect(card.block == 0, "格挡为 0")
	_expect(card.tags == ["远程", "爆矢"], "标签正确")

func _test_directory() -> void:
	print("-- 目录扫描")
	var cards := CardLoader.load_from_dir("res://data/cards/")
	_expect(cards.size() >= 1, "目录扫描至少加载 1 张卡")
	var ids := {}
	var has_volley := false
	for card in cards:
		_expect(not card.id.is_empty(), "每张卡都有非空 ID")
		if ids.has(card.id):
			_failures += 1
			printerr("  [失败] 目录内 ID 重复：%s" % card.id)
		ids[card.id] = true
		if card.id == "volley_shot":
			has_volley = true
	_expect(has_volley, "目录中能找到爆矢枪")

func _test_invalid_json_returns_null() -> void:
	print("-- 非法 JSON 容错")
	var tmp_path := "user://_bad_card_test.json"
	var file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if file != null:
		file.store_string('{"id": "broken", ')  # 故意残缺
		file.close()
	_expect(CardLoader.load_from_file(tmp_path) == null, "残缺 JSON 返回 null")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))

func _test_card_db() -> void:
	print("-- CardDB Autoload 逻辑")
	var db := CardDB.new()
	db._ready()
	_expect(db.card_count() >= 1, "CardDB 加载出卡")
	_expect(db.has_card("volley_shot"), "CardDB 包含爆矢枪")
	var card: CardData = db.get_card("volley_shot")
	_expect(card != null and card.damage == 8, "CardDB 取到的卡数据正确")
	# 测试实例不挂到场景树，退出前手动释放，避免泄漏告警
	db.free()
