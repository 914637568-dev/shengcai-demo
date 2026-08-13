extends Control
## 主菜单：阶段 1 占位场景。
## 阶段 3 开始后接入：调查官选择 → 开局流程（见《游戏制作流程.md》）。

func _ready() -> void:
	# 背景音乐在选完卡组倾向、进入剧情后再播放：主菜单保持安静，
	# 并清掉上一局残留的音乐（从结局返回时 AudioManager 仍在播放）
	AudioManager.stop_bgm()

func _on_start_pressed() -> void:
	print("开始游戏：尚未实现（阶段 2 战斗切片完成后接入）")

## Demo 双入口：选择卡组后进入战斗切片（正式流程接入后由调查官选择替代）
func _on_pure_deck_pressed() -> void:
	RunState.selected_deck_id = "pure_miracle"
	RunState.corruption = 0
	RunState.add_relic("mana_lock_chain")
	get_tree().change_scene_to_file("res://scenes/battle/battle.tscn")

func _on_corruption_deck_pressed() -> void:
	RunState.selected_deck_id = "corruption_onslaught"
	# Demo 固定腐化值（整局概念）：正式流程由叙事/抉择累积
	RunState.corruption = 10
	RunState.add_relic("corruption_incense")
	get_tree().change_scene_to_file("res://scenes/battle/battle.tscn")

## 故事模式入口：《静默灯塔》
func _on_lighthouse_story_pressed() -> void:
	_start_story("lighthouse_story")

## 故事模式入口：《双面圣像》
func _on_twin_icon_story_pressed() -> void:
	_start_story("twin_icon_story")

## 完整剧情入口：卡组选择 → 灯塔与圣像 → 深渊序曲 → 第七牢房 → 静默哨站（灰冠档案）
func _on_full_story_pressed() -> void:
	_start_story("grey_crown_archive")

## 剧情测试入口：跳过所有战斗，只走事件与结局。
func _on_skip_battles_story_pressed() -> void:
	_start_story("grey_crown_archive", true)

func _start_story(story_id: String, skip_battles: bool = false) -> void:
	RunState.selected_deck_id = ""
	RunState.corruption = 0
	RunState.skip_battles = skip_battles
	if StoryState.start_story(story_id):
		get_tree().change_scene_to_file("res://scenes/encounter/story_event.tscn")
	else:
		push_error("故事加载失败：%s" % story_id)

func _on_quit_pressed() -> void:
	get_tree().quit()
