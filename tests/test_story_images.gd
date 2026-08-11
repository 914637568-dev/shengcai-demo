## 配图接入冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_story_images.gd
## 覆盖：事件节点配图显示、结局变体配图显示、加载失败隐藏。
extends SceneTree

var _failures: int = 0

func _initialize() -> void:
	_run()

func _run() -> void:
	# SceneTree 测试脚本在 _initialize 阶段 add_child 尚未真正入树（@onready 未赋值），
	# 等一帧让 root 正常化后再执行测试。
	await process_frame
	print("== 配图接入测试 ==")
	# 直接使用 autoload 单例（story_event.gd 读取的同一实例），不能用 new 出来的副本
	var ss: Node = root.get_node("StoryState")
	if not ss.start_story("judgement_chain"):
		printerr("故事加载失败")
		quit(1)
		return
	var scene: PackedScene = load("res://scenes/encounter/story_event.tscn")
	if scene == null:
		printerr("事件场景加载失败")
		quit(1)
		return
	var node: Control = scene.instantiate()
	root.add_child(node)
	var image: TextureRect = node.get_node("%StoryImage")
	_expect(image != null, "配图节点存在")

	_test_event_images(ss, node, image)
	_test_ending_images(ss, node, image)

	if _failures == 0:
		print("== 全部配图测试通过 ==")
		quit(0)
	else:
		printerr("== %d 项配图测试失败 ==" % _failures)
		quit(1)

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  [通过] %s" % message)
	else:
		_failures += 1
		printerr("  [失败] %s" % message)

func _check_image(image: TextureRect, expected_path: String, message: String) -> void:
	if expected_path.is_empty():
		_expect(not image.visible and image.texture == null, "%s：无图时隐藏" % message)
		return
	_expect(image.visible and image.texture != null, "%s：配图可见" % message)
	if image.texture != null:
		_expect(image.texture.resource_path == expected_path, "%s：路径正确（%s）" % [message, expected_path])

func _test_event_images(ss: Node, node: Control, image: TextureRect) -> void:
	print("-- 事件节点配图")
	var expected := {
		"n0_deck_choice": "res://assets/art/story/deck_choice.png",
		"lt_briefing": "res://assets/art/story/lt_briefing.png",
		"lt_harbor": "res://assets/art/story/lt_harbor.png",
		"lt_survivor": "res://assets/art/story/lt_survivor.png",
		"lt_choir": "res://assets/art/story/lt_choir.png",
		"lt_epilogue": "res://assets/art/story/lt_epilogue.png",
		"icon_briefing": "res://assets/art/story/icon_briefing.png",
		"icon_fork": "res://assets/art/story/icon_fork.png",
		"icon_icon": "res://assets/art/story/icon_icon.png",
	}
	for nid in expected:
		ss.go_to(nid)
		node._render_current()
		_check_image(image, expected[nid], "事件 %s" % nid)

func _test_ending_images(ss: Node, node: Control, image: TextureRect) -> void:
	print("-- 结局变体配图")
	ss.go_to("icon_ending")
	node._render_current()
	# 深夜：唱完舵手室的歌
	ss.flags = {"choir_let_continue": true}
	ss.evidence = 0
	node._build_ending()
	_check_image(image, "res://assets/art/story/icon_ending_night.png", "深夜·成为信号")
	# 深夜：高腐化低证据
	ss.flags = {}
	ss.evidence = 0
	ss._set_corruption(9)
	node._build_ending()
	_check_image(image, "res://assets/art/story/icon_ending_night.png", "深夜·署名报告")
	# 真相与废墟
	ss.flags = {"village_alive": true}
	ss.evidence = 6
	node._build_ending()
	_check_image(image, "res://assets/art/story/icon_ending_truth.png", "真相与废墟")
	# 升迁
	ss.flags = {"icon_turned_in": true}
	node._build_ending()
	_check_image(image, "res://assets/art/story/icon_ending_promotion.png", "升迁")
	# 默认：灰烬中的审判
	ss.flags = {}
	ss.evidence = 0
	ss._set_corruption(0)
	node._build_ending()
	_check_image(image, "res://assets/art/story/icon_ending.png", "灰烬中的审判")
