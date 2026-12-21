# AUTD 素材来源核查

2026-12-21 · 核查基线 `067d2be`

[逐文件清单](asset_inventory.csv) 记录了 runtime 下的模型、图片、音频、插件压缩包及根图标，共 95 件。git_blob 对应当时 Git 中的文件内容，可用 `git hash-object <文件路径>` 比对。场景内的几何体和材质另见下表。本次只核对本地源文件、引用、提交记录与许可证文本，未核实外部账号权益，未检查最终发行包。

## 发布前优先处理

1. **默认音乐**。关卡通过 `AudioManager.music(&"bgm")` 播放 `bgm.mp3`。项目记录称由作者用 Suno 生成。请保存生成日期、当时的方案及适用条款。仓库中的作者声明本身不足以核对这些条件。此轮保留原曲。
2. **音效与环境音**。先补全下表中 37 个音效的原文件名，再核对 4 段改名或转码的音乐和环境音。优先通过原始压缩包、文件内容或转码记录核对。
3. **传送带**。直段和两个弯段是 runtime 中剩余的全部 FBX。三者都有 Blender 源文件，提交 `9a46aca` 说明了履带动画的制作过程。仍需确认网格和动画有无外部素材。现有动画及物料逻辑保持不变。
4. **打包范围**。核实根目录 `icon.svg` 的来源。编辑器 `cell_editor.tscn` 仍用 `land_path.png`。检查导出包是否包含 editor、docs、测试插件和清单里的两个插件 ZIP。发布前复核实际随包分发的引擎、扩展、字体及其许可文本。

## 美术变更与依据

| 范围 | 记录 |
|---|---|
| 13 份 *_faceted.blend | 低多边形项目源文件。建筑见 `34066b7`，工人见 `d423758`。史莱姆在 `bea8423` 中以几何体重新导出，移除了旧骨架及 5 组 FBX 动作。 |
| 弩炮、火炮与手持工具 | 炮塔见 [制作记录](art_samples/turret_sources.md)。斧、锤、镐在 `a55082c` 中由 Godot 基础几何体搭建，使用 models/palette 内的材质。 |
| 21 个 HUD SVG | 见 `0068165` 和 `6ef72b6`。游戏 runtime 目录未发现独立字体文件。GUT 插件字体另有 addons/gut/fonts/OFL.txt。 |
| 遗留文件 | 本轮共移出 53 份源素材或材质和 50 份导入配置。原文件保留在本机忽略目录 `.omo/retired_art/`，历史版本可从 `9e9bf4f` 查看。旧炮塔另存于 `.omo/retired_towers/`。请勿把备份目录随游戏分发。 |

## 音频证据

依据 [音频来源目录](../runtime/frontend/audio/LICENSES/) 及提交 `0074413`。下表覆盖 51 个音频文件。

| 数量 | 清单状态 | 现有证据 |
|---:|---|---|
| 9 | file-mapping | Kenney_SFX_SOURCES.txt 逐件登记了火炮开火、装填及爆炸音效对应的 Impact Sounds 文件和授权文本。 |
| 37 | pack-only | 初版音效提交和 AudioLibrary 指向 Kenney。目录内有素材包许可证，缺少每个项目文件与包内原件的对应表。 |
| 4 | candidate-match | CC0_SOURCES.txt 登记了 OpenGameArt 作者和链接。forest、crickets、medieval_fair、old_tower_inn 与条目名称吻合，最后一项还涉及 WAV 到 OGG 的格式变化。 |
| 1 | confirm-terms | ORIGINAL_WORKS.txt 登记了 bgm.mp3 的生成方式。 |

清单中 project-source 表示仓库保留可编辑的制作源文件，confirm-origin 表示仍需确认来源，review-packaging 表示待检查打包范围。插件本体按各自目录中的 LICENSE、OFL 和附带声明单独管理。
