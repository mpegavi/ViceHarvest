# 更新记录

## 0.1.3

**灶台流程**
- 菜单「灶台」页：把「烧烤架」或「锅」摆到面前；走到灶台旁（空手）按 E → 收起进包，身上有灶台时按 E → 支起
- 大型动物：按 E 扛在背上 → 走到灶台旁按 E → 烤 / 煮（手里拿锅铲 / 汤勺，播烧烤或煮的动画，期间锁输入）→ 灶台旁出现做好的菜 → 按 E 吃（菜拿在手上，播进食动画，按品质给回血 / 体力 / 专注）
- 小动物：交给游戏原生拾取（我们不出提示，也不进我们的包）
- 不在灶台旁时按 E 放下尸体

**动画**
- 改用 `TASK::PLAY_ENTITY_SCRIPTED_ANIM` 播全身（槽位 0、blend 8.0、循环/停在最后一帧），修掉 `vh.anim.play` 只报"在播"人物不动的问题；日志会写「播放动画：…」

**挎包（实物）**
- 游戏自带的背包模型背在身上；走到车边按 E 放进后备箱（跟着车走），车旁按 E 拿回来
- 包里装灶具（容量可调），行囊页显示包现在在哪

**菜单**
- 新增「动物」页：选一种回车在面前生成一只（练习/测试用）
- 新增「诊断」页：把背包变化 / 附近物体 / 死动物 / 物品使用 / 携带状态记进日志（逐项开关）
- 「设置」页：呼出快捷键（默认 Ctrl+Shift+Z）、背包、扫描半径、地图动物点、HUD、写日志、爆头品质
- 暂停菜单（ESC）里加了一行「ViceHarvest 行囊」

## 0.1.2

- 呼出窗口的快捷键可换，默认 **Ctrl+Shift+Z**（游戏内「设置」页或 config.ini 的 `[keys] window`）
- Windows 设置与升级工具改用 Rust（egui）原生界面：单个 `viceharvest-setup.exe`，没有任何命令行窗口
  - 设置里可以改快捷键、扫描半径、地图动物点、HUD、写日志、爆头品质
  - 升级 ViceHarvest 自己、升级 ViceHook 运行环境
  - 自动探测 `%LOCALAPPDATA%` 下常见加载器的 mods 文件夹，也可以浏览选择

## 0.1.1

- 新增 Windows 设置与升级工具 `launcher/ViceHarvest-Setup`（PowerShell + WinForms，免安装）
  - 改 mod 设置（写 `config.ini`，和游戏内「设置」页同一个文件）
  - 从 GitHub Releases 升级 ViceHarvest 自己（保留 `store.json` / `config.ini` / `mod.log`）
  - 从 GitHub Releases 升级 ViceHook 运行环境（`ViceHook.dll` + `ViceLua.asi`，缺菜单时补 `ViceMenu.asi`，旧文件备份到 `ViceHook-backup-*`）
- CI 增加 launcher 的 PowerShell 语法检查，Release 里附带 `ViceHarvest-Setup.zip`

## 0.1.0

第一个可测试版本。

- 地图上选动物区域，放一个自己标的路标
- 走近打死的动物出现「处理猎物」提示，按键收成食材（按物种和体型给 1~3 星）
- 支起营地（露营炉、火堆、柴堆），在营地旁烹饪
- 吃下料理：回血、回体力、充专注（效果按食材品质放大）
- 手上的道具：烹饪拿锅铲，吃饭拿做好的菜
- 地图上每个见过的物种一个橙点；「发现」页看物种、数量和距离
- 游戏内「日志」页 + `mod.log` + `ViceHook.log` 三处日志
- 设置页：扫描半径、地图动物点、HUD 状态、写日志、爆头加品质（默认关）
