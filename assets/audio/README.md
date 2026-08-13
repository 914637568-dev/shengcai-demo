# 背景音乐

按卡组自动播放（见 `scenes/battle/battle.gd` 的 `BGM_BY_DECK`）：

| 卡组 | 文件（mp3/ogg/wav 任一） |
|------|--------------------------|
| 纯净连击 · 奇迹流 | `pure_miracle_bgm.ogg`（AI 原创《圣焰连祷》） |
| 腐化数值 · 战斗爽流 | `corruption_onslaught_bgm.ogg`（AI 原创《血祭战歌》） |

文件放进来后重新导出即可生效；文件缺失时游戏正常启动、只是不播音乐。

## 当前曲目（2026-08-10 内置）

战斗 BGM 已替换为 AI 原创编排（MIDI 作曲 + GeneralUser GS 声库离线渲染），可随仓库分发：

| 场景 | 文件 | 曲名 |
|------|------|------|
| 纯净连击 · 奇迹流（战斗） | `pure_miracle_bgm.ogg` | 圣焰连祷（150 BPM，D 多利亚 · 管弦乐审判） |
| 腐化数值 · 战斗爽流（战斗） | `corruption_onslaught_bgm.ogg` | 血祭战歌（123 BPM，E 调 · Drift Phonk，旋律参照 TIRED OF PROBLEMS 原曲） |
| 故事《静默灯塔》 | `music/lighthouse_story_bgm.ogg` | 舵手室的歌（92 BPM，D 小调） |
| 故事《双面圣像》 | `music/twin_icon_story_bgm.ogg` | 圣像的两张脸（100 BPM，C 大/小调） |
| 故事《深渊序曲》 | `music/ovt_story_bgm.ogg` | 深渊序曲（90 BPM，C 小调 · 咏叹调狂热） |
| 故事《第七牢房》 | `music/cel_story_bgm.ogg` | 第七牢房（76 BPM，D 小调 · 荒漠长夜） |
| 故事《静默哨站》 | `music/out_story_bgm.ogg` | 静默哨站（64 BPM，Eb 小调 · 阴冷废墟） |

## 制作与授权

- 编排：原创 MIDI（生成脚本见 `tools/audio-toolchain/compose/`），无第三方旋律采样。
- 声库：GeneralUser GS v1.471（S. Christian Collins，免费 GM/GS SoundFont）。
- 成品：`.wav` 与 `.opus.ogg` 高保真版在 `tools/audio-toolchain/out/`；游戏用 Vorbis `.ogg`。
- 战斗曲为段落循环设计（回 A 段循环），Godot 里 `AudioStreamOggVorbis.loop = true` 播放。
