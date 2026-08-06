## 全局信号总线：模块间解耦的唯一通道。
## 战斗逻辑层不直接依赖本单例（保持可 headless 测试），
## UI 层负责把战斗事件转发到这里，供后续系统（奖励、腐化、叙事）订阅。
extends Node

## 一张卡被打出（含费用与效果已结算）
signal card_played(card: CardData)
## 战斗状态切换：见 BattleController.State
signal battle_state_changed(state: int)
## 战斗日志（UI 与未来的战斗记录模块共用）
signal log_message(text: String)
