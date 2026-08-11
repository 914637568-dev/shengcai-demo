## 牌库管理：抽牌堆 / 弃牌堆 / 手牌三区，负责抽牌与洗回。
## 抽牌堆耗尽时自动把弃牌堆洗入（手牌不参与，与主流卡牌肉鸽一致）。
class_name Deck
extends RefCounted

var draw_pile: Array[CardData] = []
var discard_pile: Array[CardData] = []
var hand: Array[CardData] = []
## 消耗堆：打出即移出战斗，不参与洗回（仅统计用）
var exhausted: Array[CardData] = []

## 初始化牌库；shuffle=false 供测试构造确定顺序
func setup(cards: Array[CardData], shuffle: bool = true) -> void:
	draw_pile = cards.duplicate()
	discard_pile.clear()
	hand.clear()
	exhausted.clear()
	if shuffle:
		draw_pile.shuffle()

## 抽 count 张牌；不足时自动洗入弃牌堆，返回实际抽到的牌
func draw(count: int) -> Array[CardData]:
	var drawn: Array[CardData] = []
	while drawn.size() < count and not _is_exhausted():
		if draw_pile.is_empty():
			_refill_from_discard()
		var card: CardData = draw_pile.pop_back()
		hand.append(card)
		drawn.append(card)
	return drawn

## 从手牌移入弃牌堆（出牌/弃牌共用）
func discard_card(index: int) -> void:
	if index < 0 or index >= hand.size():
		return
	discard_pile.append(hand[index])
	hand.remove_at(index)

## 消耗卡：从手牌移出且不进弃牌堆
func exhaust_from_hand(index: int) -> void:
	if index < 0 or index >= hand.size():
		return
	exhausted.append(hand[index])
	hand.remove_at(index)

## 弃光手牌；keep 指定的卡保留在手牌（禁魔锁链锁定卡跨回合保留）
func discard_hand(keep: CardData = null) -> void:
	if keep == null:
		discard_pile.append_array(hand)
		hand.clear()
		return
	var kept: Array[CardData] = []
	for card in hand:
		if card == keep:
			kept.append(card)
		else:
			discard_pile.append(card)
	hand = kept

## 本场移除：从手牌直接消失，不进弃牌堆/消耗堆（腐化香炉献祭用）
func remove_from_hand(index: int) -> void:
	if index < 0 or index >= hand.size():
		return
	hand.remove_at(index)

func _is_exhausted() -> bool:
	return draw_pile.is_empty() and discard_pile.is_empty()

func _refill_from_discard() -> void:
	draw_pile = discard_pile.duplicate()
	discard_pile.clear()
	draw_pile.shuffle()
