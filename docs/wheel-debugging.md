# 转盘报价与结算调试记录

适用于 Dungeonbound Steam build `27229087` 的单人 Roguelite 转盘。本局第 2 层两次按钮报价分别为 31、43 金币，与实际扣款一致。下文的 `spin_price()` 数值来自同版本游戏副本的函数调用；正式对局的 `_spin()` 顺序由脚本、存档和落点日志交叉核对。原生调试器断点和调用栈仍未经验证。

## `spin_price()` 怎样取样

游戏从当前楼层、本站已转次数 `wheel_spins_here` 和角色折扣计算 `wheel_cost()`。本站首转时，`spin_price()` 取折后价与当前可用金币的较小值；后续转动返回折后价。`wheel_full_cost()` 单独计算奖励赌注。折后价和赌注各自取整，用已取整的赌注倒算报价会丢失精度。

测试使用游戏 EXE 副本、独立 Proton 前缀和 `--headless`。在初始化完成后的 GDScript 测试回调中，将楼层设为 2，使用 Jeiku 和当局遗物；`gamble_discount()` 返回 0.3。每组设置测试角色余额和 `wheel_spins_here`，实例化 `res://game/scripts/ui/wheel_encounter.gd`，分别读取以下两个返回值。测试到报价即结束。

```gdscript
var quote = wheel.spin_price()
var stake = roguelite.wheel_full_cost(2)
```

| 测试角色余额 | 本站已转次数 | `spin_price()` | `wheel_full_cost(2)` |
| ---: | ---: | ---: | ---: |
| 0 | 0 | 0 | 45 |
| 1 | 0 | 1 | 45 |
| 269 | 0 | 31 | 45 |
| 0、1、269（分别测试） | 1 | 43 | 61 |

余额为 0、本站已转 1 次时，函数仍报价 43。是否有足够金币完成购买，由按钮状态和 `_spin()` 的扣款检查决定。上述零价样本仅验证了报价；零价后的发奖行为只有脚本路径依据。

## `_spin()` 怎样追踪

下表的行号是本 build 的游戏脚本行号。除扣款函数外，各阶段位于 `res://game/scripts/ui/wheel_encounter.gd`。

| 阶段 | 代码位置 | 观测点 |
| --- | --- | --- |
| 报价、扣款 | `spin_price()` 第 311 行，`_spin()` 第 337–347 行，`game_state.gd` 的 `spend_currency()` 第 1387 行 | 点击前记录按钮报价与余额。`_spin()` 分别读取报价和赌注。报价大于零时尝试扣款，余额不足则返回。`player_stat_changed` 信号没有金额参数。 |
| 选择奖格 | `_spin()` 第 350–362 行，`_pick()` 第 440 行 | 游戏按当时可用奖池的权重抽取奖格，并取一个用于后续结算的随机数。计数器随后递增。 |
| 写入待结算结果 | `commit_spin()` 第 511 行 | 单人 Roguelite 把 `id`、`roll`、`paid` 写入 `roguelite.round.wheel_spin` 并保存。`paid` 对应奖励赌注。此时的余额最适合与点击前比较。 |
| 动画和发奖 | `landing_angle()` 第 388 行，`_land()` 第 601 行，`apply_landing()` 第 526 行 | 动画按已选奖格停下。日志出现 `WHEEL landed … (spin N)`；结合随后战报核对具体奖励。结算会清除 `wheel_spin`，融合等后续房间还会留下 `wheel_chain`。 |

## 观测一次正常转动

1. 点击前记下**按钮报价**。检查记录器是否已启动，并读取存档里的跑局 ID、楼层、累计转数和余额。`wheel_spins` 是本局累计次数，`wheel_spins_here` 是本站次数。

   ```sh
   systemctl --user is-active dungeonbound-wheel-recorder.service
   game_user="$HOME/.local/share/Steam/steamapps/compatdata/5200620/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Dungeonbound"
   jq '. as $s | .roguelite | {run_uid, floor: .round.floor, wheel_spins, gold: $s.character_currency[.character_id]}' "$game_user/save.json"
   ```

2. 记录器运行期间正常转动一次。它每 0.1 秒检查存档变化，同时读取 `save.json.bak` 以捕捉短暂的待结算记录，按跑局 ID 和累计转数归档。若服务未启动，可以从仓库根目录运行 `python3 battle_viewer/wheel_history.py` 以前台进程采集。[记录器实现](../battle_viewer/wheel_history.py)

3. 结算后读最近的归档并对照日志。网页服务启动时也可以直接查询历史 API。[转盘历史](http://127.0.0.1:8765/api/wheel-history)

   ```sh
   curl -fsS http://127.0.0.1:8765/api/wheel-history |
     jq '.[0] | {run_uid, spin, floor, segment, reward_stake, saved_balance_decrease, secondary_roll, stream_seed_from_checkpoint}'
   rg -n -A 2 'WHEEL landed' "$game_user/logs/godot.log" | tail -12
   ```

`saved_balance_decrease` 是同一跑局、同层、连续转数下两次观测的余额差，有其他收支时需要人工核对。值为 `null` 表示缺少可比较的余额基线。`secondary_roll` 来自待结算存档；`stream_seed_from_checkpoint` 根据存档里的种子、楼层、波次和转数推算。归档依赖捕捉到 `wheel_spin`，若记录器启动过晚且两份存档均已清除该字段，可从落点日志核对奖格，金额或随机数可能无法补回。

## 两次实转的核对样本

| 本局转数 | 按钮报价 | 转前 → 转后余额 | 实扣 | 奖励赌注 | 奖格及后续结果 |
| ---: | ---: | --- | ---: | ---: | --- |
| 1 | 31 | 269 → 238 | 31 | 45 | `relic`，日志显示获得「放贷人印章」 |
| 2 | 43 | 238 → 195 | 43 | 61 | `fusion`，结算后 `wheel_chain = 6`，进入融合熔炉流程 |

第 1 转曾因误取上一层备份里的 525 金币，将余额差记为 287。点击前实测的 269 金币与转后 238 金币确认实扣 31。记录器现用上一次观察到的同层状态作基线；待结算时核对余额还可以避开奖金币入账后对差额的影响。
