extends Control
## 主菜单：阶段 1 占位场景。
## 阶段 3 开始后接入：调查官选择 → 开局流程（见《游戏制作流程.md》）。

func _on_start_pressed() -> void:
	print("开始游戏：尚未实现（阶段 2 战斗切片完成后接入）")

func _on_quit_pressed() -> void:
	get_tree().quit()

