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

### 2026-12-14：P3 第二步（UI 坐标与网格统一）

- **删掉两套并存布局**：`layout.lua`(130) 与 `UIGrid.lua`(315) 已删除，拆成三个单一职责模块：
  - `ui/coords.lua` —— 唯一坐标权威。虚拟分辨率 800x600，等比缩放 + 居中留边，提供 `toScreen/toVirtual/px/mouse/resize`。旧版 `scaleX/scaleY` 各算各的，窗口一旦不是 4:3 画面就被拉扁。
  - `ui/widgets.lua` —— 按钮命中（虚拟坐标查序号）、悬停、点击、`drawDebugBox`、描边文字。顺手清掉两个全局泄漏（`Layout.draw` 里未声明的 `offsetY`、全局函数 `DrawOutlinedText`），并删掉没人调用的通用画板 `Layout.draw`。
  - `ui/grid.lua` —— 原网格控件（原 `UIGrid`），依赖 coords/widgets。滚动的 clamp 重写：旧逻辑 `maxOffset - remainder + step` 能算出大于 `maxOffset` 的值，再靠一条 `> itemCount` 的判断兜底；现在是「对齐整行 + 夹紧到 [0, maxOffset]」。同时删掉 `Grid.page` 这个从未递增的死字段（`shop_ui` 靠它算 tooltip 序号，改为直接用 `Grid.scrollOffset`，与 `drawAll` 的 baseIndex 对齐）。
- 31 处 `require`、约 450 处调用点脚本化机械替换；全仓库 `Layout.` / `UIGrid.` 残留为 0，`800/600` 常量只剩 `coords.lua` 与 `conf.lua`。
- 默认窗口 1024x768 正好 4:3，等比缩放后观感与改动前一致（scale 1.28、无留边）；非 4:3 窗口从"拉伸铺满"改为"居中留黑边"。
- 新增 `dev/shots.lua`（`love . --shots`）：逐屏截图存到存档目录 `shots/`，补上"冒烟测试只验证不崩、不验证坐标"的缺口。本次已逐张核对 13 屏（标题 / 游戏 HUD / 暂停菜单六页 / 商店对话·买入·卖出 / 战斗 / 设置）。
- 冒烟测试扩到 14 项，新增两组：五种窗口尺寸下 `toScreen↔toVirtual` 往返与等比校验；网格格子命中往返 + 上下滚动边界。

### 2026-12-14：P3 第三步（战斗层：规则与界面分开）

原来的问题是**方向反了**：`battle.lua` 顶着"规则"的名字，真正的回合状态、敌人对象、日志、飘字全在 `BattleMenu.state` 里；`MonsterAI` 和 `Player.handleBattleTurnBuffs` 直接 require `BattleMenu` / `game_ui` 去画飘字、放特效。规则层反向依赖界面层。

- 新增 `systems/combat.lua`（规则层）：回合状态机、伤害/防御/逃跑/法术/物品结算、敌人行动执行、Buff 回合结算、奖励结算。**不碰 `love.graphics` / `EffectManager` / `Coords`**，需要让玩家看见的东西一律 `emit` 成事件（`log`/`float`/`shake`/`effect`/`anim`/`flash`），由界面层消费。
- 新增 `ui/battle_panel.lua`（界面层，原 `BattleMenu`）：绘制、输入、把事件翻译成日志行/飘字/震动/特效/受击闪白与动画帧；`activeTab`、日志、飘字、震屏、动画帧这些纯表现状态都留在这里。
- `battle.lua` 从 252 行降到 60 行，退化为控制层门面：串起 `start`（规则 + 界面 + 音乐 + 切场景）、`enterBattle`（带奖励结算）、`update`。胜负后的场景路由（赢/逃回地图、输进 gameover）集中在这里，不再藏在奖励闭包里。
- `MonsterAI.lua` 只保留「这个回合做什么」的决策（`MonsterAI.decide`），不再执行伤害、不再引 UI。
- `Player.handleBattleTurnBuffs` 删除（它内部 require `game_ui` 画飘字）；中毒回合结算移入 combat，改为发事件。`Player.takeDamage` 改为返回实际伤害，规则层不再自己重复算一遍防御。
- 删除 `BattleMenu.lua`；`scenes/battle.lua` 改为 `Battle.update` + `BattlePanel.draw/输入`。
- 冒烟测试扩到 17 项：`combat rules`（普攻扣血与事件齐全、致死→victory→onEnd("win")、防御减伤落在 45±10、escapeChance=1 直接结束）、`layering guard`（静态检查规则层不许出现 UI 依赖）、`battle playthrough`（真实点击「攻击」→ 打赢 → 回地图，全链路）。
- 顺带解决存档副作用：`Config.saveEnabled` 开关，`--smoke` / `--shots` 下不写盘，测试不再污染真实存档（之前一次冒烟把 exp 打进存档，已回滚）。

### 2026-12-14：P3 第四步（商店拆分 + 格子渲染统一）

- `shop_ui.lua` 643 行 → 210 行容器（窗口外框、页签、金币、离开按钮、输入分发），拆出：
  - `ui/shop/shared.lua`（几何/配色/卖价/可卖列表/金币显示）——窗口与页签矩形只在这里定义，画和点同一套数据。
  - `ui/shop/trade.lua`（买入/卖出页）：网格、价格与库存角标、一键出售、tooltip、买卖结算。
  - `ui/shop/dialogue.lua`（对话页）：商人台词 + 接任务/交任务，剧情变量仍在 `StoryManager`。
- **格子渲染统一**：`ui/pause/shared.createSlotRenderer` 与商店各写一套的格子代码，合并成 `ui.widgets.drawSlot(x, y, w, h, opts)`（底色/圆角/悬停/选中/已装备绿框/E 角标/图标缩放与偏移/数量角标位置/左上角库存/底部价格）。背包与商店只是传入不同 opts。
- 顺手修掉三个真 bug：
  1. **一键出售按钮画在上边、点在下边**：绘制用 `Coords.toScreen(100, 20)`，命中判定用 `winY+winH-60`（480），按钮永远点不到。现在统一到 `S.SELL_ALL`，画在窗内左下。
  2. **一键出售会触发两次**：绘制里用 `love.mouse.isDown` 轮询卖一次，`mousepressed` 里又卖一次。删掉绘制侧的点击逻辑，只在 `mousepressed` 处理。
  3. **商店 tooltip 从来没显示**：原代码把 `desc` 拼好了却不画。现在由 `Trade.draw` 生成 `shop.tooltip`、容器统一 `Grid.drawTooltip`。
- 还删掉两处文件加载时就 `newFont` 的无用字体（`FONT_SMALL` / `FONT_NORMAL` 从未被引用），`ui/shop` 全部走 `App.fonts`。
- 冒烟测试 17 → 19 项：`shop buy flow`（点第一格必须扣对钱、扣库存，验证"画的格子=点的格子"）、`shop tooltip`（悬停必须产出文本）。
- 截图核对：对话页 / 买入页与改动前逐像素一致；卖出页唯一变化是一键出售按钮从窗口外的左上角移回窗内左下（即上面第 1 个 bug 的修复）。`09d_shop_tooltip.png` 证明 tooltip 现在真的画出来了。

### 2026-12-14：P3 第五步（HUD 与飘字拆开）

`game_ui.lua`(498) 一文件四件事：飘字系统、快捷栏、状态栏、任务箭头；而且它是 8 个模块跨界调用的「万能桶」。

- 删除 `game_ui.lua`，拆成：
  - `ui/floats.lua`（73）—— 飘字服务。`add/update/draw/clear`，坐标语义随场景切换（game/battle 是世界坐标跟摄像机，其余按虚拟屏坐标）。所有只想"弹一句话"的模块（pickup / player / item / skill / craft / AssetViewer / CreativeMenu）现在直接 `require("ui.floats")`，不用再借 HUD。
  - `ui/hud.lua`（35）—— HUD 容器：`draw`（状态栏 + 箭头 + 快捷栏）、`isHovering`、`mousepressed`、`keypressed`、`load`。
  - `ui/hud/status.lua`（144）—— HP/MP/EXP 三条 + Buff 列表（图标/名称/倒计时）。
  - `ui/hud/quest_guide.lua`（43）—— 讨伐任务方向箭头。
  - `ui/hud/hotbar.lua`（213）—— 10 格快捷栏 + 主手/副手：物品模式与创造模式两套内容、数字键与点击命中共用一套几何。
- 顺手修掉两处「重复执行」：`Game.update` 里调 `GameUI.update` 与 main 的全局 update 重复（飘字在游戏场景里老化速度翻倍）；`scenes/game` 在创造模式下重复画一遍 HUD 和飘字。现在飘字只在 main 的全局 hook 老化/绘制一次，HUD 只在 `Game.draw` 最后一层画一次。
- 冒烟测试 19 → 21 项：`hotbar input`（数字键 1 与点击第 1 格必须都生效、`isHovering` 随鼠标进出切换——`game.lua` 靠它避免"点 UI 却触发挖矿"）、`creative hud`（创造模式走另一套素材快捷栏，单独跑一遍绘制）。
- `02b_game_float.png` 验证飘字仍跟着玩家（摄像机）走，`02_game_hud.png` 与改动前一致。

### 2026-12-14：P3 第六步（大地图控制层拆开）

`game.lua`(444) 是最后一坨：装配世界 + 每帧更新 + 摄像机 + 绘制顺序 + 挖掘 + 创造模式编辑 + 按键分叉，全挤在四个函数里，而且摄像机 `player - 窗口/2` 这段公式在 5 处重复。

- 新增 `world/camera.lua`（41）—— 世界摄像机的唯一实现：`follow(player)`、`current()`（给只画不更新的调用方兜底）、`toWorld/toScreen/screenToTile`。注意世界层刻意用真实窗口像素，UI 层才是虚拟 800×600。
- 新增 `systems/mining.lua`（94）—— 持续挖掘状态机：目标格、计时、工具效率、进度条绘制。掉落/改地形通过 `onMine` 回调交给调用方，所以它不认识 `Pickup` 也不认识 `Map` 的具体用法；`ctx.mouseDown` 可覆盖真实鼠标状态，方便测试。
- 新增 `world/creative_tools.lua`（85）—— 创造模式的地图编辑工具（画笔/橡皮/吸管/Shift 框选导出），带 `hasPendingState/cancel` 供 ESC 清理。
- `game.lua` 从 444 行降到 250 行，只留：`load`（种子→建筑→出生点→动画重建→商人摆放→BOSS）、`update`（摄像机/移动/实体/碰撞→战斗/挖掘或创造工具/商人检测）、`draw`（按层序画）、`keypressed`（创造与生存两条分叉）。
- 顺手修掉的真问题：
  1. **创造模式左键同时触发了挖掘**：两套逻辑都在 update 里跑，画地形的同时还会把附近的树/石头挖掉。现在创造模式与挖掘互斥。
  2. **摄像机公式 5 份拷贝**：`color floats`、调试层、挖掘、创造工具、绘制各算一遍，现在统一走 `Camera.follow`；飘字和 F3 调试层都用 `Camera.current()`。
  3. `Map.draw(Game, camX, camY)` 的 `Game` 参数从未使用 → 改回 `Map.draw(camX, camY)`。
  4. `Merchant.checkCollision(player, aabbOverlap)` 传的是未定义的全局 `aabbOverlap`（函数体根本不用它）→ 删掉该参数。
  5. 删掉死代码：`dropWood`（与 `triggerDrop` 重复）、`counter`、`menuHeight`、模块级 `w/h`、`Game.keys`、`Game.mousemoved`（`Player.mousemoved` 根本不存在，调用必崩但从未被触发）。
  6. `PlayerAnimation.draw(..., isMoving)` 之前读到的是未定义全局（该参数当前不被使用，属顺手修正）。
- `dev/shots.lua` 新增 `pose` 钩子：某些状态（如挖掘进度条）真实逻辑会因鼠标没按下而立刻复位，截图要在 update 之后、draw 之前强行摆姿势才能拍到。
- 冒烟测试 21 → 23 项：`world camera + mining`（屏幕中心→玩家坐标往返、真实挖一棵树后地形变草地且产出掉落物）、`creative paint`（画笔→吸管→橡皮三连，验证画与点落在同一格）。
- 截图新增 `02c_game_mining.png`（进度条画在目标格上方、60% 黄色填充）；`02_game_hud.png` 与改动前一致。

### 2026-12-14：P4 第一步（存档 schema 显式化）

原来的存档是「把运行态整张表序列化，再把 userdata/函数/anim 抠掉」。后果是：加一个运行时字段就可能悄悄进档；读旧档靠 `pairs` 合并碰运气；`equipment`/`vx`/`vy` 这类每帧重算的东西也一直躺在文件里。

- 新增 `systems/save.lua`（238）：存档的唯一出入口。
  - `Save.collect(runtime)` —— 按**白名单**从运行态摘出要存的字段，构造带 `version` 的纯数据表；
  - `Save.apply(data, store)` —— 反向写入运行态，就地改 `Config.data`，保证 `Player.data` 与 `Config.data.player` 仍是同一张表；
  - `Save.read/write` —— 文件 IO + 解析失败兜底；版本号不同只提示、按当前 schema 迁移。
- 明确「派生字段不落盘」：`attack/defense/maxHp/maxMp/speed/equipment/anim/w/h/vx/vy` 全部剔除，读档后由 `Player.recalcStats` + `Game.load` 重建（装备本来就在背包的 `equipSlot` 里）。
- 明确「临时状态不落盘」：`buffs`（回合数/秒数）不再存。影响：存档时身上中的毒不会带到下次启动，这比原来"带着 poison 计时器跨会话"更合理。
- `config.lua` 从 132 → 84 行，退化为内存持有者（`Config.data`）+ 薄接口；读写全交给 `Save`。修掉一处隐患：`Settings.init` 每次进设置页都会 `Config.load()` 重新读盘，会用旧档覆盖内存里还没落盘的进度——现在 `Config.loaded` 保证只读一次。
- `Player.save()` 改为直接 `Config.save()`（两者本来就是同一张表，不再逐字段拷贝）。
- 新增 `--savecheck`：读真实存档 → 按当前 schema 重写 → 退出，用于以后 schema 变更时升级存档。
- 冒烟 23 → 26 项：`save schema`（派生字段不得进档、`_` 开头字段过滤、progress 只留基本类型、任务/背包白名单）、`save roundtrip`（写临时档读回、字段不丢、不碰正式档）、`real save migration`（用真实 `save.json` 迁移后与原值逐项比对）。
- 已有存档已从 v1 迁移到 v2（迁移前备份在 `%TEMP%\save_v1_backup.json`）。验证方式：检出 `4602d0e` 旧代码 + 同一份 v1 存档跑 `--shots`，`02_game_hud.png` 与新代码逐像素同景——出生点与地形没有因为迁移而改变。

### 2026-12-14：P4 第二步（存档写入可恢复）

`Save.write` 不再是「直接覆盖 save.json」：

1. 序列化后写 `<file>.new`，立刻回读，字节不一致就放弃，正式档一个字节都不动；
2. 把现有正式档复制成 `<file>.bak`；
3. 写正式档并回读校验；
4. `Save.read` 在主档不存在/解析失败时自动回退到 `.bak`。

LÖVE 11 没有 rename，所以做不到真正原子；但「临时档先校验 + 保留上一版 + 读时回退」已经能覆盖断电/写一半的情况。冒烟 26 → 27（`save atomic`：故意写坏主档，读取必须回到上一版）。

### 2026-12-14：P4 第三步（商店内容外置）

商品表原来硬编码在 `merchant.lua` 里（id/价格/库存三列手写），和 `data/items.json` 的价格各说各话（同一个戒指 item 标 300、商店卖 10）。

- 新增 `data/shop.json`：按商店 id 分组，条目只有 `id / price / stock`；`stock` 缺省表示无限量。
- `merchant.lua` 只留「这个商人叫什么、站哪、用哪个商店 id」，商品在加载时从数据文件构造一份运行态表（买一次减一次库存，不污染数据文件对象）。
- 顺手清掉 `Merchant.checkCollision` 里已经无用的第二个参数（上一轮遗留）。
- 冒烟 27 → 28：`shop data`（运行时商品表条数/顺序必须与数据文件一致、每个 id 都能在 items.json 找到、价格为正、库存为正数、锚的库存 5 按数据加载）。
- 截图 `09b_shop_buy.png` 与改动前一致：9 件商品、$50/$120/$200/$300、剩余 5 / 剩余 1 角标全对。

### 2026-12-14：P4 第四步（怪物数据外置）

`monster.lua` 里三种小怪 + BOSS 的名字/血量/速度/侦测范围/逃跑率全是 Lua 字面量，改个数要动代码；生成密度也写死在 `EntitySpawner.new` 的参数表里。

- 新增 `data/monsters.json`：`spawn`（半径/不刷怪区/密度/间隔/上限）、`types`（史莱姆/哥布林/蝙蝠：等级/血量/攻击/技能攻击/速度/侦测/逃跑率/AI 类型/颜色/贴图与动画帧）、`boss`（魔王）。
- `monster.lua` 变成「数据 → 运行态对象」的装配器：贴图按路径缓存、quad 按 `cols/rows` 现算、`monsterTypes` 由数据构造。原来 `ANIMS` 表和 `slimeQuads` 变量都删了。
- 顺手拆出 `makeMonster`（纯构造）与 `Monster.spawnAt(key, gx, gy, tileSize)`（按类型定点生成），供截图/测试/剧情脚本使用；随机游荡仍走 `spawnMonster`。
- `spawnBoss` 改为读 `boss` 数据（血量/攻击/逃跑率/AI/尺寸），不再依赖 `bossTemplate.maxHp` 这类手写字段。
- **修一个全局泄漏**：`monster.lua` 的 `updateFunc` 里 `isMoving` 从未声明，一直是全局变量，每帧把整个 Lua 环境里的 `isMoving` 改写一遍；现在是函数内局部变量。
- **伤害公式不变的前提下把攻击拆成两档**：普通攻击原来是 `attack or level*10`，中毒/削防类技能原来走 `attack or level*8`。如果只存一个 `attack`，蝙蝠的剧毒之牙会从 19 伤害变成 24。所以数据里同时提供 `attack` 与 `debuffAttack`，`combat.lua` 的技能分支优先读 `attackDebuff`——数值与改动前逐项相同，但以后可以单独调。
- 冒烟 28 → 29：`monster data`（种类数/顺序与数据一致、血量/速度/侦测/等级合法、攻击与技能攻击按数据加载、史莱姆贴图与 8 帧 quad 建好、BOSS 的 hp/attack/aiType 落到对象上）。
- 截图新增 `02d_game_monsters.png`：史莱姆走贴图动画，哥布林/蝙蝠走占位色块，名字标签正常。

### 2026-12-14：P4 第五步（建筑模板外置）

建筑模板原来是 `data/structures.lua` 里的 Lua 表（用 `nil` 表示空格子），而且"长什么样"和"能不能被抽到"两件事混在一起：`road_sign` 定义了却从没进过随机池。

- 新增 `data/structures.json`：`sector`（`size:100 / margin:10 / spawnChance:0.8`，原来是 `generateWorldPoints` 里的字面量）+ `types[]`（well / small_house / ruins / road_sign）。
- 空格子用 `"."` 表示，`StructureManager` 加载时转回 `nil`，模板字符仍是 `map.lua` 认识的地形名。
- 新增 `placeInWorld` 字段：`road_sign` 标 `false`，只保留模板供手工放置，不参与随机抽取。这样随机池仍是 `well / small_house / ruins` 三种、顺序不变，同一个种子生成的世界与改动前完全一致。
- `StructureManager.lua` 改为从 JSON 装配：模板表、类型列表、扇区参数全部来自数据；类型列表为空时早退而不是在循环里 `break`（原来那样会静默生成 0 个建筑还不报警）。
- `debug_utils.lua` 的传送按钮改为遍历 `StructureManager.data.types`，不再 `require("data.structures")`；`data/structures.lua` 已删除。
- 冒烟 30 → 31：`structures data`（JSON 结构合法、每个模板是矩形、水井中心写 water / 四角写 flower 且真进 `Map.data`、小屋的 `"."` 保持原地形不被写）。
- 一致性验证：把 JSON 模板与旧 `structures.lua` 逐格比对一致；同种子（970146/900197）连续三次生成均为「总计 13」，可比（旧代码在 `--savecheck` 路径下不读档、每次新随机种子，数字不可直接对比）。

### 2026-12-14：P4 第六步（物品使用效果登记制）

`items.json` 里的 `"onUse": "addHP:50"` 原来是「字符串 → 闭包 → 运行时 `target[方法名]` 动态派发」：拼错名字只在控制台打一行 `Error: Target missing method`，玩家那边就是「用了没反应」；而且闭包是第一次 `get()` 时才生成并就地改写 `def.onUse`，数据表被污染。

- 新增 `systems/item_effects.lua`：效果注册表。`register(name, handler)`、`has`、`isImplemented`、`apply`。已实现 `addHP / addMP / addGold / addLevel / gainExp`，每个都直接调用 `Player` 的明确接口，不再靠字符串反射。
- `ItemManager` 改成加载期解析：`onUse` 拆成纯数据 `def.effects = { {name, amount}, ... }`（支持 `a:1|b:2` 多效果），并对着注册表校验；未注册的效果整条不生效并在启动时报物品 id 与名字。
- `ItemManager.get()` 不再改写数据，`use()` 逐条执行、遇失败即停并回传原因。
- **暴露一个真 bug**：`items.json` 里「锚」写的是 `dealDamage:50`（本意是投掷砸人），但 `Player` 从来没有 `dealDamage` 方法——一直静默失败。现在把它显式登记为「未实现」效果，使用时会提示「「dealDamage」效果还没实现」，等做投掷再实现，不擅自给它编一个打自己的行为。
- **修一处会白扣物品的地方**：`Inventory:useItem` 不看结果直接 `removeItem`，满血喝药水会扣掉一瓶。现在失败不消耗（该函数目前没有调用方，但留着就是坑）。
- 冒烟 31 → 32：`item effects`（解析成一条 `addHP:50`、`get()` 不得污染 `onUse`、满血使用必须失败、掉血后回血 50 且不超上限、无返回值的 `addGold` 也算成功、`dealDamage` 必须报未实现、未注册效果名不被承认）。
- `04_menu_item.png` 与改动前一致（17 种物品图标/数量角标正常）。

### 2026-12-14：P5（把开发工具从发行路径摘出去）

之前 `main.lua` 无条件 `require("dev.debug_overlay")`、无条件注册 `asset_viewer` 场景、无条件挂 F3/F4，`AssetViewer.lua`(712) 和 `debug_utils.lua`(318) 还躺在项目根目录——打包出来玩家按 F3 就能看传送/加钱面板。

- 新增 `core/dev_gate.lua`：唯一开关。判据只有一条——**包内有没有 `dev/selftest.lua`**。源码目录跑 → 有 → 开发状态；`.love`/打包 exe（打包时排除 `dev/`）→ 没有 → 发行状态。`--dev/--smoke/--shots/--savecheck` 只能在"有 dev 文件"的前提下强制开，缺文件时会明说并按发行版本启动，而不是崩。
- 模块归位：`AssetViewer.lua` → `dev/asset_viewer.lua`，`debug_utils.lua` → `dev/debug_panel.lua`，`scenes/asset_viewer.lua` → `dev/scene_asset_viewer.lua`；`main.lua` 改用 `DevGate.require()`，返回值可能是 `nil`，所有挂载点（绘制钩子、鼠标守卫、Shots 的 update/draw）都按"有没有"处理。
- 删死代码：`creative_menu` 场景没有任何地方 `switchTo` 过，`CreativeMenu.lua`(122) + `scenes/creative.lua` 一起删除（创造模式实际走的是 AssetViewer 素材库 + `world/creative_tools`，那部分保留）。
- 顺手清掉 `map.lua` 的一处跨界依赖：`Map.draw` 里每帧 `require("debug_utils")` 但拿到的 `Debug` 从未被使用，连同文件头的 `local Debug` 一起删掉——世界层不再认识调试面板。
- F3（调试面板）/ F4（创造模式）只在开发状态存在；发行版本按了没反应，也不会加载对应模块。
- 新增 `tools/package_release.ps1`：拷到临时目录时按排除清单过滤（`dev/`、`tools/`、`build/`、`Project_Code_Dump.txt`、`REFACTOR_PLAN.md`、`context.py`、`*.zip/.love/.exe/.bak/.new`），**打包前先断言 `dev/` 没混进去、`core/dev_gate.lua` 在**，然后压成 `.love`；`-Exe` 时再按 `E:\Programs\LOVE\build.bat` 的老办法拼成独立 exe。
- 验证：冒烟 32/32（新增 `dev gate`：源码目录下必须是开、手动关掉后 `require` 必须返回 nil、缺文件时不允许打开开关、恢复后可用）；`--shots` 20 张照常出；发行包 165 个条目、`dev/` 条目 0、`scenes/asset_viewer*` 0；`.love` 直接跑起来 `MainWindowTitle == "My RPG Game"`，stderr 空。

### 2026-12-14：P6 第一步（任务链与文本外置）

台词早在 `data/story.json` 里，但**流程本身**还散在代码里：`ui/shop/dialogue.lua` 写死 step 0/1/2/3、按钮文案、奖励物品 id、BOSS 坐标；`systems/combat.lua` 打死 BOSS 时自己拼一段任务日志文案，而且**没有把 step 推到 2**；`game.lua` 靠 `questStatus` 决定补生成 BOSS。

后果是**任务其实交不掉**：打完 BOSS，对话框还停在「任务进行中」，没有「交付任务」按钮。

- 新增 `data/quests.json`：一个任务的完整描述——`stepVar`、`steps`（0/1/2/3 四个状态的数值）、`titleKey`、`descKeys`、`greetKeys`（按 step 取商人台词）、`buttonKeys`、`toastKeys`、`accept`（推进到哪步 + BOSS 坐标）、`onKill`、`turnIn`（推进到哪步 + 奖励清单）。
- 新增 `systems/quests.lua`：规则层。`state(id)`（notStarted/active/killed/done 由 step 推出来）、`canAccept/canTurnIn`、`greetText`、`buttonText`、`accept`（返回 `{spawnBoss={x,y}}` 让调用方去生成）、`onBossKilled`、`turnIn`（返回 `{{id,count}}` 让调用方去发物品）。规则层不认识 monster / inventory。
- `ui/shop/dialogue.lua`：不再判断 step 数字，只问 `canAccept/canTurnIn`，点完用返回的坐标生成 BOSS、用返回的清单发奖励，并用飘字提示（文案来自 `system.quest_accept` / `system.quest_complete`）。
- `systems/combat.lua`：BOSS 死亡只调 `Quests.onBossKilled`，删掉那段写死的任务日志文案——**顺手修掉 step 不推进的 bug**。
- `game.lua`：补生成 BOSS 改按 `Quests.isActive` + `Quests.bossSpawn`；NPC 交互提示用 `Merchant.displayName`。
- `ui/hud/quest_guide.lua`：箭头只认 `Quests.isActive("kill_boss")`。
- 文本继续留在 `data/story.json`，新增 `ui.quest.accept/turnin`（按钮）与 `gameover.*`（死亡画面四句：标题/轮回次数格式/旁白/重生按钮）。`gameover.lua` 全部改为按 key 取，带字面量兜底。
- `data/shop.json` 结构升级为 `{ npc, items }`：NPC 的名字（`nameKey` → `merchant.name`，显示为「流浪商人」）、挂哪个任务、相对玩家的摆放偏移都数据化；`merchant.lua` 只负责装配与显示名解析（`Merchant.displayName`，每次绘制时取文本，避免 StoryManager 加载顺序问题）。
- 冒烟 32 → 34：`quest chain`（初始未接 → 接（拿到 BOSS 坐标）→ 击杀后 step 必须变 2 且可交付 → 交付拿到 `[{id=20}]` → 状态 done 且台词切到 done，全程校验任务日志文案来自 story.json）、`shop quest click`（按对话页按钮矩形的真实坐标点击，必须真的接上任务）。

### 2026-12-14：版本号与远程仓库（P7）

重构完成后进入版本化：把 `ver0.2.0` 作为第一个「重构版」里程碑，接回 GitHub。

- 版本号唯一来源 `VERSION`（内容 `0.2.0`）+ `core/version.lua`（`Version.string` / `Version.display`）。标题界面右下角不再写死 `v0.1.4`，启动日志打印 `[版本] v0.2.0`。
- `tools/package_release.ps1` 读 `VERSION` 命名产物：`firstgame_ver0.2.0.love` / `firstgame_ver0.2.0.exe`，沿用 `ver0.1.1` 那套习惯。
- `README.md`：怎么跑（`love.exe` / 冒烟 / 截图）、操作键位、目录结构、验证清单、打包方式、版本习惯。
- 远程：`origin = https://github.com/c-over/Learning-Love2D-and-git`。直连 TLS 被重置，仓库级 `http.proxy=127.0.0.1:7890`（只作用于本仓库，不动全局）；凭据由 Git Credential Manager 存入 Windows（`git:https://github.com`）。
- 分支策略：本地历史是全新一条根（`5414e58` 起 17 次提交），与远端 `main`（2025-08 ~ 2025-12 的 54 次提交）无关。为避免覆盖旧历史，新版本推到 **`refactor`** 分支，远端 `main` 原样保留；本地 `master` 改名 `refactor` 并跟踪 `origin/refactor`。annotated tag `ver0.2.0` 同步推送。
- 后续若要合并：要么在 GitHub 上把默认分支切到 `refactor`，要么用 PR 把 `refactor` 合进 `main`（历史无关，需要允许 unrelated histories，等于放弃旧 54 次提交的线性历史）。

### 2026-12-14：把「创造模式」从游戏里摘出去，变成资产管理器的地图编辑页（P8）

原来的创造模式是「游戏内按 F4 变成地图编辑器」：`CreativeManager`（素材库 + 快捷栏 + 蓝图导出）、`world/creative_tools.lua`（画笔/橡皮/吸管/框选）、`game.lua` 的 update/draw/key 三处分支、`HUD.hotbar` 的素材快捷栏、`core/app` 的 `flags.creative`。问题不只是挡在玩家面前：素材页点一下就 `switchTo("game")` 落回游戏，工具状态散在三个模块里，`asset_viewer.lua` 还直接读写全局 `CreativeManager`（运行时其实是 nil，点素材必崩）。

- 新增 `dev/map_editor.lua`：完整的地图画布，自己持有画笔/框选/镜头/导出。`gridAt/screenOf` 做像素↔格子换算，`normalizeTileName` 把素材页里的切片名（`sand_C`/`grass_TL`/`sand_set`）归一成可画的地形类型，非地形切片（桥梁等）拒绝成为画笔。导出蓝图 `buildBlueprint` 只产出文本（便于测试），`exportRegion` 负责写 `blueprints/xx.lua` + 复制剪贴板。
- `dev/asset_viewer.lua` 新增「地图编辑」页（侧栏第 4 项）：画布画在世界地图上（`translate(originX,0)` + `Map.draw(camX,camY)`），带格子网、悬停光标、框选高亮、顶栏（画笔/格子/框选大小）；「地图素材」页左键点切片 = 换画笔并自动跳回编辑页，不再切场景。
- `game.lua`：删掉创造分支（update 只留 `Mining.update`，draw 只留 `Mining.draw`，keypressed 去掉 Tab/E→资产库、Ctrl+C→蓝图、ESC 清残留），`game.lua` 不再 require `Floats`/`CreativeManager`。
- `ui/hud/hotbar.lua`：删掉 `drawCreativeSlot`/素材快捷栏分支，只保留物品栏 + 主副手。
- `core/app.lua`：`flags` 只剩 `debug`，删 `isCreative/toggleCreative`。
- `main.lua`：删 `CreativeManager.init()`；F4 改为「打开资产管理器并落在地图编辑页」（仍受 `DevGate` 保护）。
- 删除 `CreativeManager.lua` 与 `world/creative_tools.lua`（`git rm`），创造模式的代码面从 3 个模块收敛到 1 个 dev 模块。
- 冒烟：`creative hud` / `creative paint` 两条换成 `asset viewer map mode`（点侧栏第 4 项必须真的切到 map 页并跑帧绘制）与 `map editor tools`（切片归一、左键画 sand、中键吸管、右键擦成水、框选坐标归一、蓝图文本含原点与 `"sand"`、文件真的落到 `blueprints/`），仍是 35 项全过。
- 截图：`--shots` 增加 `12_asset_tiles.png` / `12b_map_editor.png`（共 20 张），肉眼确认顶栏排字不再互相压、格子网可见、框选与光标位置正确。

### 2026-12-14：地图传送魔法（P9）

目标是给玩家一个「回得去」的能力，同时把调试面板里那个只对开发者有用的传送页并进来。三种入口（`M` 键、技能页的传送术、使用锚点水晶放锚点）走同一套判定，规则全在 `systems/`，界面只负责画和收点击。

- `data/magic.json` 加 `"6"` 传送术（`type:"teleport"`、`mp:15`、`level:2`、`menuUsable`、图标 1080）。`MagicManager` 新增 `get(id)`，`cast` 遇到 teleport 不直接施放，回一句「请在地图上选择落点」——传送必须带坐标，交给界面决定。
- `data/items.json` 加 `"21"` 锚点水晶（`category:"tool"`、`usable/posable`、`onUse:"placeAnchor"`）；`data/recipes.json` 加配方：木材 ×4 + 石头 ×3。背包子标签随之多一个「工具」。
- `data/story.json` 加 `ui.map.*` 一组文案（标题、锚点计数、提示、失败原因、传送成功），地图界面不写死中文。
- 新增 `systems/exploration.lua`：以 8×8 格（约 256px）为一块记录「去过」。`Config.data.visited` 存 `"cx,cy"` 字符串；`markCell/markPixel/revealAround` 三个写入点，`isTileVisited` 供地图查询。存档因此从 v2 升到 v3（多 `visited`、`anchors`）。
- 新增 `systems/teleport.lua`：容量规则集中在 `BASE_ANCHORS=1`、`LEVEL_PER_ANCHOR=3`、`MAX_ANCHORS=8`（1 级 1 个、4 级 2 个、封顶 8）；`canPlace` 满了会说「升到 N 级可再解锁一个」；`teleportTo` 的顺序是 判蓝 → `Core.findSpawnPoint` 找安全格 → 扣蓝 → 移动 → 揭开周围 → 存盘。出生点第一次进图就写进 `Config.setRespawn`，从此 `spawn()` 有值。
- 新增 `ui/world_map.lua` + `scenes/map.lua`：面板 `{44,56,712,500}`，内区留出顶栏（锚点 n/N、MP）与底部提示；缩放档 4/6/8/12/16 默认 8px/格，8 格网格线让雾按块显示；标记只画出生点（绿菱）、锚点（青水晶 + 编号）、玩家（白圈）。`resolveClick` 把「点锚点 / 点出生点 / 调试任意点 / 没去过」的优先级收在一处，`mousepressed` 只做转发；右键拖拽平移、滚轮以视口中心缩放、`M`/`ESC` 关闭。为了让冒烟能验，暴露 `screenOfTile`。
- `game.lua` 的 `m` 键改为 `App.switchTo("map")`；`ui/pause/skill.lua` 里 `type=="teleport"` 的条目点击直接开地图，右侧显示青色「打开地图」；`systems/item_effects.lua` 注册 `placeAnchor`（走 `Teleport.placeAnchor`，坐标从目标物取）。
- `dev/debug_panel.lua` 删掉第三页「传送」（按钮表、按建筑跳转、`Debug.teleportToBoss` 一并移除），只留「功能」「剧情」两页；注释写明传送已并入 M 地图，调试模式下地图全图可见且点击不扣蓝。
- 验证：冒烟 40/40（新增 `teleport anchors`、`teleport mp`、`exploration fog`、`world map teleport`，`save schema` 补 anchors/visited 断言）；截图加 `13_map_teleport.png` / `13b_map_debug.png`（共 22 张）。调优过程：雾最初只露出一小块，`revealAround` 半径 1→2、截图脚本沿路 `markPixel` 模拟走过；调试页截图被调试面板挡住，setup 里关掉 `showUI`；默认缩放 6→8 才看得清锚点与出生点。

### 2026-12-14：特效编排层 + 传送/战斗表现（P10）

原来的特效是「一个事件换一张贴图动画」：`EffectManager.spawn(name)` 直接播 `data/effects.json` 里那段动画，砍一刀就是一段白色星芒，火球就是一朵蘑菇云，传送则什么都没有。素材表里其实还有大量没用过的动画（旋涡、环、火星、烟、地面冲击盘）。

- 新增 `data/effects.json` 的 15 段帧窗口（`vortex`/`ring_burst`/`sparkle`/`flash_star`/`smoke_cloud`/`ground_ring`/`ember`/`slash_wide`/`fire_blast`/`impact_burst`/`claw`…），全部是逐行核对过素材表后挑的，不新画图。
- 新增 `ui/fx.lua` + `data/fx.json`：一次动作 = 多张带延迟的贴图动画（可缩放/位移/角度/颜色/透明度）+ 程序化粒子（点/火星，带重力与拖拽）+ 整屏闪光 + 一次性音效。没有编排的名字自动退回老的单张动画，所以数据可以逐步升级。
- 传送：出/入两端各一套编排（旋涡 + 光环 + 亮点 + 青闪），锚点放置也有小一圈的青色光环；规则层 `systems/teleport.lua` 只加两个钩子 `onTeleport/onPlaceAnchor`，接线在 `main.lua`，规则本身不认识特效。
- 战斗：普攻 = 新月刀光 + 冲击 + 火星，暴击 = 加大刀光 + 星芒 + 光环 + 更亮的整屏闪；火球 = 火团 + 火星 + 烟 + 地焰；终极爆裂保留蘑菇云但缩小并加地面冲击盘；敌方物理攻击、爪击、毒/治疗各有编排。
- 层序：世界特效画在实体之上、HUD 之下；战斗特效画在面板之上（面板那层黑罩会压暗底下的东西）；整屏闪光走全局 draw hook，压在所有 UI 之上。
- 调参踩的坑：编排里的 `scale` 必须按「64px 格子的倍率」解释，不能再乘调用方传的 `2`（那是旧接口的语义），否则整套编排被放大两倍糊成一团白；素材里的「烟」其实是一缕轻烟（加色模式下变成白色弧线），换成蘑菇烟才像烟；刀光素材本体偏左下，需要固定偏移，随机旋转会让弧线飞到目标外面。
- 验证：冒烟 41/41（新增 `fx presets`：fx.json 能读、一次编排会排进贴图+粒子+闪光、旧名字能退回、传送/放锚点的钩子各触发一次）；截图加 `14_teleport_fx` / `14b_battle_slash` / `14c_battle_fireball`（共 25 张）。

### 2026-12-14：世界内容层（村庄/木桥/天然水晶 + 锚点落在世界里）（P11）

这一轮要解决的是「世界太空」和「锚点只是个数字」两件事，顺手修了沙地的老 bug。

- 新增 `world/props.lua`：村庄、木桥、天然水晶三种 prop，按 96 格扇区 + 种子生成（`ensureAround` 以玩家为中心补 2 圈、超过 3 圈回收，回收时连扇区标记一起清掉，走回来按同种子重建）。
  村庄 = 11×11 整平 + 外圈土路 + 十字街 + 上下各两栋房子 + 中心天然水晶 + 零星花；房子变体用扇区 rng 选，回收重建后外观不跳。
  木桥 = 扇区里采 40 个点量水宽（横/纵），只接受「两端都是岸、跨度 ≤30」的水道，按最短优先架；桥面/护栏/栏杆柱用矩形画（`tiles.png` 那块木板瓦片中间有透明缝，会把水漏出来）。
- 新增 `world/crystal.lua`：没有现成素材，用多边形现画水晶（阴影 + 加色外发光 + 六点多面体 + 明暗面 + 内部高光 + 3 颗碎光），锚点（偏青蓝）和天然水晶（偏青绿）共用。
- 新增 `world/anchors.lua`：把 `Config.data.anchors` 当格子左上角用（`floor(x/32)`，兼容老存档的像素坐标），画在格子中心，碰撞盒 14×18。
- `map.lua`：新增 `groundTypeAt`（按 moisture 噪声判沙/草）、`drawTile`（直接画一块瓦片）、`road` 换成 `{6,1}` 土路、`plank` 新瓦片；`getTile` 在 detail 之后插入一条噪声窄带当道路。
- `systems/mining.lua`：挖穿后按 `groundTypeAt` 恢复原本地面 —— 沙地 bug（底部变草地）的根因修复。
- `systems/teleport.lua`：`placeAnchor` 不再把水晶放在玩家脚下，新增 `anchorCell`（面朝方向优先、再左右后、必要时扩一圈，必须非实心且不与玩家重叠）；`teleportTo` 落点仍走 `findSpawnPoint`。
- `core.lua`：`isSolidTile` 依次查地形 → 房屋/水晶 → 玩家锚点（怪物生成、传送落点都靠它）；`isPositionSafe` 里房屋整格阻挡、桥面水格豁免、锚点小盒判定。
- `game.lua`：每帧 `Props.ensureAround` + `Crystal.update`，绘制顺序 `Map → 桥面 → 房屋 → 玩家/怪物 → 水晶/锚点 → 特效 → HUD`；靠近天然水晶提示「按 Z 使用传送水晶（不耗魔力）」，`Z` 传到另一座（落点用 `Props.landingNear` 找水晶旁边能站人的格子）。
- `ui/world_map.lua`：地图上画房屋（棕色方块）和天然水晶（青绿菱形），同样受「只显示去过区域」约束。
- 验证：冒烟 45/45（新增 `props generation`（同扇区重建一致、水晶有碰撞格）、`anchor collision`（让出一格/不压玩家/挡人）、`sand ground restored`、`crystal free teleport`）；截图加 `15_village` / `15b_bridge` / `16_anchor_world`（共 28 张）。截图脚本顺手修了「13b 打开调试后红框漏到后面所有截图」的老问题（`gotoEntry` 默认关调试）。

### 2026-12-14：角色与怪物的贴图/动画，房屋压回网格（P12）

这一轮解决「小人太小、碰撞箱对不上、怪和 NPC 是色块、房子没对齐网格」四件事，素材统一到一套。

- 素材：NinjaAdventure Asset Pack（Pixel-Boy，CC0，可商用可改），16×16 帧。主角 `Boy`（walk + idle）、NPC `Villager`（walk）、怪 `Beast`（哥布林）/ `Eye`（蝙蝠）、Boss `DemonCyclop`（魔王）；史莱姆沿用原来的 8 帧贴图，一起并进新动画系统。
- 新增 `world/anim.lua`：一套「贴图 → 动画」的最小实现。`def` 描述帧尺寸/缩放/方向排布（行或列）/每个状态的帧序列/fps/帧内锚点；`draw` 传的是**脚底中心**，所以换贴图、换缩放都不用改调用方。取代 `PlayerAnimation.lua`（已删除）。
- 主角：32px 小人 → 48px（16px 帧 ×3），碰撞盒由 16×20 改成脚下的 20×14，贴图从脚底往上长，视觉和手感终于对得上；挖掘时左右轻抖一下当挥砍。
- NPC：商人从黄色矩形 → 村民行走图（×3），带脚下影子 + 待机轻微浮动。
- 怪物：`data/monsters.json` 新增 `visual` 段（贴图/帧/缩放/方向/帧序列/碰撞盒）；每只怪各自持有动画实例（同类型不会同步踏步），朝向跟速度走，会飞的（蝙蝠）带上下浮动；Boss 换成 50×50 帧 ×2 的独眼魔王。
- 房屋对齐：`addHouse` 的底部中点从「第一格的中心」改成「3 格块中心」（`gx*32+48`），整栋房子不再左偏半格。
- 房屋/水晶碰撞：不再整格阻挡，改成每个 prop 自带像素碰撞盒（房子 = 贴图矩形，水晶 = 中间 14×18 小盒），`core.isPositionSafe` 先查 `Props.isBlocked`；整格标记只留给「别在这里刷怪 / 别把传送落点选进来」。
- 调试：`App.flags.grid` 打开后世界层画 32px 网格线，核对房屋/道路是否压格。
- 验证：冒烟 48/48（`monster data` 改成检查三种怪的贴图动画；新增 `house grid align`、`house pixel collision`、`actor sprites`）；截图加 `17_actors` / `18_house_grid`（共 30 张）。

### 遗留（下一步）

1. 滚动条/右键菜单/拖拽的命中区（`checkScrollbarPress` 用了 ±10px 的宽容边）只有单元级验证，手感仍需人工过一次。
2. 世界层还剩 `map.lua`（地形生成 190 行 + 绘制 90 行混在一个文件）、`core.lua`（旧工具函数堆）、`pickup.lua` 没盘过。
3. 任务链目前只有一条 `kill_boss`；`Player.data.questStatus` 作为旧字段仍在写（`accept/onKill/turnIn` 会同步它），等确认没有别的读点后可以删。
4. 剩余散落的 UI 文案（标题按钮、暂停菜单页签、设置项）还没外置——这批属于「界面字符串」，建议单独一步做 `data/ui_text.json`，与剧情文本分开。
5. 下一步 P6 继续：把剧情触发从「商店对话」扩成多步（例如进村对话 → 途中事件 → 结局分支），并为每条任务加 `trigger` 描述。发行包的人工手感回归仍未做。










## 四、下一轮：删除回合制战斗（P13）

用户已确认要砍掉回合制战斗，把游戏往「走位 + 动作」方向做。这一轮只做准备，不动手删。
删之前先按下面的清单过一遍，避免把探索/商店/任务链一起拆坏。

**要删**
- `battle.lua`（战斗状态机）、`scenes/battle.lua`、`ui/battle_panel.lua`、`systems/combat.lua`
- `data/magic.json` 里只服务战斗的条目（伤害/消耗/目标），传送魔法必须留下
- `data/monsters.json` 的 `attack` / `debuffAttack` / `escapeChance` / `reward.exp` 等战斗数值（探索用不到；`reward` 里的掉落要保留/迁移）
- `game.lua` 的 `Battle.enterBattle` 接触触发与 `require("battle")`
- `main.lua` / `core/app.lua` 的 `battle` 场景注册
- `dev/selftest.lua`：`battle` 场景用例、`combat rules`、`battle playthrough`、`battle item use`，以及 `fx presets` 里的战斗编排断言
- `dev/shots.lua`：`10_battle`、`10b_battle_attack`、`14b_battle_slash`、`14c_battle_fireball`
- `ItemManager` / `systems/item_effects.lua` 里只对战斗生效的效果（加攻/减伤/复活之类，逐个确认）
- `data/story.json` 的 boss 任务链（`boss_quest_step`）：改写成「到达/交互」触发，或先留着但去掉战斗前置

**要补（否则怪就只是装饰）**
- 碰到怪不再进战斗 → 先做最小反馈：扣血 + 击退 + 飘字，**别让玩家一头撞进虚无**
- 攻击键：左键现在被挖掘占用，建议「左键挖矿 / J 或空格 朝面向攻击」；判定用前向矩形或小扇形，几何量从 `Anim` 的帧尺寸推
- 怪的 AI 现在只有 idle/chase 两态，删战斗后要补「贴脸之后做什么」：攻击间隔、受击闪白、死亡掉落
- HUD / 快捷栏里的战斗技能要清，`data/magic.json` 明确区分「探索魔法」和「战斗魔法」

**已知风险**
- `ui/battle_panel.lua` 读的是 `enemy.quads/animConfig`，而本轮怪物已改成 `anim`，战斗界面现在只有色块占位 —— 反正下一轮就删，**不要再去适配它**
- 存档里的 `deathCount` / `questStatus` 与战斗相关，删之前确认兼容（必要时 `Save.VERSION` +1 并写迁移）
