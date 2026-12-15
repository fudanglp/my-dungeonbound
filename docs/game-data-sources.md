# Dungeonbound 游戏信息怎么获取

本文记录本机 Steam AppID `5200620`、build `27373546` 的静态数据来源。查基础数值用游戏资源，查某一局出现的阵容用存档，查某一次扣血用战斗记录。脚本行号和触发处理函数索引目前仍对应 build `27229087`，见[历史装备机制说明](equipment-mechanics.md)。

## 装备、人物、任务和技能从哪里来

提取时使用本机游戏 EXE 的副本和单独的 Proton 前缀，以 Godot 的 `--headless` 模式启动。副本的 `override.cfg` 加载临时 GDScript，脚本用 `DirAccess` 枚举 `res://`、用 `FileAccess` 读取内嵌资源，并查询初始化后的装备和人物数据库。正式运行时也使用同一机制加载仓库脚本。Godot 会把 `override.cfg` 中的 autoload 加入游戏进程，脚本可以监听 `/root/EventBus`、读取节点和资源对象、调用当前版本暴露的方法。游戏原始 GDScript 仍来自 EXE，运行时方法都必须按当前 Steam build 检查。仓库按 Steam build 保存结果。最初调查的社区 overlay 另外提供 `Shift+F8` 和 `F9` 导出，相关说明见[早期调查](dungeonbound-analysis-notes.md)。

| 要查的信息 | 实际读取位置或生成方法 | 仓库文件 |
| --- | --- | --- |
| 801 个基础装备 ID 及原始数值 | `res://game/data/items.json`，保留零值和 `retired` 字段 | [equipment.json](../data/27373546/equipment.json) |
| 人物和基础属性 | `CharacterDB._characters` 的 9 个基础角色，加上 `res://game/data/roguelite_characters.json` 的 44 条定义 | [characters.json](../data/27373546/characters.json) |
| 任务、目标及奖励 | `res://game/data/quests.json` 和 `roguelite_quests.json` | [quests.json](../data/27373546/quests.json) |
| 技能树及前置关系 | `res://game/data/skill_trees/*.json` | [skills.json](../data/27373546/skills.json) |
| 装备词条与效果说明 | 以装备 ID 关联原始字段、`EquipmentDB._items` 中装备的 `english_description()` 及锻造等规则表 | [affixes.json](../data/27373546/affixes.json) |
| 触发时机与伤害处理函数 | 已解析的 GDScript 分支、运行时标志和脚本行号索引，仅对应旧 build | [旧版 equipment-mechanics.json](../data/27229087/equipment-mechanics.json) |

提取时从当前游戏 EXE 的隔离副本以 Proton headless 启动，通过 Godot 读取嵌入资源和初始化后的装备、角色及任务数据库。核对版本可在 `~/.local/share/Steam/steamapps/appmanifest_5200620.acf` 查 `buildid`。当前 build 的装备机制分支索引尚待重新解析，因此旧机制说明继续单独标记为 `27229087`。

## 下一场对手和本场对手怎么查

本机 Godot `user://` 对应以下目录。后面的命令可在同一个终端执行。

```sh
game_user="$HOME/.local/share/Steam/steamapps/compatdata/5200620/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Dungeonbound"
jq '.roguelite.round | {floor, step, rivals: ((.rivals // {}) | to_entries | sort_by(.key | tonumber) | map({step: .key, player: .value.player_name, hero: .value.character, items: .value.items}))}' "$game_user/save.json"
```

`save.json` 的 `roguelite.round.rivals` 以步骤编号保存这一轮排好的对手，可以和当前 `step` 对照。`roguelite_rival_cache.json` 的 `floors` 保存各层候选阵容，可用于核对名字、装备和布局。战斗开始后，优先查本场 `enemy_engaged` 事件的 `opponent.kind`。新版记录器根据游戏的 `rival_build`、`rival_bot` 等字段区分怪物、机器人阵容、自己的历史阵容和异步对手。旧记录可能只有敌方显示名，通过缓存匹配得到的身份属于推断。[身份判定实现](../battle_recorder/recorder.gd)

## 每场战斗怎么采集和查看

本机 Steam 安装目录下的 `override.cfg` 和 `battle_recorder/` 分别链接到仓库内的配置和脚本目录。游戏启动时通过 Godot autoload 加载 `DungeonboundBattleRecorder`，它订阅 `/root/EventBus` 的战斗信号和 `/root/CombatLog.line_added` 的战报文本。`growth_recovery.gd` 使用同一个入口观察复活后的角色状态，并在方法签名兼容时请求 resolver 重新建立装备调度。`battle_started` 打开一个 `user://battle_records/*.jsonl` 文件，每行一个事件。`seq` 表示该场内的回调顺序，`elapsed_us` 表示从开始记录起经过的微秒。[加载配置](../battle_recorder/override.cfg) · [记录器](../battle_recorder/recorder.gd) · [复活成长兼容脚本](../battle_recorder/growth_recovery.gd)

查单次伤害时，对照同场的 `damage_dealt`、`line_added`、`status_ticked` 和 `equip_piece_triggered`。`damage_dealt.target.current_hp` 是这笔扣血前的快照；`status_ticked.amount` 也可能是治疗。伤害信号提供目标、类型和数值，确定来源装备还需要战报或代码分支支持。游戏自己的 `user://logs/godot.log` 在含有 `[combat]` 行时也能补查文本。[实际对局示例](equipment-mechanics.md#一段真实的结算顺序)

网页读取本机 JSONL，每 3 秒刷新。从仓库根目录运行以下命令即可启动查看器。自定义记录目录可用 `--records` 指定。[本机战斗档案](http://127.0.0.1:8765/) · [服务实现](../battle_viewer/server.py)

```sh
python3 battle_viewer/server.py
```

已启动服务时，可用 `GET /api/battles` 获取场次列表，再用 `GET /api/battles/<id>` 获取完整事件。`id` 取列表返回的文件名。

转盘报价、待结算存档和落点日志的读取方法，以及两次实转的对账样本，见[转盘报价与结算调试记录](wheel-debugging.md)。
