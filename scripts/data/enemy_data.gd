## 敌人数据定义（与 data/enemies/*.json 一一对应）
## 由 EnemyLoader 从 JSON 加载，运行期只读。
class_name EnemyData
extends Resource

## 唯一 ID（内部标识，禁止使用 IP 替换表禁用词）
@export var id: String = ""
## 显示名（原创化名称）
@export var display_name: String = ""
@export var max_hp: int = 1
## 每回合行动的基础伤害（意图系统 M3 接管后转为意图数据）
@export var base_damage: int = 0
## M3：意图序列（循环播放），每个元素形如：
##   { "type": "attack",      "amount": 8,  "label": "射击" }
##   { "type": "block",       "amount": 10, "label": "祈祷" }
##   { "type": "strength",    "amount": 3,  "label": "狂暴" }
##   { "type": "poison_attack","amount": 4,  "poison": 3, "label": "淬毒刀刃" }
##   { "type": "vulnerable_attack", "amount": 4, "vulnerable": 2, "label": "破隙撕咬" }
##   { "type": "weak_attack", "amount": 6, "weak": 2, "label": "精神压制" }
##   { "type": "charge",      "amount": 12, "label": "蓄力" }   # 本回合不动，下回合重击
## attack 的 amount 是基础伤害，结算时加上已累计的力量；poison_attack 额外对玩家施加中毒
@export var intents: Array[Dictionary] = []
@export var description: String = ""
