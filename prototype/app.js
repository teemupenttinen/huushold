'use strict';

const $ = selector => document.querySelector(selector);
const esc = value => String(value ?? '').replace(/[&<>"']/g, c =>
  ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'})[c]);
const uid = () => Math.random().toString(36).slice(2, 11);
const iso = date => [date.getFullYear(), String(date.getMonth()+1).padStart(2,'0'), String(date.getDate()).padStart(2,'0')].join('-');
const dateFrom = day => new Date(day + 'T12:00:00');
const dayOffset = (offset, start=iso(new Date())) => {
  const d = dateFrom(start);
  d.setDate(d.getDate()+offset);
  return iso(d);
};
const daysLeft = day => Math.round((dateFrom(day) - dateFrom(dayOffset(0))) / 86400000);
const formatDate = (day, opts={day:'numeric', month:'short'}) => dateFrom(day).toLocaleDateString('en-GB',opts);
const people = {a:'Anna', m:'Mikko'};
const phases = ['Notice', 'Plan', 'Do', 'Follow-up'];
const creditNames = ['Noticed', 'Planned', 'Done', 'Followed up'];
const effort = {S:1, M:2, L:3};
const nav = [['today','Today','house'],['areas','Areas','layout-grid'],['play','Play','trophy'],['check-in','Check-in','calendar-heart']];
const storageKey = 'huushold-meadow-1';
const example = 'Mom’s 70th is in March, the car needs winter tires, and we never booked the daycare parent meeting.';
const sheet = $('#sheet');
const main = $('#main');
let filter = 'all';
let checkStep = 0;
let drafts = [];
let lastFocus;
let toastTimer;
let persisted = true;

function makeTask(fields) {
  return {
    id:uid(), title:'', area:'home', owner:'', load:'M', due:'', repeat:'', notes:'',
    phase:0, owners:[], credits:[], subs:[], done:false, thanks:false, ...fields
  };
}

function demoBoard() {
  const areas = [
    ['kids','Kids’ school','graduation-cap','a','School contacts and term dates'],
    ['gifts','Gifts & occasions','gift','a','Birthdays, gifts and get-togethers'],
    ['health','Kids’ health','stethoscope','m','Appointments, prescriptions and check-ups'],
    ['home','Home upkeep','house','a','Maintenance, utilities and insurance'],
    ['car','Car','car','a','Seasonal tires, repairs and inspections'],
    ['holidays','Holidays','plane','m','Travel plans and packing lists']
  ].map(([id,name,icon,owner,description]) => ({id,name,icon,owner,description}));
  areas[4].request = {by:'m',to:'m'};
  const friday = (5-new Date().getDay()+7)%7 || 7;
  const tasks = [
    makeTask({title:'Book the daycare parent meeting',area:'kids',owner:'a',due:dayOffset(-2),
      phase:2, points:25, credits:['m','a'], owners:['m','a','a','a'],
      subs:[{text:'Check our calendars',done:true},{text:'Email the teacher for a time'}]}),
    makeTask({title:'Pick a gift idea for Mom’s 70th',area:'gifts',owner:'a',load:'L',due:dayOffset(friday),
      phase:1,points:40,credits:['a'],owners:['a','a','m',''],
      subs:[{text:'Check the budget with my siblings'},{text:'Shortlist three ideas'},{text:'Choose a gift together'}]}),
    makeTask({title:'Check home insurance renewal',area:'home',owner:'a',due:dayOffset(6),
      load:'S',points:20, repeat:'Yearly', window:'week'}),
    makeTask({title:'Compare winter tires under €400',area:'car',phase:1,credits:['a'],points:50}),
    makeTask({title:'Dentist check-up for Elsa',area:'health',load:'S',points:20})
  ];
  const completed = [
    ['Ordered school photos','kids','m','M',45,1],
    ['Paid the electricity bill','home','a','S',30,3],
    ['Booked the car service','car','m','M',50,21],
    ['Planned the weekend trip','holidays','a','L',75,28],
    ['Sent birthday cards','gifts','m','S',20,39],
    ['Bought Elsa’s winter boots','kids','a','M',45,48],
    ['Refilled the first aid kit','health','m','S',25,73],
    ['Organized the storage closet','home','a','M',60,93],
    ['Picked up a prescription','health','m','M',45,119]
  ];
  for (const [title,area,owner,load,points,hours] of completed) {
    tasks.push(makeTask({title,area,owner,load,points,phase:3,credits:[owner,owner,owner,owner],
      done:true,doneAt:Date.now()-hours*3600000,thanks:hours===21||hours>28}));
  }
  return {
    me:'a', theme:'light', play:true, read:false, areas, tasks,
    prize:'Winner picks Friday’s movie', reward:'Date night', checkins:[],
    memories:[
      {id:uid(),area:'car',text:'Our winter tires are stored at the tire shop.',by:'m',source:'Car service'},
      {id:uid(),area:'gifts',text:'Mom loves gardening, especially growing herbs.',by:'a',source:'Weekly check-in'},
      {id:uid(),area:'health',text:'Elsa’s dentist is Dr. Lehto. Booking online is fastest.',by:'m',source:'Dental check-up'}
    ],
    handovers:[], activity:[]
  };
}

function load() {
  try {
    const saved = JSON.parse(localStorage.getItem(storageKey));
    if (saved?.areas && saved?.tasks) return saved;
  } catch { persisted=false; }
  return demoBoard();
}
let board = load();
function save() {
  try { localStorage.setItem(storageKey,JSON.stringify(board)); }
  catch { if(persisted) toast('Changes will only last until you reload this page.'); persisted=false; }
}
const areaBy = id => board.areas.find(a=>a.id===id);
const taskBy = id => board.tasks.find(t=>t.id===id);
const other = () => board.me==='a' ? 'm' : 'a';
const who = p => people[p] || 'Up for grabs';
const opened = () => board.tasks.filter(t=>!t.done);
const finished = () => board.tasks.filter(t=>t.done).sort((a,b)=>b.doneAt-a.doneAt);
const recent = time => time >= dateFrom(dayOffset(-6)).setHours(0,0,0,0);
const thisWeek = () => finished().filter(t=>recent(t.doneAt));
const later = t => Boolean(t.due && daysLeft(t.due)>=(t.previous?7:8));
const liveRequest = a => a.request && a.request.by!==board.me;
function totals() {
  const done = thisWeek();
  const active = opened().filter(t=>!later(t));
  const sum = rows => rows.reduce((acc,t)=>acc+effort[t.load],0);
  const total = sum(done)+sum(active);
  const partial = active.reduce((sum,t)=>sum+effort[t.load]*(t.lifted||0),0);
  const percent = total ? Math.round(100*(sum(done)+partial)/total) : 0;
  const points = {a:0, m:0};
  for (const t of done) {
    if(!t.rewards) points[t.owner] += t.points;
  }
  for(const t of board.tasks) {
    for(const award of t.rewards||[]) if(recent(award.at)) points[award.by]+=award.value;
  }
  for (const h of board.handovers) if (recent(h.at)) {points.a+=60;points.m+=60;}
  return {percent,done:done.length,total:done.length+active.length, ...points};
}
const valueFor = t => t.points || [15,30,40,15][t.phase] * (t.owner ? 1:2);
function dueLabel(t) {
  if(!t.due) return '';
  const n=daysLeft(t.due);
  if(n<0) return 'Overdue '+(-n)+' day'+(n===-1?'':'s');
  if(n===0) return 'Due today';
  if(n===1) return 'Due tomorrow';
  if(n<=6 && t.window==='week') return 'This week';
  return 'Due '+formatDate(t.due,n<=7?{weekday:'long'}:undefined);
}
function relative(at) {
  const minutes=Math.floor((Date.now()-at)/60000);
  if(minutes<1) return 'Just now';
  if(minutes<60) return minutes+' min ago';
  if(minutes<24*60) return Math.floor(minutes/60)+'h ago';
  if(minutes<48*60) return 'Yesterday';
  return formatDate(iso(new Date(at)));
}
function record(text) {
  board.activity.unshift({by:board.me,text,at:Date.now()});
  board.activity.length=Math.min(50,board.activity.length);
}
function icon(name,size=20,cls='') {
  return `<svg aria-hidden="true" class="icon ${cls}" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round">${icons[name]||''}</svg>`;
}
const avatar = (id,size=34) => `<span aria-label="${who(id)}" role="img" class="avatar ${id}" style="--size:${size}px"></span>`;
const iconBtn = (action,name,title,id='',cls='') => `<button type="button" class="icon-btn ${cls}" data-action="${action}" data-id="${id}" title="${esc(title)}" aria-label="${esc(title)}">${icon(name,19)}</button>`;
const pill = points => board.play?`<span class="points">${icon('zap',14)}+${points}</span>`:'';
const meter = (percent,label='Weight lifted') => `<div class="meter" role="progressbar" aria-label="${label}" aria-valuenow="${percent}" aria-valuemin="0" aria-valuemax="100"><span style="width:${percent}%"></span></div>`;
const areaIcon = (a,size=17) => `<span class="area-icon ${a.id}">${icon(a.icon,size)}</span>`;
const options = (pairs,selected) => pairs.map(([key,label])=>`<option value="${key}" ${key===selected?'selected':''}>${esc(label)}</option>`).join('');
const areaPairs = () => board.areas.map(a=>[a.id,a.name]);
const personPairs = () => [['a','Anna'],['m','Mikko'],['','Up for grabs']];
const page = () => nav.find(([id])=>location.hash==='#'+id) || nav[0];

function header() {
  const [active,label] = page();
  document.title=label+' · Huushold';
  document.documentElement.dataset.theme=board.theme;
  $('#top').innerHTML=`<div class="wrap top-inner">
    <a class="brand" href="#today"><img src="assets/mark.svg" alt="" width="40" height="38">Huushold</a>
    <nav aria-label="Main">${nav.map(([id,text,i])=>`
      <a href="#${id}" ${id===active?'aria-current="page"':''}>${icon(i,19)}${text}</a>`).join('')}</nav>
    <div class="tools">
      ${iconBtn('activity','bell','Activity','','bell '+(!board.read?'unread':''))}
      <button class="profiles" data-action="profiles" aria-label="Household and settings, viewing as ${who(board.me)}">
        ${avatar(board.me,36)}${avatar(other(),36)}${icon('chevron-down',16)}
      </button>
    </div>
  </div>`;
}
function pageIntro(small,title,action='',label='',extra='') {
  return `<div class="intro"><div><p>${esc(small)}</p><h1>${esc(title)}${extra}</h1></div>
    ${action?`<button class="btn primary" data-action="${action}">${icon('plus',20)}${label}</button>`:''}</div>`;
}
function progressCard(s) {
  return `<section class="week" id="week-tile" aria-label="Weekly household progress">
    <div class="week-body">
      <h2 class="eyebrow">${icon('feather',18)}Weight lifted this week</h2>
      <strong>${s.percent}<span>%</span></strong>
      ${meter(s.percent)}
      <p>${s.done} of ${s.total} off your minds</p>
    </div>
  </section>`;
}
function matchCard(s) {
  const player = id => `<div class="player">${avatar(id,46)}<div>
    <span>${who(id)}${s[id]>s[id==='a'?'m':'a']?icon('crown',15,'gold'):''}</span>
    <b>${s[id]}</b></div></div>`;
  const detail=page()[0]==='play';
  return `<${detail?'section':'a href="#play"'} class="match surface">
    <div class="between"><h2>${icon('trophy',21,'trophy')}This week’s match</h2>${icon('chevron-right',18)}</div>
    <div class="pair-score">${player('a')}<span>vs</span>${player('m')}</div>
    <div class="split-meter"><i style="width:${(s.a+s.m)?s.a*100/(s.a+s.m):50}%"></i><i></i></div>
    <div class="prize">${icon('popcorn',17)}<span>${esc(board.prize)}</span></div>
  </${detail?'section':'a'}>`;
}
function captureBar() {
  return `<form id="capture-bar" class="surface capture">
    <button type="button" data-action="brain" aria-label="Open brain dump" title="Brain dump">${icon('sparkles',23)}</button>
    <input autocomplete="off" name="dump" aria-label="What’s on your mind?" placeholder="What’s on your mind?" maxlength="1500">
    <button type="button" class="mic" data-action="voice" title="Try a voice capture demo" aria-label="Try a voice capture demo">${icon('mic',20)}</button>
    <button class="send" type="submit" title="Sort into tasks" aria-label="Sort into tasks">${icon('arrow-up',22)}</button>
  </form>`;
}
function taskRow(t) {
  const a=areaBy(t.area);
  const due=dueLabel(t);
  const mine=t.owner===board.me;
  const label=esc(t.title);
  return `<div class="task-row" data-task="${t.id}">
    ${mine?`<button class="complete" data-action="complete" data-id="${t.id}" aria-label="Complete ${label}"><span>${icon('check',16)}</span></button>`:
      !t.owner?iconBtn('claim','hand','Take this task',t.id,'grab'):avatar(t.owner)}
    <button class="task-body" data-action="task" data-id="${t.id}">
      <span class="grow">
        <b>${label}</b>
        <span class="task-meta">${areaIcon(a,15)}${esc(a.name)}<i></i><span class="${due?'phase-name':''}">${phases[t.phase]}</span>
          ${due?`<i></i><span class="${daysLeft(t.due)<0?'late':''}">${due}</span>`:''}
        </span>
      </span>
      ${pill(valueFor(t))}${icon('chevron-right',17,'tail')}
    </button>
  </div>`;
}
function list(rows,empty='All caught up!') {
  return `<div class="surface task-list">${rows.map(taskRow).join('') || `<p class="empty">${icon('circle-check',20)}${empty}</p>`}</div>`;
}
function thanksButton(t) {
  if(t.owner===board.me) return t.thanks?`<span class="thanked" title="${who(other())} sent thanks">${icon('heart',17)}</span>`:icon('circle-check',18,'soft-check');
  return `<button class="icon-btn reaction" data-action="thanks" data-id="${t.id}" aria-pressed="${t.thanks}" title="${t.thanks?'Undo thanks':'Say thanks to '+who(t.owner)}" aria-label="Thanks for ${esc(t.title)}">${icon('heart',17)}</button>`;
}
function historyRow(t) {
  return `<div class="history-row">
    <button class="history-open" data-action="task" data-id="${t.id}">${avatar(t.owner,35)}
      <span class="grow"><b>${esc(t.title)}</b><small>${who(t.owner)} · ${relative(t.doneAt)}</small></span>
    </button>${thanksButton(t)}
  </div>`;
}
function latest() {
  return `<section class="surface latest">
    <div class="between"><h2>Recently lifted</h2><button class="link" data-action="history">See all</button></div>
    ${finished().slice(0,3).map(historyRow).join('')||'<p class="empty">Completed tasks will appear here.</p>'}
  </section>`;
}
function streak() {
  const checked=board.checkins.some(c=>recent(c.at));
  return `<a href="#check-in" class="ritual">
    <span>${icon('calendar-heart',24)}</span><div class="grow"><h3>Weekly check-in</h3>
    <p>${checked?'Checked in together':'10 min'} · ${6+(checked?1:0)}-week streak</p></div>${icon('chevron-right',18)}</a>`;
}
function today() {
  const s=totals();
  const assigned=opened().filter(t=>t.owner===board.me && (filter==='all'||filter===t.area));
  const mine=assigned.filter(t=>!later(t));
  const coming=assigned.filter(later).sort((a,b)=>a.due.localeCompare(b.due));
  const free=opened().filter(t=>!t.owner);
  const now=new Date();
  const greeting=now.getHours()<12?'Morning':now.getHours()<18?'Afternoon':'Evening';
  const date=formatDate(iso(now),{weekday:'long',day:'numeric',month:'long'});
  const sun=icon(now.getHours()<18?'sun':'moon-star',32,'sun');
  return `${pageIntro(date,greeting+', '+who(board.me),'new-task','Add task',sun)}
  <div class="dashboard">
    ${progressCard(s)}
    ${board.play?matchCard(s):streak()}
    <div class="primary-column">
      ${captureBar()}
      <section id="yours-today">
        <div class="section-head between"><h2>Yours today <span class="count">${mine.length}</span></h2>
          <label class="filter">${icon('sliders-horizontal',15)}${filter==='all'?'All areas':esc(areaBy(filter).name)}${icon('chevron-down',14)}
            <select id="filter" aria-label="Filter by area">${options([['all','All areas'],...areaPairs()],filter)}</select>
          </label>
        </div>
        ${list(mine,filter==='all'?'All caught up for today.':'Nothing due this week in this area.')}
      </section>
      ${free.length?`<section id="up-for-grabs"><div class="section-head between"><h2>Up for grabs <span class="count">${free.length}</span></h2>
        ${board.play?`<span class="double">${icon('zap',15)}Double points</span>`:''}</div>${list(free)}</section>`:''}
      ${coming.length?`<section><div class="section-head"><h2>Coming up <span class="count">${coming.length}</span></h2></div>${list(coming)}</section>`:''}
    </div>
    <aside>${latest()}${board.play?streak():''}</aside>
  </div>`;
}
function render() {
  const capture=$('#capture-bar input')?.value;
  header();
  main.innerHTML=({today,areas:areasView,play:playView,'check-in':checkinView})[page()[0]]();
  if(capture && $('#capture-bar input')) $('#capture-bar input').value=capture;
}
function update() { save(); render(); }
function toast(message) {
  const el=$('#toast');
  (sheet.open?sheet:document.body).appendChild(el);
  clearTimeout(toastTimer);
  el.textContent=message;
  el.classList.add('show');
  toastTimer=setTimeout(()=>el.classList.remove('show'),2750);
}

// Dialogs share one focus trap, with sheets anchored at the bottom on phones.
function modal(title,body,style='',back='close',id='') {
  if(sheet.contains($('#toast'))) document.body.append($('#toast'));
  $('#toast').classList.remove('show');
  if(!sheet.open) lastFocus=document.activeElement;
  sheet.className=style;
  sheet.innerHTML=`<div class="sheet-inner">
    <div class="between sheet-top"><h2 id="modal-heading">${esc(title)}</h2>
      ${iconBtn(back,back==='close'?'x':'arrow-left',back==='close'?'Close':'Back',id)}
    </div>${body}</div>`;
  if(!sheet.open) sheet.showModal();
  sheet.scrollTop=0;
  (sheet.querySelector('[autofocus]') || sheet.querySelector('.sheet-top button')).focus({preventScroll:true});
}
function closeSheet() {
  if(sheet.contains($('#toast'))) document.body.append($('#toast'));
  if(sheet.open) sheet.close();
}
sheet.addEventListener('close',()=>{
  if(sheet.contains($('#toast'))) document.body.append($('#toast'));
  if(lastFocus?.isConnected) lastFocus.focus({preventScroll:true});
});
sheet.addEventListener('click',e=>{ if(e.target===sheet)closeSheet(); });
function confirmAction(title,text,label,action,id,destructive=false) {
  modal(title,`<p class="muted">${esc(text)}</p><div class="actions">
    <button class="btn" data-action="close">Cancel</button>
    <button class="btn ${destructive?'danger':'primary'}" data-action="${action}" data-id="${id}">${label}</button></div>`);
}
function field(name,label,pairs,selected) {
  return `<label class="field">${label}<select name="${name}">${options(pairs,selected)}</select></label>`;
}
const dueField = date => `<label class="field">Due date<input type="date" name="due" value="${date}" min="1900-01-01" max="9999-12-31"></label>`;
function editTask(t,areaId) {
  const item=t||makeTask({area:areaId || (filter==='all'?'home':filter),owner:board.me});
  modal(t?'Edit task':'Add task',`<form id="edit-task" data-id="${t?.id||''}" class="stack">
    <label class="field">Task name<input autofocus required maxlength="160" name="title" placeholder="What needs doing?" value="${esc(item.title)}"></label>
    <div class="fields">
      ${field('area','Area',areaPairs(),item.area)}
      ${field('owner','Owner',personPairs(),item.owner)}
      ${dueField(item.due)}
      ${field('repeat','Repeat',[['','Never'],['Weekly','Weekly'],['Monthly','Monthly'],['Yearly','Yearly']],item.repeat)}
      ${field('load','Mental load',[['S','Small'],['M','Medium'],['L','Large']],item.load)}
      ${field('phase','Current phase',phases.map((p,i)=>[i,p]),item.phase)}
    </div>
    <label class="field">Notes<textarea rows="3" name="notes" placeholder="Anything worth remembering?">${esc(item.notes)}</textarea></label>
    <div class="between">
      ${t?iconBtn('delete-task','trash-2','Delete task',t.id,'late'):''}
      <button class="btn primary grow">${t?'Save changes':'Add task'}</button>
    </div></form>`,'',t?'task':'close',item.id);
}
function storeTask(data,id) {
  if(!data.title.trim()) return toast('Give this task a name.');
  if(data.repeat && !data.due) return toast('Choose a first due date for this repeating task.');
  const t=taskBy(id) || makeTask();
  const oldPhase=t.phase;
  const phase=Number(data.phase);
  if(!id) board.tasks.unshift(t);
  if(t.owner!==data.owner) t.owners=t.owners.map((p,i)=>i>=phase && p===t.owner ? data.owner : p);
  if(data.due!==t.due) delete t.window;
  if(phase!==oldPhase) {
    t.credits.length=Math.min(phase,t.credits.length);
    t.lifted=Math.min(t.lifted||0,phase/4);
    delete t.points;
  }
  t.owners[phase]=data.owner;
  Object.assign(t,data,{phase,title:data.title.trim()});
  record((id?'Updated ':'Added ')+t.title);
  filter='all';
  update();
  if(id) taskDetail(t);
  else { closeSheet(); toast('Task added to '+areaBy(t.area).name); }
}
function brain(value='',demo=false) {
  modal('Brain dump',`<form id="brain-form" class="stack">
    <p class="muted">Write down a few things at once. Review them before they go on your board.</p>
    <textarea autofocus required rows="5" name="dump" maxlength="1500" placeholder="What’s on your mind?">${esc(value)}</textarea>
    <div class="between">
      <button type="button" class="link" data-action="voice">${icon('mic',16)} Try an example</button>
      <button class="btn primary">${icon('sparkles',18)} Sort into tasks</button>
    </div>
    <p class="small">${demo?'Sample voice transcript. ':''}This demo sorts text locally. No recording or live AI.</p>
  </form>`);
}
let captured='';
function parseCapture(text) {
  captured=text;
  drafts=window.HuusholdAssistant.parse(text,board.areas,dayOffset(0)).map(d=>({...d,owner:areaBy(d.area).owner}));
  if(!drafts.length) { brain(text); return toast('Try a few words about what needs doing.'); }
  reviewCapture();
}
function reviewCapture() {
  modal('Brain dump',`<form id="review" class="stack">
    <div class="assistant-blurb">${icon('sparkles',21)}<span>Check the suggested tasks and owners before adding them.</span></div>
    ${drafts.map((d,i)=>`<fieldset class="draft" data-index="${i}"><legend>Task ${i+1}</legend>
      <div class="row">${areaIcon(areaBy(d.area),22)}
        <input aria-label="Task ${i+1} name" name="title" maxlength="160" required value="${esc(d.title)}">
        ${iconBtn('drop-draft','x','Remove task',i)}
      </div>
      <div class="fields">${field('area','Area',areaPairs(),d.area)}${field('owner','Owner',personPairs(),d.owner)}
        ${dueField(d.due)}${field('load','Mental load',[['S','Small'],['M','Medium'],['L','Large']],d.load)}
      </div>
      ${d.subs.length?`<details><summary>${d.subs.length} suggested steps</summary><ul>${d.subs.map(s=>`<li>${esc(s)}</li>`).join('')}</ul></details>`:''}
    </fieldset>`).join('')}
    <div class="actions"><button type="button" class="btn" data-action="revise">Edit text</button>
      <button class="btn primary grow">Add ${drafts.length} to the board</button></div>
  </form>`);
}
function addDrafts() {
  if(drafts.some(d=>!d.title.trim())) return toast('Give each task a name.');
  const tasks=drafts.map(d=>makeTask({...d,title:d.title.trim(),phase:1,credits:[board.me],
    subs:d.subs.map(text=>({text})),rewards:[{at:Date.now(),by:board.me,value:15}]}));
  board.tasks.unshift(...tasks);
  record('Added '+tasks.map(t=>t.title).join(', ')+' via brain dump');
  closeSheet();
  if($('#capture-bar input')) $('#capture-bar input').value='';
  filter='all';
  update();
  if(location.hash && location.hash!=='#today') location.hash='today';
  toast('Added '+tasks.length+(tasks.length===1?' task':' tasks')+(board.play?' · +'+tasks.length*15+' for noticing':''));
}
function credits(t) {
  return t.credits.map((p,i)=>p?`<div class="credit row">${avatar(p,28)}${creditNames[i]} by ${who(p)}${icon('check',16)}</div>`:'').join('');
}
function taskDetail(t) {
  const a=areaBy(t.area);
  const own=t.owner===board.me;
  const phase=phases[t.phase];
  const notes=board.memories.filter(m=>m.area===t.area);
  const head=`<div class="row task-info">${areaIcon(a,18)}${esc(a.name)}
    ${t.due?`<span>·</span><span class="${!t.done && daysLeft(t.due)<0?'late':''}">${formatDate(t.due)}</span>`:''}
    ${t.repeat?`<span>·</span>${icon('repeat',14)} ${t.repeat}`:''}</div>`;
  if(t.done) {
    modal(t.title,`${head}<div class="stack">
      <div class="between"><div class="row">${icon('circle-check',20)}Lifted ${relative(t.doneAt).toLowerCase()}</div>${thanksButton(t)}</div>
      <div>${credits(t)}</div>
      ${t.notes?`<p class="notes">${esc(t.notes)}</p>`:''}
      ${t.subs.length?`<ul>${t.subs.map(s=>`<li>${esc(s.text)}</li>`).join('')}</ul>`:''}
      <button class="btn" data-action="reopen" data-id="${t.id}">${icon('undo-2',17)} Reopen task</button></div>`);
    return;
  }
  const action=own?`<button class="btn primary grow" data-action="advance" data-id="${t.id}">${t.phase===3?'Finish task':'Finish '+phase} ${pill(valueFor(t))}</button>`
    :!t.owner?`<button class="btn primary grow" data-action="claim" data-id="${t.id}">${icon('hand',17)} Take this task ${pill(valueFor(t))}</button>`
    :`<button class="btn primary grow" data-action="offer-task" data-id="${t.id}">Take over from ${who(t.owner)}</button>`;
  modal(t.title,`${head}
    <div class="stack">
      <div class="phase-list">${phases.map((p,i)=>{
        const person=i<t.phase?t.credits[i]:(t.owners[i]??t.owner);
        return `<div class="phase ${t.phase===i?'current':''} ${t.phase>i?'past':''}">
          <span class="step-index">${i<t.phase?icon('check',16):i+1}</span><b>${p}</b>
          ${i===t.phase?`<small>${own?'Your move':'Current'}</small>`:''}
          <label class="phase-person">${person?avatar(person,26):icon('hand',16)}${person?who(person):i<t.phase?'Unrecorded':'Open'}
            ${i>=t.phase?`${icon('chevron-down',13)}<select aria-label="${p} owner" data-phase="${i}" data-id="${t.id}">${options(personPairs(),person)}</select>`:''}</label>
        </div>`;
      }).join('')}</div>
      ${t.notes?`<p class="notes">${esc(t.notes)}</p>`:''}
      <div><h3>Steps</h3>
        ${t.subs.map((s,i)=>`<label class="step"><input type="checkbox" data-id="${t.id}" data-sub="${i}" ${s.done?'checked':''}><span>${esc(s.text)}</span></label>`).join('')}
        <form class="row" id="step-form" data-id="${t.id}"><input required name="text" maxlength="200" placeholder="Add a step" aria-label="Add a step">
          <button class="icon-btn" aria-label="Add step">${icon('plus',20)}</button>
        </form>
      </div>
      <div class="assistant-box">
        <h3>${icon('sparkles',18)} Let Huushold do the legwork</h3>
        <div class="row"><button class="btn sm border" data-action="steps" data-id="${t.id}">Suggest steps</button>
        <button class="btn sm border" data-action="draft" data-id="${t.id}">Draft a message</button></div>
        <div id="suggestions"></div>
      </div>
      ${notes.length?`<details><summary>Household memory · ${notes.length}</summary>${notes.map(m=>`<p class="notes">${esc(m.text)}</p>`).join('')}</details>`:''}
    </div>
    <div class="task-footer"><div class="row">${iconBtn('edit','pencil','Edit task',t.id)}${action}</div>
      ${own&&t.phase<3?`<button class="link" data-action="complete" data-id="${t.id}">Mark whole task complete</button>`:''}
    </div>`,'task-sheet');
}
function suggest(t,kind) {
  const a=areaBy(t.area).name;
  const content=$('#suggestions');
  if(kind==='steps') {
    const steps=stepIdeas(t);
    content.innerHTML=steps.length?`<ul>${steps.map(s=>`<li>${esc(s)}</li>`).join('')}</ul>
      <button class="link" data-action="add-steps" data-id="${t.id}">Add ${steps.length} steps</button>`:'<p>Those steps are already on your list.</p>';
  } else {
    content.innerHTML=`<textarea rows="6" aria-label="Suggested message">${esc(window.HuusholdAssistant.draft(t,a,who(board.me)))}</textarea>
      <div class="between"><button class="link" data-action="save-draft" data-id="${t.id}">Save to notes</button>
        <button class="link" data-action="copy">${icon('copy',14)} Copy</button></div>`;
  }
  content.insertAdjacentHTML('beforeend','<small>Local demo suggestion</small>');
  content.scrollIntoView({block:'nearest'});
}
const stepIdeas = t => window.HuusholdAssistant.steps(t,areaBy(t.area).name).filter(text=>!t.subs.some(s=>s.text===text));

function repeatTask(t) {
  if(!t.repeat||!t.due||board.tasks.some(n=>n.previous===t.id)) return;
  const next=dateFrom(t.due);
  if(t.repeat==='Weekly') next.setDate(next.getDate()+7);
  else {
    const day=next.getDate();
    next.setDate(1);
    next.setMonth(next.getMonth()+(t.repeat==='Yearly'?12:1));
    const last=new Date(next.getFullYear(),next.getMonth()+1,0).getDate();
    next.setDate(Math.min(last,day));
  }
  board.tasks.push(makeTask({title:t.title,owner:t.owner,area:t.area,load:t.load,due:iso(next),
    notes:t.notes,repeat:t.repeat,previous:t.id,subs:t.subs.map(s=>({text:s.text}))}));
}
function finish(t,whole) {
  if(!t||t.done) return;
  const before=totals().percent;
  const value=valueFor(t);
  const old=t.phase;
  const completed=whole||t.phase===3;
  (t.rewards??=[]).push({by:board.me,at:Date.now(),value});
  t.credits[t.phase]=board.me;
  if(completed) {
    t.credits[2]??=board.me;
    t.done=true;
    t.owner=board.me;
    t.doneAt=Date.now();
    repeatTask(t);
    record('Completed '+t.title);
  } else {
    // Give each remaining phase an equal share of the remaining mental load.
    const lifted=t.lifted||0;
    t.lifted=lifted+(1-lifted)/(phases.length-t.phase);
    t.phase++;
    delete t.points;
    t.owner=t.owners[t.phase]??t.owner;
    record('Finished '+phases[old]+' for '+t.title);
  }
  update();
  const after=totals().percent;
  modal(completed?'Task complete':phases[old]+' done',`
    <div class="celebrate">
      <div class="tick">${icon('check',48)}</div>
      ${board.play?`<strong>+${value}</strong>`:''}
      <h3>${esc(t.title)}</h3>
      <p>${completed?'One less thing on your minds.':phases[t.phase]+' is next · '+who(t.owner)}</p>
    </div>
    <div class="stack">
      <div><div class="between"><b>Weight lifted this week</b><b>${before===after?'':before+'% → '}${after}%</b></div>${meter(before)}</div>
      <div class="credit-list"><h3>The work behind it</h3>${credits(t)}</div>
      <button class="btn bright" data-action="close">Nice. Keep going</button>
    </div>`,'done-sheet');
  requestAnimationFrame(()=>requestAnimationFrame(()=>{
    const fill=sheet.querySelector('.meter span');
    if(fill) {
      fill.parentNode.setAttribute('aria-valuenow',after);
      fill.style.width=after+'%';
    }
  }));
}
function takeTask(t) {
  if(!t.owner) t.points=valueFor(t);
  t.owner=board.me;
  t.owners[t.phase]=board.me;
  filter='all';
  record('Took on '+t.title);
  closeSheet();
  update();
  toast('You took on '+t.title);
}
function requestBox(a) {
  const incoming=liveRequest(a);
  const offer=a.request.to===board.me;
  const title=incoming ? (offer?who(other())+' asks you to take '+a.name:who(other())+' offers to take '+a.name) : 'Waiting for '+who(other())+' · '+a.name;
  return `<div class="transfer">
    <div class="row">${areaIcon(a,22)}<h3>${esc(title)}</h3></div>
    <p>Open tasks, notes and recurring reminders move together. Your history stays here.</p>
    <div class="row">${incoming?`<button class="btn bright sm" data-action="accept-area" data-id="${a.id}">${offer?'Accept':'Hand it over'}${board.play?' · +60 each':''}</button>`:''}
    <button class="btn sm" data-action="pass-area" data-id="${a.id}">${incoming?'Not yet':'Cancel request'}</button></div>
  </div>`;
}
const areaTasks = a => opened().filter(t=>t.area===a.id);
function areasView() {
  const pending=board.areas.filter(a=>a.request);
  return `${pageIntro('Who carries what','Areas','new-area','New area')}
    <div class="split-view">
      <div class="stack">
        ${pending.map(requestBox).join('')}
        <div class="area-grid">${board.areas.map(a=>{
          const tasks=areaTasks(a);
          const late=tasks.filter(t=>t.due&&daysLeft(t.due)<0).length;
          const soon=tasks.some(t=>t.due&&daysLeft(t.due)<7);
          return `<button class="surface area-card" data-action="area" data-id="${a.id}">
            <span class="between">${areaIcon(a,23)}${avatar(a.owner,31)}</span>
            <b class="head">${esc(a.name)}</b>
            <span class="between"><span class="status ${late?'late':soon?'soon':''}">${late?late+' overdue':soon?'Due soon':'Calm'}</span><small>${tasks.length} open</small></span>
          </button>`;
        }).join('')}</div>
      </div>
      <aside><div class="surface pad">
        <div class="between"><h2>Household memory</h2>${iconBtn('new-memory','plus','Add a memory')}</div>
        ${board.memories.map(memoryRow).join('') || '<p class="empty">Add something to remember together.</p>'}
      </div></aside>
    </div>`;
}
function memoryRow(m) {
  return `<button class="memory" data-action="edit-memory" data-id="${m.id}">
    <span class="row">${areaIcon(areaBy(m.area))}${esc(areaBy(m.area).name)}</span>
    <span>${esc(m.text)}</span>
    <small>${who(m.by)} · ${esc(m.source)}</small></button>`;
}
function areaDetail(a) {
  const done=finished().filter(t=>t.area===a.id);
  const notes=board.memories.filter(m=>m.area===a.id);
  modal(a.name,`<div class="stack">
    <div class="row">${avatar(a.owner)}<b>${who(a.owner)} owns this area</b></div>
    ${a.description?`<p class="muted">${esc(a.description)}</p>`:''}
    ${a.request?requestBox(a):`<button class="btn" data-action="request-area" data-id="${a.id}">${icon('arrow-left-right',16)}${a.owner===board.me?'Ask '+who(other())+' to take over':'Offer to take over'}</button>`}
    <div><div class="between"><h3>Open tasks</h3>${iconBtn('new-task','plus','Add task',a.id)}</div>
      ${list(areaTasks(a),'Nothing open in this area.')}</div>
    <div><div class="between"><h3>Memory</h3>${iconBtn('new-memory','plus','Remember something',a.id)}</div>
      ${notes.map(memoryRow).join('')||'<p class="small">No memories saved yet.</p>'}</div>
    ${done.length?`<div><h3>History</h3>${done.map(historyRow).join('')}</div>`:''}
  </div>`,'area-detail');
}
function newArea() {
  modal('New area',`<form id="area-form" class="stack">
    <label class="field">Area name<input name="name" required maxlength="45" placeholder="e.g. Our garden" autofocus></label>
    ${field('owner','Owner',personPairs().slice(0,2),board.me)}
    <label class="field">What’s included?<textarea name="description" rows="3" placeholder="Things to remember about this area"></textarea></label>
    <button class="btn primary">Create area</button></form>`);
}
function handOver(a) {
  if(!liveRequest(a)) return;
  const owner=a.request.to;
  a.owner=owner;
  delete a.request;
  for(const t of areaTasks(a)) {
    t.owner=owner;
    for(let i=t.phase;i<4;i++) t.owners[i]=owner;
  }
  board.handovers.push({at:Date.now(),area:a.id,owner});
  record(who(owner)+' took over '+a.name);
  closeSheet();
  update();
  toast(who(owner)+' now owns '+a.name);
}
function editMemory(m,area) {
  modal(m?'Edit memory':'New memory',`<form class="stack" id="memory-form" data-id="${m?.id||''}">
    <label class="field">What should you both remember?<textarea name="text" autofocus required maxlength="450" rows="4">${esc(m?.text)}</textarea></label>
    ${field('area','Area',areaPairs(),m?.area||area||'home')}
    <p class="small">Shared with Anna and Mikko in this browser.</p>
    <div class="row">${m?iconBtn('forget','trash-2','Forget memory',m.id,'late'):''}<button class="btn primary grow">Save memory</button></div>
  </form>`);
}
function playView() {
  const s=totals();
  if(!board.play) return `${pageIntro('Last 7 days','Play')}
    <div class="split-view"><div class="stack">${progressCard(s)}
    <div class="surface pad stack"><h2>Play is off</h2>
      <p class="muted">Show points and a friendly weekly match on your board.</p>
      <button class="btn primary" data-action="toggle-play">Turn on Play</button>
    </div></div><aside>${latest()}${streak()}</aside></div>`;
  const combined=s.a+s.m;
  const goal=Math.min(100,combined/5);
  const thanks=thisWeek().filter(t=>t.thanks).length;
  const noticed=[...thisWeek(),...opened()].filter(t=>t.credits[0]).length;
  const handed=board.handovers.some(h=>recent(h.at));
  const awards=[
    ['eye','Sharp eye',noticed+' noticed',noticed>=5],
    ['heart-handshake','Thanks ×10',thanks+' of 10',thanks>=10],
    ['arrow-left-right','Helping hand',handed?'Area handed over':'Share an area',handed]
  ];
  return `${pageIntro('Last 7 days','Play')}
  <div class="split-view play-view"><div class="stack">
    ${matchCard(s)}
    <div class="goal pad"><div class="between"><h3>Together</h3><span class="row">${icon('star',18)}${esc(board.reward)}</span></div>
      <b class="head">${combined} of 500</b>${meter(goal,'Shared goal')}
      <p>${combined>=500?'You reached your goal together!':(500-combined)+' points until your shared reward.'}</p>
    </div>
    <div class="surface pad"><h2>Trophies this week</h2>
      <div class="awards">${awards.map(([i,title,text,won])=>`<div class="${won?'won':''}">${icon(i,24)}<b>${title}</b><small>${text}</small></div>`).join('')}</div>
    </div></div>
    <aside><div class="surface pad stack"><h2>What counts?</h2>
      <p class="muted">You get credit for noticing, planning and following up, too. Unclaimed tasks carry double points.</p>
      ${phases.map((p,i)=>`<div class="between"><span>${p}</span><b>${[15,30,40,15][i]} pts</b></div>`).join('')}
      <p class="small">Some tasks have a custom value. Finishing the whole task earns the amount shown on it.</p>
      <button class="btn" data-action="reward">${icon('pencil',17)} Change rewards</button>
    </div>${streak()}</aside></div>`;
}
function rewards() {
  modal('Change rewards',`<form id="rewards" class="stack">
    <label class="field">This week’s match<input name="prize" maxlength="58" required value="${esc(board.prize)}"></label>
    <label class="field">Together at 500 points<input name="reward" maxlength="32" required value="${esc(board.reward)}"></label>
    <button class="btn primary">Save rewards</button></form>`);
}
function profiles() {
  modal('Our household',`<div class="stack settings">
    <p class="muted">Switch profiles to try both sides of a handover.</p>
    ${Object.keys(people).map(id=>`<button class="between account" data-action="person" data-id="${id}">
      <span class="row">${avatar(id,39)}${who(id)}</span>${id===board.me?icon('check',18):''}</button>`).join('')}
    <button class="between" role="switch" aria-checked="${board.theme==='dark'}" data-action="theme"><span class="row">${icon('moon',18)} Dark mode</span><i></i></button>
    <button class="between" role="switch" aria-checked="${board.play}" data-action="toggle-play"><span class="row">${icon('trophy',18)} Weekly match and points</span><i></i></button>
    <p class="small">${persisted?'This demo saves your household in this browser.':'This browser only keeps changes until the page reloads.'} Captures, suggestions and profile changes are simulated locally.</p>
    <button class="link late" data-action="reset">Reset demo board</button>
  </div>`);
}
function activity(historyOnly=false) {
  if(!historyOnly) {board.read=true; save(); header();}
  modal(historyOnly?'Recently lifted':'Activity',`<div class="log">
    ${historyOnly?'':board.areas.filter(liveRequest).map(requestBox).join('')+
      board.activity.map(item=>`<div class="history-row">${avatar(item.by,32)}<div class="grow">${esc(item.text)}<br><small>${who(item.by)} · ${relative(item.at)}</small></div></div>`).join('')}
    ${finished().map(historyRow).join('')}
  </div>`,historyOnly?'history-sheet':'activity-sheet');
}

document.addEventListener('submit',e=>{
  e.preventDefault();
  const form=e.target;
  const data=Object.fromEntries(new FormData(form));
  const id=form.dataset.id;
  switch(form.id) {
    case 'capture-bar':
    case 'brain-form':
      if(!data.dump.trim()) return brain();
      return parseCapture(data.dump.trim());
    case 'review': return addDrafts();
    case 'edit-task': return storeTask(data,id);
    case 'step-form': {
      const t=taskBy(id);
      if(!data.text.trim()) return;
      t.subs.push({text:data.text.trim()});
      save();
      taskDetail(t);
      $('#step-form input').focus();
      return;
    }
    case 'area-form':
      if(!data.name.trim()) return toast('Name your new area.');
      board.areas.push({...data,id:uid(),icon:'leaf'});
      record('Created '+data.name);
      break;
    case 'memory-form': {
      if(!data.text.trim()) return toast('Write something to remember.');
      const item=board.memories.find(m=>m.id===id);
      if(item) Object.assign(item,data,{by:board.me});
      else board.memories.unshift({...data,id:uid(),by:board.me,source:'Added manually'});
      record('Saved a memory in '+areaBy(data.area).name);
      break;
    }
    case 'rewards':
      if(!data.prize.trim() || !data.reward.trim()) return toast('Choose both rewards.');
      board.prize=data.prize.trim();
      board.reward=data.reward.trim();
      break;
  }
  closeSheet();
  update();
});
document.addEventListener('input',e=>{
  const el=e.target;
  const draft=el.closest('.draft');
  if(!draft) return;
  const d=drafts[Number(draft.dataset.index)];
  d[el.name]=el.value;
  if(el.name==='area') {
    d.owner=areaBy(el.value).owner;
    draft.querySelector('[name="owner"]').value=d.owner;
    draft.querySelector('.area-icon').outerHTML=areaIcon(areaBy(el.value),22);
  }
});
document.addEventListener('change',e=>{
  const el=e.target;
  if(el.id==='filter') {
    filter=el.value;
    render();
    $('#filter').focus({preventScroll:true});
  }
  const t=taskBy(el.dataset.id);
  if(!t) return;
  if(el.hasAttribute('data-sub')) {
    t.subs[Number(el.dataset.sub)].done=el.checked;
    save();
  }
  if(el.hasAttribute('data-phase')) {
    const index=Number(el.dataset.phase);
    t.owners[index]=el.value;
    if(index===t.phase) t.owner=el.value;
    record('Updated '+phases[index]+' for '+t.title);
    update();
    taskDetail(t);
  }
});
document.addEventListener('click',e=>{
  const button=e.target.closest('[data-action]');
  if(!button) return;
  const {action,id}=button.dataset;
  const t=taskBy(id), a=areaBy(id);
  if(action.startsWith('ritual-')) return checkinAction(action,id);
  switch(action) {
    case 'close': return closeSheet();
    case 'new-task': return editTask(null,id);
    case 'task': return taskDetail(t);
    case 'edit': return editTask(t);
    case 'delete-task': return confirmAction('Delete task?',t.title,'Delete','remove-task',id,true);
    case 'remove-task':
      board.tasks=board.tasks.filter(task=>task.id!==id);
      break;
    case 'complete': return finish(t,true);
    case 'advance': return finish(t,false);
    case 'reopen':
      t.done=false;
      t.thanks=false;
      t.credits=t.credits.slice(0,t.phase);
      t.rewards?.pop();
      record('Reopened '+t.title);
      break;
    case 'claim': return takeTask(t);
    case 'offer-task': return confirmAction('Take this task?',t.title+' will move to your list.','Take over','claim',id);
    case 'steps':
    case 'draft': return suggest(t,action);
    case 'add-steps':
      t.subs.push(...stepIdeas(t).map(text=>({text})));
      save();
      return taskDetail(t);
    case 'save-draft':
      t.notes=[t.notes,$('#suggestions textarea').value].filter(Boolean).join('\n\n');
      record('Saved a draft on '+t.title);
      save();
      taskDetail(t);
      return toast('Saved to notes');
    case 'copy': {
      const input=$('#suggestions textarea');
      input.select();
      if(navigator.clipboard) navigator.clipboard.writeText(input.value).then(()=>toast('Copied')).catch(()=>toast('Text selected. Copy it with your keyboard.'));
      else toast('Text selected. Copy it with your keyboard.');
      return;
    }
    case 'brain': return brain($('#capture-bar input')?.value);
    case 'voice': return brain(example,true);
    case 'drop-draft':
      drafts.splice(Number(id),1);
      return drafts.length?reviewCapture():brain(captured);
    case 'revise': return brain(captured);
    case 'profiles': return profiles();
    case 'person':
      board.me=id;
      board.read=!board.areas.some(liveRequest);
      filter='all';
      checkStep=0;
      closeSheet();
      update();
      return toast('Viewing as '+who(id));
    case 'theme':
      board.theme=board.theme==='dark'?'light':'dark';
      update();
      return profiles();
    case 'toggle-play':
      board.play=!board.play;
      update();
      if(sheet.open) profiles();
      return;
    case 'reset': return confirmAction('Reset the board?','This removes your local edits and restores the sample household.','Reset','reset-demo','',true);
    case 'reset-demo':
      board=demoBoard();
      checkStep=0;
      filter='all';
      location.hash='today';
      break;
    case 'activity': return activity();
    case 'history': return activity(true);
    case 'thanks':
      t.thanks=!t.thanks;
      if(t.thanks) record('Thanked '+who(t.owner)+' for '+t.title);
      update();
      if(sheet.open) {
        if(button.closest('.history-row')) button.outerHTML=thanksButton(t);
        else taskDetail(t);
      }
      if(t.thanks) toast('You thanked '+who(t.owner)+' ♥');
      return;
    case 'area': return areaDetail(a);
    case 'new-area': return newArea();
    case 'request-area':
      a.request={by:board.me,to:a.owner===board.me?other():board.me};
      record('Requested a handover for '+a.name);
      break;
    case 'pass-area':
      delete a.request;
      record('Kept '+a.name+' with '+who(a.owner));
      break;
    case 'accept-area': return handOver(a);
    case 'new-memory': return editMemory(null,id);
    case 'edit-memory': return editMemory(board.memories.find(m=>m.id===id));
    case 'forget': return confirmAction('Forget memory?','This removes the note from your shared household.','Forget','remove-memory',id,true);
    case 'remove-memory':
      board.memories=board.memories.filter(m=>m.id!==id);
      record('Removed a household memory');
      break;
    case 'reward': return rewards();
  }
  closeSheet();
  update();
});
window.addEventListener('hashchange',()=>{
  closeSheet();
  filter='all';
  render();
  window.scrollTo(0,0);
});
save();
render();
