extends Control
## 卡牌奖励场景（组合包版）：每事件展示 3 组两两组合，选 1 组（2 张卡）一起入组。
## 完成后推进到 StoryState.pending_next_node 指向的下一节点（战斗/事件/结局）。

const RewardGenerator := preload("res://scripts/rewards/reward_generator.gd")

@onready var title_label: Label = %TitleLabel
@onready var deck_size_label: Label = %DeckSizeLabel
@onready var cards_box: HBoxContainer = %CardsBox
@onready var skip_button: Button = %SkipButton
@onready var gift_overlay: Control = %GiftOverlay
@onready var gift_text_label: Label = %GiftTextLabel
@onready var detail_overlay: Control = %DetailOverlay
@onready var detail_text_label: Label = %DetailTextLabel

var _offer: Array[Dictionary] = []
var _selected_combo: Dictionary = {}
## 长按查看详情：记录每个组合是否已触发长按，避免长按后又触发选择。
var _combo_long_press: Dictionary = {}

func _ready() -> void:
	title_label.text = "获得卡牌"
	_offer = RewardGenerator.generate_offer(
		RunState.selected_deck_id, RunState.current_deck, RunState.shown_combo_ids
	)
	if _offer.is_empty():
		# 候选池异常（配置缺失等）：不阻塞剧情，直接继续
		push_warning("卡牌奖励候选为空，跳过本次奖励")
		_advance()
		return
	# 展示过的组合记录在案：已出现的组合后续可再次出现
	for combo in _offer:
		RunState.mark_combo_shown(str(combo.get("id", "")))
	_build_combos()
	_update_deck_size()

func _update_deck_size() -> void:
	deck_size_label.text = "牌组 %d 张" % RunState.current_deck.size()

func _build_combos() -> void:
	for combo in _offer:
		cards_box.add_child(_create_combo_card(combo))

## 组合卡片：两张卡图并排、描述放下方，卡图保持 2:3 不变形。
func _create_combo_card(combo: Dictionary) -> Control:
	var wrapper := VBoxContainer.new()
	wrapper.name = "ComboCard"
	wrapper.custom_minimum_size = Vector2(330, 300)
	wrapper.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	wrapper.add_theme_constant_override("separation", 8)

	var art_row := HBoxContainer.new()
	art_row.name = "ComboArtRow"
	art_row.alignment = BoxContainer.ALIGNMENT_CENTER
	art_row.add_theme_constant_override("separation", 10)
	for cid in combo.get("cards", []):
		var card := CardDB.get_card(str(cid))
		var art_button := Button.new()
		art_button.name = "ComboArtButton"
		art_button.custom_minimum_size = Vector2(130, 195)
		art_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		art_button.text = ""
		if card != null:
			art_button.icon = _combo_card_texture(card)
		art_button.expand_icon = true
		art_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		art_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
		art_button.pressed.connect(_on_combo_pressed.bind(combo))
		art_button.gui_input.connect(_on_combo_gui_input.bind(combo))
		var long_press_timer := Timer.new()
		long_press_timer.name = "LongPressTimer"
		long_press_timer.one_shot = true
		long_press_timer.wait_time = 0.45
		long_press_timer.timeout.connect(_on_combo_long_press.bind(combo))
		art_button.add_child(long_press_timer)
		art_button.button_down.connect(_on_combo_button_down.bind(combo, long_press_timer))
		art_button.button_up.connect(_on_combo_button_up.bind(combo, long_press_timer))
		art_row.add_child(art_button)
	wrapper.add_child(art_row)

	var desc := Label.new()
	desc.name = "ComboDesc"
	desc.custom_minimum_size = Vector2(330, 0)
	desc.text = _combo_summary_text(combo)
	desc.add_theme_font_size_override("font_size", 15)
	desc.add_theme_color_override("font_color", Color(0.97, 0.92, 0.78, 1))
	desc.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	desc.add_theme_constant_override("shadow_offset_y", 2)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wrapper.add_child(desc)

	var choose := Button.new()
	choose.name = "ChooseButton"
	choose.text = "选择这组"
	choose.custom_minimum_size = Vector2(180, 64)
	choose.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	choose.pressed.connect(_on_combo_pressed.bind(combo))
	wrapper.add_child(choose)
	return wrapper

func _combo_card_texture(card: CardData) -> Texture2D:
	if card == null or card.art_path.is_empty() or not ResourceLoader.exists(card.art_path):
		return null
	return load(card.art_path)

## 组合摘要：两张卡各自卡名 + 费用 + 关键数值/效果
func _combo_summary_text(combo: Dictionary) -> String:
	var lines := PackedStringArray()
	for cid in combo.get("cards", []):
		lines.append(_card_text(str(cid)))
		lines.append("")
	lines.append("右键卡面查看详情")
	return "\n".join(lines)

func _on_combo_pressed(combo: Dictionary) -> void:
	# 长按查看详情已经触发时，不再当作选择组合
	if _combo_long_press.get(str(combo.get("id", "")), false):
		_combo_long_press[str(combo.get("id", ""))] = false
		return
	_selected_combo = combo
	var lines := PackedStringArray()
	lines.append("你选择了这组搭配卡：")
	for cid in combo.get("cards", []):
		lines.append("")
		lines.append(_card_text(str(cid)))
	gift_text_label.text = "\n".join(lines)
	gift_overlay.visible = true

## M11：组合按钮右键 → 弹出卡牌详情预览（桌面调试用右键，触屏用长按）
func _on_combo_gui_input(event: InputEvent, combo: Dictionary) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse_event := event as InputEventMouseButton
	if not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_RIGHT:
		return
	_show_combo_detail(combo)

func _on_combo_button_down(combo: Dictionary, timer: Timer) -> void:
	_combo_long_press[str(combo.get("id", ""))] = false
	timer.start()

func _on_combo_button_up(combo: Dictionary, timer: Timer) -> void:
	timer.stop()

func _on_combo_long_press(combo: Dictionary) -> void:
	_combo_long_press[str(combo.get("id", ""))] = true
	_show_combo_detail(combo)

## 弹出卡牌详情预览（不改变选择状态）
func _show_combo_detail(combo: Dictionary) -> void:
	var lines := PackedStringArray()
	for cid in combo.get("cards", []):
		lines.append("")
		lines.append(_card_detail_text(str(cid)))
	detail_text_label.text = "\n".join(lines)
	detail_overlay.visible = true

func _on_detail_close_pressed() -> void:
	detail_overlay.visible = false

func _on_confirm_pressed() -> void:
	var added: Array[String] = []
	for cid in _selected_combo.get("cards", []):
		added.append(str(cid))
	RunState.add_cards_to_deck(added)
	_advance()

func _on_skip_pressed() -> void:
	_advance()

## 推进剧情：战斗节点先 prepare_battle 再切战斗场景，其余切回故事场景
func _advance() -> void:
	var next_id: String = StoryState.take_pending_next()
	if next_id.is_empty() or not StoryState.go_to(next_id):
		StoryState.finish_story()
		get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")
		return
	var target: Dictionary = StoryState.get_current_node()
	match str(target.get("type", "")):
		"battle":
			StoryState.prepare_battle(target)
			get_tree().change_scene_to_file("res://scenes/battle/battle.tscn")
		_:
			get_tree().change_scene_to_file("res://scenes/encounter/story_event.tscn")

## 卡面文本：卡名 + 费用 + 伤害/格挡 + 效果，与战斗手牌按钮一致
func _card_text(card_id: String) -> String:
	var card := CardDB.get_card(card_id)
	if card == null:
		return card_id
	var lines := PackedStringArray()
	lines.append(card.display_name)
	lines.append("%d 费" % card.cost)
	if card.damage > 0 and card.block > 0:
		lines.append(_damage_line(card) + " · " + _block_line(card))
	elif card.damage > 0:
		lines.append(_damage_line(card))
	elif card.block > 0:
		lines.append(_block_line(card))
	if card.hp_cost_percent > 0:
		lines.append("血誓：割舍 %d%% 生命" % card.hp_cost_percent)
	if card.low_hp_damage_bonus > 0:
		lines.append("背水：生命低时 +%d 伤" % card.low_hp_damage_bonus)
	for effect in card.effects:
		var effect_text := _effect_text(effect)
		if not effect_text.is_empty():
			lines.append(effect_text)
	return "\n".join(lines)

## M11：详情版卡面 = 数值/效果 + 卡面文案（玩家可读描述）
func _card_detail_text(card_id: String) -> String:
	var card := CardDB.get_card(card_id)
	if card == null:
		return card_id
	var lines := PackedStringArray()
	lines.append(_card_text(card_id))
	if not card.description.is_empty():
		lines.append("")
		lines.append(card.description)
	return "\n".join(lines)

func _damage_line(card: CardData) -> String:
	var base := "%d 伤害" % card.damage
	if card.hits > 1:
		base = "%d×%d 伤害" % [card.damage, card.hits]
	if card.damage_per_faith > 0:
		base += " + %d×信仰" % card.damage_per_faith
	if card.damage_per_corruption > 0:
		base += " + %d×腐化" % card.damage_per_corruption
	if card.double_damage_vs_vulnerable:
		base += "（易伤翻倍）"
	if card.lifesteal_percent > 0:
		base += "（吸血%d%%）" % card.lifesteal_percent
	return base

func _block_line(card: CardData) -> String:
	if card.block_per_faith > 0:
		return "%d + %d×信仰 格挡" % [card.block, card.block_per_faith]
	return "%d 格挡" % card.block

func _effect_text(effect: Dictionary) -> String:
	var effect_type := str(effect.get("type", ""))
	var amount := int(effect.get("amount", 0))
	match effect_type:
		"draw":
			return "抽 %d 张" % amount
		"self_damage":
			return "自伤 %d" % amount
		"heal":
			return "回血 %d" % amount
		"heal_per_faith":
			return "回复 %d×信仰 生命" % amount
		"gain_strength":
			return "力量 +%d" % amount
		"gain_faith":
			return "信仰 +%d" % amount
		"temp_lifesteal":
			return "本回合伤害牌吸血 %d%%" % amount
		"energy_cap_up":
			return "能量上限 +%d" % amount
		"apply_poison":
			return "中毒 %d 回合" % amount
		"apply_burn":
			return "燃烧 %d 回合" % amount
		"faith_to_block":
			return "信仰→格挡 1:%d" % amount
		"apply_weak":
			return "虚弱 %d 次" % amount
		"apply_vulnerable":
			return "易伤 %d 次" % amount
		"target_status_reward":
			var status_name := "状态"
			match str(effect.get("status", "")):
				"vulnerable":
					status_name = "易伤"
				"weak":
					status_name = "虚弱"
				"poison":
					status_name = "中毒"
				"burn":
					status_name = "燃烧"
			var parts: Array[String] = []
			if int(effect.get("energy", 0)) > 0:
				parts.append("回能 %d" % int(effect.get("energy", 0)))
			if int(effect.get("bonus_damage", 0)) > 0:
				parts.append("额外 %d 伤" % int(effect.get("bonus_damage", 0)))
			if parts.is_empty():
				return "目标带%s时触发奖励" % status_name
			return "目标带%s：%s" % [status_name, " + ".join(parts)]
		"gain_temp_energy":
			return "灵力溢散 %d" % amount
		"gain_berserk":
			return "狂战：下次回复翻倍"
		"gain_wound":
			return "撕裂 +%d" % amount
		"wound_to_strength":
			return "撕裂→力量 1:%d" % int(effect.get("rate", 1))
		"wound_to_block_heal":
			return "撕裂→格挡+回血 1:%d" % int(effect.get("block_rate", 1))
		"full_hp_bonus":
			return "满血：力量+%d、灵力溢散%d" % [int(effect.get("strength", 0)), int(effect.get("temp_energy", 0))]
		"low_hp_reward":
			return "背水：回能 %d" % int(effect.get("energy", 0))
		"berserk_empower":
			return "狂战时每段+%d" % int(effect.get("per_hit", 0))
	return ""
