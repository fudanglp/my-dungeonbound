'use strict';
const $ = id => document.getElementById(id);
const el = (tag, text, cls) => {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (cls) node.className = cls;
  return node;
};
const clock = new Intl.DateTimeFormat('zh-CN', {hour:'2-digit', minute:'2-digit', second:'2-digit', hour12:false});
const day = new Intl.DateTimeFormat('zh-CN', {year:'numeric', month:'2-digit', day:'2-digit'});
const groups = ['全部','战报','伤害','状态','装备','其他'];
const state = {battles:[], id:null, version:null, events:[], group:'全部', request:0};
const labels = {
  battle_started:'战斗开始', squad_cleared:'敌方队伍已清除', player_died:'玩家阵亡', battle_drawn:'战斗平局',
  enemy_engaged:'遭遇对手', enemy_defeated:'击败敌人', enemy_fled:'敌人逃离', hero_fell:'角色倒下',
  damage_dealt:'造成伤害', hit_crit:'暴击', attack_dodged:'闪避', turn_resolved:'回合结算',
  status_applied:'施加状态', status_ticked:'状态跳动', status_expired:'状态结束',
  equip_piece_triggered:'装备触发', equip_piece_timer_fired:'装备计时器触发', equip_piece_shattered:'装备破碎',
  equip_piece_stun_skipped:'装备眩晕，跳过触发', equip_chain_lightning:'装备连锁',
  mana_changed:'法力变化', rival_mana_changed:'对手法力变化', player_attack_played:'玩家攻击',
  enemy_attack_played:'敌方攻击', mate_attack_played:'队友攻击', hero_attack_windup:'角色准备攻击'
};
const damageTypes = {physical:'物理', magic:'魔法', bleed:'流血', chain:'连锁'};
const kinds = {monster:'怪物', rival_build:'异步对手阵容', own_build:'自己的历史阵容', bot_build:'机器人阵容'};
const tones = {'胜利':'win','战败':'loss','平局':'draw','未结算':'neutral'};
const nameOf = obj => obj?.display_name || obj?.id || '';
const titleOf = b => b.enemies.join('、') || `战斗 ${b.number}`;
const seconds = us => (us / 1000000).toFixed(2);
const resultBadge = b => el('span', b.outcome, `badge ${tones[b.outcome]}`);
function groupOf(event) {
  if (event === 'line_added') return '战报';
  if (['damage_dealt','hit_crit','attack_dodged'].includes(event)) return '伤害';
  if (event.startsWith('status_')) return '状态';
  if (event.startsWith('equip_')) return '装备';
  return '其他';
}
function describe(r) {
  if (r.event === 'line_added') return r.plain;
  if (r.event === 'damage_dealt') return `${nameOf(r.target) || '目标'}受到 ${r.amount} 点${damageTypes[r.dmg_type] || r.dmg_type || ''}伤害`;
  const parts = [labels[r.event] || r.event];
  for (const obj of [r.attacker,r.hero,r.enemy,r.target,r.status,r.placement?.item,r.from_placement?.item,r.to_placement?.item]) {
    if (nameOf(obj)) parts.push(nameOf(obj));
  }
  if (r.amount != null) parts.push(String(r.amount));
  if (r.current != null) parts.push(String(r.current));
  return parts.join(' · ');
}
function renderList() {
  const q = $('search').value.trim().toLowerCase();
  const list = state.battles.filter(b => titleOf(b).toLowerCase().includes(q));
  const frag = document.createDocumentFragment();
  let previousDay = '';
  for (const b of list) {
    const date = new Date(b.started), dateLabel = day.format(date);
    if (previousDay !== dateLabel) frag.append(el('p',dateLabel,'date'));
    previousDay = dateLabel;
    const btn = el('button',null,'battle');
    btn.setAttribute('aria-current', b.id === state.id ? 'true':'false');
    const top = el('div',null,'battle-top');
    top.append(el('strong',titleOf(b)),resultBadge(b));
    btn.append(top,el('small',`${clock.format(date)}　·　${b.count} 个事件`));
    btn.onclick = () => selectBattle(b);
    frag.append(btn);
  }
  $('battles').replaceChildren(list.length ? frag : el('p','没有匹配的对战','muted'));
  $('count').textContent = `${state.battles.length} 场`;
}
function renderTimeline() {
  const q = $('query').value.trim().toLowerCase();
  const rows = state.events.filter(r => (state.group === '全部' || state.group === groupOf(r.event)) && (!q || `${describe(r)} ${JSON.stringify(r)}`.toLowerCase().includes(q)));
  const frag = document.createDocumentFragment();
  for (const r of rows) {
    const box = el('details',null,'row');
    box.id = `seq-${r.seq}`;
    const summary = el('summary');
    const group = groupOf(r.event);
    summary.append(el('span',`#${r.seq}`,'seq'),el('time',`+${seconds(r.elapsed_us)}s`),el('span',group,`tag t${groups.indexOf(group)}`),el('span',describe(r),'description'));
    box.append(summary);
    box.ontoggle = () => {
      if (box.open && !box.querySelector('pre')) box.append(el('pre',JSON.stringify(r,null,2)));
    };
    frag.append(box);
  }
  $('events').replaceChildren(rows.length ? frag : el('p','没有符合条件的事件','muted'));
  $('shown').textContent = `${rows.length} / ${state.events.length}`;
  for (const btn of $('filters').children) btn.setAttribute('aria-pressed',String(btn.textContent === state.group));
}
function jump(seq) {
  state.group = '全部'; $('query').value = ''; renderTimeline();
  const row = $(`seq-${seq}`);
  if (row) { row.open = true; row.scrollIntoView({block:'center'}); }
}
function renderDetail(b, data) {
  const rows = data.events;
  const engaged = rows.find(r => r.event === 'enemy_engaged');
  const date = new Date(b.started);
  $('when').textContent = `${day.format(date)}　/　${clock.format(date)}　${kinds[engaged?.opponent?.kind] || ''}`;
  $('title').textContent = titleOf(b);
  $('outcome').replaceChildren(resultBadge(b));
  const damage = rows.filter(r => r.event === 'damage_dealt');
  const peak = damage.reduce((best,r) => (!best || r.amount > best.amount) ? r : best,null);
  const metric = (label,value,unit) => {
    const node = el('div',null,'metric');
    node.append(el('span',label),el('strong',value),el('small',unit)); return node;
  };
  const max = metric('单次最高伤害',peak?.amount ?? '—',peak ? `目标 · ${nameOf(peak.target) || '未知'}` : '无伤害回调');
  if (peak) {
    const go = el('button','定位事件 ↗','goto'); go.onclick = () => jump(peak.seq); max.append(go);
  }
  $('metrics').replaceChildren(metric('记录时长',seconds(b.elapsed),'秒'),metric('伤害回调',damage.length,'次'),max);
  const items = new Map();
  for (const r of rows) {
    const item = r.placement?.item;
    if (r.event !== 'equip_piece_triggered' || !item) continue;
    const key = item.id || nameOf(item);
    const v = items.get(key) || {item,count:0,seq:r.seq}; v.count++; items.set(key,v);
  }
  $('equipment').hidden = !items.size;
  $('items').replaceChildren(...Array.from(items.values(),v => {
    const btn = el('button',null,'item');
    const base = (v.item.id || '').split('#')[0];
    if (/^[\w-]+$/.test(base)) {
      const img = document.createElement('img'); img.alt = ''; img.src = `/sprites/${base}.png`; img.onerror = () => img.remove(); btn.append(img);
    }
    btn.append(el('span',nameOf(v.item)),el('small',`×${v.count}`));
    btn.title = '定位首次触发'; btn.onclick = () => jump(v.seq); return btn;
  }));
  $('warning').hidden = !data.skipped;
  $('warning').textContent = `有 ${data.skipped} 行记录无法解析`;
  $('detail').hidden = false; $('empty').hidden = true; renderTimeline();
}
async function json(url) {
  const response = await fetch(url);
  if (!response.ok) throw Error(String(response.status));
  return response.json();
}
async function selectBattle(b) {
  const request = ++state.request;
  if (state.id !== b.id) {
    state.group = '全部'; $('query').value = ''; state.version = null; state.id = b.id;
    $('detail').hidden = true; $('empty').hidden = false; $('empty').textContent = '正在读取事件…';
    history.replaceState(null,'',`#${b.id}`); renderList();
  }
  try {
    const data = await json(`/api/battles/${encodeURIComponent(b.id)}`);
    if (request !== state.request) return;
    state.events = data.events; state.version = b.version; renderDetail(b,data);
  } catch {
    if (request === state.request) { $('empty').hidden = false; $('empty').textContent = '读取失败，正在重试…'; }
  }
}
async function refresh() {
  try {
    const list = await json('/api/battles');
    const changed = JSON.stringify(list) !== JSON.stringify(state.battles);
    state.battles = list;
    if (changed || !list.length) renderList();
    const desired = state.id || location.hash.slice(1);
    const selected = list.find(b => b.id === desired) || list[0];
    if (selected && (selected.id !== state.id || selected.version !== state.version)) await selectBattle(selected);
    if (!selected) {
      state.request++; state.id = null; state.version = null; $('detail').hidden = true;
      $('empty').hidden = false; $('empty').textContent = '暂无战斗记录。完成一场战斗后，这里会自动更新。';
    }
    $('sync').textContent = '本机记录 · 自动刷新';
  } catch { $('sync').textContent = '连接中断 · 正在重试'; }
  setTimeout(refresh,3000);
}
for (const group of groups) {
  const btn = el('button',group); btn.onclick = () => {state.group = group; renderTimeline();}; $('filters').append(btn);
}
$('query').oninput = renderTimeline; $('search').oninput = renderList; refresh();
