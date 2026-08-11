extends Control
## 故事事件场景：渲染简报 / 事件选择 / 结局三种节点。
## 事件节点点击选项后应用后果并推进；战斗节点跳转战斗场景；结局节点回主菜单。

@onready var story_title_label: Label = %StoryTitleLabel
@onready var state_label: Label = %StateLabel
@onready var title_label: Label = %TitleLabel
@onready var text_label: Label = %TextLabel
@onready var story_image: TextureRect = %StoryImage
@onready var choices_box: VBoxContainer = %ChoicesBox
@onready var outcome_overlay: Control = %OutcomeOverlay
@onready var outcome_story_label: Label = %OutcomeStoryLabel
@onready var outcome_text_label: Label = %OutcomeTextLabel

## 叙事标记 → 玩家可读描述（选择后果弹窗展示）
const FLAG_DESCRIPTIONS := {
	"vila_trust": "薇拉信任你：决战开场格挡 +5",
	"vila_hates": "薇拉对你心怀戒备",
	"choir_let_continue": "你听完了舵手室的歌……",
	"boss_buff": "最终 Boss 获得强化",
	"icon_burned": "圣像化为灰烬",
	"icon_hidden": "你私藏了圣像",
	"icon_turned_in": "圣像已转交圣裁局",
	"village_alive": "村民幸免于清洗",
	"route_order": "你选择了秩序路线",
	"route_trust": "你选择了信任路线",
	"reveal_intent": "获得敌方意图情报",
}

## 事件特殊奖励卡 id → 显示名
const CARD_NAMES := {
	"blood_oath_contract": "血誓契约",
}

## 卡组 id → 显示名（卡组选择后果展示）
const DECK_NAMES := {
	"pure_miracle": "基础卡组 · 纯净倾向",
	"corruption_onslaught": "基础卡组 · 腐化倾向",
}

var _node: Dictionary = {}
## 后果弹窗确认后要前往的节点
var _pending_next: String = ""

func _ready() -> void:
	_render_current()

func _render_current() -> void:
	_node = StoryState.get_current_node()
	if _node.is_empty():
		# 无活动故事（异常路径）：回主菜单兜底
		story_title_label.text = "故事"
		title_label.text = "故事未加载"
		text_label.text = "请从主菜单选择故事开始。"
		_build_return_button()
		return
	story_title_label.text = "《%s》" % StoryState.story_title
	title_label.text = str(_node.get("title", ""))
	text_label.text = str(_node.get("text", ""))
	_set_story_image(str(_node.get("image", "")))
	# 剧情背景音乐由全局 AudioManager 按章节播放（跨场景延续）
	AudioManager.play_story_bgm(str(_node.get("id", "")))
	_update_state_label()
	_clear_choices()
	match str(_node.get("type", "")):
		"event":
			_build_choices(_node.get("choices", []))
		"ending":
			_build_ending()
		"battle":
			# 正常情况下战斗节点不会直接渲染（由事件跳转前转发），兜底直接开战
			StoryState.prepare_battle(_node)
			get_tree().change_scene_to_file("res://scenes/battle/battle.tscn")

func _clear_choices() -> void:
	for child in choices_box.get_children():
		child.queue_free()

func _update_state_label() -> void:
	# 腐化展示取非负：故事内部允许负值缓冲（见 StoryState.apply_outcome）
	state_label.text = "证据 %d · 腐化 %d · 影响力 %d · 信仰 %d" % [
		StoryState.evidence, maxi(0, RunState.corruption), StoryState.influence, StoryState.faith
	]

func _build_choices(choices: Array) -> void:
	for choice in choices:
		if not choice is Dictionary:
			continue
		var button := Button.new()
		button.text = str(choice.get("label", ""))
		button.custom_minimum_size = Vector2(0, 46)
		button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		button.pressed.connect(_on_choice_pressed.bind(choice))
		choices_box.add_child(button)

func _on_choice_pressed(choice: Dictionary) -> void:
	var outcome: Dictionary = choice.get("outcome", {})
	StoryState.apply_outcome(outcome)
	var lines := _describe_outcome(outcome)
	# M11：剧情解释——选择后果用叙事文本包裹，而不是冰冷的数值
	var flavor := str(choice.get("flavor", "")).strip_edges()
	if flavor.is_empty():
		outcome_story_label.visible = false
	else:
		outcome_story_label.text = flavor
		outcome_story_label.visible = true
	if lines.is_empty():
		# 纯推进节点（如开场简报）：没有数值后果，但有剧情解释时也弹窗展示
		if flavor.is_empty():
			_offer_reward_or_advance(str(choice.get("next", "")))
			return
		outcome_text_label.text = ""
		_pending_next = str(choice.get("next", ""))
		outcome_overlay.visible = true
		return
	# 有可见后果时先弹窗确认，避免"选了没反应 / 结果来得莫名其妙"
	outcome_text_label.text = "\n".join(lines)
	_pending_next = str(choice.get("next", ""))
	outcome_overlay.visible = true

func _on_outcome_continue_pressed() -> void:
	outcome_overlay.visible = false
	_offer_reward_or_advance(_pending_next)

## 统一推进：普通事件经历后先进入卡牌奖励，完成后再跳转下一节点；
## 开局卡组选择节点（n0_deck_choice）不弹奖励，避免选卡组前先发卡。
func _offer_reward_or_advance(next_id: String) -> void:
	if _should_offer_reward():
		StoryState.set_pending_next(next_id)
		get_tree().change_scene_to_file("res://scenes/reward/card_reward.tscn")
		return
	_go_to(next_id)

func _should_offer_reward() -> bool:
	return str(_node.get("id", "")) != "n0_deck_choice" and str(_node.get("type", "")) == "event"

## 把选项后果翻译成玩家可读的描述行；无任何可见后果时返回空数组
func _describe_outcome(outcome: Dictionary) -> Array[String]:
	if outcome.is_empty():
		return []
	var lines: Array[String] = []
	if outcome.has("deck_id"):
		var deck_name := str(DECK_NAMES.get(str(outcome["deck_id"]), outcome["deck_id"]))
		lines.append("卡组：「%s」" % deck_name)
	var corruption_delta := int(outcome.get("corruption_delta", 0))
	if corruption_delta != 0:
		lines.append("腐化 %s%d" % ["+" if corruption_delta > 0 else "", corruption_delta])
	var evidence_delta := int(outcome.get("evidence", 0))
	if evidence_delta != 0:
		lines.append("证据 %s%d" % ["+" if evidence_delta > 0 else "", evidence_delta])
	var intel_delta := int(outcome.get("intel", 0))
	if intel_delta != 0:
		lines.append("情报 %s%d" % ["+" if intel_delta > 0 else "", intel_delta])
	var influence_delta := int(outcome.get("influence", 0))
	if influence_delta != 0:
		lines.append("影响力 %s%d" % ["+" if influence_delta > 0 else "", influence_delta])
	var faith_delta := int(outcome.get("faith", 0))
	if faith_delta != 0:
		lines.append("信仰 %s%d" % ["+" if faith_delta > 0 else "", faith_delta])
	var opening_block := int(outcome.get("opening_block", 0))
	if opening_block > 0:
		lines.append("下一场战斗开局格挡 +%d" % opening_block)
	if outcome.get("reveal_intent", false):
		lines.append("获得敌方意图情报")
	if outcome.get("boss_buff", false):
		lines.append("最终 Boss 获得强化")
	if outcome.has("add_curse"):
		lines.append("诅咒卡「虚潮低语」加入牌组")
	if outcome.has("add_card"):
		var bonus_card := str(CARD_NAMES.get(str(outcome["add_card"]), outcome["add_card"]))
		lines.append("获得卡牌「%s」" % bonus_card)
	for flag_name in outcome.get("flags", []):
		var description := str(FLAG_DESCRIPTIONS.get(str(flag_name), ""))
		if not description.is_empty():
			lines.append(description)
	return lines

func _go_to(next_id: String) -> void:
	if next_id.is_empty() or not StoryState.go_to(next_id):
		return
	var target: Dictionary = StoryState.get_current_node()
	match str(target.get("type", "")):
		"battle":
			StoryState.prepare_battle(target)
			get_tree().change_scene_to_file("res://scenes/battle/battle.tscn")
		_:
			_render_current()

func _build_ending() -> void:
	var variant: Dictionary = StoryState.pick_variant(_node)
	title_label.text = str(variant.get("title", _node.get("title", "结局")))
	text_label.text = str(variant.get("text", ""))
	_set_story_image(str(variant.get("image", "")))
	_build_return_button()

## 展示节点配图：路径为空或加载失败时隐藏占位，避免出现空白图片框
func _set_story_image(image_path: String) -> void:
	if image_path.is_empty():
		story_image.visible = false
		story_image.texture = null
		return
	var texture: Texture2D = load(image_path)
	if texture == null:
		push_warning("事件配图加载失败：%s" % image_path)
		story_image.visible = false
		story_image.texture = null
		return
	story_image.texture = texture
	story_image.visible = true

func _build_return_button() -> void:
	var button := Button.new()
	button.text = "返回主菜单"
	button.custom_minimum_size = Vector2(0, 46)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(_on_return_menu_pressed)
	choices_box.add_child(button)

func _on_return_menu_pressed() -> void:
	StoryState.finish_story()
	get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")
