# 双人联机 Boss 挑战

**当前源码版本为 v1.1.0。** 新增 V 键房间聊天、跳跃和庭院战斗。双击根目录的「启动开发版.cmd」试玩，Windows 独立下载仍为第一版。详见 [v1.1.0 更新说明](docs/v1.1.0更新说明.md)。

这是一个横版 2.5D 网络游戏课程项目。Godot 绘制 3D 角色和庭院，镜头从侧面跟随本机玩家。联机时，每个窗口都是独立的 TCP 客户端，C++ 房间服负责分配座位、更新位置和广播职业。第一版可以单机入场，也可以和队友在同一个房间里选职业、移动。Boss 战斗计划在第二版开发。

[下载 v1.0.0 Windows x64 程序](https://github.com/A1123597-c/duo-boss-arena/releases/download/v1.0.0/DuoBossArena-v1.0.0-Windows-x64.exe)

![第一版职业选择界面，法师守岸人的游戏内预览](docs/职业选择.png)

## 自己开两个窗口

1. 双击下载的 EXE，点 **开始游戏 → 联机游戏 → 创建房间**，保留端口 `19740`，点 **下一步**。选战士（卡提希娅）或法师（守岸人），再点 **进入游戏**。第一个窗口会启动 C++ 房间服。
2. 再双击同一个 EXE，点 **开始游戏 → 联机游戏 → 加入房间**。本机双开使用 `127.0.0.1` 和同一端口，选好职业后入场。房间最多容纳三名玩家，第三个窗口也能自行选职业。
3. 选中一个窗口，用 **A / D** 左右移动，观察另一个窗口里的同一名玩家。顶部显示座位号、职业和在线人数，点 **返回菜单** 可以离房。

同一局域网内，队友在“加入房间”填房主电脑的局域网 IPv4 地址，端口与房主一致。想独自看角色和场景时，选 **开始游戏 → 单机游戏 → 选择职业**，可以直接入场。

## 目录和代码入口

| 位置 | 作用 |
| --- | --- |
| [server/main.cpp](server/main.cpp) | C++17 / Winsock 房间服。监听 TCP 连接，用 `select` 处理多个客户端，为新玩家分配座位，处理移动、转职、掉线和空位复用。 |
| [client/project.godot](client/project.godot) | Godot 工程入口，指定启动场景、全局会话和渲染器。 |
| [client/main_menu.tscn](client/main_menu.tscn) · [main_menu.gd](client/main_menu.gd) | 主菜单、单机或联机选择、主机地址和端口输入，以及职业的 3D 预览。 |
| [client/session.gd](client/session.gd) · [room_host.gd](client/room_host.gd) | 前者在场景间传递模式、地址、端口和职业。后者在创建房间时释放并启动随包附带的 C++ 服务端。 |
| [client/arena.tscn](client/arena.tscn) · [arena.gd](client/arena.gd) | 庭院、侧视相机和界面。联机时读取输入、发送 TCP 命令并应用服务端快照，单机时在本地更新位置。 |
| [client/player_avatar.gd](client/player_avatar.gd) | 根据座位和职业生成角色，平滑显示移动，更新朝向及待机、跑步动画。 |
| [client/素材](client/素材) | 战士模型在 [角色/卡提希娅](client/素材/角色/卡提希娅)，法师模型在 [角色/守岸人](client/素材/角色/守岸人)。同目录下有场景、背景、装备、预备用 Boss 模型及[素材署名](client/素材/来源与使用说明.md)。 |
| [tools/test_join.py](tools/test_join.py) · [test_three_players.py](tools/test_three_players.py) | Python 协议测试。前者验证两人进房、移动和广播，后者验证第三人中途加入、切换职业、满房拒绝及离房后补位。 |
| [tools/export_windows.ps1](tools/export_windows.ps1) · [client/export_presets.cfg](client/export_presets.cfg) | 编译 C++ 房间服，将它和用到的游戏资源一起导出成单个 Windows x64 EXE。 |

例如，玩家按 **D** 时，`arena.gd` 发送一个字节 `R`，`server/main.cpp` 更新该座位的位置，并向房间内订阅状态的客户端广播一行快照。收到 `ROOM W:1 M:0 -` 时，两个窗口都会显示一号位战士向右走了一格、二号位法师在起点、三号位空闲。

## 从源码运行和导出

Windows 开发环境使用 **Godot 4.7.2 Standard**、对应版本的 Windows 导出模板、Visual Studio 的 **使用 C++ 的桌面开发** 工作负载（MSVC x64、Windows SDK）。Python 3 用来运行协议测试。

在仓库根目录打开 PowerShell。将第一行改为本机 Godot 控制台程序的位置，再运行导出脚本。

```powershell
$godot = 'E:\Godot\Godot_v4.7.2-stable_win64_console.exe'
.\tools\export_windows.ps1 -GodotPath $godot -Version v1.0.0
```

成品在 `build/windows/v1.0.0/双人Boss挑战.exe`。脚本同时生成 `build/room.exe`，可单独启动服务端调试。用 Godot 导入 `client/project.godot` 并按 **F6** 运行当前场景，或按 **F5** 从主菜单开始。第二版完成时将版本号改为 `v2.0.0`，两个版本的输出目录独立。

测试网络协议时，在一个终端运行 `.\build\room.exe`，再在另一个终端运行 `python tools/test_join.py`。两人断开后房间进程会退出。重新启动空房间，运行 `python tools/test_three_players.py` 即可验证三人场景。
