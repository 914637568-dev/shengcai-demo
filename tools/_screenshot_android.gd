extends SceneTree
## 安卓 UI 适配截图工具（桌面 GUI 运行，非 headless）：
##   Godot.exe --path . -s tools/_screenshot_android.gd
## 依次截取主菜单 / 故事事件 / 战斗 / 奖励界面，保存到 tmp/android_shots/。

const OUT_DIR := "res://tmp/android_shots"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	await _shot_main_menu()
	await _shot_story_choices()
	await _shot_battle()
	await _shot_reward()
	print("SCREENSHOT_DONE")
	quit(0)


func _shot_main_menu() -> void:
	_reset_state()
	var node: Node = load("res://scenes/main_menu/main_menu.tscn").instantiate()
	root.add_child(node)
	await process_frame
	await process_frame
	_save("01_main_menu")
	node.queue_free()
	await process_frame


func _shot_story_choices() -> void:
	var choice_nodes := ["lt_harbor", "icon_icon", "ovt_score", "cel_choice", "out_commander"]
	for i in choice_nodes.size():
		_reset_state()
		var ss: Node = root.get_node("StoryState")
		ss.start_story("grey_crown_archive")
		ss.go_to(str(choice_nodes[i]))
		var node: Node = load("res://scenes/encounter/story_event.tscn").instantiate()
		root.add_child(node)
		await process_frame
		await process_frame
		_save("02_story_choice_%d_%s" % [i + 1, choice_nodes[i]])
		node.queue_free()
		await process_frame


func _shot_battle() -> void:
	_reset_state()
	var node: Node = load("res://scenes/battle/battle.tscn").instantiate()
	root.add_child(node)
	await process_frame
	await process_frame
	_save("03_battle")
	node.queue_free()
	await process_frame


func _shot_reward() -> void:
	_reset_state()
	var ss: Node = root.get_node("StoryState")
	# 奖励场景读取 RunState.selected_deck_id / current_deck；给一个干净可用的状态。
	ss.start_story("grey_crown_archive")
	var node: Node = load("res://scenes/reward/card_reward.tscn").instantiate()
	root.add_child(node)
	await process_frame
	await process_frame
	_save("04_reward")
	node.queue_free()
	await process_frame


func _reset_state() -> void:
	var ss: Node = root.get_node_or_null("StoryState")
	if ss != null:
		ss.finish_story()
	var rs: Node = root.get_node_or_null("RunState")
	if rs != null:
		rs.reset_deck()
		rs.selected_deck_id = ""
		rs.corruption = 0


func _save(name: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		push_error("无法获取截图图像：%s" % name)
		return
	var dir := DirAccess.open("res://")
	dir.make_dir_recursive("tmp/android_shots")
	var path := "%s/%s.png" % [OUT_DIR, name]
	var err := img.save_png(path)
	if err != OK:
		push_error("截图保存失败：%s" % path)
	else:
		print("saved ", path)
