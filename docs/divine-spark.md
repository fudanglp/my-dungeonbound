# 神圣火花的伤害结算

## build 27373546 复核

当前游戏中的 `divine_spark` 已从 Common 升为 Uncommon。基础字段仍为 `sweep` 触发、`smite` 效果、`trigger_amount = 1`、`trigger_per_rule = "status:regen"`，并保留 `+1 Speed`。当前游戏生成的说明显示该速度还会使攻击冷却缩短 0.4 秒。

用当前 build 的 `EquipmentDB.get_leveled_item("divine_spark", level)` 读取 1 至 10 级，`trigger_amount` 依次为 **1 / 1 / 2 / 2 / 3 / 3 / 4 / 4 / 5 / 5**。旧版记录中的 **1 至 10** 系数只适用于 build `27229087`。当前原始定义的 `trigger_amount` 仍为 1，没有显式设置 `trigger_level_step`。新稀有度和当前版本的默认缩放规则共同决定升级结果。

当前对象仍提供 `make_leveled`、`_scale_trigger_amount`、`spark_at_level` 和 `regen_spark` 方法。发布版 EXE 没有向 `GDScript.get_source_code()` 暴露这些方法的源文本，当前复核据运行时数据库查询完成。build `27373546` 的 `_counted_amount`、`_smite_hit` 和格挡结算分支还没有与旧版逐行比较，下面的伤害流程和实战案例仍标注为 build `27229087`。

适用版本为 Dungeonbound Steam build `27229087`。下列脚本名和行号来自本机游戏包中的 GDScript token 行号。伪代码只保留与普通神圣火花有关的分支。

## 一次扫过会造成多少伤害

`divine_spark` 的基础定义是 `sweep` 触发、`smite` 效果、`trigger_amount = 1`、`trigger_per_rule = "status:regen"`。[装备定义](../data/27229087/equipment.json)

```text
再生层数 = 持有者.get_status_stacks(REGEN)
格挡前伤害 = int(clamp(本次触发系数 × 再生层数, 0, HP_CAP))
格挡吸收 = min(目标格挡池, 格挡前伤害 - floor(格挡前伤害 / 2))
进入伤害回调的数值 = min(格挡前伤害 - 格挡吸收, DAMAGE_CAP)
```

游戏对普通火花的 `trigger_per_cap` 返回 0，因此这件装备本身没有额外的计数层数上限。格挡吸收为全额时没有正伤害回调。过量伤害仍可能高于目标剩余生命。一次扫过如有重复触发，每次独立结算。

| 代码位置 | 依据 |
| --- | --- |
| `game/scripts/runtime/combat_resolver.gd`，`_counted_amount` 第 5186–5188 行 | `status:` 分支读取 `s.me.get_status_stacks(kind)`，用持有者的层数乘当前装备的 `trigger_amount`。 |
| `game/scripts/data/equipment_item.gd`，`make_leveled` 第 2809 行、`_scale_trigger_amount` 第 3024 行 | 升级会调整系数。用游戏的 `EquipmentDB.get_leveled_item` 逐级查询，标准火花 1 至 10 级分别返回 1 至 10。 |
| `combat_resolver.gd`，`_item_crit` 第 7382–7400 行 | 符合装备暴击条件时，游戏复制本次触发的装备并提高系数。原版 1 级火花自身的 `item_crit_chance` 为 0。 |
| `combat_resolver.gd`，`_apply_trigger_core` 第 7770、8232–8240 行 | 先计算触发数值，再将其写入重击战报，随后调用 `_smite_hit`。 |
| `combatant_runtime.gd`，`block_split` 第 2207–2210 行；`combat_resolver.gd`，`_smite_hit` 第 10440–10450 行 | 格挡至多吸收向上取整的一半伤害，并消耗目标的格挡池。 |
| `combat_resolver.gd`，`deal_damage` 第 10469–10490 行 | 先广播 `damage_dealt` 再扣生命，所以伤害回调里的 `current_hp` 是扣除该笔伤害前的值。 |

## 本场核对

记录中 `seq=15` 的战报报出 3 点，`seq=16` 的伤害回调为 1 点魔法伤害，`seq=17` 的装备为 1 级 `divine_spark`。格挡函数对 3 点最多吸收 2 点，正好解释差额。此前 `seq=14` 的再生回调数值 5 是本次治疗量，旧版记录缺少当时的再生层数快照。

对手显示名为 `tlagudwns102`。本地未排位对手缓存里有同名的 `fire_angel` 阵容，其光环灰烬和神圣火花均与战报吻合，火花在 `(0, 2)`、旋转值为 `1`。缓存记录没有 `bot: true`。`Roguelite.make_opponent_runtime` 将 `rival_build` 和 `rival_bot` 保存到运行时对象；新版记录器在 `enemy_engaged` 时保存这些来源标记的判定结果，避免单凭名字判断。旧记录缺少这些标记，因此本场来源属于缓存匹配推断。
