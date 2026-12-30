# 更新记录

## 0.1.3

- 修复烹饪/进食看不到动画：不再用 `vh.anim.play`（它带半身/次要层槽位标志，游戏里只报"在播"人物不动），
  改为直接调 `TASK::PLAY_ENTITY_SCRIPTED_ANIM`，按游戏里验证过的参数播全身（槽位 0、blend 8.0、循环/停在最后一帧）；
  播放期间锁输入，播完/取消才放开；日志会写「播放动画：base（循环）」
- 行囊页：选中料理（回车）直接吃下，不再要找单独的「吃下」按钮；窗口底部加了操作提示
- 烹饪完成的提示会提醒到行囊页吃
- 新增「诊断」页：把拾取/携带/物品交互的状态记进日志（背包差集、附近物体可携带性、死动物剥皮与死因、物品使用状态、玩家携带状态），用于搞清"哪些动物能拾取、尸体能不能扛"
- 身上多了一个**挎包**：游戏自带的背包模型挂在背上（`prop_am_bag_player_rucksack_leather_01a`，找不到背骨就摆在身后），
  设置里可开关、可调容量（默认 8 份）；包满了收不了更多猎物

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
