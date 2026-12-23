# AUTD 素材来源核查

[逐文件清单](asset_inventory.csv) 覆盖根图标和 runtime 中的 87 件导入素材。运行 [管线检查](art_pipeline/README.md) 可核对 Git 内容、导入配置与记录。场景内几何体和材质单独管理。本次仅核对本地文件与仓库记录，未核实外部账号权益及最终发行包。

## 发布前优先处理

1. **默认音乐**。关卡通过 `AudioManager.music(&"bgm")` 播放 `bgm.mp3`。项目记录称由作者用 Suno 生成。请保存生成日期、当时的方案及适用条款。仓库中的作者声明本身不足以核对这些条件。此轮保留原曲。
2. **音效与环境音**。先补全下表中 37 个音效的原文件名，再核对 3 段改名或转码的音乐和环境音。优先通过原始压缩包、文件内容或转码记录核对。
3. **打包范围**。核实根目录 `icon.svg` 的来源。编辑器 `cell_editor.tscn` 仍用 `land_path.png`。检查导出包是否包含 editor、docs和测试插件。发布前复核实际随包分发的引擎、扩展、字体及其许可文本。

## 美术变更与依据

| 范围 | 记录 |
|---|---|
| 13 份 *_faceted.blend | 低多边形项目源文件。建筑见 `34066b7`，工人分件见 `b1b8861`。史莱姆在 `bea8423` 中以几何体重新导出，移除了旧骨架及 5 组 FBX 动作。 |
| 弩炮、火炮与手持工具 | 炮塔见 [制作记录](art_samples/turret_sources.md)。斧、锤、镐在 `a55082c` 中由 Godot 基础几何体搭建，使用 models/palette 内的材质。 |
| 传送带 | [直段及双向弯段](../runtime/frontend/models/buildings/conveyor/conveyor_model.gd)由 Godot 沿货物路径生成。[带面材质](../runtime/frontend/models/buildings/conveyor/track.tres)按模拟时间滚动。原有 3 个 Blender 文件、3 个 FBX 与 6 份导入配置移至本机备份，runtime 已无 FBX。[查看环线实测图](art_samples/conveyor_loop.png) |
| 21 个 HUD SVG | 见 `0068165` 和 `6ef72b6`。游戏字体为 [Noto Sans SC](../runtime/frontend/ui/fonts/OFL.txt)，保留随附 OFL。GUT 插件字体另有 addons/gut/fonts/OFL.txt。 |
| 遗留文件 | 含传送带累计移出 59 份源素材或材质和 56 份导入配置。原文件保留在本机忽略目录 `.omo/retired_art/`，历史版本可从 `9e9bf4f` 查看。旧炮塔另存于 `.omo/retired_towers/`。请勿把备份目录随游戏分发。 |

## 清理记录

已从 runtime 移除两个未引用的插件安装包和未登记到 AudioLibrary 的 medieval_fair.ogg 及导入配置。可从 `5d9ada9` 恢复。保留历史来源说明、已登记的备用曲目 old_tower_inn、编辑器使用的 land_path 贴图和插件本体。

## 音频证据

依据 [音频来源目录](../runtime/frontend/audio/LICENSES/) 及提交 `0074413`。下表覆盖 50 个音频文件。

| 数量 | 清单状态 | 现有证据 |
|---:|---|---|
| 9 | file-mapping | Kenney_SFX_SOURCES.txt 逐件登记了火炮开火、装填及爆炸音效对应的 Impact Sounds 文件和授权文本。 |
| 37 | pack-only | 初版音效提交和 AudioLibrary 指向 Kenney。目录内有素材包许可证，缺少每个项目文件与包内原件的对应表。 |
| 3 | candidate-match | CC0_SOURCES.txt 登记了 OpenGameArt 作者和链接。forest、crickets、old_tower_inn 与条目名称吻合，最后一项还涉及 WAV 到 OGG 的格式变化。 |
| 1 | confirm-terms | ORIGINAL_WORKS.txt 登记了 bgm.mp3 的生成方式。 |

清单中 project-source 表示仓库保留可编辑的制作源文件，confirm-origin 表示仍需确认来源，font-license 表示随库提供字体授权文本。插件本体按各自目录中的 LICENSE、OFL 和附带声明单独管理。
