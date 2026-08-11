## 奖励配置加载器：把 data/rewards/reward_config.json 解析为字典并缓存。
## 配置包含：候选分组（groups）、主题权重（theme_weights）、搭配表（combo）。
class_name RewardLoader
extends RefCounted

const CONFIG_PATH := "res://data/rewards/reward_config.json"

static var _cache: Dictionary = {}

## 加载奖励配置；失败时返回空字典
static func load_config() -> Dictionary:
	if not _cache.is_empty():
		return _cache
	if not FileAccess.file_exists(CONFIG_PATH):
		push_error("奖励配置不存在：%s" % CONFIG_PATH)
		return {}

	var json := JSON.new()
	var err := json.parse(FileAccess.get_file_as_string(CONFIG_PATH))
	if err != OK:
		push_error("奖励配置解析失败：%s（行 %d：%s）" % [
			CONFIG_PATH, json.get_error_line(), json.get_error_message()
		])
		return {}

	var data: Variant = json.data
	if not data is Dictionary:
		push_error("奖励配置顶层必须是对象：%s" % CONFIG_PATH)
		return {}
	_cache = data
	return _cache

## 全部候选卡 id（从组合配置推导，去重）
static func all_pool_cards() -> Array[String]:
	var config := load_config()
	var result: Array[String] = []
	var seen := {}
	for combo in config.get("combos", []):
		for cid in combo.get("cards", []):
			var card_id := str(cid)
			if not seen.has(card_id):
				seen[card_id] = true
				result.append(card_id)
	return result

## 清理缓存（测试/配置热更新用）
static func clear_cache() -> void:
	_cache.clear()
