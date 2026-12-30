# ViceHarvest 营地

GTA VI 的「打猎 → 烹饪 → 进食」mod：打大型动物、扛到灶台、烤或煮、拿在手上吃。
基于 **ViceHook** 的 Lua mod —— 只需要 `ViceHook.dll` + `ViceLua.asi`（装了 ViceMenu 也行），不需要 VISE。

## 安装

1. 装好 ViceHook（`ViceHook.dll` + `ViceLua.asi`，或 ViceMenu）。
2. 把 `mod/` 里的 5 个文件放进 `mods\scripts\viceharvest\`：
   `main.lua`、`data.lua`、`logic.lua`、`diag.lua`、`manifest.ini`
3. 进游戏（或 ViceMenu > Lua mods > Reload Lua mods）。日志 `ViceHook.log` 里会有 `ViceLua: Loaded viceharvest`。

## 怎么玩

1. **打死一只大型动物**（鹿、野猪、鳄鱼、熊、牛…）
2. 走近它 → 出现提示「**扛起鹿肉**」→ 按 **E** → 扛在背上
3. 走到**灶台**旁（灶台在窗口「灶台」页摆，或者从包里支起）→ 提示「**烤鹿肉**」/「**煮鹿肉**」→ 按 **E**
   → 手里拿厨具、播动画，几秒后灶台旁出现**做好的菜**
4. 走到菜前 → 提示「**吃 烤鹿肉**」→ 按 **E** → 菜拿在手上、播进食动画、回血 / 体力 / 专注

**小动物**（兔、鸡、鸭、鼠…）走**游戏自己的拾取**，我们不插手（也不会和游戏的原生提示打架）。

其它按 E 的事：灶台旁空手 →「收起烧烤架」；包里有灶台 →「支起烧烤架」；不在灶台边 →「放下鹿肉」；
车边 →「把包放进后备箱」/「从后备箱拿包」。

## 按键

| 按键 | 作用 |
|---|---|
| **E**（手柄 A） | 世界里的交互：扛起 / 烤 / 煮 / 吃 / 收起 / 支起 / 放包 / 拿包 / 放下 |
| **Ctrl+Shift+Z** | 打开 / 关闭「ViceHarvest 营地」窗口（设置里可换，预设 Ctrl+Shift+Z、Ctrl+Shift+H、Ctrl+Alt+Z、F12、F13） |
| ↑ ↓ / 回车 / 退格 | 窗口里：移动 / 确认 / 关闭（鼠标也能点） |

## 窗口（Ctrl+Shift+Z）

| 页面 | 做什么 |
|---|---|
| 动物区域 | 选一个生态区 → 在地图上放蓝色路标，自己开车过去 |
| 行囊 | 包在哪（背着/后备箱/地上）、包里装的灶具、灶台旁做好的菜 |
| 灶台 | 把「烧烤架」或「锅」摆在面前；从包里支起 |
| 营地 | 支起/拆掉营地（火堆 + 露营炉 + 柴堆） |
| 发现 | 见过的动物（物种 × 数量 × 距离），可清空 |
| 日志 | 最近 15 条记录 |
| 设置 | 快捷键、背包、扫描半径、地图动物点、左上角状态、写日志、爆头品质、恢复默认 |
| 诊断 | 排查用开关（见下） |
| 动物 | 选一种，回车就在面前生成一只（练习用） |
| 关于 | 版本、怎么玩、快捷键、仓库、许可、致谢 |

## 灶台与效果

| 灶台 | 模型 | 动作 | 厨具 | 菜 | 效果（★1 基准） |
|---|---|---|---|---|---|
| 烧烤架 | `prop_am_charcoal_bbq_fireking_01a` | 烤 | 锅铲 | 盘子里的菜 | 回血 30、回体力 25 |
| 锅 | `prop_am_pot_01a` | 煮 | 汤勺 | 碗 | 回血 25、专注 30 |

吃下去的效果按用掉的那只动物的品质放大：★1 ×1.0、★2 ×1.4、★3 ×1.8。
品质按体型算（小 1 / 中 2 / 大 3）。

## 包（一个实物）

- 包是游戏自带的背包模型（`prop_am_bag_player_rucksack_leather_01a`），背在背上，跟着人走
- 走到车边按 E → **放进后备箱**，包跟着车走；车旁按 E → 拿回来
- 包用来**装灶具**（烧烤架 / 锅）：走到灶台旁按 E 收起，到别处按 E 支起
- 行囊页会显示包在哪：`背着` / `在车的后备箱里` / `在地上`

## 设置（config.ini）

「设置」页改的东西存在 `mods\scripts\viceharvest\config.ini`，改完立即生效；删掉它或点「恢复默认设置」回默认。

| 项 | 默认 | 说明 |
|---|---|---|
| `[keys] window` | `ctrl+shift+z` | 呼出窗口的快捷键 |
| `[bag] visible` | `1` | 背着挎包 |
| `[bag] capacity` | `1` | 包里能装几个灶具 / 菜 |
| `[carry] big_size` | `2` | 体型 ≥ 这个档算"大型"，要扛（1 只小动物不进包） |
| `[scan] radius` | `120` | 动物扫描半径（60 / 120 / 200 米） |
| `[map] animal_points` | `1` | 地图上给每个见过的物种放一个橙点 |
| `[hud] status` | `1` | 左上角状态文字 |
| `[log] file` | `1` | 写 `mod.log` |
| `[quality] headshot` | `0` | 爆头把品质提一档（用的 native 没在游戏里核实过，默认关） |

## 诊断（排查用）

「诊断」页把下面这些状态记进 `mod.log`（只记变化，不刷屏），用来搞清"哪些动物能拾取、尸体能不能扛"：

| 开关 | 记录什么 |
|---|---|
| 背包变化 | 拾取后游戏背包里多了/少了哪个物品（hash + 数量） |
| 附近物体 | 6 米内新出现的物体、能不能携带、携带状态、是否指向某具尸体 |
| 附近死动物 | 物种、能不能搬、剥皮状态、死因 |
| 物品使用状态 | 游戏"使用物品"的状态变化（吃东西走这套） |
| 玩家携带状态 | 身上有没有东西、有没有可携带的包 |

## 日志

| 位置 | 内容 | 跨会话 |
|---|---|---|
| 游戏内「日志」页 | 最近 15 条，带时间 | 否 |
| `mods\scripts\viceharvest\mod.log` | 完整流水，带日期时间 | 是 |
| `mods\ViceHook.log` | 排查信息 | 是 |

## 更新

- **Windows 上**：运行 `viceharvest-setup.exe`（从 Releases 下，单个 exe，没有命令行窗口）
  → 选 mods 文件夹 → 改设置 / **升级 ViceHarvest** / **升级 ViceHook 运行环境**
- **游戏里**（装了 ViceMenu）：ViceMenu > Mods > ViceHarvest > 检查新版本
- **手动**：下载 `viceharvest-<版本>.zip` 解压到加载器的 `mods` 文件夹（或用 ViceHook 的 `install.bat -Mod <zip>`）；
  你的 `store.json` / `config.ini` / `mod.log` 不会被覆盖

## 开发

```
lua5.4 tools/test.lua     # 离线测试（ViceHook 的 fake-game，不启动游戏）
sh tools/package.sh       # 跑测试并打包 dist/viceharvest-<版本>.zip
```

- 测试：`tests/test_logic.lua`（纯规则）+ `tests/test_mod.lua`（假游戏里跑整条流程）
- 推一个 `vX.Y.Z` tag（或在 Actions 里手动触发并填 tag），`.github/workflows/release.yml` 会：
  Ubuntu 跑 Lua 测试并打包 mod zip；Windows 编译 `viceharvest-setup.exe`；一起挂到 Release
- Launcher 在 `launcher/`（Rust + egui）：`cargo build --release --manifest-path launcher/Cargo.toml`

## 还没做 / 要在游戏里验证的

- 小动物的肉（游戏原生拾取的物品）还没接进我们的烹饪 —— 要先用诊断日志确认是哪个物品、能不能消耗
- 动画：现在用 `TASK::PLAY_ENTITY_SCRIPTED_ANIM` 播全身（槽位 0），日志会打「播放动画：…」；人物是否真的动起来要进游戏看
- 烧烤动画游戏数据里只有 `male_a`（Jason），Lucia 用不了
- 专注 buff 的两个 native 参数含义还没在 1.0.2.1 上核实
- 挂载偏移（`data.bag.offset`、`data.carcass_offset`、`data.hand_offset`）可能要按手感微调
