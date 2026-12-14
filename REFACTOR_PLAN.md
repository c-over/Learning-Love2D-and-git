# firstgame2 重构计划

> 基线：2025 年 12 月 09 日的代码状态（与 `firstgame` 快照逐字节相同）。
> 目标：把「引擎外壳很厚、内容很薄、全局状态到处跑」的原型，整理成能持续往里塞内容的工程。

## 一、现状盘点

代码规模：8762 行 Lua、约 47MB 资源（其中字体 20MB），真正的内容只有 `data/story.json` 里的 1 个任务、1 个商人（还是黄色方块占位）。

| 分类 | 模块 | 行数 | 问题 |
|---|---|---|---|
| 入口 | `main.lua` | 327 | 手写 `currentScene` 字符串分发、内联 Transition、12 个模块手工 init |
| 场景 | `title` `game` `battle` `shop_ui` `PauseMenu` `settings` `gameover` `AssetViewer` `CreativeMenu` | — | 没有场景对象，靠全局字符串 + if/else |
| 战斗 | `battle`(252) + `BattleMenu`(616) | 868 | 规则与界面互相 require，拆在了错误的维度 |
| UI | `PauseMenu`(900) `shop_ui`(600) `game_ui`(474) `UIGrid`(285) `layout` | 2259 | 上帝文件；`Layout` 与 `UIGrid` 两套布局系统并存 |
| 系统 | `core` `config` `ItemManager` `inventory` `MagicManager` `EffectManager` `EntitySpawner` `Crafting` `StoryManager` `StructureManager` `CreativeManager` `MonsterAI` | — | 初始化顺序靠 `love.load` 手工排列 |
| 实体 | `player` `PlayerAnimation` `monster` `pickup` `merchant` | — | `merchant` 是占位实现，与 `shop_ui` 职责重叠 |
| 开发工具 | `AssetViewer`(711) `CreativeManager`/`CreativeMenu` `debug_utils`(316) | — | 混在发行版里，靠 F3/F4 开关 |

核心病症：`currentScene`、`Fonts`、`bgMusic`、`coinSound`、`debugMode`、`creativeMode`、`PlayButtonSound` 这些全局量在 17 个文件里出现 198 次，模块之间靠全局变量隐式通信，改任何一处都要靠记忆推断影响面。

## 二、目标结构

```
firstgame2/
  conf.lua
  main.lua                  # 只做 love 回调转发，不含业务逻辑
  core/
    app.lua                 # 场景栈 + 转场 + 生命周期
    services.lua            # assets / audio / save / input 的统一入口
    scene.lua               # 场景接口: enter/leave/update/draw/keypressed/mousepressed
  scenes/
    title.lua  game.lua  battle.lua  shop.lua  pause.lua  settings.lua  gameover.lua
  entities/
    player.lua  monster.lua  pickup.lua  npc.lua
  systems/
    map.lua  combat.lua  inventory.lua  items.lua  magic.lua  crafting.lua  quests.lua  effects.lua  ai.lua
  ui/
    theme.lua  widgets.lua  layout.lua
    hud.lua  inventory_panel.lua  equipment_panel.lua  skill_panel.lua
    shop_panel.lua  battle_panel.lua
  data/                     # items / story / recipes / magic / structures
  dev/                      # 只在 debug 构建加载
    asset_viewer.lua  creative.lua  debug.lua
```

原则：**场景吃输入、系统管规则、UI 只画**。三者之间只通过明确参数和 `App.services` 通信，不再读全局。

## 三、分阶段迁移（每阶段结束游戏必须能跑）

**P0 基线（已完成一半）**
- 建 git 基线提交；装 LÖVE 11.x（本机尚未安装）。
- 确认 `love .` 能进标题画面、能存档读档。这是后面每一步的验收标准。

**P1 干掉全局状态（改动最大、收益最大）**
- 新增 `core/app.lua`，持有 `scene`、`fonts`、`audio` 三个字段。
- 按文件逐个替换：`currentScene` → `App.scene:switch("game")`；`Fonts.x` → `App.fonts.x`；`bgMusic` 等 → `App.audio.title`。
- 顺序建议：`title` → `game` → `battle` → `shop_ui` → `PauseMenu` → `settings` → 其余。每改一个文件跑一次游戏。
- 目标：`grep` 搜 `currentScene` 为 0 次。

**P2 场景对象化**
- 每个 `currentScene == "x"` 的分支搬进 `scenes/x.lua`，实现统一接口。
- `main.lua` 退化为：把 `love.update/draw/keypressed/mousepressed` 转给 `App.scene`。
- 顺手把内联 Transition 挪进 `App`，成为场景切换的标准动作。

**P3 拆上帝文件**
- `PauseMenu`(900) → `ui/inventory_panel` + `ui/equipment_panel` + `ui/skill_panel` + `scenes/pause`（只做容器和标签页）。
- `battle` + `BattleMenu` → `systems/combat`（规则、伤害、回合）+ `ui/battle_panel`（绘制、动画、日志）。去掉双向 require，规则层不许碰 `love.graphics`。
- `shop_ui` → `ui/shop_panel`；删掉 `merchant.lua` 的占位绘制，商人改成 `entities/npc.lua` 的一个数据实例。
- `Layout` 与 `UIGrid` 二选一保留，另一套删除。

**P4 数据驱动**
- `data/items.json`、`story.json`、`recipes.json`、`magic.json` 成为唯一内容来源。
- 任务状态进存档 schema，`StoryManager` 只做状态机，不硬编码文案。
- 存档改成「显式 schema 的 save 表」，不再直接序列化运行态（`config.lua` 的 `cleanDataForSave` 是权宜之计）。

**P5 开发工具隔离**
- `AssetViewer`、`CreativeManager/Menu`、`debug_utils` 移到 `dev/`，由 `conf.lua` 的 debug 标志决定是否 require。
- 发行构建里不出现 F3/F4。

**P6 内容垂直切片**
- 打通唯一那条任务线：接任务 → 北上 (0,-3200) 打 boss → 回商人交任务 → 结局。
- 内容通了，再决定要不要扩地图、扩怪物、扩装备。

## 四、风险与注意

- **P1/P2 期间会有一段时间"代码能跑但很丑"**，别在中间插入新功能，否则改动面失控。
- `PauseMenu` 拆分是体力活，建议先抽公共列表/按钮组件，再搬逻辑。
- 字体 `simhei.ttf` + `fangsong.TTF` 共 20MB，占仓库一半，后续考虑只留一套并转成子集。
- 本仓库现在没有 `.gitignore`（已补），`assets/*.zip` 是原始素材包，不入库。
- GitHub 上的 `Learning-Love2D-and-git` 没有 `Map.lua` 大小写冲突问题（该冲突只在远端 HEAD 里），本地 `firstgame2` 只有 `map.lua`，无需处理。

## 五、进度

### 2026-12-14：P1 + P2 主体完成

- 新增 `core/app.lua`（场景注册/切换、转场、输入分发、全局钩子）、`core/scene.lua`（场景工厂，补齐统一接口）、`core/assets.lua`（字体/音效/音乐的唯一装载入口）。
- `main.lua` 从 356 行 / 满屏 if-else 降到 128 行，只做装配与回调转发。
- `scenes/` 下 9 个场景适配器（title/game/battle/shop/menu/settings/gameover/asset_viewer/creative_menu），取代原 `main.lua` 的场景分发。
- 全局 `currentScene` 归零（基线共 88 处引用），读改 `App.scene`，写改 `App.switchTo()`。
- `debugMode` / `creativeMode` → `App.flags.debug` / `App.flags.creative`。
- `bgMusic` / `bossMusic` / `coinSound` / `PlayButtonSound` → `App.audio.music` / `.boss` / `.coin` / `.playButton`（`Settings` 仍是局部参数，调用处传 `App.audio.music`）。
- 开发工具收进 `dev/`：`debug_overlay`（原 F3 面板）、`selftest`（`love . --smoke` 冒烟测试）。
- 顺带修掉两个真实 bug：战斗中任意按键会调用不存在的 `Battle.keypressed`（崩溃）；创造模式素材库只画不接输入（进得去出不来）。

### 2026-12-14：P3 第一步（UI 面板拆分）

- `PauseMenu.lua` 926 行 → 130 行，只保留标签页切换、导航栏、拖拽/滚动、tooltip。
- 新增 `ui/pause/`：`shared.lua`（常量 + 列表/属性差/格子渲染/底板/提示）+ `equip/item/craft/skill/quest/system` 六个面板，各自管绘制与点击。
- `Inventory:discardDuplicateEquipment()` 归位到物品面板（只有它用）。
- 全局 `Fonts` 别名删除，全部改为 `App.fonts.*`（约 60 处）。
- 冒烟测试扩到 12 项：六标签逐个绘制、导航点击、标题按钮进游戏。

### 遗留（下一步）

1. `battle`(252) + `BattleMenu`(616) 仍互相 require：规则层应拿掉 `love.graphics`，状态从 UI 里搬进 `systems/combat.lua`。
2. `shop_ui`(600) 尚未拆面板，也没用 `ui/pause/shared` 的格子渲染器。
3. `Layout` 与 `UIGrid` 两套布局并存，需要二选一。
4. 存档 schema 仍是直接序列化运行态。
5. 每次改动后跑 `love . --smoke` 做回归；它目前会顺带写一次存档，后续给 smoke 加 no-save 开关。

