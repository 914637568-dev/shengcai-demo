## 故事场景布局冒烟测试（headless 运行）：
##   Godot_console.exe --headless --path . -s tests/test_story_layout.gd
## 覆盖：背景图显示、文本面板位于画面下方且在视口内、按钮区不被顶出画面。
extends SceneTree

var _failures: int = 0

func _initialize() -> void:
	_run()

func _run() -> void:
	await process_frame
	var ss: Node = root.get_node("StoryState")
	if not ss.start_story("judgement_chain"):
		printerr("故事加载失败")
		quit(1)
		return
	# 选一个文本较长的节点，压力测试布局不溢出
	ss.go_to("lt_epilogue")
	var scene: Control = (load("res://scenes/encounter/story_event.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	# headless 下 root 物理尺寸为 64x64，布局仍按项目逻辑分辨率计算，这里直接读取项目设置
	var vp_size := Vector2(
		ProjectSettings.get_setting("display/window/size/viewport_width", 1920),
		ProjectSettings.get_setting("display/window/size/viewport_height", 1080)
	)
	var panel: Control = scene.get_node("%TextPanel")
	var panel_rect: Rect2 = panel.get_global_rect()
	var choices: VBoxContainer = scene.get_node("%ChoicesBox")
	var choices_rect: Rect2 = choices.get_global_rect()
	var image: TextureRect = scene.get_node("%StoryImage")
	print("视口尺寸: ", vp_size)
	print("TextPanel 矩形: ", panel_rect)
	print("ChoicesBox 矩形: ", choices_rect)

	_expect(image.visible and image.texture != null, "背景配图显示")
	_expect(panel_rect.position.y > vp_size.y * 0.45, "文本面板位于画面下半部分")
	_expect(panel_rect.position.y >= 0 and panel_rect.end.y <= vp_size.y + 1, "文本面板完全在画面内")
	_expect(choices_rect.position.y >= 0 and choices_rect.end.y <= vp_size.y + 1, "按钮区完全在画面内")
	_expect(choices_rect.position.y > panel_rect.position.y, "按钮区位于文本面板下方")

	if _failures == 0:
		print("== 全部布局测试通过 ==")
		quit(0)
	else:
		printerr("== %d 项布局测试失败 ==" % _failures)
		quit(1)

func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  [通过] %s" % message)
	else:
		_failures += 1
		printerr("  [失败] %s" % message)
