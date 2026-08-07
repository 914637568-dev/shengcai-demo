## 卡牌数据定义（与 data/cards/*.json 一一对应）
## 由 CardLoader 从 JSON 加载后填充，运行期只读；
## 效果规则由战斗系统按 type/tags 解释，本类只负责"一张卡是什么"。
class_name CardData
extends Resource

## 唯一 ID，如 "volley_shot"。
## 内部标识，不展示给玩家；禁止使用《版权风险分析与IP替换表》中的禁用词。
@export var id: String = ""
## 显示名（必须是通过 IP 替换表自查后的原创化名称）
@export var display_name: String = ""
## 能量消耗
@export var cost: int = 1
## 稀有度：starter/common/rare/legendary/curse
@export var rarity: String = "common"
## 卡牌类型：attack/defense/psychic/retinue/equipment/interrogation
@export var type: String = "attack"
## 基础伤害（非攻击卡为 0）
@export var damage: int = 0
## 基础格挡（非防御卡为 0）
@export var block: int = 0
## 攻击段数：总伤害 = damage × hits（如「链齿狂斩」6×2）
@export var hits: int = 1
## M4：每点信仰附加伤害（如「信仰之刃」8 + 3×信仰）；与力量同样按段叠加
@export var damage_per_faith: int = 0
## M4：每点信仰附加格挡（如「玫瑰念珠」5 + 2×信仰）
@export var block_per_faith: int = 0
## M4 扩展：目标有易伤时伤害翻倍（如「歼灭射击」10 伤，易伤目标 20）
@export var double_damage_vs_vulnerable: bool = false
## 消耗：打出后移出战斗，不进弃牌堆
@export var exhaust: bool = false
## 附加效果（声明式），支持 type：
##   draw          抽 amount 张牌
##   self_damage   自身受 amount 点伤害
##   heal          恢复 amount 点生命
##   gain_strength 获得 amount 点力量（整场战斗叠加）
##   gain_faith    获得 amount 点信仰
##   apply_poison  对主目标施加 amount 回合中毒（每回合 3 伤，无视格挡）
##   apply_burn    对主目标施加 amount 回合燃烧（每回合 4 伤，无视格挡）
##   faith_to_block 消耗全部信仰，每点转化 amount 点格挡
##   apply_weak    对主目标施加 amount 次虚弱（下次攻击伤害减半）
##   apply_vulnerable 对主目标施加 amount 次易伤（下次受到攻击 +50%）
## 效果类型由战斗系统解析，未实现的类型会告警而非崩游戏
@export var effects: Array[Dictionary] = []
## 卡面说明文字，直接展示给玩家
@export var description: String = ""
## 标签，如 ["远程", "爆矢"]；供规则过滤与 UI 分类
@export var tags: Array[String] = []
