(() => {
'use strict';
const $ = id => document.getElementById(id);
const key = document.querySelector('meta[name="pulse"]').content;
const params = new URLSearchParams(location.search);
const standalone = location.protocol === 'file:' || key === '__DEMO__' || key === '__LOCAL_KEY__';
const fake = () => standalone || location.hash === '#demo';
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/i;
const now = () => Math.floor(Date.now()/1000);
const read = (k,d) => { try { return JSON.parse(localStorage.getItem('pulse-island-v1.'+k)) ?? d } catch { return d } };
function save(k,v) {try { localStorage.setItem('pulse-island-v1.'+k, JSON.stringify(v)) } catch {}}
const esc = str => String(str ?? '').replace(/[&<>"']/g, x => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[x]));
const lang = params.get('lang') || read('lang',navigator.language);
let zh = /^zh(?:-|$)/i.test(lang);
let privacy = params.has('privacy') ? params.get('privacy') === '1' : read('privacy',false);
const pair = (cn,en) => zh ? cn : en;
const copy = {
  menu:['打开导航','Open navigation'],close:['关闭','Close'],search:['搜索任务','Search tasks'],workspace:['工作区','Workspace'],status:['任务状态','Status'],
  cards:['卡片视图','Card view'],rows:['列表视图','List view'],recent:['最近动态','Recent activity'],activity:['全部动态','Activity'],
  board:['任务看板','Task board'],about:['数据说明','About the data'],all:['全部','All'],unread:['未读','Unread'],starred:['星标','Starred'],
  run:['执行中','Running'],ask:['等我处理','Needs input'],open:['待跟进','Follow-up'],wait:['等待中','Waiting'],done:['已完成','Completed'],
  manual:['手动','Manual'],timer:['定时','Scheduled'],pending:['待运行','Pending'],turnEnded:['本轮结束','Turn ended'],
  nextRun:['下次','Next'],lastRun:['上次触发','Last triggered'],due:['原计划','Planned'],noRun:['尚无触发记录','No runs yet'],
  tomorrow:['明天','Tomorrow'],unknownTime:['时间待定','Time pending'],thread:['所属对话','Conversation'],
  once:['单次','Once'],hourly:['每小时','Hourly'],daily:['每天','Daily'],weekly:['每周','Weekly'],monthly:['每月','Monthly'],
  yearly:['每年','Yearly'],interval:['按间隔','Repeating'],scheduled:['按计划','On schedule'],
  manualNote:['本轮手动对话已结束，实际结果请回原对话核对。','The manual turn has ended. Check the conversation for the outcome.'],
  mixed:['同一会话的最近手动轮次和每项启用中的定时任务分开显示。定时任务按下次计划时间排序，实际触发时间可能略有差异。运行时也会出现在「执行中」，在「全部」只计一次。','The latest manual turn and each active schedule have separate rows. Scheduled tasks are sorted by their next planned run. Actual start times can vary. A running schedule also appears in Running and counts once in All.'],
  start:['开始本轮任务','Started a new turn'],end:['本轮对话结束','Turn finished'],abort:['本轮已中断','Turn interrupted'],
  command:['运行本地命令','Ran a local command'],edit:['编辑文件','Edited a file'],searchAction:['检索网页','Searched the web'],
  image:['处理图片','Worked on an image'],tool:['调用工具','Used a tool'],agent:['协调子任务','Coordinated a subtask'],
  approval:['请求确认操作','Requested approval'],action:['执行操作','Performed an action'],unknown:['暂无操作记录','No recorded actions'],
  demo:['演示模式','Demo mode'],paused:['演示暂停','Paused'],sample:['模拟数据','Demo data'],pause:['暂停演示','Pause demo'],play:['继续演示','Resume demo'],
  sync:['本机同步','Local sync'],refresh:['刷新本机记录','Refresh local data'],loading:['正在读取记录…','Loading tasks…'],error:['同步中断','Sync offline'],
  protect:['隐藏任务标题','Hide task titles'],reveal:['显示任务标题','Show task titles'],private:['隐私模式','Privacy mode'],
  timeframe:['时间范围','Time range'],today:['今天','Today'],week:['近 7 天','7 days'],month:['近 30 天','30 days'],any:['全部日期','All time'],
  sort:['任务排序','Sort tasks'],priority:['状态优先','By status'],latest:['最近更新','Latest first'],oldest:['最早更新','Oldest first'],
  notRead:['当前数据源不支持未读回执，无法判断哪些结果尚未查看。','Read receipts are unavailable. Unread results cannot be identified.'],
  noReceipt:['无已读回执','No read receipt'],noSource:['本机记录暂不可用。','Local task records are unavailable.'],
  partial:['部分本机记录无法读取，结果可能不完整。','Some local records could not be read. Tasks may be missing.'],
  noIndex:['未找到可用的本机索引。','No local index is available.'],
  retry:['重试','Retry'],reset:['查看所有任务','Show all tasks'],none:['当前范围没有任务','No matching tasks'],
  empty:['调整搜索内容、状态或日期范围后再试。','Try another search, status or time range.'],
  noStars:['点任务右上角的星标，方便之后找到它。','Star a task to keep it here.'],
  noUnread:['没有符合筛选条件的未读结果。','No unread results match these filters.'],
  noEvents:['暂无近期执行记录','No recent activity'],details:['任务详情','Task details'],feed:['执行记录','Action history'],
  star:['添加星标','Star task'],unstar:['取消星标','Remove star'],openIn:['回到 Codex','Open in Codex'],
  leaveUnread:['在这里查看详情不会将 Codex 对话标为已读。','Viewing details here keeps the Codex conversation unread.'],
  privacyNote:['隐私模式已隐藏任务标题、定时时间和定时活动。搜索仅匹配代号。','Privacy mode hides titles, schedule times and scheduled activity. Search uses aliases only.'],
  minutes:['近 30 分钟','Last 30 min'],spent:['本轮用时','Turn duration'],updated:['最后更新','Last update'],
  scope:['日期筛选保留跨日未读、执行中、等我处理和定时任务。','Date filters keep unread, running and scheduled tasks and input requests from earlier days.'],
  demoNote:['演示仅使用虚构任务，所有状态和活动均在浏览器内生成。','Demo tasks and activity are fictional and generated in this browser.'],
  sources:['本机数据','Local data'],readOnly:['页面可见时每 5 秒读取本机的任务记录。只显示任务名、状态、操作类别和时间。','While visible, this page checks local tasks every five seconds. It shows titles, statuses, action types and times.'],
  blue:['蓝点来自 Codex 本机未读回执。每个会话只计一次，未读列表优先显示已完成的结果。回执可能与侧栏不同步，查看这里的详情不会改变回执。','Blue dots come from local Codex receipts. Each thread counts once, with completed results first under Unread. Receipts can differ from the sidebar. Opening details here leaves them unchanged.'],
  explain:['每根柱对应本轮一分钟内记录到的操作，越靠右越近。柱高按该任务的峰值缩放，不能用来推算完成百分比。','Each bar shows one minute of recorded actions in this turn, newest on the right. Heights are scaled to each task’s peak and do not measure completion.'],
  local:['星标和偏好只保存在此浏览器。隐私模式用临时代号替换标题，打开原对话仍会显示实际内容。','Stars and preferences stay in this browser. Privacy mode uses temporary labels. Opening Codex reveals the original conversation.'],
  unavailable:['此任务暂未出现在当前记录中','This task is not in the current data'],
  personal:['任务名称已隐藏','Task titles hidden'],read:['已读','Read']
};
const t = k => copy[k]?.[zh ? 0 : 1] ?? '';
const symbols = {
 menu:'M3 5h18M3 12h18M3 19h18', close:'M6 6l12 12M6 18 18 6',
 search:'M18 10.5a7.5 7.5 0 1 1-15 0 7.5 7.5 0 0 1 15 0Zm-2 5.5 5 5',
 info:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0ZM12 11v5M12 7.5h.01',
 pulse:'M2 12h5l3-9 4 18 3-9h5', closeEye:'m3 3 18 18M10 5.2C15.5 4 20 8 22 12a17 17 0 0 1-3 4M6 6.9A17 17 0 0 0 2 12q6 10 15 6M9 9q-1 7 6 6',
 eye:'M2 12Q12-2 22 12Q12 26 2 12ZM15.1 12a3.1 3.1 0 1 1-6.2 0 3.1 3.1 0 0 1 6.2 0Z',
 refresh:'M20.5 10A8.5 8.5 0 0 0 5 7l-2 3m0-6v6h6M3.5 14A8.5 8.5 0 0 0 19 17l2-3m0 6v-6h-6',
 grid:'M3 3h7v7H3ZM14 3h7v7h-7ZM3 14h7v7H3ZM14 14h7v7h-7Z',
 rows:'M8 5h13M8 12h13M8 19h13M3 5h.3M3 12h.3M3 19h.3',
 calendar:'M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2ZM7 3v4M17 3v4M3 10h18',
 sort:'M3 5h15M3 11h11M3 17h7M18 10v11l-3-3m3 3 3-3', down:'m6 9 6 6 6-6',
 star:'m12 2 3.1 6.45 7 1.02-5.05 5 .99 7.03L12 18.15 5.8 21.5l1.15-7.03-5.05-5 7-1.02Z',
 play:'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0ZM10 8l6 4-6 4Z',
 expand:'M7 7h10v10M6 18 17 7', clock:'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0ZM12 6v6l4 2',
 run:'M12 2a10 10 0 1 1-9 5.7M5 5l.4-.4M8.3 2.7h.1',
 ask:'M12 2a10 10 0 1 1 0 20 10 10 0 0 1 0-20Zm0 5v6m0 4h.01',
 wait:'M5 3h14m-14 18h14M6 3c0 6 3 6 6 9 3-3 6-3 6-9m0 18c0-6-3-6-6-9-3 3-6 3-6 9',
 open:'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0ZM9 9v6m6-6v6',
 done:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0ZM7.5 12l3 3 6-6',
 command:'m4 6 6 6-6 6m9 0h7', edit:'m15 5 4 4M4 16l-1 5 5-1L21 7l-4-4Z',
 image:'M3 3h18v18H3ZM3 16l5-5 5 5 3-3 5 5M15 8h.1',
 tool:'M8 4 2 12l6 8M16 4l6 8-6 8',
 agent:'M9 3h6v5H9ZM3 16h6v5H3ZM15 16h6v5h-6ZM6 16v-4h12v4M12 8v4',
 end:'m4 12 5 5 11-11', abort:'M6 6l12 12M6 18 18 6'
};
function icon(k,z=17) {return `<svg width="${z}" height="${z}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${symbols[k] || symbols.pulse}"/></svg>`}
function label(el,txt) {el.title=txt;el.setAttribute('aria-label',txt)}
document.querySelectorAll('[data-symbol]').forEach(el=>el.innerHTML=icon(el.dataset.symbol));
function options(el, pairs) {
  el.innerHTML=pairs.map(([v,k])=>`<option value="${v}">${t(k)}</option>`).join('');
}
const states=['run','ask','wait','open','done','timer'];
const frequencies=['once','hourly','daily','weekly','monthly','yearly','interval','scheduled','hidden'];
const hideSchedule=row=>isTimer(row)&&(privacy||row.frequency==='hidden');
const isTimer=row=>row.kind==='timer';
const manualEnd=row=>row.kind==='manual'&&row.status==='done';
const inGroup=(row,k)=>k==='timer'?isTimer(row):!states.includes(k)||row.status===k;
const bySchedule=(a,b)=>(a.nextRun||Infinity)-(b.nextRun||Infinity)||b.updated-a.updated||a.id.localeCompare(b.id);
let demo=fake(), group='board', tab='all', mode=read('mode','grid'), range=1, orderBy='priority', cap=24, feedCap=55;
let origin=now(), synced=origin, paused=false, data=null, error=false, cursor=0, request=null;
let drawerKey=null, lastFocus=null, handle=null;
let target=params.get('task');
function hideTarget() {
  if(!privacy||!params.has('task'))return;
  const next=new URL(location.href);next.searchParams.delete('task');
  try {history.replaceState(null,'',next)} catch {}
}
hideTarget();
let favorites=new Set(read('favorites',[]));
const nicknames=new Map();
const pad=n=>String(n).padStart(2,'0');
const time=s=>{const d=new Date(s*1000);return [d.getHours(),d.getMinutes(),d.getSeconds()].map(pad).join(':')};
const day=s=>{const d=new Date(s*1000);return pad(d.getMonth()+1)+'/'+pad(d.getDate())};
const minute=s=>Math.floor(s/60);
const shortTime=s=>!s?'—':day(s)===day(synced)?time(s):day(s)+' '+time(s).slice(0,5);
const duration=x=>{x=Math.max(0,x);return (x>=3600?pad(Math.floor(x/3600))+':':'')+pad(Math.floor(x/60)%60)+':'+pad(x%60)};
const baseClock=()=>demo?now():Math.min(now(),synced+10);
function nameOf(row) {
  const n=nicknames.get(row.id);
  if(privacy)return pair('任务 ','Task ')+n;
  return row.title || pair('未命名任务 ','Untitled task ')+n;
}
const actionLabels=['start','end','abort','command','edit','search','image','tool','agent','approval'];
function actionKey(event) {
  if(!event)return 'unknown';
  return actionLabels.includes(event.text)?event.text:actionLabels.includes(event.kind)?event.kind:'action';
}
const actionName=ev=>t(actionKey(ev)==='search'?'searchAction':actionKey(ev));
function stateOf(row) {
  if(manualEnd(row))return t('turnEnded');
  if(row.status==='timer')return t('pending');
  if(row.status==='open'&&row.state==='aborted')return pair('已中断','Interrupted');
  if(row.status==='open'&&row.state==='failed')return pair('失败','Failed');
  return t(row.status);
}
function planned(row) {
  if(!row.nextRun)return t('unknownTime');
  const run=new Date(row.nextRun*1000);
  const today=new Date(synced*1000),tomorrow=new Date(synced*1000);
  tomorrow.setDate(tomorrow.getDate()+1);
  const stamp=run.toDateString()===today.toDateString()?t('today'):
    run.toDateString()===tomorrow.toDateString()?t('tomorrow'):day(row.nextRun);
  return t(row.nextRun<synced-60?'due':'nextRun')+' · '+stamp+' '+time(row.nextRun).slice(0,5);
}
const parentOf=row=>isTimer(row)&&row.threadId?data?.tasks.find(task=>task.id===row.threadId&&!isTimer(task)):null;
function description(row) {
  if(isTimer(row))return hideSchedule(row)?t('personal'):planned(row);
  if(manualEnd(row))return t('updated')+' · '+shortTime(row.updated);
  if(!row.events.length) return t('unknown');
  const s=actionName(row.events[0]);
  return s+' · '+shortTime(row.events[0].ts);
}
function language() {
  document.documentElement.lang=zh?'zh-CN':'en';
  document.title='Pulse Island · '+t('board');
  $('language').textContent=pair('EN','中文');
  label($('language'),pair('Switch to English','切换到中文'));
  label($('query'),t('search'));
  document.querySelectorAll('[data-label]').forEach(el=>label(el,t(el.dataset.label)));
  document.querySelectorAll('[data-copy]').forEach(el=>el.textContent=t(el.dataset.copy));
  label($('views'),t('workspace'));label($('statuses'),t('status'));
  options($('dateRange'),[[1,'today'],[7,'week'],[30,'month'],[0,'any']]);
  $('dateRange').value=range;
  label($('dateRange'),t('timeframe'));$('dateRange').title=t('scope');
  options($('sort'),[['priority','priority'],['latest','latest'],['oldest','oldest']]);
  $('sort').value=orderBy;label($('sort'),t('sort'));
}
function html(id,content) {
  const el=$(id);
  if(privacy)content=content.replace(/[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}/gi,id=>'private-'+(nicknames.get(id)||'item'));
  if(el._content===content)return;
  const active=el.contains(document.activeElement)?document.activeElement.dataset.keep:null;
  const y=el.scrollTop;
  el.innerHTML=content;
  el._content=content;
  if(active)Array.from(el.querySelectorAll('[data-keep]')).find(b=>b.dataset.keep===active)?.focus({preventScroll:true});
  el.scrollTop=y;
}
function toast(msg) {
  clearTimeout(handle);
  $('toast').textContent=msg;
  $('toast').hidden=false;
  handle=setTimeout(()=>$('toast').hidden=true,2200);
}
// Sample rows are separate from the local API. No session content is bundled.
const sampleRows=[
 ['重建文档搜索索引','Rebuild the search index','run',true,5,1220,'command'],
 ['检查键盘导航','Check keyboard navigation','run',false,17,784,'edit'],
 ['整理图标资源','Organize the icon library','run',false,8,476,'image'],
 ['核对导出格式','Review export formats','ask',true,135,1010,'approval'],
 ['同步测试日历','Sync the test calendar','wait',false,312,1430,'tool'],
 ['复查离线缓存','Check the offline cache','open',false,632,1813,'agent'],
 ['整理彗星档案索引','Index the comet archive','done',true,86480,87100,'end']
];
function samples(clock) {
  const age=Math.max(0,clock-origin);
  const rotation=['command','edit','search','tool','agent','image','edit','command'];
  const rows=sampleRows.map(([cn,en,status,unread,lag,span,first],i)=>{
    const running=status==='run', interval=12;
    const count=running?Math.floor((age+[0,8,4][i])/interval):0;
    const updated=running?origin+count*interval-[0,8,4][i]:origin-lag;
    const started=origin-span;
    const events=[],minutes={};
    const add=(ts,text)=>events.push({ts,kind:['start','end','abort'].includes(text)?text:'action',text});
    add(updated,count?rotation[(count+i*2)%rotation.length]:first);
    for(let s=updated-14,n=1;s>Math.max(started,clock-1800)&&n<100;n++) {
      const key=rotation[(n+3*i)%rotation.length];
      add(s,key);
      s-=15+((n+3)*(i+2)*17)%61;
    }
    add(started,'start');
    for(const ev of events)if(ev.kind==='action'){
      const m=minute(ev.ts);
      minutes[m]=(minutes[m]||0)+1;
    }
    const plan=i===0?{current:3+count%6,total:9}:i===3?{current:2,total:4}:{};
    return {id:'sample-'+i,title:privacy?'':pair(cn,en),status,started,updated,unread,events:events.slice(0,14),minutes,...plan};
  });
  const manual=rows[6];
  manual.kind='manual';
  const lastRun=Math.floor((clock-1218)/3600)*3600+1200;
  const review=new Date(origin*1000);
  review.setDate(review.getDate()+1);
  review.setHours(10,45,0,0);
  const common={kind:'timer',threadId:manual.id,status:'timer',unread:null,minutes:{}};
  rows.push({...common,id:'sample-7',title:privacy?'':pair('同步彗星观测记录','Sync comet observations'),
    frequency:'hourly',updated:lastRun+18,lastRun,nextRun:lastRun+3600,
    events:[{ts:lastRun+18,kind:'end'},{ts:lastRun,kind:'start'}]},
    {...common,id:'sample-8',title:privacy?'':pair('复查彗星档案','Review the comet archive'),
      frequency:'once',updated:origin-86480,lastRun:null,nextRun:review.getTime()/1000,events:[]});
  return rows;
}
function sampleData() {
  if(!paused)synced=now();
  data={tasks:samples(synced),readSupported:true,warning:''};
}
function accepted(payload) {
  if(!Array.isArray(payload.tasks)||!Number.isFinite(payload.now))throw Error('Invalid snapshot');
  const tasks=[];
  const seen=new Set();
  for(const item of payload.tasks){
    if(typeof item?.id!=='string'||!uuid.test(item.id)||seen.has(item.id)||!states.includes(item.status))continue;
    seen.add(item.id);
    const kind=item.kind==='timer'||item.status==='timer'?'timer':item.kind==='manual'?'manual':'';
    const threadId=typeof item.threadId==='string'&&uuid.test(item.threadId)?item.threadId:kind==='timer'?null:item.id;
    const stamp=s=>Number.isSafeInteger(s)&&s>0&&s<253402214400?s:null;
    tasks.push({
      kind,threadId,nextRun:stamp(item.nextRun),lastRun:stamp(item.lastRun),
      frequency:frequencies.includes(item.frequency)?item.frequency:'scheduled',
      id:item.id,title:!privacy&&typeof item.title==='string'?item.title.trim():'',
      current:Number.isInteger(item.current)?item.current:0,total:Number.isInteger(item.total)?item.total:0,
      status:item.status,state:item.state,unread:payload.readSupported===true&&typeof item.unread==='boolean'?item.unread:null,
      updated:Number(item.updated)||0,started:Number(item.started)||0,minutes:item.minutes||{},
      events:(Array.isArray(item.events)?item.events:[]).filter(e=>Number.isFinite(e?.ts)).sort((a,b)=>b.ts-a.ts)
    });
  }
  return {tasks,readSupported:payload.readSupported===true,warning:payload.warning};
}

function navButton(id,shape,n,selected) {
  return `<button class="nav-item" data-filter="${id}" data-keep="nav-${id}" aria-current="${selected}">${icon(shape)}${t(id)}${n==null?'':`<span class="count">${n}</span>`}</button>`;
}
function status(row) {
  const badge=row.kind?`<span class="badge ${row.kind}">${t(row.kind)}</span>`:'';
  return `<span class="status ${row.status}">${badge}${icon(row.status==='timer'?'clock':row.status,15)}${stateOf(row)}</span>`;
}
function flags(row) {
  const active=favorites.has(row.id), title=active?t('unstar'):t('star');
  const unread=row.unread===true?`<span class="new-label"><i class="unread"></i>${t('unread')}</span>`:'';
  return `<span class="indicators">${unread}<button data-keep="pin-${row.id}" class="ico star" data-pin="${row.id}" title="${title}" aria-label="${title} · ${esc(nameOf(row))}" aria-pressed="${active}">${icon('star',17)}</button></span>`;
}
function timing(row) {
  const last=row.lastRun?t('lastRun')+' · '+shortTime(row.lastRun):t('noRun');
  return `<div class="timing"><span>${icon('calendar',14)}${t(row.frequency)}</span><span>${last}</span></div>`;
}
function metric(row,detail=false) {
  if(hideSchedule(row))return '';
  if(isTimer(row)&&row.status==='timer')return `<div class="metric">${timing(row)}</div>`;
  const m=minute(synced);
  const bars=Array.from({length:30},(_,i)=>Math.max(0,Number(row.minutes[m-29+i])||0));
  const count=bars.reduce((a,b)=>a+b,0),peak=Math.max(1,...bars);
  const counts=pair(`近 30 分钟 · ${count} 次操作`,`${count} ${count===1?'action':'actions'} · 30 min`);
  const timeline=`<div class="histogram" role="img" aria-label="${counts}">${bars.map((n,i)=>`<i class="${n?'':'quiet'}" title="${time((m+i-29)*60).slice(0,5)} · ${n}" style="height:${n?Math.max(15,Math.round(100*n/peak)):10}%"></i>`).join('')}</div>`;
  const running=row.status==='run'&&row.started;
  const updated=running?
    `<span title="${t('spent')}">${icon('clock',14)}<time data-start="${row.started}">${duration(synced-row.started)}</time></span>`:
    `<span title="${t('updated')}">${icon('clock',14)}${shortTime(row.updated)}</span>`;
  const hasPlan=row.total>0&&row.current>=0&&row.current<=row.total;
  if(manualEnd(row)&&!hasPlan&&!count&&!detail){
    const length=row.started&&row.started<=row.updated?duration(row.updated-row.started):'—';
    return `<div class="metric"><div class="timing manual-time"><span>${icon('clock',14)}${t('spent')}</span><span>${length}</span></div></div>`;
  }
  let progress='';
  if(hasPlan) {
    const value=Math.round(100*row.current/row.total);
    const cap=pair(`已完成 ${row.current} / ${row.total} 步`,`${row.current} of ${row.total} steps`);
    progress=`<div class="progress" role="progressbar" aria-label="${cap}" aria-valuenow="${value}"><div><i style="width:${value}%"></i></div><b>${value}%</b></div><div class="stamp"><span>${cap}</span>${updated}</div>`;
  }
  const activity=`${timeline}<div class="stamp"><span>${counts}</span>${hasPlan?'':updated}</div>`;
  return `<div class="metric">${progress}${!hasPlan||detail?activity:''}</div>`;
}
function card(row) {
  return `<article class="card ${row.status}">
    <div class="between card-top">${status(row)}${flags(row)}</div>
    <div class="identity">
      <h2><button class="open-task" data-keep="task-${row.id}" data-task="${row.id}">${esc(nameOf(row))}</button></h2>
      <p class="message">${description(row)}</p>
    </div>${metric(row)}</article>`;
}
function feedButton(ev) {
  const action=actionKey(ev);
  const shape=({start:'play',approval:'ask',unknown:'pulse'})[action]||action;
  return `<button class="event ${action}" data-task="${ev.row.id}" data-keep="evt-${ev.row.id}-${ev.ts}-${action}">
    <span class="event-heading"><strong>${esc(nameOf(ev.row))}</strong><time>${shortTime(ev.ts)}</time></span>
    <span class="event-label">${icon(shape,14)}${actionName(ev)}</span></button>`;
}
function empty() {
  const msg=tab==='starred'?'noStars':tab==='unread'?'noUnread':'empty';
  return `<div class="empty"><b>${t('none')}</b>${t(msg)}<button data-reset>${t('reset')}</button></div>`;
}
function bars() {
  document.body.classList.toggle('stale',error);
  document.body.classList.toggle('sim',demo);
  $('syncLabel').textContent=t(error?'error':demo?paused?'paused':'sample':'sync');
  $('lastSync').textContent=data?time(synced):'';
  label($('sync'),t(demo?paused?'play':'pause':'refresh'));
  html('syncIcon',icon(demo?paused?'play':'open':'refresh',15));
  label($('privacy'),t(privacy?'reveal':'protect'));
  $('privacy').setAttribute('aria-pressed',String(privacy));
  $('query').placeholder=privacy?t('personal'):t('search');
  html('privacy',icon(privacy?'closeEye':'eye',18));
  $('demoMode').setAttribute('aria-pressed',String(demo));
  $('demoText').textContent=standalone?t(paused?'play':'pause'):t('demo');
  $('switch').hidden=standalone;
  $('grid').setAttribute('aria-pressed',String(mode==='grid'));
  $('rows').setAttribute('aria-pressed',String(mode==='rows'));
  $('layoutSwitch').hidden=group==='activity';
  $('sortBox').hidden=group==='activity';
  const warnings=[];
  if(error)warnings.push(t('noSource')+(data?' '+t('updated')+' '+time(synced):'')+`<button data-retry>${t('retry')}</button>`);
  if(data?.warning)warnings.push(t(({no_index:'noIndex',partial:'partial'})[data.warning]||'noSource'));
  if(data&&!data.readSupported)warnings.push(t('notRead'));
  if(privacy)warnings.push(t('privacyNote'));
  html('notices',warnings.join('<br>'));
  $('notices').hidden=warnings.length===0;
}
function draw() {
  bars();
  $('pageTitle').textContent=t(group);
  if(!data){
    html('cards',`<div class="empty">${t(error?'noSource':'loading')}</div>`);
    ['views','statuses','tabs','feed','summary'].forEach(id=>html(id,''));
    $('more').hidden=true;
    return;
  }
  const dayStart=new Date(synced*1000);
  dayStart.setHours(0,0,0,0);dayStart.setDate(dayStart.getDate()-range+1);
  const cutoff=range?dayStart.getTime()/1000:0;
  const query=$('query').value.trim().toLowerCase();
  for(const r of data.tasks)if(!nicknames.has(r.id))nicknames.set(r.id,pad(nicknames.size+1));
  if(!data.readSupported&&tab==='unread')tab='all';
  // Date filtering never hides unresolved work or unread results.
  const matches=data.tasks.filter(row=>
    (!range || row.updated>=cutoff || row.unread===true || row.status==='run' || row.status==='ask' || isTimer(row))
    && (!query || nameOf(row).toLowerCase().includes(query) || (!privacy&&parentOf(row)?.title.toLowerCase().includes(query)))
  );
  const byTab=(row,k)=>k==='all' || (k==='unread'?row.unread===true:favorites.has(row.id));
  const selected=matches.filter(row=>byTab(row,tab));
  const inScope=matches.filter(row=>inGroup(row,group));
  const visible=inScope.filter(row=>byTab(row,tab));
  const nUnread=inScope.filter(row=>row.unread===true).length;
  const nRunning=inScope.filter(r=>r.status==='run').length;
  const needs=inScope.filter(r=>r.status==='ask').length;
  let summary=pair(`${nRunning} 项执行中，${needs} 项等你处理`,`${nRunning} running · ${needs} ${needs===1?'needs':'need'} input`);
  if(states.includes(group))summary=pair(`${inScope.length} 项任务`,`${inScope.length} ${inScope.length===1?'task':'tasks'}`);
  if(group==='timer')summary+=pair(` · ${nRunning} 项执行中`,` · ${nRunning} running`);
  if(data.readSupported)summary+=pair(` · ${nUnread} 条未读`,` · ${nUnread} unread`);
  html('summary',(demo?t('sample')+' · ':'')+summary);
  html('views',navButton('board','grid',null,group==='board')+navButton('activity','pulse',null,group==='activity'));
  html('statuses',states.map(k=>navButton(k,k==='timer'?'clock':k,selected.filter(r=>inGroup(r,k)).length,group===k)).join(''));
  html('tabs',['all','unread','starred'].map(k=>{
    const disabled=k==='unread'&&!data.readSupported;
    const n=disabled?'—':inScope.filter(row=>byTab(row,k)).length;
    const isNew=k==='unread'&&n>0;
    return `<button class="tab ${isNew?'hasNew':''}" data-keep="tab-${k}" data-tab="${k}" aria-pressed="${k===tab}" ${disabled?'disabled':''}>${isNew?'<i class="unread"></i>':''}${t(k)}<b>${n}</b></button>`
  }).join(''));
  const active=group==='activity';
  $('layout').classList.toggle('activity',active);
  $('cards').classList.toggle('rows',mode==='rows');
  visible.sort((a,b)=>{
    if(tab==='unread'&&orderBy==='priority')return Number(b.status==='done')-Number(a.status==='done')||b.updated-a.updated;
    if(orderBy==='priority'&&!privacy&&(group==='timer'||a.status==='timer'&&b.status==='timer'))return bySchedule(a,b);
    const diff=orderBy==='priority' ? states.indexOf(a.status)-states.indexOf(b.status)||Number(!!b.unread)-Number(!!a.unread) : 0;
    if(diff)return diff;
    if(orderBy==='priority'&&a.status==='run'&&b.status==='run') return b.started-a.started||a.id.localeCompare(b.id);
    return orderBy==='oldest'?a.updated-b.updated:b.updated-a.updated;
  });
  html('cards',active?'':visible.length?visible.slice(0,cap).map(card).join(''):empty());
  $('more').hidden=visible.length<=cap;
  $('more').textContent=pair('加载更多','Load more')+`（${Math.min(cap,visible.length)} / ${visible.length}）`;
  const events=visible.filter(row=>!privacy||!isTimer(row)).flatMap(row=>row.events.slice(0,active?20:4).map(ev=>({...ev,row}))).sort((a,b)=>b.ts-a.ts);
  const count=active?feedCap:15;
  html('feed',events.length?events.slice(0,count).map(feedButton).join('')+
    (active&&events.length>count?`<button class="secondary more" data-later>${pair('查看更多动态','View more activity')}</button>`:''):
    active&&!visible.length?empty():`<div class="empty">${t('noEvents')}</div>`);
  if(drawerKey)detail(drawerKey);
  if(target&&uuid.test(target)&&!demo){show(target);target=null}
  tick();
}
function detail(id) {
  $('drawerHead').textContent=id==='info'?'Pulse Island':t(demo?'sample':'details');
  if(id==='info'){
    html('details',`<h2 id="drawerTitle">${t('about')}</h2>
      <p>${t(demo?'demoNote':'readOnly')}</p><h3>${t('unread')}</h3><p>${t('blue')}</p>
      <h3>${t('manual')} · ${t('timer')}</h3><p>${t('mixed')}</p>
      <p>${t('scope')}</p><h3>${t('minutes')}</h3><p>${t('explain')}</p>
      <h3>${t('private')}</h3><p>${t('local')}</p>`);
    return;
  }
  const row=data?.tasks.find(r=>r.id===id);
  if(!row){html('details',`<h2 id="drawerTitle">${t('unavailable')}</h2>`);return}
  const receipt=row.unread===true?t('leaveUnread'):row.unread===false?t('read'):t('noReceipt');
  const actions=row.events.map(ev=>`<div class="logrow"><time>${shortTime(ev.ts)}</time><span>${actionName(ev)}</span></div>`).join('');
  const parent=parentOf(row);
  const hidden=hideSchedule(row);
  const subtitle=hidden?'':isTimer(row)?`<p>${planned(row)}</p>${row.status==='timer'?'':timing(row)}`:
    `<p>${t('updated')} · ${shortTime(row.updated)}</p>`;
  const related=!privacy&&parent?.title?`<p class="hint">${t('thread')} · ${esc(parent.title)}</p>`:'';
  const link=!privacy&&!demo&&row.threadId?`<a class="primary" href="codex://threads/${row.threadId}" data-keep="goto" rel="noreferrer">${t('openIn')}${icon('expand')}</a>`:'';
  html('details',`<div class="between">${status(row)}${flags(row)}</div>
    <h2 id="drawerTitle">${esc(nameOf(row))}</h2>
    ${subtitle}${related}
    <p class="hint">${hidden?t('privacyNote'):demo?t('demoNote'):receipt}</p>
    ${manualEnd(row)?`<p class="hint">${t('manualNote')}</p>`:''}
    ${metric(row,true)}${link}
    ${hidden?'':`<h3>${t('feed')}</h3>${actions||`<p>${t('noEvents')}</p>`}`}`);
}
function show(id) {
  if(!$('drawer').open)lastFocus=document.activeElement;
  drawerKey=id;detail(id);$('drawer').scrollTop=0;
  if(!$('drawer').open)$('drawer').showModal();
}
function resetScroll() {
  cap=24;feedCap=55;
  $('sheet').scrollTop=$('feed').scrollTop=0;
  draw();
}
function closeSidebar() {
  document.body.classList.remove('nav-open');
  $('sheet').inert=false;
  document.querySelector('header').inert=false;
}
function search() {
  closeSidebar();
  document.body.classList.add('search-open');
  $('query').focus();$('query').select();
}
function clearSearch() {
  document.body.classList.remove('search-open');
  $('query').value='';$('query').blur();
  resetScroll();
}
$('menu').onclick=()=>{
  document.body.classList.add('nav-open');
  $('sheet').inert=true;
  document.querySelector('header').inert=true;
  $('menuClose').focus();
};
matchMedia('(max-width:1170px)').addEventListener('change',closeSidebar);
$('menuClose').onclick=$('shade').onclick=closeSidebar;
$('miniSearch').onclick=()=>document.body.classList.contains('search-open')?clearSearch():search();
$('query').oninput=resetScroll;
$('dateRange').onchange=()=>{range=Number($('dateRange').value);resetScroll()};
$('sort').onchange=()=>{orderBy=$('sort').value;resetScroll()};
$('grid').onclick=$('rows').onclick=ev=>{mode=ev.currentTarget.id;save('mode',mode);draw()};
$('expand').onclick=()=>{group='activity';resetScroll()};
$('more').onclick=()=>{cap+=24;draw()};
$('about').onclick=()=>{closeSidebar();show('info')};
// Safari before 15.4 has no native <dialog>. Keep the fallback local to this drawer.
const drawer=$('drawer');
if(typeof drawer.showModal!=='function'){
  drawer.setAttribute('role','dialog');
  drawer.setAttribute('aria-modal','true');
  Object.defineProperty(drawer,'open',{get:()=>drawer.hasAttribute('open')});
  drawer.showModal=()=>{
    drawer.setAttribute('open','');
    document.body.classList.add('drawer-fallback');
    $('close').focus();
  };
  drawer.close=()=>{
    drawer.removeAttribute('open');
    document.body.classList.remove('drawer-fallback');
    drawer.onclose();
  };
  $('shade').onclick=()=>drawer.open?drawer.close():closeSidebar();
  document.addEventListener('focusin',e=>{
    if(drawer.open&&!drawer.contains(e.target))$('close').focus();
  });
  document.addEventListener('keydown',e=>{
    if(drawer.open&&e.key==='Escape'){e.preventDefault();drawer.close()}
  },true);
}
$('close').onclick=()=>$('drawer').close();
$('drawer').onclose=()=>{
  drawerKey=null;
  if(lastFocus?.isConnected)lastFocus.focus({preventScroll:true});
};
$('drawer').onclick=evt=>{if(evt.target===$('drawer')&&evt.clientX<$('drawer').getBoundingClientRect().left)$('drawer').close()};
$('language').onclick=()=>{
  zh=!zh;save('lang',zh?'zh':'en');language();
  if(demo)sampleData();
  draw();
};
$('privacy').onclick=()=>{
  privacy=!privacy;
  if(!params.has('privacy'))save('privacy',privacy);
  $('query').value='';
  hideTarget();
  html('details','');
  if(demo){sampleData();resetScroll();return}
  cursor++;request?.abort();request=null;data=null;
  resetScroll();refresh();
};
document.addEventListener('keydown',ev=>{
  if($('drawer').open)return;
  if((ev.metaKey||ev.ctrlKey)&&ev.key.toLowerCase()==='k'){ev.preventDefault();search()}
  if(ev.key==='Escape'){
    if(document.body.classList.contains('nav-open'))closeSidebar();
    else clearSearch();
  }
});
document.addEventListener('click',ev=>{
  const b=ev.target.closest('button');
  if(!b)return;
  const d=b.dataset;
  if(d.filter){group=d.filter;closeSidebar();resetScroll()}
  if(d.tab){tab=d.tab;resetScroll()}
  const resolveID=id=>id?.startsWith('private-')?data?.tasks.find(row=>nicknames.get(row.id)===id.slice(8))?.id:id;
  if(d.task)show(resolveID(d.task));
  if(d.pin){
    const taskId=resolveID(d.pin);if(!taskId)return;
    favorites.has(taskId)?favorites.delete(taskId):favorites.add(taskId);
    save('favorites',[...favorites]);draw();
  }
  if('later' in d){feedCap+=55;draw()}
  if('retry' in d)refresh(true);
  if('reset' in d){
    group='board';tab='all';range=0;$('dateRange').value='0';
    clearSearch();
  }
});
function tick() {
  if(!data||paused||error)return;
  const clock=baseClock();
  document.querySelectorAll('time[data-start]').forEach(el=>el.textContent=duration(clock-Number(el.dataset.start)));
}
async function refresh(manual=false) {
  if(demo||fake()){if(demo){sampleData();draw()}return}
  if(request)return;
  const current=cursor;
  const ctrl=new AbortController();
  request=ctrl;
  const timeout=setTimeout(()=>ctrl.abort(),7000);
  if(manual)$('syncIcon').classList.add('busy');
  try{
    const response=await fetch(privacy?'/api/tasks?privacy=1':'/api/tasks',{cache:'no-store',signal:ctrl.signal,headers:{'X-Pulse':key}});
    if(current!==cursor||fake())return;
    if(!response.ok)throw Error('Unavailable');
    const body=await response.json();
    if(current!==cursor||fake())return;
    data=accepted(body);synced=body.now;error=false;
    if(manual)toast(pair('本机记录已刷新','Local data refreshed'));
  }catch{
    if(current===cursor)error=true;
  }finally{
    clearTimeout(timeout);
    if(current===cursor){
      request=null;
      setTimeout(()=>$('syncIcon').classList.remove('busy'),350);
    }
  }
  if(current===cursor)draw();
}
function toggle() {
  if(!demo){refresh(true);return}
  if(paused){origin+=now()-synced;paused=false;sampleData()}
  else{sampleData();paused=true}
  draw();
}
function switchSource() {
  if(fake()===demo)return;
  cursor++;request?.abort();request=null;
  if($('drawer').open)$('drawer').close();
  drawerKey=null;html('details','');
  demo=fake();syncReset();
}
function syncReset(){
  data=null;paused=false;error=false;origin=synced=now();nicknames.clear();
  $('query').value='';group='board';tab='all';
  $('syncIcon').classList.remove('busy');
  if(demo)sampleData();
  resetScroll();
  if(!demo)refresh();
}
$('sync').onclick=toggle;
$('demoMode').onclick=()=>{
  closeSidebar();
  if(standalone){toggle();return}
  const url=new URL(location.href);
  url.hash=demo?'':'demo';
  history.replaceState(null,'',url);
  switchSource();
};
window.addEventListener('hashchange',switchSource);
setInterval(()=>{if(!document.hidden&&!demo)refresh()},5000);
setInterval(()=>{
  if(document.hidden||paused)return;
  if(demo&&Math.floor((now()-origin)/4)!==Math.floor((synced-origin)/4)){
    sampleData();draw();
  }else tick();
},1000);
document.addEventListener('visibilitychange',()=>{if(!document.hidden)refresh()});
language();
syncReset();
})();
