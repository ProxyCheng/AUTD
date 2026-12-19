# 自动化塔防游戏 - 技术设计文档

> 版本：v1.0  
> 日期：2026年2月10日  
> 配套文档：game_design_document.md

---

## 目录

1. [技术栈概述](#一技术栈概述)
2. [项目目录结构](#二项目目录结构)
3. [JSON数据设计](#三json数据设计)
4. [GDScript代码架构](#四gdscript代码架构)
5. [核心系统实现](#五核心系统实现)
6. [事件驱动架构](#六事件驱动架构)
7. [存档系统](#七存档系统)
8. [性能优化](#八性能优化)
9. [测试规范](#九测试规范)
10. [美术资源规范](#十美术资源规范)
11. [附录](#十一附录)

---

## 一、技术栈概述

### 1.1 开发环境

| 项目 | 技术选型 | 版本要求 |
|------|----------|----------|
| 游戏引擎 | Godot Engine | 4.x |
| 脚本语言 | GDScript | - |
| 美术资源 | SVG矢量图 | - |
| 数据存储 | JSON | - |
| 版本控制 | Git | - |

### 1.2 设计原则

| 原则 | 说明 |
|------|------|
| **数据驱动** | 游戏数值、配方、建筑属性等全部存储在JSON文件中 |
| **代码与数据分离** | 脚本只负责逻辑，不硬编码任何数值 |
| **模块化设计** | 各系统独立，通过信号通信 |
| **事件驱动** | 用事件响应替代轮询，提高性能和响应性 |
| **前后端分离** | 逻辑层与表现层解耦，为联机预留架构 |
| **可扩展性** | 新增内容只需修改JSON数据，无需改动代码 |

### 1.3 与策划文档的对应关系

| 策划文档章节 | 技术实现位置 |
|--------------|--------------|
| 第三章 建筑系统 | 4.3 实体基类、5.2 生产系统 |
| 第五章 人力资源 | 5.1 人口系统、5.3 任务分配系统 |
| 第六章 战斗系统 | 5.4 战斗系统、5.5 效果系统 |
| 第七章 波次系统 | 5.6 波次系统 |
| 第十二章 物流系统 | 5.7 物流系统 |
| 第十章 存档系统 | 第七章 存档系统 |

---

## 二、项目目录结构

```
res://
├── assets/                     # 资源文件
│   ├── sprites/                # SVG图形资源
│   │   ├── buildings/          # 建筑图形
│   │   ├── enemies/            # 敌人图形
│   │   ├── items/              # 物品图标
│   │   ├── ui/                 # UI元素
│   │   └── effects/            # 特效图形
│   ├── audio/                  # 音频资源
│   │   ├── sfx/                # 音效
│   │   └── music/              # 背景音乐
│   └── fonts/                  # 字体文件
│
├── data/                       # 游戏数据(JSON)
│   ├── resources.json          # 资源定义
│   ├── buildings/              # 建筑定义（分文件）
│   │   ├── extraction.json     # 采集建筑
│   │   ├── production.json     # 生产建筑
│   │   ├── defense.json        # 防御建筑
│   │   └── logistics.json      # 物流建筑
│   ├── enemies.json            # 敌人定义
│   ├── waves.json              # 波次配置
│   ├── technologies.json       # 科技树
│   ├── effects.json            # Buff/Debuff效果
│   └── config.json             # 游戏配置
│
├── scenes/                     # 场景文件
│   ├── main/                   # 主场景
│   ├── buildings/              # 建筑场景
│   ├── enemies/                # 敌人场景
│   ├── ui/                     # UI场景
│   └── effects/                # 特效场景
│
├── scripts/                    # 脚本文件
│   ├── autoload/               # 自动加载单例
│   ├── backend/                # 后端逻辑层
│   ├── frontend/               # 前端表现层
│   ├── shared/                 # 共享模块
│   └── utils/                  # 工具类
│
└── project.godot               # 项目配置
```

### 2.1 脚本目录详细结构

```
scripts/
├── autoload/                   # 自动加载单例
│   ├── event_bus.gd            # 事件总线
│   ├── database_manager.gd     # 数据管理器
│   ├── backend.gd              # 后端入口
│   └── frontend.gd             # 前端入口
│
├── backend/                    # 后端（纯逻辑）
│   ├── core/
│   │   ├── game_world.gd       # 游戏世界容器
│   │   └── entity.gd           # 实体基类
│   ├── systems/                # 游戏系统
│   │   ├── population_system.gd    # 人口系统
│   │   ├── production_system.gd    # 生产系统
│   │   ├── task_system.gd          # 任务分配系统
│   │   ├── combat_system.gd        # 战斗系统
│   │   ├── effect_system.gd        # 效果系统
│   │   ├── wave_system.gd          # 波次系统
│   │   ├── logistics_system.gd     # 物流系统
│   │   ├── power_system.gd         # 电力系统
│   │   ├── tech_system.gd          # 科技系统
│   │   └── priority_system.gd      # 优先级系统
│   └── entities/               # 实体数据类
│       ├── building_entity.gd
│       ├── enemy_entity.gd
│       ├── worker_entity.gd
│       └── soldier_entity.gd
│
├── frontend/                   # 前端（表现层）
│   ├── core/
│   │   ├── world_renderer.gd   # 世界渲染器
│   │   └── view_factory.gd     # View工厂
│   ├── views/                  # 视图组件
│   ├── ui/                     # UI系统
│   └── vfx/                    # 视觉特效
│
└── shared/                     # 共享模块
	├── resource_manager.gd     # 资源管理器
	├── save_manager.gd         # 存档管理器
	└── audio_manager.gd        # 音频管理器
```

---

## 三、JSON数据设计

### 3.1 设计原则

| 原则 | 说明 |
|------|------|
| **简洁直观** | 使用JSON存储游戏数据，结构清晰易读 |
| **嵌套结构** | 配方的输入/输出直接作为数组嵌入，无需额外关联 |
| **易于修改** | 策划可以直接编辑JSON文件调整数值 |
| **版本控制友好** | 文本格式便于Git追踪变更 |
| **自动合并** | 启动时自动扫描并深度合并所有JSON文件 |

### 3.2 数据加载机制

#### 3.2.1 自动扫描与合并

**加载流程：**
1. `_ready()` 时调用 `_load_all_data()`
2. 使用 `DirAccess` 递归扫描 `res://data/` 下所有 `.json` 文件
3. 每个文件用 `JSON.parse_string()` 解析
4. 使用 `_deep_merge()` 递归合并到 `_data` 字典

**深度合并规则：**

| 数据类型 | 合并方式 |
|----------|----------|
| Dictionary | 递归合并，相同key继续深度合并 |
| Array | 使用 `append_array()` 追加 |
| 其他 | 后加载的覆盖先加载的 |

#### 3.2.2 分表机制

文件命名完全自由，只要文件包含对应字段，加载时会自动深度合并：

```
res://data/
├── core.json           # { "resources": {...}, "config": {...} }
├── buildings/
│   ├── extraction.json # { "buildings": {...} }
│   ├── production.json # { "buildings": {...} }
│   └── defense.json    # { "buildings": {...} }
├── enemies/
│   ├── basic.json      # { "enemies": {...} }
│   └── bosses.json     # { "enemies": {...} }
└── waves/
	├── early.json      # { "waves": [...] }
	└── late.json       # { "waves": [...] }
```

### 3.3 资源数据结构

```json
{
  "resources": {
	"<resource_id>": {
	  "name": "显示名称",
	  "description": "描述文本",
	  "category": "raw | intermediate | product | ammo | special",
	  "stack_size": 100,
	  "sprite": "res://assets/sprites/items/xxx.svg"
	}
  }
}
```

**资源分类说明：**

| category | 说明 | 示例 |
|----------|------|------|
| `raw` | 原材料 | 铁矿、木材、水 |
| `intermediate` | 中间产品 | 铁锭、零件、火药 |
| `product` | 最终产品 | 食物、建材 |
| `ammo` | 弹药类 | 子弹、炮弹、魔法弹 |
| `special` | 特殊资源 | 科技点、魔力精华 |

### 3.4 建筑数据结构

所有建筑使用统一结构，通过特定字段区分类型：

```json
{
  "buildings": {
	"<building_id>": {
	  "name": "显示名称",
	  "description": "描述文本",
	  "category": "extraction | production | defense | logistics | power | military",
	  "tier": 1,
	  "size": [2, 2],
	  "workers_required": 2,
	  "power_consumption": 0,
	  "base_efficiency": 1.0,
	  "unlock": "tech_id | null",
	  "upgrade_from": "building_id | null",
	  
	  "build_cost": [
		{ "resource": "wood", "amount": 20 },
		{ "resource": "stone", "amount": 10 }
	  ],
	  "build_points": 50,
	  
	  "production": {...},
	  "combat": {...},
	  "military": {...},
	  
	  "sprite": "res://assets/sprites/buildings/xxx.svg",
	  "scene": "res://scenes/buildings/xxx.tscn"
	}
  }
}
```

#### 3.4.1 生产结构（production）

生产类建筑将配方直接内嵌在建筑定义中。不同等级的同类建筑可拥有不同的配方参数（配比、耗时等）。

```json
{
  "production": {
	"work_points_required": 100,
	"recipes": [
	  {
		"id": "iron_ingot",
		"name": "铁锭",
		"inputs": [
		  { "resource": "iron_ore", "amount": 2 },
		  { "resource": "coal", "amount": 1 }
		],
		"outputs": [
		  { "resource": "iron_ingot", "amount": 1 }
		],
		"requires_terrain": null
	  }
	],
	"selected_recipe": 0
  }
}
```

**字段说明：**

| 字段 | 类型 | 说明 |
|------|------|------|
| `work_points_required` | int | 完成一次生产所需总工作量 |
| `recipes` | array | 该建筑可用的配方列表（内嵌，非引用） |
| `recipes[].id` | string | 配方标识，用于统计和存档 |
| `recipes[].inputs` | array | 输入材料及数量 |
| `recipes[].outputs` | array | 输出产品及数量 |
| `recipes[].requires_terrain` | string? | 特定地形要求（如"water"），null表示无要求 |
| `selected_recipe` | int | 当前选中的配方索引（默认0） |

**设计说明：**
- 配方直接属于建筑，而非全局共享。不同等级的熔炉可以有不同的铁锭配方（更高效的配比或更快的速度）
- `work_points_required` 替代原来的 `time`，与工人提交工作量的机制对应
- 多配方建筑（如组装机）通过 `selected_recipe` 切换当前生产目标

**示例：T1熔炉 vs T2熔炉**

```json
// T1 熔炉
"production": {
  "work_points_required": 100,
  "recipes": [
	{
	  "id": "iron_ingot_basic",
	  "inputs": [{ "resource": "iron_ore", "amount": 2 }, { "resource": "coal", "amount": 1 }],
	  "outputs": [{ "resource": "iron_ingot", "amount": 1 }]
	}
  ]
}

// T2 熔炉（更高效）
"production": {
  "work_points_required": 80,
  "recipes": [
	{
	  "id": "iron_ingot_efficient",
	  "inputs": [{ "resource": "iron_ore", "amount": 3 }, { "resource": "coal", "amount": 1 }],
	  "outputs": [{ "resource": "iron_ingot", "amount": 2 }]
	}
  ]
}
```

#### 3.4.2 战斗结构（combat）

防御类建筑包含战斗属性：

```json
{
  "combat": {
	"range": 6,
	"fire_rate": 3.0,
	"rotation_speed": 180,
	"target_priority": "nearest | strongest | weakest | first",
	"ammo_types": [
	  {
		"ammo": "basic_bullet",
		"damage": 10,
		"damage_type": "physical",
		"armor_penetration": 0,
		"splash_radius": 0,
		"apply_effects": []
	  }
	]
  }
}
```

#### 3.4.3 军事结构（military）

兵营类建筑包含军事属性：

```json
{
  "military": {
	"capacity": 4,
	"rally_range": 5,
	"soldier_buff": {
	  "health": 1.0,
	  "attack": 1.0,
	  "armor": 1.0
	}
  }
}
```

### 3.5 敌人数据结构

```json
{
  "enemies": {
	"<enemy_id>": {
	  "name": "显示名称",
	  "description": "描述文本",
	  "tier": 1,
	  "base_health": 100,
	  "base_speed": 1.0,
	  "base_damage": 10,
	  "damage_type": "physical",
	  "is_flying": false,
	  "is_boss": false,
	  "block_required": 1,
	  "resistances": {
		"physical": 0,
		"magical": 0,
		"fire": 0,
		"ice": 0,
		"lightning": 0,
		"poison": 0
	  },
	  "abilities": [],
	  "loot": [
		{ "resource": "tech_point", "amount": 1, "chance": 1.0 }
	  ],
	  "sprite": "res://assets/sprites/enemies/xxx.svg",
	  "scene": "res://scenes/enemies/xxx.tscn"
	}
  }
}
```

**抗性计算公式：**
```
实际伤害 = 原始伤害 × 100 / (100 + 抗性)
```
- 抗性值0表示正常伤害
- 抗性值100表示50%伤害
- 抗性值999表示几乎免疫

### 3.6 波次数据结构

```json
{
  "wave_config": {
	"base_interval": 60,
	"scaling": {
	  "health_per_wave": 0.05,
	  "count_per_wave": 0.03,
	  "speed_per_wave": 0.01
	}
  },
  
  "waves": [
	{
	  "wave": 1,
	  "is_boss_wave": false,
	  "interval_override": null,
	  "enemies": [
		{ "type": "goblin", "count": 5, "spawn_delay": 0 },
		{ "type": "orc", "count": 3, "spawn_delay": 10 }
	  ],
	  "loot_bonus": []
	}
  ]
}
```

**波次插值机制：**
- 只需定义关键波次（1, 5, 10, 20...）
- 未定义的波次根据前后波次自动插值生成
- 插值考虑敌人类型、数量、属性缩放

### 3.7 效果数据结构（Buff/Debuff）

```json
{
  "effects": {
	"<effect_id>": {
	  "name": "显示名称",
	  "description": "描述文本",
	  "type": "buff | debuff",
	  "duration": 5.0,
	  "stackable": true,
	  "max_stacks": 5,
	  "tick_interval": 1.0,
	  "on_apply": {
		"damage": { "amount": 0, "type": "physical" },
		"modify_stat": { "stat": "move_speed", "value": -0.3, "is_percent": true }
	  },
	  "on_tick": {
		"damage": { "amount": 10, "type": "poison" }
	  },
	  "on_expire": {
		"damage": { "amount": 0, "type": "physical" }
	  },
	  "sprite": "res://assets/sprites/effects/xxx.svg",
	  "particle": "res://scenes/effects/xxx.tscn"
	}
  }
}
```

**可修改的属性（stat）：**

| 属性名 | 说明 |
|--------|------|
| `move_speed` | 移动速度 |
| `attack_speed` | 攻击速度 |
| `damage_taken` | 受到伤害倍率 |
| `armor` | 护甲值 |
| `resistance.<type>` | 特定伤害类型抗性 |

### 3.8 科技树数据结构

```json
{
  "technologies": {
	"<tech_id>": {
	  "name": "显示名称",
	  "description": "描述文本",
	  "tier": 1,
	  "cost": [
		{ "resource": "tech_point", "amount": 10 }
	  ],
	  "research_time": 30,
	  "prerequisites": ["tech_id_1", "tech_id_2"],
	  "unlocks": {
		"buildings": ["building_id_1"],
		"upgrades": ["upgrade_id_1"]
	  },
	  "effects": {
		"enemy_buff": 0.03
	  }
	}
  }
}
```

**科技效果说明：**
- `unlocks.buildings`: 解锁的建筑ID列表（建筑自带其所有配方，无需单独解锁配方）
- `unlocks.upgrades`: 解锁的升级路径
- `effects.enemy_buff`: 敌人属性提升比例（每解锁一个科技，敌人+3%属性）

### 3.9 游戏配置数据结构

```json
{
  "game": {
	"initial_resources": {
	  "wood": 50,
	  "stone": 30,
	  "food": 20
	},
	"main_base_health": 1000,
	"grid_size": [100, 100],
	"cell_size": 32
  },
  
  "population": {
	"initial_count": 5,
	"food_cycle": 30,
	"food_per_person": 1,
	"recovery_cost": 10,
	"recovery_time": 8,
	"overcapacity": {
	  "warning_duration": 30,
	  "efficiency_drop_duration": 30,
	  "efficiency_penalty": 0.3,
	  "loss_interval": 10
	}
  },
  
  "workers": {
	"carry_capacity": 10,
	"move_speed": 0.5,
	"build_speed": 1.0
  },
  
  "soldiers": {
	"base_health": 100,
	"base_attack": 10,
	"base_armor": 10,
	"attack_speed": 1.0,
	"block_count": 1
  },
  
  "power": {
	"low_power_efficiency": 0.5
  },
  
  "demolish": {
	"return_rate": 0.5
  },
  
  "repair": {
	"material_per_percent": 0.01,
	"worker_repair_speed": 1.0
  }
}
```

### 3.10 地图与道路数据

#### 3.10.1 地形类型

```json
{
  "terrain_types": {
	"ground": {
	  "name": "平地",
	  "buildable": true,
	  "walkable": true,
	  "description": "可自由建造和通行"
	},
	"ore_deposit": {
	  "name": "矿脉",
	  "buildable": ["miner"],
	  "walkable": true,
	  "description": "只能放置采矿类建筑"
	},
	"water": {
	  "name": "水域",
	  "buildable": ["water_pump"],
	  "walkable": false,
	  "description": "只能放置水泵类建筑"
	},
	"enemy_path": {
	  "name": "敌人路径",
	  "buildable": false,
	  "underground_allowed": true,
	  "walkable": true,
	  "trap_allowed": true,
	  "description": "敌人行进道路，不可建造地面建筑"
	},
	"obstacle": {
	  "name": "障碍物",
	  "buildable": false,
	  "walkable": false,
	  "clearable": true,
	  "description": "需要清理后才能使用"
	}
  }
}
```

#### 3.10.2 敌人路径系统

敌人沿固定路径向主城移动，玩家不可在路径上放置建筑，但可以：
- 放置**地下建筑**（地下传送带、地下管道）穿过路径
- 通过**陷阱投放建筑**向路径上投放道具/陷阱

| 规则 | 说明 |
|------|------|
| **建筑限制** | 地面建筑不可放置在 `enemy_path` 地形上 |
| **地下穿越** | `layer = underground` 的建筑可穿过路径 |
| **单位通行** | 工人和士兵可自由在路径上行走 |
| **陷阱投放** | 特定建筑可向路径上投放陷阱（如减速陷阱、地刺） |

#### 3.10.3 陷阱建筑数据结构

```json
{
  "trap_deployer": {
	"type": "trap_deployer",
	"deploy_range": 3,
	"deploy_interval": 10.0,
	"trap_type": "slow_trap",
	"trap_duration": 5.0,
	"ammo_cost": [
	  { "resource": "mechanism", "amount": 1 }
	]
  }
}
```

| 字段 | 说明 |
|------|------|
| `deploy_range` | 可投放陷阱的范围（格子数） |
| `deploy_interval` | 投放间隔（秒） |
| `trap_type` | 投放的陷阱类型 |
| `trap_duration` | 陷阱持续时间 |
| `ammo_cost` | 每次投放消耗的资源 |

**陷阱效果类型**：

| 陷阱类型 | 效果 |
|----------|------|
| `slow_trap` | 减速经过的敌人 |
| `damage_trap` | 对经过的敌人造成伤害 |
| `stun_trap` | 短暂眩晕敌人 |

---

## 四、GDScript代码架构

### 4.1 前后端分离架构

#### 4.1.1 设计理念

游戏采用**前后端分离架构**，将逻辑处理与表现层完全解耦：

| 层级 | 职责 | 特点 |
|------|------|------|
| **Backend** | 游戏逻辑、数据计算、状态管理 | 纯数据处理，无渲染依赖 |
| **Frontend** | 视觉表现、动画、音效、UI | 响应后端事件进行展示 |

**设计优势**：
- 网络联机就绪：后端可直接移植为服务端
- 性能优化：后端可降低不可见区域的Tick频率
- 逻辑清晰：数据与表现分离，便于调试
- 可替换性：前端可独立替换而不影响游戏逻辑

#### 4.1.2 架构总览

```
┌─────────────────────────────────────────────────────────────┐
│                       Godot Engine                          │
│  ┌─────────────────────────────────────────────────────┐   │
│  │                     Game Loop                        │   │
│  │  _physics_process ──→ Backend.tick(delta)           │   │
│  │  _process ──────────→ Frontend.render(delta)        │   │
│  └─────────────────────────────────────────────────────┘   │
│                                                             │
│  ┌───────────────────┐         ┌───────────────────────┐   │
│  │     BACKEND       │         │      FRONTEND         │   │
│  │  (Logic Layer)    │         │  (Presentation)       │   │
│  │                   │  Events │                       │   │
│  │  GameWorld ───────┼────────→│  WorldRenderer        │   │
│  │  Systems[] ───────┼────────→│  Views[]              │   │
│  │  Entities[] ──────┼────────→│  UIManager            │   │
│  │                   │         │                       │   │
│  │  EventBus ────────┼────────→│  EventListener        │   │
│  └───────────────────┘         └───────────────────────┘   │
│                                                             │
│  ┌─────────────────────────────────────────────────────┐   │
│  │              Shared Managers                         │   │
│  │  DatabaseManager | ResourceManager | SaveManager     │   │
│  └─────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────┘
```

#### 4.1.3 通信机制

**后端 → 前端（事件驱动）**：
- 后端状态变化时，通过EventBus发送事件
- 事件携带实体ID、变化数据、位置等信息
- 前端监听感兴趣的事件，执行动画、音效、UI更新

**前端 → 后端（接口调用）**：
- 前端通过Backend单例调用请求方法
- 后端验证请求合法性，执行逻辑
- 结果通过事件返回给前端

#### 4.1.4 Tick与渲染分离

| 循环 | 频率 | 执行内容 |
|------|------|----------|
| `_physics_process` | 固定60 FPS | 后端逻辑Tick |
| `_process` | 可变帧率 | 前端渲染、动画插值 |

**后端Tick频率优化**：

根据实体的重要性和可见性，分配不同的更新频率：

| 优先级 | 更新频率 | 适用对象 |
|--------|----------|----------|
| HIGH | 每帧 | 战斗中的敌人、正在攻击的炮塔 |
| NORMAL | 每2帧 | 普通建筑、移动中的工人 |
| LOW | 每6帧 | 屏幕外的实体 |
| DORMANT | 每30帧 | 远离视野的静态建筑 |

每次跳帧更新时，delta时间会相应倍增以保证逻辑时间准确。

### 4.2 自动加载单例

在 `project.godot` 中注册：

```ini
[autoload]
EventBus="*res://scripts/autoload/event_bus.gd"
DatabaseManager="*res://scripts/autoload/database_manager.gd"
Backend="*res://scripts/autoload/backend.gd"
Frontend="*res://scripts/autoload/frontend.gd"
ResourceManager="*res://scripts/shared/resource_manager.gd"
AudioManager="*res://scripts/shared/audio_manager.gd"
```

#### 4.2.1 EventBus（事件总线）

**职责**：全局事件分发中心，解耦各系统间的通信。

**核心方法**：

| 方法 | 说明 |
|------|------|
| `emit(事件名, 数据)` | 发送事件给所有监听者 |
| `subscribe(事件名, 回调)` | 订阅事件 |
| `unsubscribe(事件名, 回调)` | 取消订阅 |

**标准事件列表**：

| 事件名 | 数据 | 触发时机 |
|--------|------|----------|
| `building_placed` | building_id, position | 建筑放置完成 |
| `building_destroyed` | building_id, position | 建筑被摧毁 |
| `building_upgraded` | building_id, new_tier | 建筑升级完成 |
| `production_completed` | building_id, outputs | 生产完成 |
| `enemy_spawned` | enemy_id, position | 敌人生成 |
| `enemy_damaged` | enemy_id, damage, remaining_hp | 敌人受伤 |
| `enemy_died` | enemy_id, position, loot | 敌人死亡 |
| `wave_started` | wave_number | 波次开始 |
| `wave_completed` | wave_number | 波次结束 |
| `population_changed` | current, max, delta | 人口变化 |
| `worker_assigned` | worker_id, building_id | 工人分配 |
| `worker_freed` | worker_id | 工人空闲 |
| `task_published` | task_id, task_type, priority | 任务发布 |
| `task_completed` | task_id | 任务完成 |
| `logistics_request_delivery` | target, target_bag, item_id, amount | Entity请求补货 |
| `logistics_request_pickup` | source, source_bag, item_id, amount | Entity请求取货 |
| `resource_changed` | resource_id, amount, delta | 资源变化 |
| `tech_researched` | tech_id | 科技研究完成 |
| `game_speed_changed` | speed | 游戏速度改变 |
| `game_paused` | is_paused | 游戏暂停 |

#### 4.2.2 DatabaseManager（数据管理器）

**职责**：统一管理所有JSON数据的加载与查询。

**对外接口**：

| 方法 | 返回 | 说明 |
|------|------|------|
| `get_resource(id)` | Dictionary | 获取资源定义 |
| `get_building(id)` | Dictionary | 获取建筑定义 |
| `get_enemy(id)` | Dictionary | 获取敌人定义 |
| `get_effect(id)` | Dictionary | 获取效果定义 |
| `get_technology(id)` | Dictionary | 获取科技定义 |
| `get_wave(wave_number)` | Dictionary | 获取波次数据 |
| `get_config(section)` | Dictionary | 获取配置段落 |
| `get_buildings_by_category(cat)` | Array | 按分类获取建筑 |
| `get_unlocked_buildings(techs)` | Array | 获取已解锁建筑 |

#### 4.2.3 ResourceManager（资源管理器）

**职责**：管理玩家的资源仓库。

**发出的事件**：
- `resource_changed`：资源数量变化时
- `storage_full`：存储空间满时

**对外接口**：

| 方法 | 返回 | 说明 |
|------|------|------|
| `add_resource(id, amount)` | int | 添加资源，返回实际添加量 |
| `remove_resource(id, amount)` | bool | 移除资源，返回是否成功 |
| `has_resources(requirements)` | bool | 批量检查资源需求 |
| `consume_resources(requirements)` | bool | 批量消耗资源（原子操作） |
| `get_amount(id)` | int | 获取资源数量 |
| `increase_storage(id, amount)` | void | 增加存储上限 |

**实现要点**：
- `consume_resources()` 必须是原子操作：先全部校验，再全部扣除
- 避免消耗到一半发现不够的情况

### 4.3 核心类图

以下类图展示系统的继承与依赖关系。

#### 4.3.1 后端实体继承层次

```mermaid
classDiagram
	direction TB
	
	class RefCounted {
		<<Godot内置>>
	}
	
	class Entity {
		<<abstract>>
		+String id
		+String type_id
		+Vector2i position
		+int tick_priority
		+Dictionary~String,Bag~ bags
		+tick(delta)
		+get_data() Dictionary
		+get_bag(name) Bag
		+add_bag(name, bag)
	}
	
	class BuildingEntity {
		+int tier
		+int current_hp
		+float power_satisfied
		+Array assigned_workers
		+Dictionary pending_requests
		+tick(delta)
		+check_input_bags()
		+process()
		bags: 按需配置
	}
	
	class StorageBuilding {
		bags: storage
		不主动请求物流
	}
	
	class MobileEntity {
		+int current_hp
		+int max_hp
		+int armor
		+int magic_resist
		+float move_speed
		+Vector2 target_position
		+Array active_effects
		+Brain current_brain
		+move_toward(target, delta)
		+set_brain(brain)
		+take_damage(amount, damage_type)
		bags: carrying, loot
	}
	
	class ProjectileEntity {
		+Entity source
		+Entity target
		+int damage
		+move(delta)
	}
	
	RefCounted <|-- Entity
	Entity <|-- BuildingEntity
	Entity <|-- MobileEntity
	Entity <|-- ProjectileEntity
	BuildingEntity <|-- StorageBuilding
	MobileEntity --> Brain : 持有
```

**BuildingEntity 统一设计**：

所有建筑共用 `BuildingEntity`，通过配置区分行为：

| 建筑类型 | input bags | output bags | process() 行为 |
|----------|------------|-------------|----------------|
| 采矿机 | 无 | ore | 定时产出矿石 |
| 熔炉 | ore | ingot | 配方加工 |
| 弹药厂 | ingot, gunpowder | ammo | 配方加工 |
| 机枪塔 | ammo | 无 | 消耗弹药，攻击敌人 |
| 发电机 | fuel | 无 | 消耗燃料，产生电力 |
| 仓库 | 无 | 无 | 无（继承 StorageBuilding） |

**统一的 tick 流程**：

```
BuildingEntity.tick(delta):
  1. check_input_bags()  → 检查所有 input bag，不足则发起请求
  2. process(delta)      → 执行具体行为（生产/攻击/发电等）
```

#### 4.3.2 Brain 行为策略层次

```mermaid
classDiagram
	direction TB
	
	class Brain {
		<<abstract>>
		+MobileEntity owner
		+think(delta)
		+on_enter()
		+on_exit()
	}
	
	class IdleBrain {
		<<默认>>
		+think(delta)
		寻找任务或待命
	}
	
	class WorkerBrain {
		+BuildingEntity workplace
		+think(delta)
		操作生产设备
	}
	
	class BuilderBrain {
		+ConstructionSiteEntity worksite
		+think(delta)
		在工地施工
	}
	
	class CarrierBrain {
		+Bag from_bag
		+Bag to_bag
		+CarrierBag carrying
		+think(delta)
		在Bag之间转移物品
	}
	
	class SoldierBrain {
		+Entity block_target
		+float attack_cooldown
		+think(delta)
		拦截敌人并战斗
	}
	
	class EnemyBrain {
		+Array~Vector2~ path
		+int path_index
		+MobileEntity blocking_enemy
		+think(delta)
		沿路径前进，被拦截时战斗
	}
	
	class HealingBrain {
		+BuildingEntity medical_building
		+think(delta)
		前往医疗建筑治疗
	}
	
	Brain <|-- IdleBrain
	Brain <|-- WorkerBrain
	Brain <|-- BuilderBrain
	Brain <|-- CarrierBrain
	Brain <|-- SoldierBrain
	Brain <|-- EnemyBrain
	Brain <|-- HealingBrain
```

**Brain 模式设计说明**：

| 设计要点 | 说明 |
|----------|------|
| **统一移动实体** | `MobileEntity` 是所有可移动单位的基类，包含移动、寻路、受伤逻辑 |
| **行为与实体分离** | 具体行为由 `Brain` 决定，实体本身只负责"能做什么"（移动、受伤） |
| **角色切换简化** | 工人→士兵：只需 `set_brain(SoldierBrain.new())`，无需复杂状态机 |
| **敌我共用框架** | 敌人也是 `MobileEntity`，只是使用 `EnemyBrain` |

**Brain 切换流程**：

```
1. 调用 current_brain.on_exit()  → 清理旧状态
2. 设置 current_brain = new_brain
3. 调用 current_brain.on_enter() → 初始化新状态
```

**Brain 类型与职责**：

| Brain 类型 | 触发条件 | 行为描述 |
|------------|----------|----------|
| `IdleBrain` | 默认/任务完成 | 待命，响应任务分配系统的调度 |
| `WorkerBrain` | 被分配到生产建筑 | 前往工作地点，操作机器，完成后返回 Idle |
| `BuilderBrain` | 被分配建造任务 | 前往工地，施工直至完成，返回 Idle |
| `CarrierBrain` | 被分配搬运任务 | 取货→送货→返回 Idle |
| `SoldierBrain` | 被分配为士兵 | 前往战斗位置，拦截并攻击敌人 |
| `HealingBrain` | HP < 50% 且非战斗中 | 前往医疗建筑，治疗完成后返回原 Brain |
| `EnemyBrain` | 敌人生成时 | 沿路径向主城前进，被士兵拦截时停下战斗 |

#### 4.3.3 Bag 容器类

Bag 是一个通用的物品容器类，直接实例化使用，不需要继承。任何 Entity 都可以持有一个或多个 Bag。

```mermaid
classDiagram
	direction LR
	
	class Bag {
		+String bag_id
		+Entity owner
		+Dictionary items
		+int capacity
		+Array~String~ filter
		+add(item_id, amount) int
		+remove(item_id, amount) bool
		+has(item_id, amount) bool
		+get_amount(item_id) int
		+is_full() bool
		+get_free_space() int
		+accepts(item_id) bool
		+get_all() Dictionary
		+clear()
	}
	
	class Entity {
		+Dictionary~String,Bag~ bags
		+get_bag(name) Bag
		+add_bag(name, bag)
	}
	
	Entity --> Bag : 持有 0..*
```

**Bag 类属性与方法**：

| 属性/方法 | 说明 |
|-----------|------|
| `bag_id` | 容器唯一标识 |
| `owner` | 所属实体 |
| `items` | 物品字典 `{item_id: amount}` |
| `capacity` | 容量上限（0表示无限） |
| `filter` | 允许存入的物品类型（空表示不限制） |
| `has_belt` | 是否已连接传送带（物流系统用） |
| `is_inputting` | 是否正在接收物品（传送带系统用，前端动画） |
| `is_outputting` | 是否正在输出物品（传送带系统用，前端动画） |
| `add(item_id, amount)` | 添加物品，返回实际添加量 |
| `remove(item_id, amount)` | 移除物品，返回是否成功 |
| `has(item_id, amount)` | 检查是否有足够物品 |
| `accepts(item_id)` | 检查是否接受该物品类型 |
| `get_all()` | 返回所有物品 `{item_id: amount}` |
| `clear()` | 清空容器 |

**Bag 设计原则**：

Bag 是**纯数据容器**，创建时向物流系统注册。物流系统根据注册信息自动调度搬运任务。

```
┌─────────────────────────────────────────────────────────────┐
│                    Bag 注册模型                              │
├─────────────────────────────────────────────────────────────┤
│  建筑创建时注册 Bag：                                        │
│    LogisticsSystem.register_bag(bag, direction, filter,     │
│                                  safety_stock)              │
│                                                             │
│  注册信息：                                                  │
│    - bag: Bag引用                                           │
│    - direction: input | output | buffer                     │
│    - filter: 允许的物品类型（白名单/黑名单）                │
│    - safety_stock: 安全库存阈值                             │
│                                                             │
│  示例：                                                      │
│    ProductionBuilding:                                      │
│      register_bag(input_bag, "input", recipe.inputs, 10)   │
│      register_bag(output_bag, "output", recipe.outputs, 0) │
│    StorageBuilding:                                         │
│      register_bag(storage_bag, "buffer", configurable, 0)  │
│    TurretEntity:                                            │
│      register_bag(ammo_bag, "input", ammo_types, 20)       │
└─────────────────────────────────────────────────────────────┘
						  │
						  ▼
┌─────────────────────────────────────────────────────────────┐
│           LogisticsSystem（自动调度搬运）                    │
├─────────────────────────────────────────────────────────────┤
│  触发重新评估的事件：                                        │
│    - bag_inventory_changed（库存变化）                       │
│    - bag_registered / bag_unregistered（注册/注销）         │
│    - belt_connected / belt_disconnected（传送带变化）       │
│                                                             │
│  调度优先级：                                                │
│    1. output → input  （生产链直连）                         │
│    2. buffer → input  （仓库补货）                           │
│    3. output → buffer （产品入库）                           │
│                                                             │
│  注意：已连接传送带的 Bag 不参与工人搬运调度                 │
└─────────────────────────────────────────────────────────────┘
```

**Bag 模式设计说明**：

| 设计要点 | 说明 |
|----------|------|
| **Entity 持有 Bag** | 任何实体都可以有多个命名 Bag（通过 `bags` 字典管理） |
| **无全局仓库** | 所有物资必须存放在具体建筑中（主城、仓库等） |
| **统一容器类** | 一个 Bag 类满足所有场景，通过 `filter` 和 `capacity` 配置差异 |
| **死亡掉落** | Entity 死亡时读取 `loot_bag` 内容，由 Entity 自行生成掉落物实体 |

**各实体的 Bag 配置**：

| 实体类型 | Bag 名称 | 注册类型 | capacity | filter | safety_stock | 用途 |
|----------|----------|----------|----------|--------|--------------|------|
| ProductionBuilding | `input` | input | 小（20） | 配方原料 | 配方单次用量 | 待加工原料 |
| ProductionBuilding | `output` | output | 小（20） | 配方产物 | 0 | 加工成品 |
| StorageBuilding | `storage` | buffer | 大（500+） | 可配置 | 0 | 仓储缓冲 |
| TurretEntity | `ammo` | input | 小（50） | 弹药类型 | 20 | 弹药储备 |
| MobileEntity (玩家) | `carrying` | 不注册 | 极小（5） | 无限制 | - | 搬运中物品 |
| MobileEntity (敌人) | `loot` | 不注册 | - | - | - | 死亡战利品 |

**物品转移流程**：

```
1. 检查 from_bag.has(item, amount)
2. 检查 to_bag.accepts(item) 且有空间
3. from_bag.remove(item, amount)
4. to_bag.add(item, amount)
```

**全局资源操作**：

当需要"从玩家仓库扣除资源"时：
1. 遍历所有仓储类建筑（主城、仓库）
2. 累计各 Bag 中该物品的数量
3. 按优先级从各 Bag 中扣除

**搬运请求数据结构**：

| 字段 | 说明 |
|------|------|
| from_bag | 源容器引用 |
| to_bag | 目标容器引用 |
| item_id | 物品类型 |
| amount | 数量 |
| priority | 优先级 |

#### 4.3.4 前端视图继承层次

```mermaid
classDiagram
	direction TB
	
	class Node2D {
		<<Godot内置>>
	}
	
	class BaseView {
		<<abstract>>
		+Entity backend_entity
		+bind(entity)
		+unbind()
		+sync_position()
		+_on_event(data)
	}
	
	class BuildingView {
		+AnimatedSprite2D sprite
		+ProgressBar hp_bar
		+show_damage_flash()
		+play_work_animation()
	}
	
	class EnemyView {
		+AnimatedSprite2D sprite
		+HealthBar hp_bar
		+play_move_animation()
		+play_death_animation()
	}
	
	class WorkerView {
		+AnimatedSprite2D sprite
		+play_walk_animation()
		+play_work_animation()
	}
	
	class ProjectileView {
		+Sprite2D sprite
		+GPUParticles2D trail
		+play_impact_effect()
	}
	
	class DamageNumberView {
		+Label number_label
		+float_up_and_fade()
	}
	
	Node2D <|-- BaseView
	BaseView <|-- BuildingView
	BaseView <|-- EnemyView
	BaseView <|-- WorkerView
	BaseView <|-- ProjectileView
	BaseView <|-- DamageNumberView
```

#### 4.3.5 系统与管理器依赖关系

```mermaid
classDiagram
	direction LR
	
	class EventBus {
		<<Autoload>>
		+emit(event, data)
		+subscribe(event, callback)
		+unsubscribe(event, callback)
	}
	
	class DatabaseManager {
		<<Autoload>>
		+get_building(id)
		+get_enemy(id)
		+get_effect(id)
	}
	
	class Backend {
		<<Autoload>>
		+GameWorld world
		+tick(delta)
		+place_building()
		+assign_worker()
	}
	
	class Frontend {
		<<Autoload>>
		+ViewPool pool
		+render(delta)
		+spawn_view()
		+recycle_view()
	}
	
	class GameWorld {
		+Dictionary entities
		+Array~System~ systems
		+add_entity()
		+remove_entity()
		+tick_all(delta)
	}
	
	class ProductionSystem {
		+process_buildings(delta)
	}
	
	class CombatSystem {
		+process_combat(delta)
		+find_targets()
	}
	
	class WaveSystem {
		+spawn_wave()
		+calculate_scaling()
	}
	
	class TaskSystem {
		+Array~Task~ task_queue
		+publish_task()
		+assign_workers()
	}
	
	class PowerSystem {
		+calculate_distribution()
		+get_satisfaction()
	}
	
	class ViewPool {
		+Dictionary pools
		+acquire(type) BaseView
		+release(view)
	}
	
	%% 依赖关系
	Backend --> GameWorld : 持有
	Backend --> EventBus : 发送事件
	Backend ..> DatabaseManager : 查询数据
	
	GameWorld --> ProductionSystem : 调度
	GameWorld --> CombatSystem : 调度
	GameWorld --> WaveSystem : 调度
	GameWorld --> TaskSystem : 调度
	GameWorld --> PowerSystem : 调度
	
	Frontend --> ViewPool : 持有
	Frontend --> EventBus : 监听事件
	
	ProductionSystem ..> EventBus : 发送事件
	CombatSystem ..> EventBus : 发送事件
	WaveSystem ..> EventBus : 发送事件
```

#### 4.3.6 类关系说明

| 关系类型 | 符号 | 含义 |
|----------|------|------|
| 继承 | `<\|--` | 子类继承父类 |
| 组合/持有 | `-->` | A拥有B的实例 |
| 依赖/使用 | `..>` | A调用B的方法 |

**关键设计决策**：

| 决策 | 说明 |
|------|------|
| Entity继承RefCounted | 不挂载到场景树，纯数据对象，性能更高 |
| View继承Node2D | 需要参与渲染和场景管理 |
| 系统使用组合而非继承 | GameWorld持有多个System实例，更灵活 |
| 通过EventBus解耦 | Backend/Frontend不直接引用，通过事件通信 |

---

### 4.4 实体类设计

所有游戏实体继承自Entity基类，使用RefCounted而非Node以提高性能。

#### 4.4.1 Entity（实体基类）

| 属性 | 类型 | 说明 |
|------|------|------|
| id | String | 唯一实例ID（自动生成） |
| type_id | String | 类型ID（对应JSON定义） |
| position | Vector2i | 网格位置 |
| tick_priority | int | 更新优先级 |

**核心方法**：
- `tick(delta)` → 每帧逻辑更新，子类实现
- `get_data()` → 从DatabaseManager获取JSON配置

#### 4.4.2 BuildingEntity（建筑实体）

| 属性 | 说明 |
|------|------|
| tier | 建筑等级 |
| current_hp / max_hp | 当前/最大生命值 |
| priority | 玩家设置的优先级 |
| assigned_workers | 已分配的工人列表 |
| power_satisfied | 电力满足度（0~1） |
| current_recipe_id | 当前配方ID |
| craft_progress | 生产进度 |
| input_buffer / output_buffer | 输入/输出缓冲区 |

**状态**：空闲、工作中、等待输入、等待工人、升级中、已损坏

**效率计算**：`基础效率 × 电力满足度 × 工人满足度`

#### 4.4.3 MobileEntity（移动实体）

通过 Brain 模式实现不同行为，工人、士兵、敌人共用同一基类。

| 属性 | 说明 |
|------|------|
| current_hp / max_hp | 当前/最大生命值 |
| move_speed | 移动速度 |
| is_flying | 是否飞行单位（仅敌人） |
| active_effects | 身上的Buff/Debuff列表 |
| current_brain | 当前行为控制器（Brain实例） |
| faction | 阵营：`PLAYER` / `ENEMY` |

**通用方法**：
- `move_toward(target, delta)` → 向目标移动
- `set_brain(new_brain)` → 切换行为模式
- `take_damage(amount, type)` → 受伤处理

**受伤计算**：`实际伤害 = 原始伤害 × 100 / (100 + 对应抗性)`

**阵营与Brain对应**：

| 阵营 | 可用Brain | 说明 |
|------|-----------|------|
| PLAYER | IdleBrain, WorkerBrain, CarrierBrain, SoldierBrain | 可互相切换 |
| ENEMY | EnemyBrain | 生成时固定 |

#### 4.4.4 Brain（行为控制器）

Brain 是附加在 MobileEntity 上的行为策略，决定实体"想做什么"。

| 属性/方法 | 说明 |
|-----------|------|
| owner | 所属的 MobileEntity |
| `think(delta)` | 每帧调用，执行行为逻辑 |
| `on_enter()` | 切换到此Brain时调用 |
| `on_exit()` | 离开此Brain时调用 |

**各Brain职责**：

| Brain | 核心逻辑 |
|-------|----------|
| **IdleBrain** | 待命状态，等待TaskSystem分配任务 |
| **WorkerBrain** | 前往workplace，执行生产操作，完成后返回Idle |
| **CarrierBrain** | 从from_building取货，送到to_building，完成后返回Idle |
| **SoldierBrain** | 前往rally_point，拦截敌人，战斗直到敌人死亡或自己死亡 |
| **EnemyBrain** | 沿path前进，被士兵拦截时停下战斗，击败拦截者后继续前进 |
| **HealingBrain** | 前往医疗建筑，治疗完成后返回之前的Brain |

**角色切换示例**：
- 工人 → 士兵：`entity.set_brain(SoldierBrain.new(barracks, rally_point))`
- 士兵 → 工人：`entity.set_brain(IdleBrain.new())` → 等待任务分配

**死亡处理**：
- 玩家单位死亡 → 发送`unit_died`事件，人口系统创建空槽位待恢复
- 敌人死亡 → 发送`enemy_died`事件，掉落战利品

---

## 五、核心系统实现

### 5.1 人口系统（PopulationSystem）

**对应策划**：GDD第五章人力资源系统

#### 5.1.1 核心数据

| 数据 | 说明 |
|------|------|
| total_population | 当前总人口 |
| max_population | 人口上限（住房提供） |
| workers | 工人列表 |
| soldiers | 士兵列表 |
| empty_slots | 待恢复的空槽位 |
| overcapacity_stage | 超员阶段（0~3） |

#### 5.1.2 食物消耗机制

**消耗公式**：`需要食物 = ceil((工作人口 + 闲置人口 * 0.5) / 10)`

**执行周期**：每30秒消耗一次

**消耗说明**：
- 工作中的单位（WorkerBrain/BuilderBrain/CarrierBrain/SoldierBrain）按100%计算
- 闲置单位（IdleBrain/HealingBrain）按50%计算
- 此设计避免玩家无限扩张人口

**食物不足时**：发送`food_shortage`事件，前端显示饥荒警告

#### 5.1.3 人口超员机制

| 阶段 | 持续时间 | 效果 |
|------|----------|------|
| 0 正常 | - | 无影响 |
| 1 警告期 | 0~30秒 | 仅显示警告 |
| 2 效率下降期 | 30~60秒 | 所有建筑效率降低 |
| 3 人口流失期 | 60秒后 | 每隔一段时间流失1人口 |

**流失优先级**：闲置 > 低优先级工人 > 普通工人 > 高优先级工人 > 士兵

#### 5.1.4 人口恢复机制

**恢复条件**：
- 当前人口未达上限
- 医疗中心有足够食物（10单位）

**恢复过程**：每个空槽位需要8秒恢复时间，完成后创建新工人

### 5.2 任务分配系统（TaskSystem）

**核心设计**：完全事件驱动，不使用轮询

#### 5.2.1 任务数据结构

| 属性 | 说明 |
|------|------|
| id | 任务唯一标识 |
| type | 类型：建造/搬运/维修/供给 |
| priority | 玩家设置的优先级 |
| building_priority | 建筑类型优先级 |
| target_building | 目标建筑 |
| resources_needed | 所需资源 |
| assigned_worker | 已分配的工人 |
| state | 状态：等待中/已分配/进行中/已完成 |

#### 5.2.2 事件驱动的任务分配

**监听的事件**：
- `task_published` → 新任务加入队列，尝试分配
- `task_completed` → 任务完成，工人释放
- `worker_freed` → 工人空闲，尝试为其分配任务
- `worker_created` → 新工人产生，加入分配池
- `building_priority_changed` → 重新排序任务队列

#### 5.2.3 优先级排序规则

| 优先级 | 规则 | 说明 |
|--------|------|------|
| 第一 | 玩家设置的优先级 | 紧急(1) > 高(2) > 中(3) > 低(4) |
| 第二 | 建筑类型 | 防御 > 兵营/医疗 > 生产 > 其他 |
| 第三 | 距离 | 距离最近工人近的任务优先 |

#### 5.2.4 任务分配流程

1. 获取所有空闲工人
2. 对待分配任务按优先级排序
3. 从最高优先级任务开始
4. 为每个任务找距离最近的空闲工人
5. 分配成功后，工人和任务各自更新状态
6. 发送`task_assigned`事件

### 5.3 生产系统

生产由**工人驱动**，建筑被动接收工作量。

#### 5.3.1 工人驱动模型

```
┌─────────────────────────────────────────────────────────────┐
│           WorkerBrain.think(delta)                          │
├─────────────────────────────────────────────────────────────┤
│  1. 计算工作量：workload = delta × efficiency              │
│  2. 提交给建筑：workplace.receive_workload(workload)       │
└─────────────────────────────────────────────────────────────┘
						  │
						  ▼
┌─────────────────────────────────────────────────────────────┐
│           BuildingEntity.receive_workload(workload)         │
├─────────────────────────────────────────────────────────────┤
│  1. 若 is_crafting == false:                                │
│       - 检查原料是否充足、输出是否有空间                    │
│       - 若满足：从 input_bags 扣除原料，is_crafting = true  │
│       - 若不满足：return（不累计进度）                      │
│  2. craft_progress += workload                              │
│  3. if craft_progress >= recipe.time:                       │
│       process()  → 产出到 output_bag                        │
│       craft_progress -= recipe.time                         │
│       is_crafting = false（准备下一轮）                     │
└─────────────────────────────────────────────────────────────┘
```

**关键设计**：原料在生产**开始时**扣除，而非完成时。这确保生产过程中原料不会被其他系统（物流调度、玩家操作）拿走导致生产失败。

#### 5.3.2 工人效率计算

```gdscript
# WorkerBrain.think(delta)
var efficiency = owner.base_efficiency  # 基础 1.0

# 应用修正
efficiency *= owner.get_hunger_modifier()    # 饥饿：0.5 ~ 1.0
efficiency *= owner.get_health_modifier()    # 受伤：0.5 ~ 1.0
efficiency *= workplace.get_power_modifier() # 缺电：0.0 ~ 1.0

var workload = delta * efficiency
workplace.receive_workload(workload)
```

**效率修正因素**：

| 因素 | 修正范围 | 说明 |
|------|----------|------|
| 饥饿状态 | 0.5 ~ 1.0 | 饥饿时效率降低 |
| 健康状态 | 0.5 ~ 1.0 | 受伤时效率降低 |
| 建筑电力 | 0.0 ~ 1.0 | 缺电时效率降低或停止 |
| 超员惩罚 | 0.7 ~ 1.0 | 人口超员阶段2时效率-30%（见5.1人口系统） |
| 工人等级 | 0.8 ~ 1.5 | 熟练工效率更高（可选） |

#### 5.3.3 多工人加速

多个工人同时工作时，工作量累加：

```
工人A 提交 workload = 0.016 (1帧 × 效率1.0)
工人B 提交 workload = 0.012 (1帧 × 效率0.75)
建筑本帧累计 = 0.028
```

**设计优势**：
- 无工人 → 进度不增长
- 多工人 → 加速生产
- 工人状态影响产出

#### 5.3.4 建筑接收工作量

建筑维护一个 `is_crafting` 状态，表示当前是否正在进行一轮生产。

**当建筑收到工人提交的工作量时**：

1. **若当前未在生产中**（`is_crafting = false`）：
   - 检查输入背包中的原料是否满足配方需求
   - 检查输出背包是否有足够空间容纳产物
   - 若条件不满足，直接返回，不累计进度
   - 若条件满足，**立即从输入背包扣除原料**，标记 `is_crafting = true`

2. **累计生产进度**：将工作量加到 `craft_progress` 上

3. **检查是否完成**：若 `craft_progress` 达到配方所需时间：
   - 将产物放入输出背包
   - 扣除已完成的时间，标记 `is_crafting = false`
   - 发布生产完成事件
   - 若原料仍然充足，立即开始下一轮（扣除原料，`is_crafting = true`）

**设计要点**：原料在生产**开始时**扣除，而非完成时。这确保生产过程中原料不会被其他系统（物流调度、玩家操作）拿走导致生产失败。

#### 5.3.5 建筑 tick 职责

建筑的 `tick()` **不负责物流调度**，仅处理自身状态：
- 生产进度完全由工人提交的工作量驱动
- 补货由物流系统根据 Bag 注册信息主动调度（见 5.7.2）
- 建筑只需在创建时注册 Bag，无需在 tick 中轮询库存

#### 5.3.6 建造系统

建造流程同样采用**工人驱动**模式，与生产系统逻辑一致。

**建造阶段**：

| 阶段 | 实体状态 | 说明 |
|------|----------|------|
| 规划中 | `ConstructionSiteEntity` | 玩家放置蓝图，生成工地实体 |
| 备料中 | `state = waiting_materials` | 等待物流系统将材料送到工地 |
| 施工中 | `state = constructing` | 工人在工地工作，累计建造进度 |
| 完成 | 替换为 `BuildingEntity` | 删除工地实体，创建实际建筑 |

**ConstructionSiteEntity 属性**：

| 属性 | 说明 |
|------|------|
| target_building_id | 目标建筑类型 |
| build_cost | 所需材料（从 JSON 读取） |
| build_points | 所需建造点数 |
| current_progress | 当前建造进度 |
| material_bag | 已交付材料的 Bag（注册为 input 类型） |
| assigned_workers | 已分配的建造工人 |

**建造工人行为（BuilderBrain）**：

```
1. 若工地材料不足 → 等待（物流系统负责送材料）
2. 若工地材料充足 → 提交工作量：worksite.receive_workload(delta × efficiency)
3. 完成后 → 切换回 IdleBrain，等待下一个任务
```

**工地接收工作量**：

```
ConstructionSiteEntity.receive_workload(workload):
  1. 若材料未备齐 → return（不累计进度）
  2. current_progress += workload
  3. if current_progress >= build_points:
	   - 消耗 material_bag 中的材料
	   - 销毁自身，创建目标 BuildingEntity
	   - 发送 building_constructed 事件
```

**与生产系统的统一设计**：

| 相似点 | 生产系统 | 建造系统 |
|--------|----------|----------|
| 驱动方式 | 工人提交 workload | 工人提交 workload |
| 进度条件 | 原料充足才能推进 | 材料充足才能推进 |
| 完成动作 | 输出产品到 output bag | 替换为目标建筑 |
| 物流集成 | input bag 注册物流 | material bag 注册物流 |

### 5.4 战斗系统（CombatSystem）

#### 5.4.1 炮塔攻击流程

1. **冷却计时**：每帧减少fire_cooldown
2. **检查弹药**：弹药不足时发布供给任务，暂停攻击
3. **寻找目标**：当前目标无效时，根据优先级重新选择
4. **旋转瞄准**：炮塔朝向目标旋转
5. **开火**：冷却完成且瞄准完成时发射子弹
6. **重置冷却**：`冷却时间 = 1 / 射速`

**目标选择优先级**（可在JSON中配置）：

| 优先级模式 | 说明 |
|------------|------|
| nearest | 最近的敌人 |
| strongest | 血量最高的敌人 |
| weakest | 血量最低的敌人 |
| first | 路径进度最前的敌人 |

#### 5.4.2 伤害计算

**基础伤害公式**：
```
实际伤害 = 基础伤害 × 100 / (100 + 有效抗性)
有效抗性 = 目标抗性 × (1 - 穿透率)
```

**溅射伤害**：
- 获取爆炸半径内所有敌人
- 边缘伤害衰减：`衰减系数 = 1 - (距离/半径) × 0.5`
- 最远处仍有50%伤害

### 5.5 效果系统（EffectSystem）

#### 5.5.1 效果应用流程

1. 从DatabaseManager获取效果定义
2. 检查目标是否已有该效果
   - 已有且可叠加 → 增加层数（不超过上限），刷新持续时间
   - 已有不可叠加 → 仅刷新持续时间
   - 没有 → 创建新效果，执行on_apply触发器
3. 发送`effect_applied`事件

#### 5.5.2 效果更新逻辑

每帧对目标身上的所有效果执行：
1. 减少剩余持续时间
2. 如果有周期触发（tick_interval > 0），累加计时器
3. 计时器达到间隔时执行on_tick触发器
4. 持续时间归零时执行on_expire触发器，移除效果

#### 5.5.3 属性修改器

计算目标某属性的总修改值：
- 遍历目标身上所有效果
- 累加所有影响该属性的修改值
- 考虑层数：`单层修改值 × 当前层数`

### 5.6 波次系统（WaveSystem）

#### 5.6.1 核心数据

| 数据 | 说明 |
|------|------|
| current_wave | 当前波次编号 |
| wave_in_progress | 波次是否进行中 |
| enemies | 当前存活的敌人列表 |
| spawn_queue | 待生成敌人队列 |

#### 5.6.2 波次启动流程

1. 设置波次编号，标记进行中
2. 从DatabaseManager获取波次数据
3. 计算敌人属性缩放系数
4. 将所有敌人加入生成队列（按生成时间排序）
5. 发送`wave_started`事件

#### 5.6.3 敌人属性缩放

| 属性 | 缩放公式 |
|------|----------|
| 生命值 | `基础值 × (1 + (波次-1) × 5% + 科技数 × 3%)` |
| 速度 | `基础值 × (1 + (波次-1) × 1%)` |
| 伤害 | `基础值 × (1 + (波次-1) × 3% + 科技数 × 3%)` |

#### 5.6.4 敌人生成

- 按生成队列的时间顺序依次生成
- 同类敌人间隔0.5秒
- 生成时应用缩放系数到属性
- 发送`enemy_spawned`事件

### 5.7 物流系统

物流系统分为两个独立子系统：**传送带系统**和**工人搬运系统**。

#### 5.7.1 传送带系统（BeltSystem）

传送带系统采用 **Port 注册 + 中央调度** 模型。传送带和带有输入输出功能的建筑都通过注册 Port 向传送带系统报告自己的传输能力，由传送带系统统一调度。

##### 核心概念

**Bag 的传输状态**：

每个 Bag 维护两个传输状态标记，用于表示当前是否正在进行物品传输：

| 状态 | 说明 | 用途 |
|------|------|------|
| `is_inputting` | 正在接收物品 | 前端播放物品进入动画 |
| `is_outputting` | 正在输出物品 | 前端播放物品离开动画 |

这两个状态在传送带系统触发传输时设置，传输完成后清除。前端可以根据这些状态播放相应的传输动画。

**Port（端口）**：

Port 是建筑/传送带向传送带系统报告其输入输出能力的数据结构。一个建筑可以注册多个 Port（对应不同的 Bag 和方向）。

| 字段 | 类型 | 说明 |
|------|------|------|
| `port_id` | String | 端口唯一标识 |
| `owner` | Entity | 所属实体（建筑/传送带） |
| `bag` | Bag | 关联的 Bag |
| `direction` | PortDirection | 端口类型：`INPUT` / `OUTPUT` |
| `grid_position` | Vector2i | 端口在网格上的位置 |
| `facing` | Direction | 端口朝向（上/下/左/右） |
| `filter` | Array[String] | 接受/输出的物品类型过滤 |
| `enabled` | bool | 是否启用（可动态开关） |

**端口类型说明**：

| 类型 | 含义 | 报告条件 |
|------|------|----------|
| `INPUT` | 可以接收物品 | Bag 有空间 且 当前未在输入 |
| `OUTPUT` | 可以输出物品 | Bag 有物品 且 当前未在输出 |

##### 传送带的数据结构

每个传送带占据 1 个格子，拥有 1 个 Bag，并同时报告输入和输出两个 Port。

**传送带 Entity 数据**：

| 字段 | 类型 | 说明 |
|------|------|------|
| `grid_position` | Vector2i | 传送带在网格上的位置 |
| `output_direction` | Direction | 输出方向（物品流向） |
| `speed` | float | 传输速度（秒/次，值越小越快） |
| `bag` | Bag | 传送带上的物品（容量通常为 1 个物品堆） |
| `transfer_timer` | float | 传输计时器 |

**传送带注册的 Port**：

| Port | 方向 | facing | 说明 |
|------|------|--------|------|
| 输入端口 | INPUT | 除 output_direction 外的三个方向 | 可从非输出方向接收物品 |
| 输出端口 | OUTPUT | output_direction | 向输出方向传出物品 |

**注意**：传送带的输入端口实际上报告多个方向（上/下/左/右中除了输出方向以外的三个），传送带系统会根据实际相邻情况匹配。

##### 生产建筑的 Port 注册

生产建筑根据自己的 Bag 配置注册相应的 Port：

| Bag 类型 | 注册的 Port | 说明 |
|----------|-------------|------|
| 输入 Bag（原料） | INPUT Port | 位置和朝向根据建筑设计决定 |
| 输出 Bag（产品） | OUTPUT Port | 位置和朝向根据建筑设计决定 |

**示例：熔炉**
- 注册 1 个 INPUT Port（关联 input_bag，接收矿石和煤炭）
- 注册 1 个 OUTPUT Port（关联 output_bag，输出铁锭）

**示例：分拣器**
- 注册 1 个 INPUT Port
- 注册多个 OUTPUT Port（不同方向，可配置过滤规则）

##### 传送带系统的调度逻辑

传送带系统（BeltSystem）维护所有已注册 Port 的列表，每帧执行调度：

```
每帧执行：
1. 收集所有 Port 注册信息
   - 遍历所有传送带和建筑，收集当前可用的 Port
   - Port 的可用性根据其 Bag 状态动态判断：
	 - INPUT Port 可用：Bag 有空间 且 is_inputting == false
	 - OUTPUT Port 可用：Bag 有物品 且 is_outputting == false

2. 匹配相邻的 OUTPUT-INPUT 对
   - 对每个可用的 OUTPUT Port：
	 - 查找相邻格子是否有匹配的 INPUT Port
	 - 匹配条件：
	   a. INPUT Port 在 OUTPUT Port 的 facing 方向的相邻格子
	   b. INPUT Port 的 facing 朝向 OUTPUT Port（或接受任意方向）
	   c. INPUT Port 的 filter 接受 OUTPUT Port 要输出的物品
	   d. 两个 Port 都处于可用状态

3. 触发传输
   - 对每个匹配成功的 OUTPUT-INPUT 对：
	 a. 检查 OUTPUT 方的传输计时器（针对传送带速度）
	 b. 计时器就绪时：
		- 从 OUTPUT Bag 取出物品
		- 放入 INPUT Bag
		- 标记两个 Bag 的状态：
		  - OUTPUT Bag: is_outputting = true
		  - INPUT Bag: is_inputting = true
		- 重置传输计时器
		- 发送事件通知前端

4. 清除传输状态
   - 传输动画完成后（或下一帧），清除 is_inputting / is_outputting 状态
```

##### 传输状态的生命周期

```
┌─────────────────────────────────────────────────────────────┐
│  传送带 A (OUTPUT)          传送带 B (INPUT)                │
│  ┌─────────────┐           ┌─────────────┐                 │
│  │ Bag: [铁矿] │   ──→     │ Bag: []     │                 │
│  │ is_out: ❌  │           │ is_in: ❌   │                 │
│  └─────────────┘           └─────────────┘                 │
│                                                             │
│  ══════════════ 传送带系统匹配成功，触发传输 ══════════════  │
│                                                             │
│  ┌─────────────┐           ┌─────────────┐                 │
│  │ Bag: []     │   ──→     │ Bag: [铁矿] │                 │
│  │ is_out: ✅  │           │ is_in: ✅   │   ← 前端播放动画 │
│  └─────────────┘           └─────────────┘                 │
│                                                             │
│  ══════════════ 下一帧，清除状态 ════════════════════════   │
│                                                             │
│  ┌─────────────┐           ┌─────────────┐                 │
│  │ Bag: []     │           │ Bag: [铁矿] │                 │
│  │ is_out: ❌  │           │ is_in: ❌   │                 │
│  └─────────────┘           └─────────────┘                 │
└─────────────────────────────────────────────────────────────┘
```

##### 传送带速度与计时器

不同等级的传送带有不同的传输速度：

| 传送带类型 | 速度（秒/次） | 每秒传输量 |
|------------|---------------|------------|
| 基础传送带 T1 | 1.0 | 1 物品堆/秒 |
| 快速传送带 T2 | 0.5 | 2 物品堆/秒 |
| 高速传送带 T3 | 0.25 | 4 物品堆/秒 |

**计时器逻辑**：
- 每个传送带维护一个 `transfer_timer`
- 每帧 `transfer_timer -= delta`
- 当 `transfer_timer <= 0` 且匹配成功时，执行传输并重置 `transfer_timer = speed`

##### 堵塞处理

当下游无法接收（INPUT Port 不可用）时：
- OUTPUT Port 的物品保留在原 Bag
- 传送带系统不触发传输
- 物品堆积在上游，形成自然的背压机制

##### 前端动画响应

前端监听传送带系统发送的事件，根据 Bag 的状态播放动画：

| 事件 | 数据 | 前端响应 |
|------|------|----------|
| `belt_transfer_start` | source_pos, target_pos, item | 创建物品移动动画 |
| `belt_transfer_complete` | target_pos, item | 移除移动中的物品精灵 |

前端也可以直接轮询 Bag 的 `is_inputting` / `is_outputting` 状态来决定动画表现。

##### 特殊建筑的 Port 配置

**分拣器（Splitter）**：
- 1 个 INPUT Port
- 多个 OUTPUT Port（每个有独立的 filter）
- 轮询或按规则选择输出方向

**地下传送带入口**：
- 1 个 INPUT Port（地面）
- 1 个 OUTPUT Port（连接到地下传送带出口）

**地下传送带出口**：
- 1 个 INPUT Port（来自地下传送带入口）
- 1 个 OUTPUT Port（地面）

#### 5.7.2 管道系统（PipeSystem）

管道系统用于流体运输，采用类似传送带的 Port 注册模型，但处理连续流量而非离散物品。

**核心数据**：

| 数据 | 说明 |
|------|------|
| segments | 管道段列表 |
| fluid_type | 当前流体类型（管道只能传输单一流体） |
| fluid_amount | 管道内流体存量 |
| max_capacity | 管道最大容量 |
| flow_rate | 流速（单位/秒） |

**tick 逻辑**：

```
每帧执行：
1. 计算可传输量
   transfer = min(flow_rate × delta, fluid_amount, 下游可接收量)

2. 传输到下一节点：
   - 下一节点是管道 → 流入（受下游容量限制）
   - 下一节点是建筑 → 流入 fluid_input_bag
   - 下游满了 → 减少传输量（压力回传）

3. 从上游拉取：
   - 上一节点是建筑 → 从其 fluid_output_bag 拉取
   - 管道已满 → 不拉取
```

**流体特性**：
- 流体是连续的，不像物品那样离散
- 管道有容量，可以暂存一定量的流体
- 多条管道汇入同一节点时，按比例分配流量

#### 5.7.3 工人搬运系统（LogisticsSystem）

LogisticsSystem 负责**没有传送带连接的建筑之间的物资运输**，采用 **Bag 注册模型**。

##### Bag 注册机制

建筑创建时，将自己的 Bag 向物流系统注册，告知其方向、过滤规则和需求。

**注册类型**：

| Bag 类型 | 方向 | 说明 | 示例 |
|----------|------|------|------|
| **输入型（input）** | 只入 | 固定需要某些物品 | 生产建筑的原料 bag、炮塔的弹药 bag |
| **输出型（output）** | 只出 | 产出物品供其他地方使用 | 生产建筑的产品 bag、矿机的 output bag |
| **缓冲型（buffer）** | 可入可出 | 作为中转站 | 仓库、物流中心 |

**注册信息**：

| 字段 | 说明 |
|------|------|
| bag_ref | Bag 的引用 |
| owner | 所属建筑 |
| direction | input / output / buffer |
| filter | 过滤规则：whitelist（指定物品）/ blacklist / any（任意物品） |
| items | 过滤的物品列表（whitelist/blacklist 时使用） |
| priority | 物流优先级（紧急/高/中/低） |
| safety_stock | 安全库存阈值（仅 input 类型有效） |

**注册时机**：

| 事件 | 行为 |
|------|------|
| 建筑创建完成 | 注册所有 Bag |
| 配方切换 | 更新 input bag 的 filter 和 safety_stock |
| 传送带连接 | 更新 Bag 的 has_belt 标记，物流系统忽略该 Bag |
| 传送带断开 | 清除 has_belt 标记，物流系统恢复管理 |
| 建筑拆除 | 注销所有 Bag |

##### 物流系统调度流程

物流系统维护全局的 Bag 注册表，当 Bag 状态变化时重新评估调度。

**触发重新评估的时机**：
- 任意已注册 Bag 的内容发生变化（添加/移除物品）
- 新 Bag 注册或注销
- 定期轮询（兜底机制，如每 1 秒）

**三种流向及优先级**：

物流系统按以下顺序依次处理，优先级从高到低：

| 优先级 | 流向 | 说明 |
|--------|------|------|
| 1 | output → input | 生产链直连：产品直接送到需求方 |
| 2 | buffer → input | 仓库补货：仓库存货送到需求方 |
| 3 | output → buffer | 入库暂存：产品暂时没人要，先存仓库 |

**为什么这个顺序**：
- 优先满足生产链的直接需求（output → input）
- 仓库补货是备选方案（buffer → input）
- 入库是兜底操作，避免产品堆积堵塞生产（output → buffer）

**调度逻辑**：

```
1. 遍历所有 input 类型 Bag，计算缺口
   缺口 = 安全库存 - 当前库存 - 已分配搬运量

2. 对每个有缺口的 input Bag：
   a. 先查找能提供该物品的 output Bag（优先级1）
   b. 若 output 不足，再查找 buffer Bag（优先级2）
   c. 按距离排序，选择最近的源

3. 遍历所有 output 类型 Bag，检查积压
   积压 = 当前库存 - 已分配搬运量
   
4. 对每个有积压的 output Bag：
   a. 查找有空间的 buffer Bag（优先级3）
   b. 按距离排序，选择最近的仓库
```

**生成搬运任务**：
- 计算搬运量 = min(缺口或积压量, 源库存, 工人携带上限)
- 将搬运任务发送给任务系统
- 更新源和目标的已分配搬运量，避免重复调度

##### 仓库的特殊处理

仓库的 Bag 注册为 **buffer** 类型，具有以下特点：

- **可入**：当 input 类型 Bag 需要物品，而其他 output Bag 都没有时，从仓库取
- **可出**：当 output 类型 Bag 有物品没人要时，搬入仓库暂存
- **不主动请求**：仓库永远不会主动请求 "把东西搬来" 或 "把东西搬走"
- **被动响应**：只作为源或目的地被其他 Bag 的需求调度

**为什么仓库不能主动请求**：如果仓库 A 满了请求搬走，物品搬到仓库 B，仓库 B 满了也请求搬走，会导致物品在仓库之间循环。

##### 搬运任务生命周期

| 阶段 | 说明 |
|------|------|
| 任务创建 | 物流系统生成任务，标记源和目标 Bag 的已分配量 |
| 任务分配 | 任务系统将任务分配给空闲工人 |
| 搬运中 | 工人前往源取货、前往目标送货 |
| 任务完成 | 清除已分配量标记 |
| 任务取消 | 若工人死亡/建筑拆除，回滚已分配量 |

##### 传送带与工人搬运的互斥

一个 Bag 同一时间只能由一种方式供货：

- 若 Bag 连接了传送带，物流系统**忽略**该 Bag，由传送带系统负责
- 若传送带断开（被拆除），物流系统**恢复**对该 Bag 的管理
- 切换时，物流系统需要取消该 Bag 相关的所有待处理任务

#### 5.7.4 传送带 vs 工人搬运

| 方面 | BeltSystem / PipeSystem | LogisticsSystem |
|------|-------------------------|-----------------|
| 触发方式 | 每帧 tick | 事件驱动 |
| 处理对象 | 传送带/管道上的物品 | 工人搬运任务 |
| 调度逻辑 | 无，纯物理流动 | 有，根据优先级分配 |
| 堵塞处理 | 物品堵在原地 | 任务排队等待工人 |
| 是否互相干涉 | 否 | 否 |

**优先级排序规则**（仅适用于工人搬运）：

| 优先级 | 规则 |
|--------|------|
| 第一 | 玩家设置的优先级 |
| 第二 | 建筑类型（防御 > 军事 > 生产 > 其他） |
| 第三 | 距离工人当前位置的远近 |

### 5.8 电力系统（PowerSystem）

#### 5.8.1 电力网络结构

| 数据 | 说明 |
|------|------|
| poles | 网络中的电线杆列表 |
| generators | 网络中的发电建筑列表 |
| consumers | 网络中的耗电建筑列表 |
| total_supply | 总供电量 |
| total_demand | 总需求量 |

**网络形成规则**：
- 电线杆互相连接形成网络
- 电线杆覆盖范围内的建筑自动加入网络
- 独立的电线杆组形成独立的网络

#### 5.8.2 电力分配流程

1. **统计供需**：
   - 遍历发电机，累加供电量
   - 遍历消费者，累加需求量

2. **计算满足度**：
   - `满足度 = min(供电量 / 需求量, 1.0)`
   - 供电充足时，所有建筑满足度为1.0

3. **电力不足时的优先分配**：
   - 按建筑优先级排序消费者
   - 从高优先级开始，尽量满足每个建筑的需求
   - 低优先级建筑可能只获得部分电力或无电力

#### 5.8.3 电力不足的影响

| 满足度 | 效果 |
|--------|------|
| 100% | 正常运行 |
| 50%~99% | 效率降低，按比例减产 |
| 0%~49% | 进入低电力模式，效率固定为50% |
| 0% | 完全停止工作 |

---

## 六、事件驱动架构

### 6.1 设计理念

**核心原则**：用事件响应替代轮询，仅在状态变化时触发计算。

| 对比项 | 轮询模式 | 事件驱动模式 |
|--------|----------|--------------|
| 触发时机 | 固定间隔（如每2秒） | 状态变化时立即触发 |
| 性能开销 | 持续消耗，与状态无关 | 仅在需要时消耗 |
| 响应速度 | 最差情况延迟=轮询间隔 | 立即响应 |
| 复杂度 | 简单但低效 | 需要设计事件流 |

### 6.2 任务分配的事件触发

任务分配系统不使用定时轮询，而是在以下事件发生时触发重新分配：

| 触发事件 | 触发时机 | 处理逻辑 |
|----------|----------|----------|
| 新任务发布 | 建筑请求工人 | 将任务加入队列，尝试分配空闲工人 |
| 任务完成 | 工人完成工作 | 从活跃队列移除，工人变为空闲 |
| 工人空闲 | 工人完成任务或被释放 | 尝试为该工人分配新任务 |
| 工人产生 | 人口系统生成新工人 | 加入空闲池，尝试分配任务 |
| 优先级改变 | 玩家调整建筑优先级 | 重新排序任务队列 |
| 建筑被摧毁 | 建筑HP归零 | 取消相关任务，释放工人 |

### 6.3 典型事件流程

**建造流程**：
1. 玩家点击建造 → 后端创建工地
2. 工地发布"需要建造"任务
3. 任务系统监听到任务，找空闲工人
4. 工人被分配，开始搬运材料
5. 材料到位后开始施工
6. 施工完成 → 工地变成正式建筑
7. 前端收到通知，显示建筑视图

**战斗流程**：
1. 敌人进入炮塔射程 → 炮塔开始攻击
2. 炮塔发射子弹 → 从对象池获取子弹实例
3. 子弹命中敌人 → 计算伤害、应用效果
4. 敌人死亡 → 子弹和敌人返回对象池
5. 前端播放死亡动画

### 6.4 事件合并策略

**问题**：短时间内可能触发大量事件（如一次性摧毁多个建筑）

**解决方案**：
- 设置100ms的合并窗口
- 窗口内的同类事件只处理一次
- 例如：100ms内收到10个"重新分配任务"请求，只执行1次分配

### 6.5 游戏速度控制

| 速度档位 | 倍率 | 说明 |
|----------|------|------|
| 暂停 | 0x | 游戏完全停止 |
| 正常 | 1x | 默认速度 |
| 快速 | 2x | 双倍速 |
| 极速 | 4x | 四倍速 |

**实现方式**：

在 Backend 调用 `tick()` 时，将实际 delta 乘以速度倍率后传入：

```
scaled_delta = delta × speed_multiplier
Backend.tick(scaled_delta)
```

| 方案 | 说明 |
|------|------|
| ~~Engine.time_scale~~ | 不采用，会影响UI动画和音效 |
| **手动缩放delta** | 只影响后端逻辑，UI/音效保持正常速度 |

**暂停处理**：
- 倍率为0时跳过 `Backend.tick()` 调用
- 前端渲染和UI交互正常运行

**建造暂停**：可选功能，玩家进入建造模式时自动暂停游戏

---

## 七、存档系统

### 7.1 存档策略

**存档路径**：`user://saves/<存档名>.json`

| 存档类型 | 触发方式 | 数量限制 |
|----------|----------|----------|
| 手动存档 | 玩家点击保存 | 最多10个槽位 |
| 自动存档 | 每5分钟自动 | 保留最近3个 |
| 快速存档 | 快捷键(F5) | 1个专用槽位 |

### 7.2 存档内容

存档文件为JSON格式，包含以下数据：

| 数据类别 | 保存内容 |
|----------|----------|
| 元信息 | 存档名称、时间、游戏版本、当前波次、缩略图 |
| 游戏状态 | 当前波次、是否战斗中、游戏时间、主基地HP |
| 资源 | 所有资源的当前数量 |
| 人口 | 当前人口、上限、空槽恢复进度 |
| 建筑 | 每个建筑的类型、位置、等级、HP、优先级、生产进度、缓冲区物品、分配的工人 |
| 工人 | 每个工人的状态、位置、分配的建筑、携带的物品 |
| 士兵 | 每个士兵的HP、所属兵营、位置、装备及耐久 |
| 科技 | 已解锁的科技列表、正在研究的科技及进度 |
| 敌人 | 战斗中敌人的类型、HP、位置、路径进度、身上的效果 |
| 物流 | 传送带路径、传送带上物品的位置 |

### 7.3 保存流程

1. 收集所有系统的状态数据
2. 组装成统一的JSON结构
3. 写入文件，触发"已保存"事件
4. 如果是自动存档，检查并删除超出数量的旧存档

### 7.4 加载流程

1. 读取JSON文件并解析
2. 检查版本号，如需要则进行数据迁移
3. 清空当前游戏状态
4. 按顺序恢复：游戏状态 → 资源 → 人口 → 建筑 → 工人 → 士兵 → 科技 → 敌人 → 物流
5. 触发"已加载"事件，前端刷新显示

### 7.5 版本兼容

**迁移策略**：
- 存档中记录版本号
- 加载时比较版本，低版本存档需要迁移
- 迁移逻辑：为新增字段填充默认值，移除废弃字段
- 迁移按版本链式执行（如0.8→0.9→1.0）

---

## 八、性能优化

### 8.1 对象池

**问题**：频繁创建和销毁敌人、子弹会导致内存碎片和GC压力

**解决方案**：
- 预先创建一批实例，放入"池"中
- 需要时从池中取出，用完后放回池中
- 避免反复实例化场景

#### 8.1.1 前端视图对象池

**核心理念**：前端View只是"皮肤"，可以动态绑定到不同的后端Entity

| 操作 | 说明 |
|------|------|
| 绑定（Bind） | 从池中取出View，关联到后端Entity，开始渲染 |
| 解绑（Unbind） | 断开与Entity的关联，重置状态，放回池中 |

**适用对象**：
- 敌人视图（EnemyView）
- 子弹视图（BulletView）
- 伤害数字（DamageNumber）
- 粒子特效（ParticleEffect）
- 工人/士兵视图

**工作流程**：
1. 后端创建EnemyEntity，发送`enemy_spawned`事件
2. 前端从池中取出一个EnemyView
3. EnemyView绑定到该Entity，读取type_id加载对应外观
4. 敌人死亡时，EnemyView解绑并放回池中，等待下次复用

**优势**：
- 后端Entity是轻量的RefCounted，创建销毁几乎无开销
- 前端View（Node2D+Sprite+动画）开销较大，通过池化避免重复创建
- 同一个View可以在不同时刻表现不同类型的敌人

#### 8.1.2 预加载策略

| 对象类型 | 预创建数量 | 扩展策略 |
|----------|------------|----------|
| EnemyView | 50 | 波次开始时根据敌人数扩展 |
| BulletView | 100 | 炮塔数量增加时扩展 |
| DamageNumber | 20 | 按需扩展 |
| ParticleEffect | 30 | 按需扩展 |

### 8.2 可见性剔除

**原理**：屏幕外的实体不需要渲染和高频更新

**实现方式**：
- 监听摄像机移动事件
- 计算当前可视区域（加200像素边距）
- 可视范围内的实体：正常渲染、高优先级更新
- 可视范围外的实体：隐藏渲染、低优先级更新

### 8.3 空间分区

**问题**：查找"炮塔射程内的敌人"需要遍历所有敌人，效率低

**解决方案**：将地图划分为64x64像素的网格
- 每个实体根据位置归属到某个网格
- 查询时只检查相关网格内的实体
- 大幅减少距离计算次数

**效果**：1000个敌人的范围查询，从O(1000)降到O(50)左右

### 8.4 分帧更新

**问题**：大量实体每帧都更新会拖慢帧率

**解决方案**：将实体分成4组，轮流更新
- 第1帧更新第1组，第2帧更新第2组...
- 每组实体的delta时间乘以4补偿
- 视觉上几乎无差异，CPU负载降低75%

**适用条件**：对时间精度要求不高的逻辑（如工人移动）

### 8.5 查询缓存

**问题**：同一查询短时间内被多次调用

**解决方案**：
- 缓存查询结果，设置500ms过期时间
- 500ms内相同查询直接返回缓存
- 适用于：范围内敌人查询、路径查找结果

---

## 九、测试规范

### 9.1 测试策略

后端逻辑采用**单元测试 + 集成测试**确保接口和事件触发符合预期。

| 测试类型 | 目标 | 工具 |
|----------|------|------|
| 单元测试 | 单个类/函数的行为正确性 | GUT (Godot Unit Test) |
| 集成测试 | 多个系统协作的流程正确性 | GUT + 场景模拟 |
| 事件测试 | 事件发布/订阅的时序和数据正确性 | EventBus Mock |

### 9.2 核心测试用例

#### 9.2.1 Bag 系统测试

| 测试用例 | 预期结果 |
|----------|----------|
| 添加物品到空 Bag | 物品数量正确增加 |
| 添加物品超过容量 | 返回实际添加量，不超过 max_capacity |
| 移除物品 | 物品数量正确减少 |
| 移除超过持有量 | 返回实际移除量，不出现负数 |
| 过滤器-白名单 | 仅允许白名单内物品添加 |
| 过滤器-黑名单 | 拒绝黑名单内物品添加 |

#### 9.2.2 生产系统测试

| 测试用例 | 预期结果 |
|----------|----------|
| 原料充足时开始生产 | input_bag 扣除原料，is_crafting = true |
| 原料不足时接收工作量 | 不累计进度，不扣除原料 |
| 生产完成 | 产物进入 output_bag，is_crafting = false |
| 输出满时接收工作量 | 不开始新生产，进度不累计 |
| 多工人同时工作 | 工作量累加，生产加速 |
| 工人效率为 0 | 不提交工作量，生产停滞 |

#### 9.2.3 物流系统测试

| 测试用例 | 预期结果 |
|----------|----------|
| Bag 注册 | 物流系统注册表正确记录 |
| Bag 注销 | 从注册表移除，相关任务取消 |
| output → input 调度 | 生成搬运任务，已分配量正确标记 |
| buffer → input 调度 | 仅当 output 无货时触发 |
| output → buffer 调度 | 仅当 output 有积压且无 input 需求时触发 |
| 传送带连接 | Bag 标记 has_belt，物流系统忽略 |
| 传送带断开 | 清除 has_belt，物流系统恢复管理 |

#### 9.2.4 战斗系统测试

| 测试用例 | 预期结果 |
|----------|----------|
| 炮塔发现目标 | 选择符合优先级的目标 |
| 炮塔开火 | 弹药消耗，冷却重置 |
| 弹药耗尽 | 停止攻击，触发补给请求 |
| 伤害计算 | 抗性和穿透正确应用 |
| 敌人死亡 | 触发掉落，从存活列表移除 |
| 溅射伤害 | 范围内所有敌人受到衰减伤害 |

#### 9.2.5 事件系统测试

| 测试用例 | 预期结果 |
|----------|----------|
| 事件发布 | 所有订阅者收到事件 |
| 事件数据完整性 | 订阅者收到的数据与发布时一致 |
| 订阅者异常 | 单个订阅者异常不影响其他订阅者 |
| 事件顺序 | 同步事件按订阅顺序触发 |

### 9.3 测试数据准备

测试时使用独立的测试数据，不依赖正式 JSON 配置：

| 测试数据 | 说明 |
|----------|------|
| test_items.json | 简化的物品定义（铜矿、铜锭） |
| test_buildings.json | 简化的建筑（矿机、熔炉、仓库），配方内嵌在建筑中 |
| test_enemies.json | 简化的敌人（基础敌人） |

### 9.4 Mock 对象

| Mock 对象 | 用途 |
|-----------|------|
| MockEventBus | 记录所有发布的事件，验证事件触发 |
| MockTaskSystem | 模拟任务分配，验证任务创建 |
| MockPathfinding | 返回预设路径，避免寻路计算 |

### 9.5 测试命名规范

```
test_[被测对象]_[场景]_[预期结果]

示例：
test_bag_add_item_success
test_bag_add_over_capacity_returns_actual
test_production_no_material_no_progress
test_logistics_output_to_input_creates_task
```

### 9.6 持续集成

| 阶段 | 执行内容 |
|------|----------|
| 提交前 | 运行相关模块的单元测试 |
| 合并前 | 运行全部测试用例 |
| 发布前 | 运行集成测试 + 性能测试 |

---

## 十、美术资源规范

### 10.1 文件组织

| 目录 | 内容 |
|------|------|
| `assets/sprites/buildings/` | 建筑图像，按类型分子目录（采集/生产/防御/物流/电力） |
| `assets/sprites/enemies/` | 敌人图像，分basic和bosses |
| `assets/sprites/items/` | 物品图标，分原材料/中间产品/弹药 |
| `assets/sprites/ui/` | UI元素，分图标/按钮/面板 |
| `assets/sprites/effects/` | 特效图像，分弹道/击中效果 |

### 10.2 尺寸规范

| 资源类型 | 尺寸 |
|----------|------|
| 建筑(1x1格) | 32×32像素 |
| 建筑(2x2格) | 64×64像素 |
| 建筑(4x4格) | 128×128像素 |
| 物品图标 | 32×32像素 |
| UI图标 | 24×24像素 |
| 普通敌人 | 32×32像素 |
| BOSS | 64×64像素 |

### 10.3 颜色规范

**伤害类型颜色**：
- 物理系：橙红色 #FF6B35
- 魔法系：紫色 #7B68EE
- 混合系：金色 #FFD700
- 科技系：青色 #00CED1

**UI颜色**：
- 主色调：深蓝灰 #2C3E50
- 强调色：蓝色 #3498DB
- 成功：绿色 #2ECC71
- 警告：橙色 #F39C12
- 危险：红色 #E74C3C
- 禁用：灰色 #95A5A6

**优先级颜色**：
- 紧急：红色
- 高：橙色
- 中：白色
- 低：蓝色
- 暂停：灰色

### 10.4 SVG制作建议

- 简化路径，减少锚点数量
- 为图层命名，便于动画控制
- 避免使用复杂滤镜（Godot支持有限）
- 优先使用矩形、圆形等基本形状

### 10.5 Godot导入设置

- Scale：1.0
- Antialiased：开启
- Generate Mipmaps：开启

---

## 十一、附录

### 11.1 优先级定义

**玩家设置的优先级**（数值越小越优先）：

| 等级 | 数值 | 说明 |
|------|------|------|
| 紧急 | 1 | 最高优先 |
| 高 | 2 | 高优先 |
| 中 | 3 | 默认值 |
| 低 | 4 | 低优先 |
| 暂停 | 99 | 不分配工人 |

**建筑类型优先级**（相同玩家优先级时的次级排序）：

| 类型 | 数值 |
|------|------|
| 防御建筑 | 1 |
| 兵营/医疗 | 2 |
| 生产建筑 | 3 |
| 其他 | 4 |

### 11.2 伤害类型

| 类型ID | 说明 |
|--------|------|
| physical | 物理伤害 |
| magical | 魔法伤害 |
| fire | 火焰伤害 |
| ice | 冰霜伤害 |
| lightning | 闪电伤害 |
| poison | 毒素伤害 |
| true | 真实伤害，无视抗性 |

### 11.3 常用公式汇总

| 公式 | 说明 |
|------|------|
| 实际伤害 = 基础伤害 × 100 ÷ (100 + 抗性) | 抗性减伤 |
| 建筑效率 = 基础效率 × 电力满足度 × 工人满足度 | 生产效率 |
| 食物消耗 = 人口 ÷ 10（向上取整） | 每30秒消耗 |
| 敌人生命 = 基础生命 × (1 + 波次×5% + 科技数×3%) | 敌人缩放 |
| 拆除回收 = 建造成本 × 50% | 拆除返还 |
| 升级成本 = 高级成本 - 低级成本 | 差价升级 |
| 维修成本 = 建造成本 × 损失HP% × 1% | 维修消耗 |

### 11.4 调试面板

按F3键开启调试面板，显示以下信息：
- FPS帧率
- 实体总数
- 待处理任务数 / 活跃任务数
- 当前人口 / 人口上限
- 资源概览

### 11.5 数据验证检查表

在编辑JSON数据文件时，确保满足以下条件：

| 检查项 | 要求 |
|--------|------|
| 唯一ID | 每个实体都有唯一的字符串ID |
| 引用有效 | 所有ID引用指向存在的实体 |
| 嵌套深度 | 不超过3层 |
| 类型一致 | 数组用于列表，对象用于键值映射 |
| 必填字段 | 不可为空或缺失 |

### 11.6 GDScript代码规范

#### 11.6.1 命名规范

| 类型 | 规范 | 示例 |
|------|------|------|
| 类名 | PascalCase | `BuildingEntity`, `WaveSystem` |
| 函数名 | snake_case | `get_enemies_in_range()`, `apply_damage()` |
| 变量名 | snake_case | `current_hp`, `spawn_queue` |
| 常量 | UPPER_SNAKE_CASE | `MAX_WORKERS`, `TILE_SIZE` |
| 私有成员 | 前缀下划线 | `_internal_state`, `_cached_result` |
| 信号名 | snake_case，过去式 | `enemy_killed`, `wave_completed` |
| 枚举值 | UPPER_SNAKE_CASE | `State.IDLE`, `Priority.HIGH` |

#### 11.6.2 文件组织

**脚本结构顺序**：
1. `class_name` 声明
2. `extends` 声明
3. 信号定义（`signal`）
4. 枚举定义（`enum`）
5. 常量（`const`）
6. 导出变量（`@export`）
7. 公开变量
8. 私有变量（`_`前缀）
9. `@onready` 变量
10. 生命周期函数（`_ready`, `_process`等）
11. 公开方法
12. 私有方法（`_`前缀）

#### 11.6.3 类型标注

**强制要求**：所有公开接口必须标注类型

```
# ✓ 正确
func get_damage(base: float, multiplier: float) -> float:

# ✗ 错误
func get_damage(base, multiplier):
```

**变量声明**：

```
# ✓ 推荐：显式类型
var health: int = 100
var enemies: Array[EnemyEntity] = []

# ○ 可接受：类型推断
var health := 100
```

#### 11.6.4 注释规范

**类注释**：说明类的职责和使用场景
```
## 管理所有敌人的生成、更新和销毁
## 负责波次逻辑和敌人属性缩放
class_name WaveSystem
```

**函数注释**：复杂函数需说明参数和返回值
```
## 计算实际伤害值
## [param base_damage] 基础伤害
## [param target] 目标敌人
## [return] 经过抗性计算后的实际伤害
func calculate_damage(base_damage: float, target: EnemyEntity) -> float:
```

**行内注释**：解释"为什么"而非"做什么"
```
# 避免除零错误
if total_demand > 0:
	satisfaction = supply / total_demand
```

#### 11.6.5 代码风格

**缩进**：使用Tab（Godot默认）

**行长度**：建议不超过100字符

**空行**：
- 类成员之间：1个空行
- 函数之间：2个空行
- 逻辑块之间：1个空行

**条件语句**：
```
# ✓ 简单条件可写一行
if health <= 0: die()

# ✓ 复杂条件换行
if health <= 0 and not is_invincible and state != State.DEAD:
	die()
```

**三元表达式**：仅用于简单情况
```
# ✓ 简单
var status = "alive" if health > 0 else "dead"

# ✗ 复杂嵌套避免使用
```

#### 11.6.6 性能相关规范

| 规范 | 说明 |
|------|------|
| 避免在`_process`中分配内存 | 预先分配数组，循环中复用 |
| 使用对象池 | 频繁创建销毁的对象必须池化 |
| 缓存节点引用 | 用`@onready`缓存，避免重复`get_node()` |
| 避免字符串拼接 | 循环中使用`StringName`或预计算 |
| 谨慎使用`find_*`系列 | 优先使用直接引用或信号 |

#### 11.6.7 错误处理

**断言**：开发期检查不应发生的情况
```
assert(entity != null, "Entity不能为空")
```

**静默处理**：运行时可恢复的错误
```
if not buildings.has(id):
	push_warning("建筑ID不存在: " + id)
	return null
```

**错误返回**：让调用者决定如何处理
```
func load_save(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}  # 返回空字典表示失败
```

#### 11.6.8 信号使用规范

| 规范 | 说明 |
|------|------|
| 命名用过去式 | `enemy_died`而非`enemy_die` |
| 携带必要数据 | `enemy_died(enemy_id, position, loot)` |
| 避免过度使用 | 直接调用比信号更清晰时，优先直接调用 |
| 及时断开 | 对象销毁前断开信号连接 |

---

## 修订记录

| 版本 | 日期 | 修改内容 |
|------|------|----------|
| v1.0 | 2026-02-10 | 全面重写，与GDD v2.0同步 |

---

*本文档为技术设计文档，与游戏策划文档(game_design_document.md)配合使用。*
