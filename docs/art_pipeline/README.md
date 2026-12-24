# AUTD 美术生产与验收

从仓库根目录执行下方命令。先做一个样件，在第一关实际镜头下确认轮廓、尺寸与交互，再批量制作同类资产。[资产清单](../asset_inventory.csv)记录导入文件，[来源核查](../asset_audit.md)记录证据与待核实事项。

![当前 19 个模型的 Godot 正交预览](model_sheet.png)

图中每件单独缩放，便于比较轮廓和配色。实际占地、遮挡与人物比例要在关卡里验收。图中空料堆、裸树和空弹仓表示未绑定库存。

## 操作工位与高架运输

![工人、炮塔、两种工坊和高架传送带的同尺度预览](stations.png)

上图使用游戏里的场景和示例库存，所有格子等大。复查工位以这张图为准。运行下方命令可重新渲染。

```powershell
& 'E:/Projects/CPP/godot/bin/godot.windows.editor.dev.x86_64.console.exe' --path . --rendering-method gl_compatibility --resolution 1536x864 --script res://docs/art_pipeline/station_sheet.gd
```

- 炮塔和两座工坊共用 `drive_station_model.tscn`。工人站在机座局部 +Z 方向 0.445 格，曲柄轴心离地 0.132 格。工人手臂和曲柄使用同一模拟时间相位。改动工位时同时检查四种摆放方向。
- 弹仓固定在机座右侧，按件展示，装填后扣掉武器中那一发。工坊的每个产出仓各绑一只 `ItemStack`，按仓容比例显示。检查空仓、满仓和对象池重绑。
- 传送带沿格边中点对接，承重横梁下方约有 0.62 格净空。道路仍由地形数据决定，只有传送带能在空道路格施工。检查直段、左右转、相邻带交接、工人和敌人通行。

## 选取制作源

| 类别 | 从哪里开始 | 交付要点 |
|---|---|---|
| 岛上建筑、自然物 | `models/buildings/tree_workshop`、`stone_mine` | Blender 低面数平面着色，先做大轮廓，再用少量亮色区分用途。场景里单独配置 ItemStack，禁止把可消耗的木头和石块烘进模型。 |
| 人物、怪物 | `models/entities/labor`、`slime` | 保留关节原点和可动部件名。工人使用 head、torso、arm_l/r、boot_l/r，工具和货物通过挂点驱动。史莱姆以底面为缩放基准。 |
| 炮塔、工具 | [炮塔制作记录](../art_samples/turret_sources.md)、`models/entities/axe` | 直接编辑 Godot 场景的基础几何体。工具共用 palette 材质，长轴 +Z，刃朝 -X。炮管在 body 零俯仰时朝局部 -Y，保留炮口和转轴。 |
| 传送带 | `models/buildings/conveyor` | 用 ConveyorModel 生成网格，检查直段、两个转向、货物间距和暂停。 |
| 图标与文字 | `ui/icons/axe.svg`、`ui/foundry_theme.tres` | 参考 72 × 72 viewBox、深色轮廓与 32 像素显示效果。复用主题字体，分别核对中英文。 |

表中短路径相对 `runtime/frontend/`。现有 13 件 Blender 资产都由 Godot 直接导入 `*_faceted.blend`，无需生成重复的 FBX。若另有 FBX 交付，遵循 [AGENTS.md 第 9 节](../../AGENTS.md) 的导出参数和材质规则。

## 每批制作

1. 先列出本批类型名、用途、格子占地、动作、库存挂点、图标和素材来源。类型名使用小写下划线，按 `models/<buildings 或 entities>/<类型>/<类型>.tscn` 组织。复制样件时让编辑器为新资源生成独立 UID。替换同名资源时保留原始导入配置。
2. 在 Blender 以米为单位，地面 Z=0。用 Godot 导入结果核对 Y=0 和 1×1 格。建筑先在空地和相邻格各放一次。可用几何节点生成系列变体，保留可编辑源，检查导入结果是否包含所需实例与材质。
3. Godot 编辑器的 Blender 路径应指向可用版本。本机验证用 5.3。待导入完成后检查 .import 和脚本 .uid。类型场景通过路径动态加载，新增类型还需对应后端类。道具检查 ItemStack 的类型表和槽位，建筑检查 get_display_bag、bind_bag，动作脚本按信号更新并支持对象池重绑。
4. 用下面的工具检查。仓库中现有建筑约 138–433 个 Blender 多边形，工人 150 个。数字用于比较复杂度，几何节点、三角化、材质与批次也会影响实际渲染成本。
5. 在第一关检查远近镜头、库存空半满、普通速度与倍速、暂停、移出视野再回来。检查炮塔时额外验证转向、装填、发射和落点。确认样件后再替换整批。
6. 新文件或改版文件用 `git hash-object <路径>` 核对内容，复核来源后更新清单的 path、git_blob、status、evidence 四列。音频授权记录放在 `runtime/frontend/audio/LICENSES/`。同批资源、引用、导入配置一起提交。

## 批量检查与预览

```powershell
$godot = 'E:/Projects/CPP/godot/bin/godot.windows.editor.dev.x86_64.console.exe'
$blender = 'D:/Program Files/Blender Foundation/Blender 5.3/blender.exe'
python docs/art_pipeline/check_assets.py
& $blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python docs/art_pipeline/check_blends.py
& $godot --headless --path . --script res://docs/art_pipeline/model_sheet.gd
& $godot --path . --resolution 1250x1000 --script res://docs/art_pipeline/model_sheet.gd
```

- Python 3 检查清单与文件内容、导入配置、残留备份、模型目录及直接路径引用。它不推断全部动态加载关系，也不自动删除文件。
- Blender 在独立后台进程逐个打开源文件，检查可渲染面、材质槽和工人关节名，不保存改动。命令末尾可加 `-- labor slime` 只核对两份源文件。
- Godot 依次实例化同名模型场景，检查可见网格和包围盒。无界面模式只检查，图形模式写入 `.godot/model_sheet.png`。命令末尾可加 `-- cannon crossbow labor` 只看这一批。检查日志中的脚本错误，确认预览后按需更新本页快照。
- 这些工具放在带 .gdignore 的 docs 目录，使用命令行启动。它们不修改游戏逻辑，不在发布包内运行。

## 退役资产

先查路径和 UID，再查类型工厂、ItemStack、AudioLibrary、编辑器场景及测试。保留仍在使用的制作源和许可证。确认退役后将跟踪文件与对应 .import 一起移除，记录可恢复版本。不要直接清空 addons 或本地备份。此次移出的六个 .blend1 位于本机 `.omo/retired_art/pre_faceted_backups/`。
