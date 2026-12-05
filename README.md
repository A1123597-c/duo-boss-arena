# 双人联机 Boss 挑战

**v2.0.3 支持 Windows x64 与 32 位 Linux（i686）跨平台联机。** Windows 下载后双击 EXE。Linux 将压缩包解到一个文件夹，在其中运行 `./play`。两个发行包都带有 C++ 房间服，可以创建房间或加入队友的房间。

这是一个横版 2.5D 网络游戏课程项目。Godot 绘制 3D 角色和庭院，镜头从侧面跟随本机玩家。联机时，每个窗口都是独立的 TCP 客户端，C++ 房间服负责分配座位、更新位置、推进怪物 AI、判定伤害并广播战况。开发版中，玩家走进金色光圈会召出两只斥候，清场后获得全队攻击加成，再挑战骷髅守卫。

[下载 Windows x64](https://github.com/A1123597-c/duo-boss-arena/releases/download/v2.0.3/DuoBossArena-v2.0.3-Windows-x64.exe) · [下载 Linux i686](https://github.com/A1123597-c/duo-boss-arena/releases/download/v2.0.3/DuoBossArena-v2.0.3-Linux-i686.tar.gz) · [v2.0.3 更新说明](https://github.com/A1123597-c/duo-boss-arena/releases/tag/v2.0.3)

## v2.0.3 断线退房

返回菜单或关掉窗口时，客户端发送离房指令。房间服收到指令、TCP 断开或收发失败后释放座位，向其他玩家广播新的在线名单。队友的画面会移除角色和血条，在线人数随之更新。新玩家可以补位，房主关闭客户端后，只要房间服所在的电脑仍在线，其他人就能继续这场战斗。

新版客户端每 2 秒自动发送一次心跳。网络中断、没有收到 TCP 断开通知时，房间服在距最后一次心跳 15 秒后清理该玩家。玩家站着不动、打开聊天或把窗口放在后台也会发送心跳。两端使用 v2.0.3 并重新开房即可启用这项保护。

![第一版职业选择界面，法师守岸人的游戏内预览](docs/职业选择.png)

## 给接手开发的 AI

当前工程位于 `E:\课设\duo-boss-arena`，源码标签为 `v2.0.3`。接手时先运行 `git status --short`，保留已修改和未跟踪的文件。此前的需求与设计决定见[新对话交接提示词](docs/新对话交接提示词.md)。

- 改战斗规则先看 `server/encounter.h` 和 `server/combat_skills.h`，改网络收发看 `server/main.cpp`。Godot 的 `client/arena.gd` 发送玩家输入、接收房间快照，角色和特效脚本负责呈现结果。
- 改过 C++ 后，在仓库根目录运行 `.\tools\build_server.ps1`，再双击「启动开发版.cmd」并重新开房。技能、关卡和聊天回归分别运行 `python tools/test_combat_skills.py`、`python tools/test_encounter.py`、`python tools/test_chat.py`，三个脚本都会自行开测试房间。
- 已在 Windows 宿主机与 Ubuntu 16.04 i686 虚拟机之间实测联机。两端的发行版加入 Linux 房间后，分别强制结束客户端，都能释放座位。Windows 双客户端还验证了返回菜单、角色消失、人数刷新，以及房主退出后队友继续移动。

## 第二版战斗操作

| 按键 | 效果 |
| --- | --- |
| A / D、空格、J | 左右移动、跳跃、普通攻击。 |
| 战士 K | 朝面向斩出可穿透敌人的剑波，每个目标受到一次 40 点基础伤害。存活的斥候后仰 0.2 秒，正在蓄力的出招被打断。冷却 3 秒。 |
| 法师 K | 在 8 米内最近敌人的头顶放置星落法阵。法阵跟随目标持续 3 秒，每 0.5 秒对范围内敌人造成 10 点基础伤害，首段命中会定住圈内斥候 1 秒，期间它仍可原地攻击。冷却 5 秒，附近没有敌人时不消耗冷却。 |
| Shift | 朝当前面向闪避，按住 A 或 D 可指定方向。约 0.27 秒内免伤并移动 3.2 米，冷却 1.2 秒。 |
| 1、V | 1 切换自己的无敌模式，再按一次关闭。V 打开房间聊天。 |

斥候和 Boss 第一招使用普攻，之后每四招随机选一招释放冲击波。看到红圈和「冲击波蓄力」时，可以跳过沿地扩散的波纹，或按 Shift 穿过去。

## 自己开两个窗口

1. 两个窗口使用同一版本的 EXE。双击进入，点 **开始游戏 → 联机游戏 → 创建房间**，保留端口 `19740`，点 **下一步**。选战士（卡提希娅）或法师（守岸人），再点 **进入游戏**。第一个窗口会启动 C++ 房间服。
2. 再双击同一个 EXE，点 **开始游戏 → 联机游戏 → 加入房间**。本机双开使用 `127.0.0.1` 和同一端口，选好职业后入场。房间最多容纳三名玩家，第三个窗口也能自行选职业。
3. 选中一个窗口，用 **A / D** 左右移动，观察另一个窗口里的同一名玩家。顶部显示座位号、职业和在线人数，点 **返回菜单** 可以离房。

同一局域网内，队友在“加入房间”填房主电脑的局域网 IPv4 地址，端口与房主一致。想独自看角色和场景时，选 **开始游戏 → 单机游戏 → 选择职业**，可以直接入场。

## 宿主机和 VMware 虚拟机联机

宿主机先创建房间并进入庭院。在虚拟机中启动对应系统的游戏，选择「联机游戏 → 加入房间」。两端使用同一个 TCP 端口，默认 `19740`。Windows 房主用 `ipconfig` 查看网卡的 IPv4，Ubuntu 房主用 `hostname -I` 查看地址。Linux i686 包保留虚拟机适用的低开销角色动画、合批地面和帧率显示。

| 虚拟机网络模式 | 在虚拟机游戏中填写的主机地址 |
| --- | --- |
| NAT（默认 VMnet8） | 宿主机 VMware Network Adapter VMnet8 的 IPv4 |
| 仅主机（默认 VMnet1） | 宿主机 VMware Network Adapter VMnet1 的 IPv4 |
| 桥接 | 宿主机与虚拟机同网段的 Wi-Fi 或以太网 IPv4 |

进场后顶部应显示 `2/3 在线`。若连接超时，检查所选网卡、房主是否已经进场，以及房主的防火墙是否允许该网段的 TCP 19740 入站。

## 目录和代码入口

| 位置 | 作用 |
| --- | --- |
| [server/main.cpp](server/main.cpp) | C++17 房间服。Windows 使用 Winsock，Linux 使用 POSIX Socket。用 `select` 监听多个连接，处理移动、转职、离房、心跳超时和空位复用。 |
| [server/encounter.h](server/encounter.h) · [combat_skills.h](server/combat_skills.h) | 关卡与怪物 AI、剑波和法阵命中、闪避免伤、冲击波判定及状态广播。 |
| [client/project.godot](client/project.godot) | Godot 工程入口，指定启动场景、全局会话和渲染器。 |
| [client/main_menu.tscn](client/main_menu.tscn) · [main_menu.gd](client/main_menu.gd) | 主菜单、单机或联机选择、主机地址和端口输入，以及职业的 3D 预览。 |
| [client/session.gd](client/session.gd) · [room_host.gd](client/room_host.gd) | 前者在场景间传递模式、地址、端口和职业。后者在创建房间时释放并启动随包附带的 C++ 服务端。 |
| [client/arena.tscn](client/arena.tscn) · [arena.gd](client/arena.gd) | 庭院、侧视相机和界面。读取输入并显示 C++ 战斗快照。联机走 TCP，单机通过匿名管道连接本地房间进程。 |
| [client/player_avatar.gd](client/player_avatar.gd) | 根据座位和职业生成角色，平滑显示移动，更新朝向及待机、跑步动画。 |
| [client/skill_effect.gd](client/skill_effect.gd) | 按服务端下发的位置和时间绘制飞行剑波、持续法阵和地面冲击波。 |
| [client/素材](client/素材) | 战士模型在 [角色/卡提希娅](client/素材/角色/卡提希娅)，法师模型在 [角色/守岸人](client/素材/角色/守岸人)。同目录下有场景、背景、装备、预备用 Boss 模型及[素材署名](client/素材/来源与使用说明.md)。 |
| [tools/test_join.py](tools/test_join.py) · [test_three_players.py](tools/test_three_players.py) | Python 协议测试。前者验证两人进房、移动和广播，后者验证第三人中途加入、切换职业、满房拒绝及离房后补位。 |
| [tools/test_combat_skills.py](tools/test_combat_skills.py) | 运行 `python tools/test_combat_skills.py`，用三个 TCP 客户端检查技能伤害、闪避、无敌、怪物出招及中途入场。 |
| [tools/test_disconnect.py](tools/test_disconnect.py) | 在 Windows 运行 `python tools/test_disconnect.py`，或在 Linux 运行 `python3 tools/test_disconnect.py --server ./room-linux`。自动创建临时房间，验证主动离房、连接重置、静默超时、空闲玩家保留和座位复用。 |
| [tools/export_windows.ps1](tools/export_windows.ps1) · [client/export_presets.cfg](client/export_presets.cfg) | 编译 C++ 房间服，将它和用到的游戏资源一起导出成单个 Windows x64 EXE。 |

例如，玩家按 **D** 时，`arena.gd` 发送一个字节 `R`，`server/main.cpp` 更新该座位的位置，并向房间内订阅状态的客户端广播一行快照。收到 `ROOM W:1 M:0 -` 时，两个窗口都会显示一号位战士向右走了一格、二号位法师在起点、三号位空闲。

## 从源码运行和导出

Windows 开发环境使用 **Godot 4.7.2 Standard**、对应版本的 Windows 导出模板、Visual Studio 的 **使用 C++ 的桌面开发** 工作负载（MSVC x64、Windows SDK）。Python 3 用来运行协议测试。

在仓库根目录打开 PowerShell。将第一行改为本机 Godot 控制台程序的位置，再运行导出脚本。

```powershell
$godot = 'E:\Godot\Godot_v4.7.2-stable_win64_console.exe'
.\tools\export_windows.ps1 -GodotPath $godot -Version v2.0.3
```

Windows 成品在 `build/windows/v2.0.3/双人Boss挑战.exe`。脚本同时生成 `build/room.exe`，可单独启动服务端调试。用 Godot 导入 `client/project.godot` 并按 **F5** 从主菜单开始，也可双击根目录的「启动开发版.cmd」。已有该版本的 EXE 时，导出脚本要求使用新版本号。

Linux i686 客户端使用 Godot 的 `Linux x86_32` 导出预设。发行包里的 `room-linux` 是单独编译的 32 位 C++ 服务端。Ubuntu 16.04 使用包内的 `runtime/` 兼容库，请将它和 `play`、`DuoBossArena-i686`、`room-linux` 放在同一个目录。

测试网络协议时，在一个终端运行 `.\build\room.exe`，再在另一个终端运行 `python tools/test_join.py`。两人断开后房间进程会退出。重新启动空房间，运行 `python tools/test_three_players.py` 即可验证三人场景。
