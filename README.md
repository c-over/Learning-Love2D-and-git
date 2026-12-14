# My RPG Game（LÖVE 2D）

一个用 LÖVE 11.5 写的 2D 角色扮演 + 生存建造小游戏：程序化生成的无限地图、砍树挖矿、
商店交易、回合制战斗、任务链。

当前版本：**v0.5.0**（版本号写在根目录 `VERSION` 文件里，标题界面与启动日志都读它）

## 运行

需要 LÖVE 11.5（本机路径 `E:\Programs\LOVE`）。

```powershell
# 正常游玩
& "E:\Programs\LOVE\love.exe" "D:\92507\Documents\LOVE programs\firstgame2"

# 带控制台（看 print / 报错）
& "E:\Programs\LOVE\lovec.exe" "D:\92507\Documents\LOVE programs\firstgame2" --dev
```

存档在 `%APPDATA%\LOVE\firstgame2\save.json`（同目录有 `save.json.bak`）。

## 操作

| 按键 | 作用 |
| --- | --- |
| WASD / 方向键 | 移动（Shift 加速） |
| 鼠标左键 | 挖矿 / 砍树（按住） |
| Z | 与商人交谈 / 使用传送水晶（靠近时） |
| E / Tab | 背包（暂停菜单） |
| Esc | 暂停菜单 |
| M | 世界地图 / 传送（只显示去过的区域） |
| F3 | 调试面板（开发状态才有效；地图里可传送到任意位置） |
| F4 | 打开资产管理器（开发状态才有效，落在「地图编辑」页） |

## 目录结构

```
main.lua              组合根：装配场景与系统，只做转发
core/                 引擎层：app（场景/输入）、assets、scene、dev_gate、version
ui/                   界面层：coords（虚拟 800×600）、widgets、grid、world_map、fx（特效编排）、hud/、pause/、shop/
scenes/               场景适配器：title / game / battle / shop / settings / gameover / map
world/                camera、anim（贴图帧动画）、props（村庄/木桥/天然水晶）、anchors（玩家锚点）、crystal（水晶绘制）
systems/              combat(规则)、mining、save、quests、item_effects、exploration、teleport
data/                 内容数据：items / recipes / magic / story / shop / monsters / structures / quests / effects / fx
dev/                  开发工具（调试面板、素材查看器、地图编辑、冒烟测试、截图），不进发行包
tools/                package_release.ps1 打包脚本
```

设计原则：规则层不依赖界面，内容尽量放 `data/*.json`，界面只做「取数据 + 摆位置 + 收输入」。

## 开发与验证

```powershell
# 冒烟测试：逐个场景跑帧，输出 [OK]/[FAIL]，不写真实存档
& "E:\Programs\LOVE\lovec.exe" "<项目>" --smoke

# 截图：30 张 PNG 落到 %APPDATA%\LOVE\firstgame2\shots\
& "E:\Programs\LOVE\lovec.exe" "<项目>" --shots
```

`dev/` 里的工具只在「源码目录运行」时可用；打包后的 `.love` / exe 里没有这些文件，
`core/dev_gate.lua` 会自动关掉它们（按 F3/F4 不会有反应）。

## 世界内容

地形之外还有一层「大件」，和地形一样按扇区 + 种子无限生成，走到哪补到哪，走远回收：

- **村庄**（11×11 格）：整平 + 外圈土路 + 十字街 + 上下各两栋房子（`assets/Objects/House.png` 里两栋，按包围盒切），
  中心一座**天然传送水晶**。水晶不耗魔力，站上去按 `Z` 传到「最近的另一座天然水晶」（列表里只有它自己就回出生点）。
- **木桥**：在扇区里采样水宽，挑一条最短、两端真的是岸的水道架桥（桥面 + 护栏 + 栏杆柱全部画出来），
  桥面下仍是水格，靠 `Props.isOnBridge` 豁免碰撞，所以能走上去。
- **道路**：`map.lua` 里一条细噪声窄带（宽 1–2 格）铺土路，沙漠草原都有，无限延伸；村庄和桥两端也会铺路连上去。
- **玩家锚点**：`Z` 放的水晶现在真的在世界里——朝面向让出一格、对齐格子、占一小块碰撞盒（14×18），
  不占整格所以贴边走不卡；房屋和天然水晶也走像素碰撞盒（房子 = 贴图矩形，水晶 = 中间小盒），不再整格阻挡。

挖穿树石后恢复成这一格**原本的地面**（`Map.groundTypeAt`），沙地还是沙地，不会莫名其妙变草地。

## 特效

一次动作（砍一刀、放火球、传送落地）不是一个贴图，而是一小段编排：

- `data/effects.json`：贴图动画的帧窗口（哪张表、第几行第几列、几帧、多久、音效）；
- `data/fx.json`：编排。`sprites` 是带延迟的多张动画（可给缩放、位移、角度、颜色、透明度），
  `particles` 是程序化粒子（数量、扩散、速度、寿命、重力、点或火星），`flash` 是整屏闪光，`sound` 只放一次；
- `ui/fx.lua`：按编排在正确的时间点生成动画和粒子，粒子的速度/重力/淡出都在这里；
- 规则层（`systems/combat.lua`、`systems/teleport.lua`）只发名字和坐标。名字在 `fx.json` 里没有编排时，
  自动退回「单张动画」的老路径，所以可以一个个升级，不会一次性全坏。

`assets/effects.png` 与 `assets/effects_physical.png` 是主要素材表；新增动画时优先在这两张里挑帧窗口，
再在 `fx.json` 里组合，不用为每个技能单独画图。

## 角色与素材

所有会动的角色（主角、NPC、怪、Boss）走同一套 `world/anim.lua`：`def` 里写帧尺寸、缩放、
方向排布（行或列）、每个状态用哪几帧、fps、帧内锚点；`Anim.draw(anim, x, y)` 传的是**脚底中心**，
所以换贴图、换缩放都不用改绘制代码。

- 主角 / 商人 / 哥布林 / 蝙蝠 / 魔王来自 **NinjaAdventure Asset Pack**（作者 Pixel-Boy，CC0 公共领域，
  可商用可改），16×16 帧；主角按 3 倍绘制（约 48px，一格半高），碰撞盒只有脚下的 20×14。
- 史莱姆沿用 `assets/monsters/slime.png`（8 帧）。
- 房屋 / 木桥 / 树木来自 Sprout Lands 与项目自带的 `tiles.png`。

`App.flags.grid = true` 会在世界层叠一层 32px 网格，用来核对房屋、道路有没有压在格子上。

## 打包

```powershell
# 出 build\firstgame_ver0.5.0.love
pwsh -File tools/package_release.ps1
# 再拼一个独立 exe
pwsh -File tools/package_release.ps1 -Exe
```

脚本会先断言包内没有 `dev/`、有 `core/dev_gate.lua`，然后才压缩。

## 版本习惯

- 版本号只在 `VERSION` 里改一处；
- 里程碑提交用 `verX.Y.Z ...` 开头，并打同名 tag（例如 `ver0.2.0`）；
- 发行产物命名 `firstgame_verX.Y.Z.love/.exe`。
