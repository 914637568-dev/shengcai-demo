extends Control
## 战斗场景：只做"显示"，不持有规则。
## 所有状态由 BattleController 信号驱动刷新；
## 卡组/敌人由 RunState 与 StoryState 配置。

const EnemyLoader := preload("res://scripts/data/enemy_loader.gd")
const DeckLoader := preload("res://scripts/data/deck_loader.gd")
const RelicLoader := preload("res://scripts/data/relic_loader.gd")

## 主菜单可选卡组预设：RunState.selected_deck_id → 预设文件路径。
## 未选择（空 id）或预设加载失败时回退到 STARTING_DECK_IDS（机制演示卡组）。
const DECK_PRESETS := {
	"pure_miracle": "res://data/decks/pure_miracle.json",
	"corruption_onslaught": "res://data/decks/corruption_onslaught.json",
}
const DECK_NAMES := {
	"pure_miracle": "基础卡组 · 纯净倾向",
	"corruption_onslaught": "基础卡组 · 腐化倾向",
}

## 占位初始卡组（10 张）：覆盖 M2 基础循环（攻击/防御/抽牌）与 M4 全部状态机制。
## 战斗只从初始卡组抽牌（当前没有卡牌奖励系统），新卡必须加进来才能被抽到。
## 诅咒卡暂不入组：负面卡应等阶段 3 事件/奖励系统引入，避免直接塞进初始体验。
## 阶段 3 接入 RunState 后由玩家自选调查官决定初始卡组
const STARTING_DECK_IDS: Array[String] = [
	"volley_shot", "faith_blade",
	"dragon_breath", "gas_grenade",
	"battle_roar", "intimidating_shot",
	"armor_piercing_sting", "annihilate_shot",
	"defensive_shot", "rose_beads",
]

var _deck_name := "机制演示卡组"

@onready var player_panel: Control = %PlayerPanel
@onready var enemy_panel: Control = %EnemyPanel
@onready var player_hp_label: Label = %PlayerHpLabel
@onready var player_hp_bar_fill: ColorRect = %PlayerHpBarFill
@onready var player_block_label: Label = %PlayerBlockLabel
@onready var player_status_label: Label = %PlayerStatusLabel
@onready var energy_label: Label = %EnergyLabel
@onready var enemy_name_label: Label = %EnemyNameLabel
@onready var enemy_hp_label: Label = %EnemyHpLabel
@onready var enemy_hp_bar_fill: ColorRect = %EnemyHpBarFill
@onready var enemy_block_label: Label = %EnemyBlockLabel
@onready var enemy_status_label: Label = %EnemyStatusLabel
@onready var enemy_intent_label: Label = %EnemyIntentLabel
@onready var turn_label: Label = %TurnLabel
@onready var deck_name_label: Label = %DeckNameLabel
@onready var relic_label: Label = %RelicLabel
@onready var log_label: Label = %LogLabel
@onready var log_scroll: ScrollContainer = %LogScroll
@onready var end_turn_button: Button = %EndTurnButton
@onready var continue_button: Button = %ContinueButton
@onready var hand_box: HBoxContainer = %HandBox

var _controller: BattleController
var _is_running := true
## 故事模式：战斗结束后记录胜负，供继续按钮跳转
var _story_victory := false
## M12：当前故事战斗配置（开场临时卡 / 胜利奖励卡）
var _pending_battle: Dictionary = {}
## 故事模式：跳转防重（自动跳转与手动点击都可能触发）
var _story_transitioning := false
## M5：记录上一帧生命，用于伤害飘字计算（hp_changed 不带旧值）
var _prev_player_hp := -1
var _prev_enemy_hp := -1
var _player_bar_tween: Tween
var _enemy_bar_tween: Tween
## M6：输入锁——出牌动画期间忽略新点击，防止连点秒出多张
var _is_animating := false
var _hand_locked := false
## 长按遗物操作：记录每张手牌是否已触发长按，避免长按后又触发普通出牌。
var _long_press_triggered: Dictionary = {}
## M6：合成音效播放器（占位，阶段 5 换正式音源）
var _sfx_play: AudioStreamPlayer
var _sfx_hit: AudioStreamPlayer
var _sfx_kill: AudioStreamPlayer
## 上一次意图文本：意图切换时高亮闪烁，让"预告更新"可见
var _last_intent_text := ""

func _ready() -> void:
	_build_battle()
	_connect_signals()
	_init_sfx()
	_play_bgm()
	deck_name_label.text = "卡组：" + _deck_name
	_apply_relics()
	_refresh_all()

## M10：从 RunState 写入遗物并刷新 UI
func _apply_relics() -> void:
	if _controller != null:
		_controller.relics = RunState.relics.duplicate()
	_refresh_relic_label()

## M10：遗物栏显示（含操作提示）
func _refresh_relic_label() -> void:
	var names := PackedStringArray()
	for relic_id in RunState.relics:
		var relic = RelicLoader.load_from_file("res://data/relics/%s.json" % relic_id)
		if relic != null:
			names.append(relic.display_name)
	if names.is_empty():
		relic_label.text = "遗物：—"
		return
	var hint := ""
	if RunState.relics.has("mana_lock_chain"):
		hint = "（长按手牌锁定/解锁）"
	elif RunState.relics.has("corruption_incense"):
		hint = "（长按手牌献祭）"
	relic_label.text = "遗物：" + " · ".join(names) + hint

func _build_battle() -> void:
	var player := Combatant.new("调查官", 80)
	# 整局腐化值写入玩家（Demo 由主菜单固定给定；战斗中不变化）。
	# 取非负：故事模式允许负值缓冲，但腐化卡伤害不应为负
	player.corruption = maxi(0, RunState.corruption)
	# 故事模式：敌人与开场增益全部来自 StoryState 待开配置
	if StoryState.is_story_active():
		_build_story_battle(player)
		return
	# 当前默认敌人为小 Boss「虚潮主教」：决策必须正确才能取胜。
	# 普通敌人（虚潮信徒/暗渊猎手）数据保留，阶段 3 地图接入后按节点分配难度。
	var enemy_data := EnemyLoader.load_from_file("res://data/enemies/void_tide_bishop.json")
	if enemy_data == null:
		push_error("战斗场景初始化失败：无法加载敌人数据")
		return
	var enemy := Combatant.new(
		enemy_data.display_name, enemy_data.max_hp, enemy_data.base_damage, enemy_data.intents
	)
	var starting_cards: Array[CardData] = _build_starting_deck()
	_controller = BattleController.new(player, [enemy], starting_cards)

## 故事模式战斗：按待开配置加载敌人，应用开场格挡与 Boss 强化
func _build_story_battle(player: Combatant) -> void:
	var pending: Dictionary = StoryState.take_pending_battle()
	_pending_battle = pending
	var enemies: Array[Combatant] = []
	var boss_buff := bool(pending.get("boss_buff", false))
	for entry in pending.get("enemies", []):
		var enemy_data := EnemyLoader.load_from_file(
			"res://data/enemies/%s.json" % str(entry.get("id", ""))
		)
		if enemy_data == null:
			push_error("故事战斗无法加载敌人：%s" % str(entry.get("id", "")))
			continue
		var count := int(entry.get("count", 1))
		for i in count:
			var enemy := Combatant.new(
				enemy_data.display_name, enemy_data.max_hp, enemy_data.base_damage, enemy_data.intents
			)
			# 让合唱完成的代价：最终 Boss +20 生命
			if boss_buff and enemies.is_empty():
				enemy.max_hp += 20
				enemy.hp += 20
			enemies.append(enemy)
	if enemies.is_empty():
		# 数据缺失兜底：回退默认小 Boss，避免白屏
		push_error("故事战斗没有可用敌人，回退默认小 Boss")
		var enemy_data := EnemyLoader.load_from_file("res://data/enemies/void_tide_bishop.json")
		if enemy_data != null:
			enemies.append(Combatant.new(
				enemy_data.display_name, enemy_data.max_hp, enemy_data.base_damage, enemy_data.intents
			))
	if enemies.is_empty():
		return
	var starting_cards: Array[CardData] = _build_starting_deck()
	_controller = BattleController.new(player, enemies, starting_cards)
	# 开场格挡在控制器构建后追加：回合开始时清格挡逻辑已执行完毕，格挡可持续到敌人行动
	var opening_block := int(pending.get("opening_block", 0))
	if opening_block > 0:
		player.gain_block(opening_block)
	# M12：货舱孤女——决战开场把临时「镇定祷词」塞入手牌（0 费消耗，打出即消失）
	var opening_card := str(pending.get("opening_card", ""))
	if not opening_card.is_empty():
		var opening_card_data := CardDB.get_card(opening_card)
		if opening_card_data != null:
			_controller.deck.hand.append(opening_card_data)
			_controller.hand_changed.emit()

## 按主菜单选择加载卡组预设；失败/未选择时回退机制演示卡组（场景测试依赖 STARTING_DECK_IDS）
func _build_starting_deck() -> Array[CardData]:
	# 局内累积牌组优先：故事模式第一场战斗后由奖励系统持续追加，
	# 之后每场战斗都从这个累积牌组发牌，构筑才会跨战斗成型。
	if not RunState.current_deck.is_empty():
		var run_cards: Array[CardData] = []
		for card_id in RunState.current_deck:
			var card := CardDB.get_card(card_id)
			if card != null:
				run_cards.append(card)
		if not run_cards.is_empty():
			_deck_name = str(DECK_NAMES.get(RunState.selected_deck_id, "故事卡组"))
			return run_cards
	var preset_path: String = DECK_PRESETS.get(RunState.selected_deck_id, "")
	if not preset_path.is_empty():
		var preset: Dictionary = DeckLoader.load_from_file(preset_path)
		if not preset.is_empty() and not preset["cards"].is_empty():
			_deck_name = str(preset["display_name"])
			var preset_cards: Array[CardData] = []
			var preset_ids: Array[String] = []
			for card in preset["cards"]:
				preset_cards.append(card)
				preset_ids.append(card.id)
			# 懒初始化：把预设牌组写入局内累积状态，供后续奖励追加
			RunState.current_deck = preset_ids.duplicate()
			return preset_cards
	var cards: Array[CardData] = []
	for card_id in STARTING_DECK_IDS:
		var card := CardDB.get_card(card_id)
		# 数据缺失时跳过而非塞入 null，避免运行期炸牌库
		if card != null:
			cards.append(card)
	return cards

func _connect_signals() -> void:
	_controller.log_message.connect(_on_log_message)
	_controller.state_changed.connect(_on_state_changed)
	_controller.hand_changed.connect(_refresh_hand)
	_controller.player_changed.connect(_refresh_player)
	_controller.enemy_changed.connect(func(_index: int) -> void: _refresh_enemy())
	_controller.card_played.connect(_forward_card_played)
	_controller.battle_finished.connect(_on_battle_finished)
	# M4：状态变化也要驱动 UI 刷新（Bug 台账：信号链路断裂是共性根因）
	_controller.player.status_changed.connect(func(_c) -> void: _refresh_player())
	for enemy in _controller.enemies:
		enemy.status_changed.connect(func(_c) -> void: _refresh_enemy())
	# M5：生命变化直接驱动伤害飘字（回血/受击/状态伤害统一走这里）
	_controller.player.hp_changed.connect(_on_player_hp_changed)
	# 多敌人战斗：每只敌人的血量变化都要驱动飘字与面板刷新（只连第一只会漏）
	for enemy in _controller.enemies:
		enemy.hp_changed.connect(_on_enemy_hp_changed)

func _forward_card_played(card: CardData) -> void:
	# 桥接到全局总线，供后续模块（奖励、叙事）订阅
	EventBus.card_played.emit(card)
	# M5：出牌反馈——屏幕上方短暂显示卡名横幅
	_spawn_card_banner(card.display_name)
	# M6：出牌音效
	_sfx_play.play()

func _on_state_changed(state: int) -> void:
	EventBus.battle_state_changed.emit(state)
	_refresh_turn()
	# 回合切换时手牌必然变化，双重保险刷新（防御未来逻辑漏发信号）
	_refresh_hand()
	# M4 修复：敌人意图在敌人行动后已推进，必须在新回合开始立即刷新敌人面板
	# （否则新意图要等玩家打出第一张牌才显示，造成"随玩家动作切换"的错觉）
	_refresh_enemy()

func _on_battle_finished(victory: bool) -> void:
	_is_running = false
	end_turn_button.disabled = true
	turn_label.text = "战斗胜利！" if victory else "战斗失败……"
	turn_label.add_theme_color_override(
		"font_color", Color(0.6, 0.85, 0.55) if victory else Color(0.9, 0.35, 0.3)
	)
	# 故事模式：胜利后可继续推进剧情，失败则回主菜单
	if StoryState.is_story_active():
		_story_victory = victory
		continue_button.visible = true
		continue_button.text = "继续故事" if victory else "返回主菜单"
		if victory:
			# M12：胜利奖励——腐化质变卡「副歌回响」入组（歌声在你体内留下回响）
			var victory_card := str(_pending_battle.get("victory_card", ""))
			if not victory_card.is_empty():
				RunState.add_card_to_deck(victory_card)
			# 自动进入剧情：短暂展示胜利结果后跳转，玩家也可点按钮提前继续
			_auto_advance_story()

func _on_continue_pressed() -> void:
	_transition_story()

func _auto_advance_story() -> void:
	# 用信号连接而非 await：场景在等待期间被释放时，信号连接会自动清理，避免悬空协程
	var timer := get_tree().create_timer(1.4)
	timer.timeout.connect(_transition_story)

## 统一跳转：胜利推进剧情，失败结束故事回主菜单
func _transition_story() -> void:
	if _story_transitioning:
		return
	_story_transitioning = true
	if _story_victory and StoryState.advance_from_battle():
		get_tree().change_scene_to_file("res://scenes/encounter/story_event.tscn")
	else:
		StoryState.finish_story()
		get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn")

func _on_end_turn_pressed() -> void:
	if _is_animating or not _is_running:
		return
	_is_animating = true
	end_turn_button.disabled = true
	turn_label.text = "第 %d 回合 · 敌人行动中……" % _controller.turn_number
	await get_tree().create_timer(0.45).timeout
	_controller.end_player_turn()
	_is_animating = false
	# 必须在解锁后再刷新按钮状态，否则按钮会停留在"动画中"的禁用态
	_refresh_turn()

func _on_card_button_pressed(hand_index: int) -> void:
	if _is_animating or not _is_running:
		return
	# 长按遗物操作已经触发时，不再当作普通出牌
	if _long_press_triggered.get(hand_index, false):
		_long_press_triggered[hand_index] = false
		return
	if _controller == null or hand_index < 0 or hand_index >= _controller.deck.hand.size():
		return
	var card := _controller.deck.hand[hand_index]
	var widget := hand_box.get_child(hand_index) as Control
	var art_button := _hand_card_button(widget)
	# M6：能量不足时只闪红提示，不播动画（避免"点了没反应"的错觉）
	if _controller.energy < card.cost:
		if art_button != null:
			_flash_button_fail(art_button)
		return
	# M6：出牌先播飞行动画（克隆卡面，不依赖即将刷新的原按钮），再同步结算
	if art_button != null:
		_play_card_animation(art_button, card)
	_controller.play_card(hand_index)

func _on_log_message(text: String) -> void:
	log_label.text += text + "\n"
	var lines := log_label.text.split("\n")
	if lines.size() > 40:
		# 只保留最近 40 行，避免长战斗把日志撑出屏幕
		log_label.text = "\n".join(lines.slice(lines.size() - 40))
	# 新日志追加后滚动到底部（日志区固定高度，超出部分滚动查看）
	log_scroll.scroll_vertical = 100000

func _refresh_all() -> void:
	# 飘字基准：信号已连接后先记录当前生命，之后任何生命变化才能算出差值
	_prev_player_hp = _controller.player.hp
	var enemy := _current_enemy()
	_prev_enemy_hp = enemy.hp if enemy != null else -1
	_refresh_player()
	_refresh_enemy()
	_refresh_hand()
	_refresh_turn()

func _refresh_player() -> void:
	if _controller == null:
		return
	player_hp_label.text = "生命：%d / %d" % [_controller.player.hp, _controller.player.max_hp]
	player_block_label.text = "格挡：%d" % _controller.player.block
	energy_label.text = "能量：%d / %d" % [_controller.energy, _controller.max_energy]
	# M9：灵力溢散（本回合临时能量）单独标注
	if _controller.temp_energy > 0:
		energy_label.text += "（+%d 临时）" % _controller.temp_energy
	player_status_label.text = _status_text(_controller.player, true)
	if _player_bar_tween != null:
		_player_bar_tween.kill()
	_player_bar_tween = _update_hp_bar(player_hp_bar_fill, _controller.player.hp, _controller.player.max_hp)

func _refresh_enemy() -> void:
	if _controller == null or _controller.enemies.is_empty():
		return
	# 当前主目标 = 第一个存活敌人（与战斗控制器的单体攻击目标一致）；
	# 全部阵亡时回退显示第一只（已倒下），保证界面不空白
	var enemy := _current_enemy()
	if enemy == null:
		enemy = _controller.enemies[0]
	var alive_count := 0
	for e in _controller.enemies:
		if not e.is_dead():
			alive_count += 1
	enemy_name_label.text = enemy.display_name + ("（已倒下）" if enemy.is_dead() else "")
	if alive_count > 1:
		enemy_name_label.text += " · 剩余 %d 只" % alive_count
	enemy_hp_label.text = "生命：%d / %d" % [enemy.hp, enemy.max_hp]
	enemy_block_label.text = "格挡：%d" % enemy.block
	enemy_status_label.text = _status_text(enemy, false)
	# M5：击杀反馈——敌人面板整体变暗
	# 用 self_modulate：受击闪烁走 modulate，两者相乘互不覆盖
	enemy_panel.self_modulate = Color(0.45, 0.45, 0.45, 0.75) if enemy.is_dead() else Color.WHITE
	if _enemy_bar_tween != null:
		_enemy_bar_tween.kill()
	_enemy_bar_tween = _update_hp_bar(enemy_hp_bar_fill, enemy.hp, enemy.max_hp)
	var intent := enemy.get_current_intent()
	if intent.is_empty():
		enemy_intent_label.text = "意图（下回合）：—"
		enemy_intent_label.add_theme_color_override("font_color", Color(0.75, 0.72, 0.68, 1))
	else:
		# M4 扩展：意图直接显示数值，让玩家能对着数字做决策
		var intent_type := str(intent.get("type", ""))
		var amount := int(intent.get("amount", 0))
		var intent_text := str(intent.get("label", "行动"))
		match intent_type:
			"attack":
				intent_text += " %d" % (amount + enemy.strength)
			"armor_break":
				intent_text += " %d（破防）" % (amount + enemy.strength)
			"poison_attack":
				intent_text += " %d（毒 %d）" % [
					amount + enemy.strength, int(intent.get("poison", 0))
				]
			"vulnerable_attack":
				intent_text += " %d（易伤 %d）" % [
					amount + enemy.strength, int(intent.get("vulnerable", 0))
				]
			"weak_attack":
				intent_text += " %d（虚弱 %d）" % [
					amount + enemy.strength, int(intent.get("weak", 0))
				]
			"charge":
				intent_text += "（下回合重击 %d）" % amount
			"block":
				intent_text += " +%d 挡" % amount
			"strength":
				intent_text += " +%d 力" % amount
		enemy_intent_label.text = "意图（下回合）：%s" % intent_text
		# M5：意图类型用颜色区分，攻击红 / 毒刃紫 / 防御蓝 / 强化金
		var intent_color := Color(0.95, 0.75, 0.3, 1)
		match intent_type:
			"attack", "armor_break":
				intent_color = Color(0.95, 0.4, 0.35, 1)
			"poison_attack", "vulnerable_attack", "weak_attack":
				intent_color = Color(0.8, 0.45, 0.9, 1)
			"block":
				intent_color = Color(0.45, 0.7, 0.95, 1)
			"strength":
				intent_color = Color(0.95, 0.75, 0.3, 1)
		enemy_intent_label.add_theme_color_override("font_color", intent_color)
	# 意图内容变化时高亮闪烁：让"敌人换了预告"这个事件可感知
	if _last_intent_text != "" and enemy_intent_label.text != _last_intent_text:
		_flash_intent_label()
	_last_intent_text = enemy_intent_label.text

func _refresh_hand() -> void:
	if _controller == null:
		return
	for child in hand_box.get_children():
		hand_box.remove_child(child)
		child.queue_free()
	for i in _controller.deck.hand.size():
		var card: CardData = _controller.deck.hand[i]
		hand_box.add_child(_create_hand_card(card, i))

## 手牌卡片：卡图与描述分离；卡图用 2:3 按钮展示，描述放下方独立文本。
func _create_hand_card(card: CardData, hand_index: int) -> Control:
	var wrapper := VBoxContainer.new()
	wrapper.name = "HandCard"
	wrapper.custom_minimum_size = Vector2(150, 270)
	wrapper.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	wrapper.add_theme_constant_override("separation", 4)

	var art_button := Button.new()
	art_button.name = "CardArtButton"
	art_button.custom_minimum_size = Vector2(150, 225)
	art_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art_button.text = ""
	art_button.icon = _card_texture(card)
	art_button.expand_icon = true
	art_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	art_button.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	art_button.disabled = not _is_running or _hand_locked
	art_button.pressed.connect(_on_card_button_pressed.bind(hand_index))
	art_button.gui_input.connect(_on_card_gui_input.bind(hand_index))
	var long_press_timer := Timer.new()
	long_press_timer.name = "LongPressTimer"
	long_press_timer.one_shot = true
	long_press_timer.wait_time = 0.45
	long_press_timer.timeout.connect(_on_card_long_press.bind(hand_index))
	art_button.add_child(long_press_timer)
	art_button.button_down.connect(_on_card_button_down.bind(hand_index, long_press_timer))
	art_button.button_up.connect(_on_card_button_up.bind(hand_index, long_press_timer))
	if _controller.locked_card == card:
		art_button.modulate = Color(1, 0.85, 0.4, 1)
	wrapper.add_child(art_button)

	var desc := Label.new()
	desc.name = "CardDesc"
	desc.custom_minimum_size = Vector2(150, 0)
	desc.text = _card_summary_text(card)
	desc.add_theme_font_size_override("font_size", 13)
	desc.add_theme_color_override("font_color", Color(0.97, 0.92, 0.78, 1))
	desc.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	desc.add_theme_constant_override("shadow_offset_y", 2)
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wrapper.add_child(desc)
	return wrapper

## 卡面摘要：卡名、费用、伤害/格挡、关键效果
func _card_summary_text(card: CardData) -> String:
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

func _card_texture(card: CardData) -> Texture2D:
	if card.art_path.is_empty() or not ResourceLoader.exists(card.art_path):
		return null
	return load(card.art_path)

## M10：手牌右键 → 当前流派遗物操作（桌面调试用右键，触屏用长按）
func _on_card_gui_input(event: InputEvent, hand_index: int) -> void:
	if not event is InputEventMouseButton:
		return
	var mouse_event := event as InputEventMouseButton
	if not mouse_event.pressed or mouse_event.button_index != MOUSE_BUTTON_RIGHT:
		return
	_trigger_relic_action(hand_index)

## 触屏长按：按下时启动计时，抬起时取消。
func _on_card_button_down(hand_index: int, timer: Timer) -> void:
	_long_press_triggered[hand_index] = false
	timer.start()

func _on_card_button_up(_hand_index: int, timer: Timer) -> void:
	timer.stop()

## 长按计时到点：触发遗物操作。
func _on_card_long_press(hand_index: int) -> void:
	_long_press_triggered[hand_index] = true
	_trigger_relic_action(hand_index)

## 当前流派遗物操作（禁魔锁链锁定、腐化香炉献祭）
func _trigger_relic_action(hand_index: int) -> void:
	if _controller == null or not _is_running or _hand_locked:
		return
	if _controller.has_relic("mana_lock_chain"):
		_controller.toggle_lock_card(hand_index)
		call_deferred("_refresh_hand")
	elif _controller.has_relic("corruption_incense"):
		_controller.sacrifice_card(hand_index)
		call_deferred("_refresh_hand")

func _damage_text(damage: int, hits: int) -> String:
	return "%d×%d 伤害" % [damage, hits] if hits > 1 else "%d 伤害" % damage

## M4：信仰缩放伤害的卡面文本（如「信仰之刃」8 + 3×信仰）
func _damage_line(card: CardData) -> String:
	var base := _damage_text(card.damage, card.hits)
	if card.damage_per_faith > 0:
		base += " + %d×信仰" % card.damage_per_faith
	if card.damage_per_corruption > 0:
		base += " + %d×腐化" % card.damage_per_corruption
	if card.double_damage_vs_vulnerable:
		base += "（易伤×2）"
	if card.lifesteal_percent > 0:
		base += "（吸血%d%%）" % card.lifesteal_percent
	return base

func _block_line(card: CardData) -> String:
	if card.block_per_faith > 0:
		return "%d + %d×信仰 格挡" % [card.block, card.block_per_faith]
	return "%d 格挡" % card.block

## M4：把状态数值拼成 UI 一行；玩家额外显示信仰
func _status_text(combatant: Combatant, is_player: bool) -> String:
	var parts: Array[String] = []
	if is_player:
		if combatant.faith > 0:
			parts.append("信仰 %d" % combatant.faith)
		if combatant.corruption > 0:
			parts.append("腐化 %d" % combatant.corruption)
		if combatant.wound > 0:
			parts.append("撕裂 %d" % combatant.wound)
		if combatant.berserk > 0:
			parts.append("狂战")
	if combatant.strength > 0:
		parts.append("力量 %d" % combatant.strength)
	if combatant.poison > 0:
		parts.append("中毒 %d" % combatant.poison)
	if combatant.burn > 0:
		parts.append("燃烧 %d" % combatant.burn)
	if combatant.weak > 0:
		parts.append("虚弱 %d" % combatant.weak)
	if combatant.vulnerable > 0:
		parts.append("易伤 %d" % combatant.vulnerable)
	return "状态：" + " · ".join(parts) if not parts.is_empty() else "状态：—"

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
			if int(effect.get("draw", 0)) > 0:
				parts.append("抽 %d" % int(effect.get("draw", 0)))
			if int(effect.get("gain_strength", 0)) > 0:
				parts.append("力量 +%d" % int(effect.get("gain_strength", 0)))
			if int(effect.get("heal", 0)) > 0:
				parts.append("回血 %d" % int(effect.get("heal", 0)))
			if int(effect.get("bonus_damage", 0)) > 0:
				parts.append("额外 %d 伤" % int(effect.get("bonus_damage", 0)))
			if parts.is_empty():
				return "目标带%s时触发奖励" % status_name
			return "目标带%s：%s" % [status_name, " + ".join(parts)]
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

func _refresh_turn() -> void:
	if _controller == null:
		return
	if not _is_running:
		# 战斗已结束：保留"战斗胜利/失败"文案，避免被回合状态刷新覆盖
		end_turn_button.disabled = true
		return
	end_turn_button.disabled = (
		not _is_running
		or _is_animating
		or _controller.state != _controller.State.PLAYER_TURN
	)
	var state_text: String = {
		_controller.State.PLAYER_TURN: "玩家行动中",
		_controller.State.ENEMY_TURN: "敌人行动中",
		_controller.State.VICTORY: "胜利",
		_controller.State.DEFEAT: "失败",
		}.get(_controller.state, "未知")
	turn_label.text = "第 %d 回合 · %s" % [_controller.turn_number, state_text]

## M5：玩家生命变化 → 伤害飘字（受伤红字，回血绿字）
func _on_player_hp_changed(_combatant: Combatant) -> void:
	if _controller == null:
		return
	var hp := _controller.player.hp
	if _prev_player_hp >= 0:
		var diff := _prev_player_hp - hp
		if diff > 0:
			_spawn_damage_popup(player_panel, -diff, false)
			_flash_panel(player_panel, false)
			_sfx_hit.play()
		elif diff < 0:
			_spawn_damage_popup(player_panel, -diff, true)
			_flash_panel(player_panel, true)
	_prev_player_hp = hp

func _on_enemy_hp_changed(_combatant: Combatant) -> void:
	if _controller == null or _controller.enemies.is_empty():
		return
	var enemy := _current_enemy()
	if enemy == null:
		# 全部阵亡：飘字基准跟随最后一只，避免胜利瞬间误判血量变化
		enemy = _controller.enemies[0]
	var hp := enemy.hp
	if _prev_enemy_hp >= 0:
		var diff := _prev_enemy_hp - hp
		if diff > 0:
			_spawn_damage_popup(enemy_panel, -diff, false)
			_flash_panel(enemy_panel, false)
			_sfx_hit.play()
			if hp <= 0:
				# M6：击杀音效（上行双音，与普通受击区分）
				_sfx_kill.play()
		elif diff < 0:
			_spawn_damage_popup(enemy_panel, -diff, true)
			_flash_panel(enemy_panel, true)
	_prev_enemy_hp = hp

## 当前主目标：第一个存活敌人；与 BattleController._get_primary_enemy 保持一致
func _current_enemy() -> Combatant:
	if _controller == null:
		return null
	for enemy in _controller.enemies:
		if not enemy.is_dead():
			return enemy
	return null

## M5：伤害飘字——浮起 + 淡出，挂在场景根节点上避免被布局挤动
func _spawn_damage_popup(anchor: Control, amount: int, is_heal: bool) -> void:
	var label := Label.new()
	label.name = "DamagePopup"
	label.text = ("+%d" if is_heal else "-%d") % absi(amount)
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_color_override(
		"font_color", Color(0.5, 0.9, 0.5, 1) if is_heal else Color(0.95, 0.42, 0.35, 1)
	)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("outline_size", 4)
	label.z_index = 10
	label.position = anchor.global_position + Vector2(34, -6)
	add_child(label)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "position:y", label.position.y - 38, 0.9) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(label, "modulate:a", 0.0, 0.9)
	tween.chain().tween_callback(label.queue_free)

## M5：血条平滑变化；返回新 Tween 由调用方持有，避免重复动画叠加
func _update_hp_bar(fill: ColorRect, hp: int, max_hp: int) -> Tween:
	if max_hp <= 0:
		return null
	var target_width := 200.0 * clampf(float(hp) / float(max_hp), 0.0, 1.0)
	var tween := create_tween()
	tween.tween_property(fill, "size:x", target_width, 0.25)
	return tween

## M5：出牌反馈——屏幕上方短暂显示「打出卡名」横幅
func _spawn_card_banner(card_name: String) -> void:
	var banner := Label.new()
	banner.name = "CardBanner"
	banner.text = "打出「%s」" % card_name
	banner.add_theme_font_size_override("font_size", 24)
	banner.add_theme_color_override("font_color", Color(0.95, 0.85, 0.55, 1))
	banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	banner.add_theme_constant_override("outline_size", 5)
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.custom_minimum_size = Vector2(260, 40)
	banner.position = Vector2((size.x - 260.0) / 2.0, 140.0)
	banner.modulate.a = 0.0
	banner.z_index = 10
	add_child(banner)
	var tween := create_tween()
	tween.tween_property(banner, "modulate:a", 1.0, 0.12)
	tween.tween_interval(0.5)
	tween.tween_property(banner, "modulate:a", 0.0, 0.25)
	tween.tween_callback(banner.queue_free)

## M6：出牌飞行动画——克隆卡面从手牌飞向目标（攻击→敌人，其余→玩家）
func _play_card_animation(button: Button, card: CardData) -> void:
	_is_animating = true
	_lock_hand(true)
	var ghost := _clone_button(button)
	var start_pos := ghost.global_position
	var target := player_panel if card.damage <= 0 else enemy_panel
	var target_pos := target.global_position + Vector2(70, 30)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(ghost, "global_position", target_pos, 0.28) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(ghost, "scale", Vector2(0.55, 0.55), 0.28)
	tween.tween_property(ghost, "modulate:a", 0.0, 0.28)
	tween.chain().tween_callback(func() -> void:
		_is_animating = false
		_lock_hand(false)
		ghost.queue_free()
		_refresh_turn()
	)

## M6：克隆手牌按钮作为飞行卡面（独立节点，原按钮刷新销毁不影响动画）
func _clone_button(button: Button) -> Button:
	var ghost := Button.new()
	ghost.name = "CardGhost"
	ghost.text = button.text
	ghost.icon = button.icon
	ghost.expand_icon = button.expand_icon
	ghost.icon_alignment = button.icon_alignment
	ghost.vertical_icon_alignment = button.vertical_icon_alignment
	ghost.custom_minimum_size = button.custom_minimum_size
	ghost.disabled = true
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.modulate = Color(1, 1, 1, 0.9)
	add_child(ghost)
	ghost.global_position = button.global_position
	return ghost

func _lock_hand(locked: bool) -> void:
	_hand_locked = locked
	for child in hand_box.get_children():
		var art_button := _hand_card_button(child as Control)
		if art_button != null:
			art_button.disabled = locked or not _is_running

## 从手牌卡片容器中取出卡图按钮
func _hand_card_button(widget: Control) -> Button:
	if widget == null or widget.get_child_count() == 0:
		return null
	return widget.get_child(0) as Button

## M6：受击反馈——面板闪红（回血闪绿）+ 轻微抖动（scale 抖动不干扰容器布局）
func _flash_panel(panel: Control, is_heal: bool) -> void:
	var flash_tween := create_tween()
	flash_tween.tween_property(
		panel, "modulate",
		Color(1.3, 0.5, 0.5) if not is_heal else Color(0.55, 1.3, 0.55),
		0.06
	)
	flash_tween.tween_property(panel, "modulate", Color.WHITE, 0.22)
	if not is_heal:
		var shake := create_tween()
		shake.tween_property(panel, "scale", Vector2(1.03, 0.97), 0.04)
		shake.tween_property(panel, "scale", Vector2(0.98, 1.02), 0.06)
		shake.tween_property(panel, "scale", Vector2(1.01, 0.99), 0.05)
		shake.tween_property(panel, "scale", Vector2.ONE, 0.04)

## M6：能量不足反馈——按钮闪红，明确"这张现在打不出来"
func _flash_button_fail(button: Button) -> void:
	if button == null:
		return
	var tween := create_tween()
	tween.tween_property(button, "modulate", Color(1.3, 0.35, 0.35), 0.06)
	tween.tween_property(button, "modulate", Color.WHITE, 0.18)

## M4 修复：意图切换时短暂高亮，让"敌人换了预告"这个事件可感知
func _flash_intent_label() -> void:
	var tween := create_tween()
	tween.tween_property(enemy_intent_label, "modulate", Color(2.0, 1.7, 0.75), 0.12)
	tween.tween_property(enemy_intent_label, "modulate", Color.WHITE, 0.25)

## M6：合成音效（占位）。阶段 5 换正式音频文件时，只替换这里的 stream。
func _init_sfx() -> void:
	_sfx_play = _make_audio_player(_make_tone(880.0, 0.07, 0.22))
	_sfx_hit = _make_audio_player(_make_tone(150.0, 0.12, 0.35))
	_sfx_kill = _make_audio_player(_make_kill_sfx())
	for player in [_sfx_play, _sfx_hit, _sfx_kill]:
		add_child(player)

## 按主菜单选择的卡组播放背景音乐（纯净/腐化各一首）；
## 文件缺失时静默跳过，避免打包/开发期缺资源直接崩局
func _play_bgm() -> void:
	# 战斗背景音乐 = 所在剧情章节的音乐（与剧情场景无缝延续），由全局 AudioManager 播放；
	# 非故事模式（直接战斗调试）不播放专属音乐。
	if not StoryState.is_story_active():
		return
	AudioManager.play_story_bgm(str(StoryState.get_current_node().get("id", "")))

func _make_audio_player(stream: AudioStream) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.stream = stream
	return player

## 生成单音 WAV：正弦波 + 线性衰减包络（避免爆音）
func _make_tone(freq: float, duration: float, volume: float) -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var t := float(i) / rate
		var envelope := 1.0 - float(i) / count
		var sample := sin(TAU * freq * t) * volume * envelope
		data.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav

## 击杀音效：440→880Hz 上行滑音，与普通受击区分
func _make_kill_sfx() -> AudioStreamWAV:
	var rate := 22050
	var duration := 0.28
	var count := int(rate * duration)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in count:
		var t := float(i) / rate
		var freq := lerpf(440.0, 880.0, float(i) / count)
		var envelope := 1.0 - float(i) / count
		var sample := sin(TAU * freq * t) * 0.3 * envelope
		data.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav
