'use strict';
const outcomes = {break: '损毁', curse: '诅咒', affinity: '亲和', upgrade: '升级', jackpot: '大奖'};
const messages = {
  outside: '等待进入赌徒熔炉', spinning: '本次锻造正在结算', used: '本次锻造已完成',
  at_peak: '这件装备已达上限，请换一件装备', unavailable: '等待读取本局状态',
  offline: '等待游戏内读取器连接', error: '读取失败，正在重试'
};
function render(state) {
  let context = '', detail = '';
  let verdict = messages[state.status] || messages.error;
  if (state.status === 'ready' && outcomes[state.outcome]) {
    context = `第 ${state.floor} 层 · 本站第 ${state.attempt} 次 · 落点 ${(state.stop * 100).toFixed(2)}%`;
    const conditional = !state.item && ['curse', 'affinity'].includes(state.section);
    verdict = (conditional ? '指针落在' : '下一次') + '「' + outcomes[state.outcome] + '」';
    detail = conditional ? '放入装备后显示它的实际结果。' : state.item;
    if (state.tags) detail += ' · ' + (state.tags[0] ? state.tags.join(' → ') : `获得 ${state.tags[1]}`);
    if (state.section !== state.outcome) detail += ` · 指针落在「${outcomes[state.section]}」，这件物品会升级。`;
  }
  document.getElementById('context').textContent = context;
  document.getElementById('verdict').textContent = verdict;
  const note = document.getElementById('detail');
  note.textContent = detail;
  note.hidden = !detail;
}
async function refresh() {
  try {
    const response = await fetch('/api/forge', {cache: 'no-store', signal: AbortSignal.timeout(5000)});
    if (!response.ok) throw Error();
    render(await response.json());
  } catch {
    render({status: 'error'});
  } finally {
    setTimeout(refresh, 1000);
  }
}
refresh();
