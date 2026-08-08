## 地图节点：一幕地图中的一个可选地点（纯数据，不依赖场景树）。
class_name MapNode
extends RefCounted

## 节点类型，与《审判之锤》设计文档 5.3 对应。
enum NodeType {
	START,          ## 幕起点
	COMBAT,         ## 战斗（普通）
	ELITE,          ## 精英战
	EVENT,          ## 事件（道德抉择）
	SURVEY,         ## 调查
	INTERROGATION,  ## 审讯
	REST,           ## 休整点（恢复 / 移除 / 升级卡）
	SUPPLY,         ## 补给点（商店）
	BOSS,           ## 幕终 Boss
}

## 路径难度权重：用于计算“这条路线打下来会有多危险”。
## 0.0 表示不推高路线难度；值越大越危险（精英战明显高于普通战斗）。
const TYPE_DIFFICULTY := {
	NodeType.START: 0.0,
	NodeType.COMBAT: 1.0,
	NodeType.ELITE: 2.5,
	NodeType.EVENT: 0.6,
	NodeType.SURVEY: 0.4,
	NodeType.INTERROGATION: 0.5,
	NodeType.REST: 0.0,
	NodeType.SUPPLY: 0.0,
	NodeType.BOSS: 0.0,
}

## 节点 id（整幕唯一，等于在 MapData.nodes 中的下标）
var id: int = -1
## 所在层：0 = 起点层，最后一层 = Boss 层
var layer: int = 0
## 所在列（同层槽位），仅用于布局与连线规则
var column: int = 0
## 节点类型
var type: int = NodeType.COMBAT
## 路径难度权重（按类型自动计算）
var difficulty: float = 1.0
## 预留字段：敌人配置 / 事件 id / 商店内容等，由上层填充
var meta: Dictionary = {}

func _init(
	p_id: int = -1,
	p_layer: int = 0,
	p_column: int = 0,
	p_type: int = NodeType.COMBAT
) -> void:
	id = p_id
	layer = p_layer
	column = p_column
	type = p_type
	difficulty = TYPE_DIFFICULTY.get(p_type, 1.0)

func type_name() -> String:
	match type:
		NodeType.START: return "起点"
		NodeType.COMBAT: return "战斗"
		NodeType.ELITE: return "精英"
		NodeType.EVENT: return "事件"
		NodeType.SURVEY: return "调查"
		NodeType.INTERROGATION: return "审讯"
		NodeType.REST: return "休整"
		NodeType.SUPPLY: return "补给"
		NodeType.BOSS: return "Boss"
	return "未知"
