# ViceHarvest 营地

GTA VI 的「打猎 → 烹饪 → 进食」mod，基于 **ViceHook** 的 Lua mod（不需要 ViceMenu，也不需要 VISE）。

- 地图上选动物区域 → 放路标 → 自己找过去
- 靠近打死的动物出现「处理猎物」按钮 → 尸体变成食材（按物种/体型给 1~3 星）
- 支起营地（露营炉、火堆、柴堆）→ 在营地旁烹饪 → 吃下 → 回血 / 回体力 / 充专注

当前是 **0.1.0 最小闭环**，用来在游戏里验证流程。

## 安装

1. 装好 ViceHook（`ViceHook.dll` + `ViceLua.asi`，或装了 ViceMenu 也行）。
2. 把 `mod/` 整个复制到 `mods\scripts\viceharvest\`，即：
   ```
   mods\scripts\viceharvest\main.lua
   mods\scripts\viceharvest\data.lua
   mods\scripts\viceharvest\logic.lua
   mods\scripts\viceharvest\manifest.ini
   ```
3. 进游戏（或菜单里 Reload Lua mods）。`ViceHook.log` 里应有这个 mod 加载的记录。

## 使用

- **Ctrl+Shift+Z**（默认，可在「设置」页或 `viceharvest-setup.exe` 里换成别的；装了 ViceMenu 的话 Lua mods > ViceHarvest 里也有入口）打开「ViceHarvest 营地」窗口：
  - **动物区域**：选一个生态区，点「在地图上标记」→ 地图上放一个路标（只放路标，不会传送）
  - **行囊**：包里的食材和做好的菜（容量 = 背包上限）
  - **灶台**：选「烧烤架」或「锅」，点「在面前摆一个」→ 它就立在那儿（位置会记住，重进游戏还在）
  - **营地**：支起/拆掉营地（火堆 + 露营炉 + 柴堆）
  - **发现**：见过的动物（物种、数量、离你多远），可一键清空
  - **日志**：看最近的记录（同一份内容也在 `mod.log` 和 `ViceHook.log` 里）
  - **设置**：呼出快捷键、扫描半径、地图动物点、HUD 状态、写 mod.log、爆头加品质、挎包与容量，以及「恢复默认」
  - **诊断**：排查用——把「拾取/携带/物品交互」的状态记进日志，开关可逐项关掉
  - **动物**：选一种动物，回车就在面前生成一只（练习/测试用）
- 走近**打死的动物**（12 米内）会出现游戏原生提示「处理猎物（鹿肉）」→ 按提示键收取，食材进背包。
- **烹饪**：站在**灶台**旁、背包里有食材时，出现提示「烤（鹿肉）」/「煮（鹿肉）」→ 按提示键：
  手里会拿起厨具（锅铲 / 汤勺），播放烧烤或煮的动画，几秒后**灶台旁出现做好的菜**（一个道具）。
- **进食**：靠近做好的菜 → 提示「吃 烤鹿肉」→ 按提示键：菜拿在手上，播放进食动画，给回血 / 体力 / 专注（按食材品质放大）。
- **挎包（实物）**：包是一个真的道具，不是界面上的数字。
  - 平时背在身上；走到车边按提示键可以**放进车的后备箱**，它会跟着车走（车开走包也走）
  - 到了地方按提示键「从后备箱拿包」把它取回来背上
  - **食材就装在这个包里**：包不在你身边（还在车里/掉在别处）就收不了猎物、也烤不了
  - 容量由设置决定（默认 8 份），装满了就收不了更多猎物
- 左上角显示当前目标、附近见过的动物和背包容量。

### 灶台与效果

| 灶台 | 模型 | 动词 | 厨具 | 做出来的东西 | 效果（★1 基准） |
|---|---|---|---|---|---|
| 烧烤架 | `prop_am_charcoal_bbq_fireking_01a` | 烤 | 锅铲 | 盘子里的菜 | 回血 30、回体力 25 |
| 锅 | `prop_am_pot_01a` | 煮 | 汤勺 | 碗 | 回血 25、专注 30 |

做出来的东西按用掉的食材品质放大：★1 ×1.0、★2 ×1.4、★3 ×1.8。

### 调试接口（测试流程用）

别的 mod 或 ViceHook 控制台可以发事件 `viceharvest.dev`：

```json
{ "cmd": "mark", "index": 1 }                        -- 选区域并放路标
{ "cmd": "spawn", "model": "crm_deer_whitetailed_m_00" }  -- 面前生成一只动物
{ "cmd": "camp" }                                    -- 支起营地
{ "cmd": "cook", "index": 1 }                        -- 做第 1 个配方
{ "cmd": "eat", "index": 1 }                         -- 吃第 1 道菜
```

控制台里大致是 `vh.emit("viceharvest.dev", {cmd="spawn", model="crm_deer_whitetailed_m_00"})` 这样的写法（以 ViceHook 控制台为准）。

## 设置（config.ini）

「设置」页改的东西存在 `mods\scripts\viceharvest\config.ini`（`vh.config`），改完立即生效：

| 项 | 默认 | 说明 |
|---|---|---|
| `[keys] window` | `ctrl+shift+z` | 呼出窗口的快捷键。可写 `ctrl+shift+z`、`ctrl+shift+h`、`ctrl+alt+z`、`f12`、`f13` 等组合（修饰键 `ctrl` / `shift` / `alt` + 一个键名） |
| `[bag] visible` | `1` | 背着挎包（游戏自带模型，挂在背上；关掉后包就落在地上） |
| `[bag] capacity` | `8` | 背包容量（4 / 8 / 16 / 32 份食材与菜） |
| `[scan] radius` | `120` | 动物扫描半径（60 / 120 / 200 米） |
| `[map] animal_points` | `1` | 地图上给每个见过的物种放一个橙点 |
| `[hud] status` | `1` | 左上角状态文字 |
| `[log] file` | `1` | 写 `mod.log`（`ViceHook.log` 和游戏内日志页照旧） |
| `[quality] headshot` | `0` | 爆头把品质提一档；用的 native 没在游戏里核实过，默认关 |

删掉 `config.ini` 或点「恢复默认设置」就回到默认值。

## 关于「背包」

现在食材和菜存在 **mod 自己的存档**（`store.json`），只在我们的窗口里看得见；**游戏暂停菜单里那个背包（武器 / 衣服 / 道具）还是空的**，
我们还没把物品克隆进游戏的物品库（那条路有坑：克隆物品只本次会话有效，而且 mod 没法把物品从玩家背包里拿掉）。

要真进游戏背包，可行的做法是只把「做好的菜」做成游戏物品（克隆自游戏的食物物品），玩家在营地里用掉它 —— 游戏消耗它并播它自己的进食动画，
我们监听这个交互再按品质给 buff。这部分还没做。

## 升级

- **Windows 设置与升级工具 `viceharvest-setup.exe`**（从 Releases 下，单个 exe，直接双击，没有命令行窗口）：
  - 选 mods 文件夹（自动探测 `%LOCALAPPDATA%` 下常见加载器的 mods，也可以浏览）
  - 改所有设置（写 `config.ini`，和游戏内「设置」页是同一个文件）
  - **检查更新 / 升级 ViceHarvest**（从 GitHub Releases 下载 zip 覆盖 mod 文件，保留 `store.json` / `config.ini` / `mod.log`）
  - **升级 ViceHook 运行环境**（`ViceHook.dll` + `ViceLua.asi`，没有菜单时补 `ViceMenu.asi`；旧文件备份到 `ViceHook-backup-*`）
- **游戏里**（装了 ViceMenu）：ViceMenu > **Mods** > **ViceHarvest** > **检查新版本**。`manifest.ini` 里写了 `repo = mpegavi/ViceHarvest`。
- **手动**：从 Releases 下 `viceharvest-<版本>.zip`，解压到加载器的 `mods` 文件夹（或用 ViceHook 的 `install.bat -Mod <zip>`）。

工具源码在 `launcher/`（Rust + egui/eframe）。在 Windows 上自己编译：

```
cargo build --release --manifest-path launcher/Cargo.toml
```

产物是 `launcher/target/release/viceharvest-setup.exe`。

## 发布（维护者）

```
sh tools/package.sh          # 跑测试，然后打包 dist/viceharvest-<版本>.zip
```

推一个 `v0.1.2` 这样的 tag（或在 Actions 里手动触发 workflow 并填 tag），GitHub Actions（`.github/workflows/release.yml`）会：
Ubuntu 跑 Lua 测试并打包 mod zip；Windows 编译 `viceharvest-setup.exe`；最后一起挂到 Release 上。

## 地图上的标记

全是 **mod 自己标的**（`vh.marker_add`），不碰游戏自己的标记；mod 关闭/重载就没了：

| 标记 | 样子 | 含义 |
|---|---|---|
| 区域路标 | 蓝色 waypoint | 你在「动物区域」页选的那块地 |
| 动物点 | 橙色 objective | **每个物种一个点**（不是每只动物一个），位置是最近一次看到它的地方 |

- 扫描范围 120 米（`[scan] radius` 可调），每 2 秒一次；同一个物种 40 米内算同一只，所以计数是"附近几只"
- 地图上**不显示物种名**：游戏的路标文字只认它自己的文字标签（`vh.marker_name` 传的是标签键），所以名字列在「发现」页和左上角 HUD（"附近见过：鹿肉 84 米"）

## 诊断（排查用）

「诊断」页把下面这些状态记进 `mod.log`（只记变化，不会刷屏）：

| 开关 | 记录什么 |
|---|---|
| 背包变化 | `vh.wardrobe(me)` 的差集：拾取后背包里多了哪个物品（hash + 数量）、少了哪个 |
| 附近物体 | 6 米内新出现的物体模型名、是否可携带（`GET_IS_CARRIABLE_ENTITY`）、携带状态、是否指向某具尸体（`GET_LOOTING_PICKUP_TARGET_ENTITY`） |
| 附近死动物 | 物种、能不能搬、携带状态、剥皮状态（`_IS_ANIMAL_SKINNED`）、死因（`GET_PED_CAUSE_OF_DEATH`） |
| 物品使用状态 | `GET_ITEM_INTERACTION_STATE` / `GET_ITEM_INTERACTION_ITEM_ID` / `IS_PED_RUNNING_TASK_ITEM_INTERACTION` 的变化（吃东西走这套） |
| 玩家携带状态 | 身上有没有东西、有没有可携带的包 |

## 日志

三处都有：

| 位置 | 内容 | 跨会话 |
|---|---|---|
| 游戏内「日志」页 | 最近 15 条，带时间（`HH:MM:SS`） | 否（本次运行） |
| `mods\scripts\viceharvest\mod.log` | `vh.log_file` 写的完整流水，带日期时间 | 是 |
| `mods\ViceHook.log` | `vh.log` 写的排查信息，和别的 mod 混在一起 | 是 |

记的事件：地图标记、收取食材（含品质）、不能吃的动物、支起/拆掉营地、材料不够、没有营地、开始烹饪、做好、吃下（附回血/体力/专注数值）、动画没播成、道具挂到哪根骨头、专注 buff 的前后数值。

## 离线测试

需要 Lua 5.4（macOS：`brew install lua@5.4`）：

```
lua5.4 tools/test.lua
```

测试用的是 ViceHook 仓库自带的 `fake-game.lua`（`tools/` 下），会在不启动游戏的情况下检查：
区域/路标、死动物检测与提示、收取入背包、营地生成、配方消耗、吃下回血、动画调用等（17 项全部通过）。

## 进游戏后要验证的点（还没在真机上跑过）

1. `vh.nearby("ped", ...)` + `ENTITY::GET_IS_ANIMAL` + `ENTITY::IS_ENTITY_DEAD` 能不能稳定拿到打死的动物
2. `vh.hud.prompt` 提示显示与按键响应
3. 露营道具模型 `prop_am_camping_stove_01a` / `prop_am_firepit_05a` / `prop_am_firewood_pile_01a` 能否生成并落地（`PLACE_OBJECT_ON_GROUND_PROPERLY` 参数）
4. 动画：烧烤用 `ambient@scenarios@prop@bbqgas@cook@burgers@male_a@average@base`（clip `base`，男性专属），吃东西用 `ambient@scenarios@lean@wall@back@eat@handheldfood@male_a@average@base`（clip `base`）。ViceHook 文档有过“说在播但看不到动”的先例，要实测；女性吃东西有 `female_a` 变体可换
5. 专注 buff 的两个 native `PLAYER::VI_GET_PLAYER_SPECIAL_ABILITY_AMOUNT` / `PLAYER::VI_CHARGE_SPECIAL_ABILITY` 参数含义（目前传的是 ability=0、amount=数值、true、true），日志里会记 `focus buff: before=...`
6. 路标 `vh.marker_add({x,y,z}, "waypoint")` 的位置是否落在地图上
7. **手上的道具**：`GET_ENTITY_BONE_INDEX_BY_NAME` 的手骨名（候选 `SKEL_R_HAND` / `SKEL_Hand_R` / `SKEL_R_Hand` / `SKEL_R_FOREARM` / `SKEL_L_HAND`）在 1.0.2.1 上叫哪个；`ATTACH_ENTITY_TO_ENTITY` 的偏移（改 `mod/data.lua` 里的 `hand_offset`）；查不到手骨时代码会退化成“道具摆在身前”，日志里会写明

## 还没做（后续）

- 爆头/击杀方式影响品质（`_PED_WAS_KILLED_BY_HEADSHOT` 置信度 "guide"，默认没开）
- 分解成肉/皮/骨多件产物、更多物种和配方
- 女性烹饪动画（游戏数据里烧烤只有 `male_a`）
- 手持道具用不同模型（现在按菜名固定一个模型）
