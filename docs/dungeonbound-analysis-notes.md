# Dungeonbound 分析记录

本文记录 2026-12-08 的初步调查。已实际使用的资源提取、存档查询和战斗采集方法见[游戏信息获取说明](game-data-sources.md)。

## 当前环境

Steam 已安装 Dungeonbound，游戏正在运行。Steam 应用 ID 为 `5200620`，安装目录为

`/home/glp/.local/share/Steam/steamapps/common/Dungeonbound`

本地启动项为 `/home/glp/.local/share/applications/Dungeonbound.desktop`，其中通过
`steam://rungameid/5200620` 启动游戏。

Steam 清单记录了以下信息。

| 项目 | 值 |
| --- | --- |
| 游戏名称 | Dungeonbound |
| Steam AppID | `5200620` |
| 安装目录名 | `Dungeonbound` |
| Steam build ID | `27229087` |
| Proton | Proton Experimental |
| 引擎 | Godot 4.7.2，导出模板字符串显示为 `4.7.2.stable.custom_build` |
| 可执行文件 | `dungeonbound.exe` |

游戏进程最近一次检查结果如下。

| 项目 | 值 |
| --- | --- |
| 游戏 PID | `166036` |
| 父进程 | Proton/Wine 进程，PID `165908` |
| 命令行 | `S:\steamapps\common\Dungeonbound\dungeonbound.exe` |
| Linux 可执行映射 | Proton 的 `wine64-preloader` |
| 当前工作目录 | `/home/glp/.local/share/Steam/steamapps/common/Dungeonbound` |
| 采样时 CPU | 约 `127%` |
| 采样时内存 | 约 `7.7%` |

安装目录目前能看到 `dungeonbound.exe`、`steam_api64.dll`、`libgodotsteam.windows.template_release.x86_64.dll`、`SavesDir/` 和 `steam_input/`。没有单独的 `.pck` 文件，游戏资源很可能嵌在导出的 EXE 中。

## GitHub 仓库调查

### 优先使用的仓库

#### KyleDerZweite/dungeonbound

仓库地址为 <https://github.com/KyleDerZweite/dungeonbound>。

这是一个 Godot 4 overlay，能够读取游戏中的装备、角色属性和战斗状态，并提供装备推荐、战斗估算、库存整理和 Build Planner。仓库 README 中提供了两个对当前分析很有用的导出功能。

- `Shift+F8` 或 `DBO → Debug → Export Game Data` 导出 `dbo_items.json` 和 `dbo_sprites/`
- `F9` 在启用调试状态导出后写出游戏状态 dump

`dbo_items.json` 可以用于建立装备名称、内部 ID、稀有度、槽位、标签、属性和形状之间的对应表。`F9` dump 可以用于观察运行时 Godot 对象、节点、脚本方法和当前战斗状态。优先阅读 `dbo/probe.gd`、`dbo/state.gd`、`dbo/stats.gd`、`dbo/score.gd` 和 `dbo/autosorter/apply.gd`。

这个仓库是运行时观察和估算工具，不是 Dungeonbound 的原始源码。它的函数名和属性访问方式会随着游戏版本变化，当前 Steam build 使用前需要先检查兼容性。

#### arxae/DungeonboundOverlay

仓库地址为 <https://github.com/arxae/DungeonboundOverlay>。

这是原始 Dungeonbound overlay。KyleDerZweite 的 README 明确注明其项目继承了这个 overlay。它可以作为读取装备、角色属性、战斗预测、突然死亡计时器和调试状态的参考实现。

### 可用于交叉验证的仓库

#### neoru-droid/dungeonbound-mod-ru

仓库地址为 <https://github.com/neoru-droid/dungeonbound-mod-ru>。

这是针对单人模式的 mod menu、Cheat Engine 表和 starter save。README 提到无敌、敌人生命值和格挡、攻击、暴击、闪避、战斗速度、金币、经验和技能点等字段。它可以提供运行时数值的线索，帮助判断哪些属性可能存在于内存中。

该仓库针对特定版本，不能把其中的地址或数值直接套用到当前 Steam build。分析时应把它当作字段线索，结合当前版本的导出数据和二进制调用链重新验证。

#### zelineszepshyrlsla/dungeonbound

仓库地址为 <https://github.com/zelineszepshyrlsla/dungeonbound>。

仓库自称 DungeonBound Official Wiki，但目前公开内容很少，暂时不适合作为二进制分析入口。

#### Otboinik/dungeonbound-casino-shrine

仓库地址为 <https://github.com/Otboinik/dungeonbound-casino-shrine>。

这是 Real Gamba mod 的 Windows 下载仓库，与装备词条和伤害公式的直接关系较小。

### 名称相同但与当前 Steam 游戏无关的仓库

GitHub 搜索还会返回多个同名项目，例如 C++ 地牢爬行游戏、Game Off 2019 game jam 项目、移动端 2D RPG、大学课程项目和 WebGL 原型。这些项目的名称相同，但不能作为当前 Dungeonbound 的代码来源。

## 二进制初步判断

`dungeonbound.exe` 是 x86-64 Windows PE GUI 程序。字符串中包含 Godot Engine 4.7.2、GDScript、`project.godot`、`user://logs/godot.log` 和 Godot 导出模板相关内容。程序没有保留可直接使用的完整调试符号，静态分析需要从嵌入式 Godot 资源、字符串和运行时对象入手。

当前已确认的本地二进制路径为

`/home/glp/.local/share/Steam/steamapps/common/Dungeonbound/dungeonbound.exe`

## 建议的分析顺序

1. 关闭游戏备份 `dungeonbound.exe` 和 `SavesDir/`，记录文件大小、SHA-256 和 Steam build ID。
2. 优先使用 KyleDerZweite overlay 的导出功能获取 `dbo_items.json`、装备图片和 F9 状态 dump。
3. 从导出数据建立装备内部 ID、显示名称、词条、基础属性、等级和稀有度表。
4. 使用 Ghidra、IDA 或 Binary Ninja 对 EXE 做 PE 和 Godot 资源识别，搜索装备 ID、属性名称、战斗日志文本和序列化字段。
5. 将 F9 dump 中出现的 Godot 节点、脚本方法和对象属性与静态字符串和调用位置对应起来。
6. 对一组可重复的战斗记录逐项改变装备或词条，比较战斗前后状态和日志，确认伤害公式、暴击、增伤、减伤、护甲、反伤和触发条件。
7. 对“描述与日志不一致”的案例记录完整输入，包括双方 build、装备等级、战斗顺序、随机种子线索、日志原文和状态 dump，再判断是显示问题、叠加顺序问题、溢出问题还是触发条件问题。

## REA skill 判断

当前可用的本地 Codex skill 列表中没有名为 `rea` 或“Reverse Engineering Assistant”的 skill。因此目前不需要为了开始这项工作安装 REA。现有工具已经足够完成文件检查、进程检查、GitHub 仓库阅读和基础静态分析准备。

如果你指的是某个具体的 REA GitHub 仓库或 Codex skill，需要提供它的仓库地址或完整名称。安装第三方 skill 前应先确认其来源、安装路径和它实际提供的工具，再决定是否加入环境。

## 已克隆仓库和有效性检查

为方便本地阅读，当前工作区的 `third_party/` 下已经克隆了三个最相关的仓库。

| 本地目录 | 上游仓库 | 当前用途 |
| --- | --- | --- |
| `third_party/KyleDerZweite-dungeonbound` | <https://github.com/KyleDerZweite/dungeonbound> | 主要分析入口，包含 Godot overlay、状态 dump、装备导出和 Build Planner |
| `third_party/arxae-DungeonboundOverlay` | <https://github.com/arxae/DungeonboundOverlay> | 原始 overlay，作为节点路径、属性名、评分和战斗读取逻辑的参考 |
| `third_party/neoru-droid-dungeonbound-mod-ru` | <https://github.com/neoru-droid/dungeonbound-mod-ru> | Cheat Engine 表和单人 mod，仅作为属性和内存结构线索 |

主仓库通过 Git submodule 固定这三个参考仓库的提交，上游地址见 [.gitmodules](../.gitmodules)。首次克隆主仓库时使用 `git clone --recurse-submodules <主仓库地址>`。已有检出可在主仓库根目录运行 `git submodule update --init --recursive`，再用 `git submodule status` 查看实际版本。

### 已完成的离线检查

- KyleDerZweite 仓库的 `docs/planner/items.json` 可以正常解析，包含 52 个英雄和 648 个装备条目，字段包括内部 ID、显示名称、槽位、稀有度、标签、属性和格子形状。
- Build Planner 的 `encodeBuild` 和 `decodeBuild` 已通过 Node.js 往返测试，`DB1:` build code 可以正确保留英雄、装备、等级和位置。
- KyleDerZweite 的安装脚本和卸载脚本已在临时目录完成演练。它们只创建和移除 `override.cfg`、`dbo` 两个链接，脚本没有触碰当前 Steam 游戏目录。
- `neoru-droid` 的 `Dungeonbound_RU_v1.0.CT` 可以按 XML 解析，包含 5 组核心修改条目和一个打开网页的辅助条目。表中能看到 `atk`、`armor`、`crit`、`dodge`、`block` 等字段名称和偏移访问逻辑。
- 当前游戏 EXE 的 SHA-256 为 `c668b66be81189a2d59e855c532584105d860cf48883f72d7ffe4db1498e7149`，文件大小为 328,327,064 字节。这个哈希用于后续判断游戏更新后是否需要重新验证 overlay 和 Cheat Engine 表。

### 有效性结论

KyleDerZweite overlay 已证明可以在离线层面导出装备目录、编解码 Build Planner 数据并生成调试 dump。它是当前最适合作为装备词条和战斗状态采集工具的仓库。

原始 arxae overlay 提供了更少的功能，但 `state.gd` 和 `probe.gd` 中的节点查找、装备字段读取和 `combat_resolver.gd` 定位逻辑对静态分析很有价值。

neoru-droid 的 Cheat Engine 表可以解析并提供字段线索，但它绑定旧版本和特定单人模式。当前尚未在 Dungeonbound build `27229087` 上验证这些地址，因此不能把它当作当前版本的可用修改工具。

真正的游戏内兼容性还需要在游戏启动后运行 overlay，并通过 `Shift+F8` 导出 `dbo_items.json`、通过 F9 生成状态 dump，再与仓库自带的 `docs/planner/items.json` 对比。由于当前游戏当时仍在运行，本轮没有重启游戏，也没有把任何 overlay 文件写入实际安装目录。
