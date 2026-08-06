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
@export var description: String = ""
