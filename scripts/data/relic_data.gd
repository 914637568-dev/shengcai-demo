## 遗物数据定义（与 data/relics/*.json 一一对应）
## 由 RelicLoader 从 JSON 加载，运行期只读；效果规则由战斗系统按 id 实现。
class_name RelicData
extends Resource

## 唯一 ID，如 "mana_lock_chain"
@export var id: String = ""
## 显示名
@export var display_name: String = ""
## 稀有度：starter/common/rare/legendary
@export var rarity: String = "starter"
## 类型：relic
@export var type: String = "relic"
## 卡面说明文字，直接展示给玩家
@export var description: String = ""
## 遗物配图路径（res://assets/art/relics/*.png），展示层置于介绍上方
@export var image: String = ""
## 故事性介绍（黑暗之魂式物品文案），选择卡组后随正式说明一起展示
@export var flavor: String = ""
## 标签，如 ["纯净"] / ["腐化"]；供流派归属与 UI 分类
@export var tags: Array[String] = []
