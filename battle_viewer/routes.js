'use strict';
const rooms = {
  ENEMY: ['怪物', '与本层怪物交战。'], ELITE: ['精英', '与本层精英交战。'],
  CHALLENGER: ['挑战者', '与对手阵容交战。'], BOSS: ['首领', '与本层首领交战。'],
  SHOP: ['商店', '可以花费金币购买装备。'], TREASURE: ['宝箱', '打开宝箱领取战利品。'],
  SHRINE: ['神龛', '进入神龛事件。'], LADDER: ['楼梯', '通往下一层。'], EXIT: ['出口', '离开本层。']
};
const shrines = {
  FUSE: ['融合熔炉', '选两件符合条件的装备进行融合，可预览以哪件为基底。'],
  CURSE: ['诅咒神龛', '为选中的装备附加一项增益和一项诅咒，确认前可查看两项词条。'],
  WHEEL: ['命运转盘', '花金币旋转，可能获得金币、战利品或遗物，也可能遇到负面结果。连续旋转费用递增。'],
  ATTUNE: ['亲和熔炉', '为装备添加或替换角色的亲和标签，可用选项取决于放入的装备。'],
  ALTAR: ['升级祭坛', '选择一件尚未达到等级上限的装备升级。'],
  BLESS: ['祝福', '获得永久属性加成。'],
  CAMPSITE: ['营地', '休息恢复生命，清除身上的异常状态。'],
  DISMANTLE: ['拆解台', '拆解装备，保留部分属性。'],
  UNCURSE: ['净化泉', '清除装备上的诅咒。'],
  SLOT_BLESS: ['符文基座', '为装备棋盘上的位置添加符文效果。'],
  COLLECTOR: ['收藏家', '交付符合要求的装备以获得报酬。'],
  MEGA_FORGE: ['大型熔炉', '将多件装备组合成一件。'],
  GENIE: ['精灵', '与精灵互动并选择愿望。'],
  GAMBLE: ['赌徒熔炉', '赌一件装备的强化结果，可能升级、获得词条或损毁。'],
  ALCHEMY: ['炼金熔炉', '组合药剂。'],
  SANCTIFY: ['圣化祭坛', '预览祝福并圣化装备，可解除其诅咒。'],
  UNSOCKET: ['宝石拆卸台', '从符合条件的装备上取下宝石。'],
  SLOTS: ['老虎机', '进行一次随机抽取。'], COOP_FORGE: ['合作熔炉', '多人合作锻造。'],
  DRAFT: ['选秀神龛', '从选秀选项中选择。'], CHEST: rooms.TREASURE,
  SHOP: rooms.SHOP, ROGUE_SHOP: rooms.SHOP, EMPTY: ['空房间', '此次未抽到神龛事件。']
};
const get = id => document.getElementById(id);
let snapshot;
function element(tag, text, cls) {
  const node = document.createElement(tag);
  if (text != null) node.textContent = text;
  if (cls) node.className = cls;
  return node;
}
function render(data) {
  get('paths').replaceChildren();
  get('route-title').textContent = data.waiting ? `第 ${data.floor} 层 · 路线预览` : '路线预览';
  if (!data.waiting) {
    get('source').textContent = data.source === 'awaiting_reader' ? '等待选路数据。下次启动游戏后，进入选路界面即可自动读取。' : '等待游戏进入选路界面…';
    return;
  }
  get('source').textContent = data.source === 'live' ? '当前选路界面 · 按经过顺序排列' : '根据本局存档种子重建 · 按经过顺序排列';
  for (const path of data.paths) {
    const card = element('section', null, 'route-card');
    const header = element('div', null, 'heading');
    header.append(element('h2', `路线 ${path.number}`));
    if (path.gold != null) header.append(element('b', `终点 +${path.gold} 金币`, 'gold'));
    card.append(header);
    const list = element('ol');
    for (const stop of path.stops) {
      const hidden = stop.unknown && !get('reveal').checked;
      const shrine = shrines[stop.shrine_kind];
      const [name, description] = shrine || rooms[stop.kind] || [stop.kind, ''];
      const station = element('li');
      const title = shrine ? name : (stop.label === 'Elite' ? '精英' : stop.label || name);
      station.append(element('strong', hidden ? '未知站点' : title));
      if (stop.unknown) station.append(element('small', '问号', 'tag t1'));
      if (!hidden) {
        if (stop.shrine_source) station.append(element('small', stop.shrine_source === 'named' ? '地图已指定' : '种子预测', 'tag t1'));
        station.append(element('p', `${description && (shrine || !stop.label) ? description + '　' : ''}地图坐标 (${stop.x}, ${stop.y})`, 'muted'));
      }
      list.append(station);
    }
    card.append(list);
    get('paths').append(card);
  }
  if (data.paths.some(path => path.stops.some(stop => stop.shrine_source === 'prediction'))) {
    get('source').textContent += '。神龛按当前装备和上一间事件推算，进房前条件变化可能改变结果。';
  }
}
async function refresh() {
  try {
    const response = await fetch('/api/routes');
    if (!response.ok) throw Error('route data unavailable');
    const next = await response.json();
    if (JSON.stringify(snapshot) !== JSON.stringify(next)) render(next);
    snapshot = next;
    get('sync').textContent = '本机路线 · 自动刷新';
  } catch {
    get('sync').textContent = '读取失败 · 正在重试';
  } finally { setTimeout(refresh, 2000); }
}
get('reveal').onchange = () => { if (snapshot) render(snapshot); };
refresh();
