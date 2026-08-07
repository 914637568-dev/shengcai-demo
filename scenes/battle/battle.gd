extends Control
## 战斗场景（M2 占位 UI）：只做"显示"，不持有规则。
## 所有状态由 BattleController 信号驱动刷新；
## 卡组/敌人目前是占位配置，阶段 3 接入 RunState 后替换。

const EnemyLoader := preload("res://scripts/data/enemy_loader.gd")

## 占位初始卡组（10 张）：覆盖 M2 基础循环（攻击/防御/抽牌）与 M4 全部状态机制。
## 战斗只从初始卡组抽牌（当前没有卡牌奖励系统），新卡必须加进来才能被抽到。
## 诅咒卡暂不入组：负面卡应等阶段 3 事件/奖励系统引入，避免直接塞进初始体验。
## 阶段 3 接入 RunState 后由玩家自选调查官决定初始卡组
const STARTING_DECK_IDS: Array[String] = [
	"volley_shot", "volley_shot",
	"faith_blade", "dragon_breath",
	"gas_grenade", "battle_roar",
	"defensive_shot", "faith_shield",
	"rose_beads", "mind_scan",
]

@onready var player_hp_label: Label = %PlayerHpLabel
@onready var player_block_label: Label = %PlayerBlockLabel
@onready var player_status_label: Label = %PlayerStatusLabel
@onready var energy_label: Label = %EnergyLabel
@onready var enemy_name_label: Label = %EnemyNameLabel
@onready var enemy_hp_label: Label = %EnemyHpLabel
@onready var enemy_block_label: Label = %EnemyBlockLabel
@onready var enemy_status_label: Label = %EnemyStatusLabel
@onready var enemy_intent_label: Label = %EnemyIntentLabel
@onready var turn_label: Label = %TurnLabel
@onready var log_label: Label = %LogLabel
@onready var end_turn_button: Button = %EndTurnButton
@onready var hand_box: HBoxContainer = %HandBox

var _controller: BattleController
var _is_running := true

func _ready() -> void:
	_build_battle()
	_connect_signals()
	_refresh_all()

func _build_battle() -> void:
	var player := Combatant.new("调查官", 80)
	var enemy_data := EnemyLoader.load_from_file("res://data/enemies/void_cultist.json")
	if enemy_data == null:
		push_error("战斗场景初始化失败：无法加载敌人数据")
		return
	var enemy := Combatant.new(
		enemy_data.display_name, enemy_data.max_hp, enemy_data.base_damage, enemy_data.intents
	)
	var starting_cards: Array[CardData] = []
	for card_id in STARTING_DECK_IDS:
		var card := CardDB.get_card(card_id)
		# 数据缺失时跳过而非塞入 null，避免运行期炸牌库
		if card != null:
			starting_cards.append(card)
	_controller = BattleController.new(player, [enemy], starting_cards)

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

func _forward_card_played(card: CardData) -> void:
	# 桥接到全局总线，供后续模块（奖励、叙事）订阅
	EventBus.card_played.emit(card)

func _on_state_changed(state: int) -> void:
	EventBus.battle_state_changed.emit(state)
	_refresh_turn()
	# 回合切换时手牌必然变化，双重保险刷新（防御未来逻辑漏发信号）
	_refresh_hand()

func _on_battle_finished(victory: bool) -> void:
	_is_running = false
	end_turn_button.disabled = true
	turn_label.text = "战斗胜利！" if victory else "战斗失败……"
	turn_label.add_theme_color_override(
		"font_color", Color(0.6, 0.85, 0.55) if victory else Color(0.9, 0.35, 0.3)
	)

func _on_end_turn_pressed() -> void:
	_controller.end_player_turn()

func _on_card_button_pressed(hand_index: int) -> void:
	_controller.play_card(hand_index)

func _on_log_message(text: String) -> void:
	log_label.text += text + "\n"
	var lines := log_label.text.split("\n")
	if lines.size() > 40:
		# 只保留最近 40 行，避免长战斗把日志撑出屏幕
		log_label.text = "\n".join(lines.slice(lines.size() - 40))

func _refresh_all() -> void:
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
	player_status_label.text = _status_text(_controller.player, true)

func _refresh_enemy() -> void:
	if _controller == null or _controller.enemies.is_empty():
		return
	var enemy := _controller.enemies[0]
	enemy_name_label.text = enemy.display_name + ("（已倒下）" if enemy.is_dead() else "")
	enemy_hp_label.text = "生命：%d / %d" % [enemy.hp, enemy.max_hp]
	enemy_block_label.text = "格挡：%d" % enemy.block
	enemy_status_label.text = _status_text(enemy, false)
	var intent := enemy.get_current_intent()
	if intent.is_empty():
		enemy_intent_label.text = "意图：—"
	else:
		enemy_intent_label.text = "意图：%s" % str(intent.get("label", "行动"))

func _refresh_hand() -> void:
	if _controller == null:
		return
	for child in hand_box.get_children():
		# 先移出再释放，避免与新增按钮同帧重叠
		hand_box.remove_child(child)
		child.queue_free()
	for i in _controller.deck.hand.size():
		var card: CardData = _controller.deck.hand[i]
		var lines := PackedStringArray()
		lines.append(card.display_name)
		lines.append("%d 费" % card.cost)
		if card.damage > 0 and card.block > 0:
			lines.append(_damage_line(card) + " · " + _block_line(card))
		elif card.damage > 0:
			lines.append(_damage_line(card))
		elif card.block > 0:
			lines.append(_block_line(card))
		for effect in card.effects:
			var effect_text := _effect_text(str(effect.get("type", "")), int(effect.get("amount", 0)))
			if not effect_text.is_empty():
				lines.append(effect_text)
		var button := Button.new()
		button.custom_minimum_size = Vector2(150, 128)
		button.text = "\n".join(lines)
		button.disabled = not _is_running
		button.pressed.connect(_on_card_button_pressed.bind(i))
		hand_box.add_child(button)

func _damage_text(damage: int, hits: int) -> String:
	return "%d×%d 伤害" % [damage, hits] if hits > 1 else "%d 伤害" % damage

## M4：信仰缩放伤害的卡面文本（如「信仰之刃」8 + 3×信仰）
func _damage_line(card: CardData) -> String:
	var base := _damage_text(card.damage, card.hits)
	if card.damage_per_faith > 0:
		base += " + %d×信仰" % card.damage_per_faith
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
	if combatant.strength > 0:
		parts.append("力量 %d" % combatant.strength)
	if combatant.poison > 0:
		parts.append("中毒 %d" % combatant.poison)
	if combatant.burn > 0:
		parts.append("燃烧 %d" % combatant.burn)
	return "状态：" + " · ".join(parts) if not parts.is_empty() else "状态：—"

func _effect_text(effect_type: String, amount: int) -> String:
	match effect_type:
		"draw":
			return "抽 %d 张" % amount
		"self_damage":
			return "自伤 %d" % amount
		"heal":
			return "回血 %d" % amount
		"gain_strength":
			return "力量 +%d" % amount
		"gain_faith":
			return "信仰 +%d" % amount
		"apply_poison":
			return "中毒 %d 回合" % amount
		"apply_burn":
			return "燃烧 %d 回合" % amount
		"faith_to_block":
			return "信仰→格挡 1:%d" % amount
	return ""

func _refresh_turn() -> void:
	if _controller == null:
		return
	end_turn_button.disabled = not _is_running or _controller.state != _controller.State.PLAYER_TURN
	var state_text: String = {
		_controller.State.PLAYER_TURN: "玩家行动中",
		_controller.State.ENEMY_TURN: "敌人行动中",
		_controller.State.VICTORY: "胜利",
		_controller.State.DEFEAT: "失败",
	}.get(_controller.state, "未知")
	turn_label.text = "第 %d 回合 · %s" % [_controller.turn_number, state_text]
