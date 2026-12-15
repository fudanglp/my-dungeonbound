# Dungeonbound 本地分析工具

这个仓库保存 Dungeonbound Steam build `27373546` 的本地游戏数据、战斗记录器、路线预览和分析文档。历史分析资料仍按其验证时的 build 标注。Steam AppID 为 `5200620`。工具面向本机单人或异步对战数据的观察，记录器和路线读取器只读取游戏状态，不修改战斗结果。

## 第一次检出

三个参考仓库已经固定为 Git submodule。完整检出使用：

```sh
git clone --recurse-submodules <仓库地址>
cd my-dungeonbound
git submodule status
```

已有工作区补齐 submodule：

```sh
git submodule update --init --recursive
```

参考仓库包括 KyleDerZweite 的 overlay、arxae 的原始 overlay 和 neoru-droid 的单人 mod 参考。它们固定在当前已验证提交，更新前应重新检查游戏 build 兼容性。

## 已提取的数据

`data/27373546/` 保存当前 build 的 JSON 数据。`data/27229087/` 保留旧 build 的数据和机制索引。

| 文件 | 内容 |
| --- | --- |
| `equipment.json` | 801 条装备原始定义，含 66 条 retired 标记 |
| `affixes.json` | 当前 build 的装备说明、词条字段反查和规则常量 |
| `characters.json` | 9 个基础角色和 44 个 Roguelite 角色 |
| `quests.json` | 28 条常规任务和 85 条 Roguelite 任务 |
| `skills.json` | 12 棵技能树和 504 个技能节点 |
| 历史机制索引 | build `27229087` 的触发处理函数和脚本行号见 [旧版 equipment-mechanics.json](data/27229087/equipment-mechanics.json) |

常用查询：

```sh
jq '.items[] | select(.id == "kitchen_knife")' data/27373546/equipment.json
jq '.by_item.kitchen_knife' data/27373546/affixes.json
jq '.effects["trigger/enemy_status"]' data/27229087/equipment-mechanics.json
```

数据来源、资源路径和提取方法见 [游戏信息获取说明](docs/game-data-sources.md)。升级与融合见 [装备升级与普通熔炉融合](docs/equipment-upgrades-and-fusion.md)。

## 安装游戏内记录器和运行时脚本

`override.cfg` 是 Godot 导出游戏支持的配置覆盖文件。游戏启动时，它会把仓库中的 GDScript 作为 autoload 加载到游戏进程内。脚本可以订阅 `/root/EventBus`、读取运行时对象和调用当前版本暴露的方法。这个机制用于只读记录器、路线和转盘读取器，也用于需要在游戏事件后重新建立运行时状态的兼容补丁。游戏原始脚本仍来自 EXE，兼容脚本作为额外 autoload 节点运行。脚本中的节点名、信号名和私有方法名需要按当前 build 重新检查。

实际 Steam 游戏目录需要有两个链接，安装前确认目标没有同名文件：

```sh
game_dir="$HOME/.local/share/Steam/steamapps/common/Dungeonbound"
ln -s "$PWD/battle_recorder/override.cfg" "$game_dir/override.cfg"
ln -s "$PWD/battle_recorder" "$game_dir/battle_recorder"
```

如果游戏目录里已经有旧链接，先确认它们指向当前工作区。安装或修改后重启游戏，正在运行的 Godot 进程不会自动重新加载 autoload 配置。`override.cfg` 新增的 autoload 会在下次启动时生效。

当前配置中的运行时脚本分工如下。

- `recorder.gd` 记录战斗事件和装备快照。
- `route_reader.gd`、`forge_reader.gd` 和 `wheel_reader.gd` 读取路线、赌徒熔炉和命运之轮状态。
- `growth_recovery.gd` 监听死亡后复活，并在当前 resolver 提供兼容的零参数方法时重新建立扫过列表和装备时钟。它只在检测到复活后调用 `rebuild_sweep()` 和 `_wind_clocks()`，并将结果写入 `user://growth_recovery.log`。如果当前 build 的方法签名不同，它会跳过调用并保留日志。

### 战斗记录器

`battle_recorder/recorder.gd` 订阅 `/root/EventBus` 和 `/root/CombatLog`。

- 每个 `battle_started` 创建一个 `user://battle_records/*.jsonl`
- 保存 `damage_dealt`、暴击、状态、战报文本和装备触发的顺序
- 新版本在开战和遇敌时保存玩家、怪物或异步对手的装备快照
- `damage_dealt.target.current_hp` 是这笔伤害扣除前的生命快照

Linux + Proton 下，记录目录通常是：

```text
~/.local/share/Steam/steamapps/compatdata/5200620/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Dungeonbound/battle_records/
```

## 启动战斗 Web UI

启动本地服务：

```sh
python3 battle_viewer/server.py
```

打开以下入口：

- [战斗列表](http://127.0.0.1:8765/)
- [路线预览](http://127.0.0.1:8765/routes)
- [命运之轮预测](http://127.0.0.1:8765/wheel) 在命运之轮房间显示下一次以及后续几次的奖格预测。需要重启游戏以加载命运之轮读取器。
- [赌徒熔炉](http://127.0.0.1:8765/forge) 实时显示下一次锻造的落点与结果。在 build `27260465` 中，读取器使用独立 RNG 重算幸运重抽和本站使用次数，放入物品后会计入消耗品和亲和转换规则。
- `GET /api/battles` 获取场次列表
- `GET /api/battles/<文件名>` 获取一场 JSONL 事件
- `GET /api/equipment/<装备 ID>` 获取 build `27229087` 的装备资料和机制索引
- `GET /api/routes` 获取当前路线预览
- `GET /api/wheel-history` 获取转盘历史

战斗页面支持按日期、对手、事件类型和关键词筛选。点击装备可以查看基础词条、当前记录字段、触发处理函数，并跳到首次触发事件。

## 路线和神龛预览

进入游戏的选路界面后，`route_reader.gd` 会在 `user://route_preview.json` 写入当前路线。网页会自动刷新各条路线、站点类型、地图坐标和终点金币。

神龛有两种来源。

- `地图已指定` 表示游戏已经保存了该神龛类型。
- `种子预测` 表示按照本局种子、楼层、路线、神龛序号和当前候选池重算。进入房间前装备或条件变化时，结果可能重新抽取。

神龛的房间类型可以提前预测，具体诅咒词条、融合成品和转盘奖励需要进入房间后再读取。

## 转盘历史记录器

后台启动只读转盘记录器：

```sh
systemd-run --user --unit=dungeonbound-wheel-recorder --collect \
  --property=Restart=on-failure --working-directory="$PWD" \
  /usr/bin/python3 "$PWD/battle_viewer/wheel_history.py"
```

查看状态和历史：

```sh
systemctl --user status dungeonbound-wheel-recorder
curl -fsS http://127.0.0.1:8765/api/wheel-history | jq
```

记录器观察 `save.json` 和 `save.json.bak` 的变化，并保存：

- 本局 ID、转数、楼层和种子
- 游戏抽出的奖格
- 用于奖励结算的赌注
- 二次随机数
- 相邻存档可推导出的实际余额变化

记录器不会改变报价、扣款或奖格。转盘的调用顺序、`spin_price()` 边界测试和两次实转对账见 [转盘报价与结算调试记录](docs/wheel-debugging.md)。

## 推荐的常驻启动方式

```sh
systemd-run --user --unit=dungeonbound-battle-viewer --collect \
  --working-directory="$PWD" \
  /usr/bin/python3 "$PWD/battle_viewer/server.py"

systemd-run --user --unit=dungeonbound-wheel-recorder --collect \
  --property=Restart=on-failure --working-directory="$PWD" \
  /usr/bin/python3 "$PWD/battle_viewer/wheel_history.py"
```

两个服务都绑定本机回环地址。停止服务：

```sh
systemctl --user stop dungeonbound-battle-viewer dungeonbound-wheel-recorder
```

## 开发检查

```sh
node --check battle_viewer/app.js
node --check battle_viewer/routes.js
python3 -m py_compile battle_viewer/server.py battle_viewer/wheel_history.py
git diff --check
git submodule status
```

涉及新 Steam build 时，先记录 `appmanifest_5200620.acf` 的 build ID 和游戏 EXE 的 SHA-256，再重新验证 JSON 提取、路线预测和记录器信号。更多逆向分析背景见 [Dungeonbound 分析记录](docs/dungeonbound-analysis-notes.md)。
