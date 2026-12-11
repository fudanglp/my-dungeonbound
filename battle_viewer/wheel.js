'use strict';
const labels = {
  gold: '金币', coins: '金币', relic: '遗物', fusion: '融合', buff: '增益',
  curse: '诅咒', hex: '诅咒', damage: '伤害', heal: '治疗', blessing: '祝福',
  upgrade: '升级', empty: '空奖格'
};
const messages = {
  outside: '等待进入命运之轮', spinning: '命运之轮正在结算', used: '本次转动已完成',
  unavailable: '等待读取本局状态', offline: '等待游戏内读取器连接', error: '读取失败，正在重试'
};
function render(state) {
  let context = '', detail = '';
  let verdict = messages[state.status] || messages.error;
  if (state.status === 'ready') {
    context = `第 ${state.floor} 层 · 本站第 ${state.spin} 次`;
    const name = labels[state.segment] || state.segment || '未知奖格';
    verdict = `下一次「${name}」`;
    detail = state.reward_stake == null ? '' : `奖励赌注 ${state.reward_stake}`;
  }
  document.getElementById('context').textContent = context;
  document.getElementById('verdict').textContent = verdict;
  const note = document.getElementById('detail');
  note.textContent = detail;
  note.hidden = !detail;
  const sequence = document.getElementById('sequence');
  sequence.replaceChildren();
  if (state.status === 'ready' && Array.isArray(state.sequence)) {
    for (const entry of state.sequence) {
      const item = document.createElement('li');
      item.textContent = `第 ${entry.spin} 次　${labels[entry.segment] || entry.segment || '未知奖格'}`;
      sequence.append(item);
    }
    sequence.hidden = false;
  } else {
    sequence.hidden = true;
  }
}
async function refresh() {
  try {
    const response = await fetch('/api/wheel', {cache: 'no-store', signal: AbortSignal.timeout(5000)});
    if (!response.ok) throw Error();
    render(await response.json());
  } catch { render({status: 'error'}); }
  finally { setTimeout(refresh, 1000); }
}
refresh();
