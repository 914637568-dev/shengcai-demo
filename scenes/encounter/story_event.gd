extends Control
## 故事事件场景：渲染简报 / 事件选择 / 结局三种节点。
## 事件节点点击选项后应用后果并推进；战斗节点跳转战斗场景；结局节点回主菜单。

const RelicLoaderScript := preload("res://scripts/data/relic_loader.gd")

@onready var story_title_label: Label = %StoryTitleLabel
@onready var state_label: Label = %StateLabel
@onready var title_label: Label = %TitleLabel
@onready var text_label: Label = %TextLabel
@onready var ending_hint_label: Label = %EndingHintLabel
@onready var story_image: TextureRect = %StoryImage
@onready var choices_box: VBoxContainer = %ChoicesBox
@onready var outcome_overlay: Control = %OutcomeOverlay
@onready var outcome_story_label: Label = %OutcomeStoryLabel
@onready var outcome_text_label: Label = %OutcomeTextLabel
@onready var relic_overlay: Control = %RelicOverlay
@onready var relic_image: TextureRect = %RelicImage
@onready var relic_name_label: Label = %RelicNameLabel
@onready var relic_mechanic_label: Label = %RelicMechanicLabel
@onready var relic_flavor_label: Label = %RelicFlavorLabel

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

## 隐藏线索类 flag：选项携带这些标记时高亮，提示玩家这是值得注意的细节。
const CLUE_FLAGS: Array[String] = ["lt_choir_relic", "icon_lining", "karn_brand", "out_signature"]

var _node: Dictionary = {}
## 后果弹窗确认后要前往的节点
var _pending_next: String = ""
## M11：卡组选择后待展示的起始遗物 id
var _pending_relic_id: String = ""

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
	ending_hint_label.visible = false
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
		if _is_clue_choice(choice):
			_highlight_clue_button(button)
		choices_box.add_child(button)

## 判定选项是否携带隐藏线索标记
func _is_clue_choice(choice: Dictionary) -> bool:
	var flags: Array = choice.get("outcome", {}).get("flags", [])
	for flag in flags:
		if CLUE_FLAGS.has(str(flag)):
			return true
	return false

## 隐藏线索选项：金色描边 + 金色文字 + 线索提示
func _highlight_clue_button(button: Button) -> void:
	button.text += "  · 线索"
	button.add_theme_color_override("font_color", Color(0.98, 0.82, 0.32, 1))
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.9, 0.5, 1))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.13, 0.05, 0.65)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(0.85, 0.65, 0.2, 0.95)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.corner_radius_bottom_left = 6
	sb.corner_radius_bottom_right = 6
	sb.content_margin_left = 10
	sb.content_margin_top = 6
	sb.content_margin_right = 10
	sb.content_margin_bottom = 6
	button.add_theme_stylebox_override("normal", sb)
	button.add_theme_stylebox_override("hover", sb)
	button.add_theme_stylebox_override("pressed", sb)

func _on_choice_pressed(choice: Dictionary) -> void:
	var outcome: Dictionary = choice.get("outcome", {})
	StoryState.apply_outcome(outcome)
	# M11：卡组选择 → 记录随卡组赠送的遗物，后果确认后弹出介绍
	_pending_relic_id = _relic_for_deck(str(outcome.get("deck_id", "")))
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
	if not _pending_relic_id.is_empty():
		_show_relic(_pending_relic_id)
		return
	_offer_reward_or_advance(_pending_next)

## M11：卡组 id → 起始遗物 id
func _relic_for_deck(deck_id: String) -> String:
	match deck_id:
		"pure_miracle":
			return "mana_lock_chain"
		"corruption_onslaught":
			return "corruption_incense"
	return ""

## M11：展示遗物（配图置于介绍上方 + 正式机制说明 + 故事性介绍）
func _show_relic(relic_id: String) -> void:
	var relic = RelicLoaderScript.load_from_file("res://data/relics/%s.json" % relic_id)
	if relic == null:
		# 遗物数据缺失不阻塞流程
		_pending_relic_id = ""
		_offer_reward_or_advance(_pending_next)
		return
	relic_name_label.text = relic.display_name
	relic_mechanic_label.text = relic.description
	relic_flavor_label.text = relic.flavor
	var texture: Texture2D = load(relic.image) if not relic.image.is_empty() else null
	if texture == null:
		relic_image.visible = false
	else:
		relic_image.texture = texture
		relic_image.visible = true
	relic_overlay.visible = true

func _on_relic_continue_pressed() -> void:
	relic_overlay.visible = false
	_pending_relic_id = ""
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
	# 数据驱动：节点声明 skip_reward=true 时（序章/卡组选择等流程节点）不弹卡牌奖励；
	# 其余事件由 StoryState 节流为每隔一个事件给一次。
	var eligible := str(_node.get("type", "")) == "event" and not bool(_node.get("skip_reward", false))
	return StoryState.should_offer_reward(eligible)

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
			if _should_skip_battle():
				StoryState.skip_battle()
				_render_current()
			else:
				get_tree().change_scene_to_file("res://scenes/battle/battle.tscn")
		_:
			_render_current()

## 剧情测试：RunState.skip_battles 为 true 时跳过战斗，直接按胜利推进。
func _should_skip_battle() -> bool:
	return RunState.skip_battles

func _build_ending() -> void:
	var variant: Dictionary = StoryState.pick_variant(_node)
	title_label.text = str(variant.get("title", _node.get("title", "结局")))
	text_label.text = str(variant.get("text", ""))
	_set_story_image(str(variant.get("image", "")))
	# 体验版结束提示：引导玩家回主菜单尝试其他流派，并收集反馈
	ending_hint_label.text = "—— 体验版剧情到此结束 ——\n你可以返回主菜单，尝试另一套流派卡组。\n游玩过程中的想法与建议对我们极其宝贵，欢迎反馈给开发组。"
	ending_hint_label.visible = true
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
