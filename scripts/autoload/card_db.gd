## 全局卡库：启动时扫描 data/cards/ 并缓存全部 CardData。
## 唯一取卡入口：战斗、奖励、UI 一律通过 get_card(id) 拿卡，禁止直接读 JSON。
extends Node

const CardLoader := preload("res://scripts/data/card_loader.gd")

signal cards_loaded(cards: Array)

const CARDS_DIR := "res://data/cards/"

var _cards_by_id: Dictionary = {}

func _ready() -> void:
	reload()

## 重新扫描数据目录；内容迭代期（改 JSON）后调用即可热刷新
func reload() -> void:
	var cards := CardLoader.load_from_dir(CARDS_DIR)
	_cards_by_id.clear()
	for card in cards:
		_cards_by_id[card.id] = card
	cards_loaded.emit(cards)
	print("[CardDB] 已加载 %d 张卡牌" % cards.size())

func get_card(id: String) -> CardData:
	return _cards_by_id.get(id)

func has_card(id: String) -> bool:
	return _cards_by_id.has(id)

func get_all_cards() -> Array[CardData]:
	var result: Array[CardData] = []
	for card in _cards_by_id.values():
		result.append(card)
	return result

func card_count() -> int:
	return _cards_by_id.size()
