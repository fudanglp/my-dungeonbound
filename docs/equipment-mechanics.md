# Dungeonbound 装备怎样触发，又怎样扣血

适用于 Steam build `27229087`。目录收录游戏装备表中的 782 个基础 ID，其中 66 条带有 `retired` 标记。每条可查基础效果、触发时点、条件、数值和处理函数。实战中的等级、融合、镶嵌、棋盘位置和双方状态会改变结果。[逐件机制 JSON](../data/27229087/equipment-mechanics.json)

升级后的数值、同族合并条件和熔炉基底的继承规则见[装备升级与普通熔炉融合](equipment-upgrades-and-fusion.md)。

## 查一件装备

例如，`kitchen_knife` 的基础面板加 7 攻击、5% 暴击；主槽为 `on_crit`，效果为 `enemy_status`，基础剂量 2，状态是 `bleed`。这里有三个计算时点：装备时改面板、攻击暴击时施加流血、流血爆发时扣血。可以在项目根目录运行以下查询，换掉 ID 即可查其他装备。

```sh
jq '.by_item.kitchen_knife' data/27229087/equipment-mechanics.json
jq '.effects["trigger/enemy_status"]' data/27229087/equipment-mechanics.json
jq '.field_references.bonus_bleed_dmg' data/27229087/equipment-mechanics.json
```

`trigger_slots` 按装备原有的主、副槽排列。每个槽的 `effects` 可以有两个效果，`ref` 指向 `effects` 下的中文解释、脚本行号和使用同一效果的装备 ID。`other_effects` 收录饮用、反应和命中连锁的额外效果。`runtime_flags` 是基础装备对象在提取环境中返回的判断，`fields` 保留该基础定义中非空且非零的机制字段。条件性的运行时标志需要结合当前模式使用。完整零值、槽位、标签和形状可按同一 ID 查原始表。[原始装备表](../data/27229087/equipment.json)

## 什么时候会触发

| 入口 | 游戏怎样决定 | 代码入口 |
| --- | --- | --- |
| 装备及摆放 | 基础属性进入角色面板，相邻格、标签或数量奖励再按当前棋盘计算。纯面板装备可以一直影响普攻。 | `CombatantRuntime.from_player`，`combatant_runtime.gd:972`；各字段的 `field_references` |
| 棋盘扫过 | 按放置位置建立顺序，扫到该格时检查装备是否仍有效。冻结、摧毁、眩晕、法力或弹药可改变结果。弓、法力武器、消耗品、自身或命中状态也有单独入口。 | `rebuild_sweep:3150`、`_sweep_stages:4820` |
| 定时器 | 装备计时到点后按适用的频次、条件、触发概率、弹药和法力结算。副槽若有自己的秒数可有独立时钟，某些副槽共用主时钟。 | `_wind_clocks:3213`、`_timed_firing:3454`；`EquipmentItem.first_clock_seconds:4782` |
| 战斗事件 | 开战、闪避、暴击、受伤、击杀、流血爆发等按阶段匹配主副槽。`on_hurt` 要求实际传入的受伤量大于零。命中暴击与装备自身效果暴击分别有判定。 | `_fire_triggers:5966`、`_fire_hit_reactions:5223`、`_on_hurt:9177`、`_item_crit:7382` |
| 其他装备触发 | 反应装备读取刚触发的格子，并按左右或任意位置规则响应。连锁闪电可以再次激活另一件装备，其造成的伤害取决于被激活的效果。 | `_notify_reactors:3593`、`_react:3724`、`_chain_strike:7558` |
| 消耗品 | 检查余量，按药效依次尝试各条效果。至少一个效果成功才进入使用后的处理。使用会派发 `on_consumable_use`，耗尽时再派发 `on_consumed`。 | `_sip_consumable:6579`、`_apply_consume:6212` |

有 478 件定义了至少一个触发槽，66 件同时有主副槽。`trigger_effect_2` 是同一槽的附加效果，`trigger2_type` 定义另一套时机。例如锁子甲 `chest_rare` 的主槽每 4.75 秒给 1 格挡，并使装备永久成长 1 格挡；另一个槽在攀登模式受到未被格挡的伤害时给 3 格挡。主槽成长后，本场计时还会变慢。通用处理见 `EquipmentItem.second_trigger:2170`、`_fire_trigger_effect:7290` 和 `_second_effect_live:7370`。

## 哪些数值最后变成伤害

| 机制 | 结算关系 | 代码入口（默认 `combat_resolver.gd`） |
| --- | --- | --- |
| 普攻 | 单体英雄攻击先从有效攻击出发，依次处理暴击倍率、双倍判定和情境倍率，再加入特定状态奖励，经过减伤和格挡。弓的 `+Dmg this swing`、法杖的法力加攻会改这次攻击使用的面板。 | `hit_damage:8540`、`_do_single_target_attack:8586`、`_mitigated_before_ward:10875`、`_fire_bow:6877`、`_cast_spell:6966` |
| 即时装备伤害 | 普通 `smite` 使用本次触发值，格挡池最多吸收向上取整的一半。`reality_breaker` 的 `smite_half_hp` 则取自身当前 HP 整除 10 加自己的格挡池整除 2，上限为目标最大 HP 的 25%，至少 1；目标格挡可以吸收整笔。 | `_apply_trigger_core:8232`、`_smite_hit:10440`、`_apply_trigger_core:8301` |
| 状态跳动 | 施加状态时记录层数与每层强度。灼烧跳伤按层数乘每层强度并应用灼烧抗性；毒还有特定模式下的生命比例项和抗性。`status_ticked` 同时用于伤害和治疗，读取时必须检查状态 ID。 | `CombatantRuntime.dot_tick_damage:2187`、`tick_statuses_step:11452` |
| 引爆及命中连锁 | 流血爆发消耗已有流血，按已累积伤害与适用的爆发加成扣血。`emberbreaker` 走另一条路径，消耗目标灼烧层数，以层数 × 装备系数 × 持有者有效攻击计算 `chain` 伤害。基础系数为 35%。 | `_trigger_bleed:9366`、`_resolve_item_chain:9467` |
| 反伤 | 荆棘以防守方的荆棘数值为基础。满足缩放条件时还会计入来袭伤害的一部分。反击先消耗原攻击者的格挡池，再对其扣血。 | `_apply_thorns:9515`、`_thorns_strike:9543` |
| 属性、治疗、资源 | `gain_atk` 修改攻击，`gain_armor` 授予格挡，`heal` 恢复生命；金币、复制或补弹等效果也可能派发“装备触发”。只有沿对应分支走到扣血才产生伤害。 | `_apply_trigger_core:7766`、`_apply_consume:6212` |

`_trigger_amount:5171` 会根据装备规则读取当前状态、属性或摆放计数，然后应用该装备的计数上限。同一件装备还可能受到等级成长、装备暴击或重复触发影响。核对一笔大数时，要看它是一次提高后的触发、连续几次触发，还是先叠状态、随后由另一件装备引爆。`deal_damage:10469` 在扣除生命前发出 `damage_dealt`，该信号的 `target.current_hp` 对应扣血前的生命。

## 一段真实的结算顺序

第 10 场对 `タカチコ` 的记录中，`seq=100–108` 依次出现以下事件。

| 序号 | 战斗记录 | 归属 |
| --- | --- | --- |
| 100–102 | 玩家暴击，对手收到 `physical = 222` | 角色攻击 |
| 103–104 | 施加状态，战报点名 4 级菜刀施加流血 | 装备的暴击触发槽 |
| 105–106 | 流血爆发，对手收到 `bleed = 29` | 此时目标身上的流血总量，已有层数也可能参与 |
| 107–108 | 玩家因恐惧受到 `physical = 14` | 本次受击者是玩家本人 |

这段事件中对手的两笔伤害合计 251。只按相邻时间或伤害类型汇总，还会把打在玩家自己身上的 14 点算进去。[本场 JSONL](</home/glp/.local/share/Steam/steamapps/compatdata/5200620/pfx/drive_c/users/steamuser/AppData/Roaming/Godot/app_userdata/Dungeonbound/battle_records/2026-12-08T16-41-21_340_1473078837_10.jsonl:101>)

## 覆盖范围

索引覆盖 782 个基础 ID、18 种配置触发时点、17 种条件和 109 个带命名空间的效果标识，其中包含 77 个槽效果、27 个消耗效果、4 个命中连锁效果和 1 个额外反应效果。多个标识可以共用处理分支。每个标识均核对到本版本游戏脚本的分支；199 个有效机制字段均附有代码引用，引用本身可能是读取或写入。实战举例来自已有记录，尚未逐件独立测量 782 件装备，也未枚举锻造、融合和升级能够产生的所有变体。
