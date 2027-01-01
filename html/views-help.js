// Responsibilities, where a hand is useful, and what’s heavy this week: UI/DutyViews.swift and Core/Helping.swift.
'use strict'

// MARK: Sample data

/// A household with plenty going on. `viewer` is whose iPhone it is.
function sampleHelp(store, viewer = 'Mikko') {
  const day = n => at(addDays(now(), n), 9), created = addDays(now(), -5)
  const areas = {
    clothes: newDuty(L('Ella’s clothes'), 'tshirt', 'Anna', { about: L('Sizes, what’s missing, buying, and passing on what’s too small.'), pieces: [L('Measure Ella’s height and feet'), L('Take the small ones to the flea market')], know: L('Size 128, shoes 32.') }),
    school: newDuty(L('Daycare and school'), 'backpack', 'Anna', { about: L('Messages, absences, meetings and forms.'), pieces: [L('Read this week’s messages'), L('Tell them about absences')], know: fi('Molemmat voivat olla yhteyshenkilöitä. Silloin viestit tulevat kummallekin.', 'Both of you can be contact persons. Messages then reach both.') }),
    party: newDuty(fi('Juhlat ja lahjat', 'Parties and gifts'), 'gift', 'Anna', { about: fi('Kutsut, tarjoilut, lahjaideat ja tila.', 'Invitations, food, gift ideas and the place.'), pieces: [fi('Leivo juhliin', 'Bake for the party'), fi('Kysy, ketkä tulevat', 'Ask who’s coming')] }),
    hobbies: newDuty(L('Hobbies'), 'bag', 'Anna', { about: fi('Etsiminen, ilmoittautumiset, poissaolot ja varusteet.', 'Finding them, signing up, absences and gear.'), pieces: [L('Pack the bag the night before')] }),
    home: newDuty(fi('Kodin huolto ja vakuutukset', 'Home repairs and insurance'), 'house', 'Anna', { about: fi('Taloyhtiö, viat, korvaukset ja vakuutukset.', 'The housing company, faults, claims and insurance.'), pieces: [fi('Soita avoimista asioista', 'Call about what’s waiting'), fi('Vertaa vakuutustarjouksia', 'Compare insurance offers')], know: fi('Huollon numero on kodin muistissa.', 'The service number is in Household memory.') }),
    health: newDuty(fi('Omat terveysasiat', 'My own health'), 'heart', 'Anna', { own: true }),
    days: newDuty(L('Mornings and evenings'), 'sun.max', 'Mikko', { about: fi('Aamupala, viennit ja haut, päivällinen ja nukutus.', 'Breakfast, daycare run, dinner and bedtime.') }),
    cleaning: newDuty(L('Cleaning'), 'sparkles', 'Mikko', { about: L('The routines under Household.') }),
  }
  const add = (area, title, more = {}) => { const task = newTask(title, areas[area].owner, { created, duty: areas[area].id, help: 'show', waiting: null, ...more }); store.board.tasks.push(task); return task }
  store.board.tasks[0].duty = areas.school.id
  store.board.tasks[0].help = 'show'
  add('home', fi('Ilmoita vuotavasta hanasta', 'Report the leaking tap'), { waiting: addDays(now(), -6) })
  add('clothes', fi('Osta Ellalle talvikengät, koko 32', 'Buy winter boots for Ella, size 32'), { due: day(5), why: fi('Vanhat käyvät pieniksi', 'The old ones are getting small') })
  add('party', fi('Ellan synttärit', 'Ella’s birthday party'), { due: day(18), help: 'ask', steps: [step(fi('Lähetä kutsut', 'Send the invitations'), 'Anna'), step(fi('Varaa tila', 'Book the place'), 'Anna', true), step(L('Order the cake'), 'Anna'), step(fi('Lahjaideat isovanhemmille', 'Gift ideas for grandparents'), 'Anna')] })
  add('hobbies', fi('Ilmoita kevään uimakouluun', 'Sign up for spring swimming'), { due: day(11) })
  add('health', fi('Varaa oma lääkäriaika', 'Book my own doctor’s appointment'), { help: 'own' })
  add('days', fi('Vie pyörä huoltoon', 'Take the bike in for service'), { doing: true })
  store.board.tasks.find(t => t.duty === areas.hobbies.id).doing = true
  store.board.letters = sampleMessages(areas)
  store.viewer = viewer
  store.board.duties = Object.values(areas)
  store.help = { done: null, later: {} }
  return areas
}

// MARK: What it does (Core/Helping.swift)

const areaOf = (store, id) => store.board.duties.find(a => a.id === id)
const openIn = (store, duty) => store.board.tasks.filter(t => t.duty === duty.id && !t.completed).sort((a, b) => (a.due ?? Infinity) - (b.due ?? Infinity) || a.created - b.created)
const openSteps = (task, name) => task.steps.filter(s => !s.done && s.owner === name)
const isHeavy = routine => !!routine.heavy && now() - routine.heavy < 7 * DAY
/// What this person said in the last seven days.
const weekNote = (store, name) => store.board.weekNotes.filter(n => n.by === name && now() - n.at < 7 * DAY).sort((a, b) => b.at - a.at)[0]

/// Why a task of the other one is worth bringing up now, or null. The most useful has the lowest rank.
function helpReason(store, task) {
  const duty = areaOf(store, task.duty), asked = task.help === 'ask'
  if (task.completed || task.helping || task.owner !== store.partner || task.help === 'own' || duty?.own || (task.doing && !asked) || (!duty && !asked && !task.waiting) || openSteps(task, store.me).length) return null
  const waited = task.waiting ? between(task.waiting, now()) : 0, left = task.due ? between(now(), task.due) : null
  const text = [
    asked && L('%@ would like help', task.owner),
    waited >= 5 && L('No reply in %lld days', waited),
    task.why?.trim(),
    left !== null && left <= 21 && (left < 0 ? L('Overdue') : left === 0 ? L('Today') : left === 1 ? L('Tomorrow') : L('%lld days left', left)),
  ].filter(Boolean)
  if (!text.length && !duty?.heavy) return null
  return { task, duty, text: text.slice(0, 2).join(' · '), rank: (asked ? 0 : waited >= 5 ? 20 : 40 + (left ?? 50)) - (duty?.heavy ? 15 : 0) }
}
const helpful = store => store.board.tasks.filter(t => !store.help.later[t.id]).map(t => helpReason(store, t)).filter(Boolean).sort((a, b) => a.rank - b.rank || a.task.created - b.task.created)
/// Routines the other one has marked as heavy this week. Taking one is for this time only.
const heavyRoutines = store => store.board.routines.filter(r => r.owner === store.partner && !r.helping && !r.paused && isHeavy(r) && !doneToday(r) && !store.help.later[r.id])
/// What weighs on this person now. A routine somebody took for them is still theirs.
const heavyThings = (store, name) => [...store.board.duties.filter(a => a.owner === name && a.heavy), ...store.board.routines.filter(r => (r.helping ?? r.owner) === name && isHeavy(r))].map(x => x.title)

/// Where you are. What was taken is told only where it was taken.
const helpPlace = () => JSON.stringify([A.store.tab, A.store.path, A.sheets.map(s => [s.id, s.path])])
const helpTook = (store, about, text, undo) => { store.help.done = { about, text, undo, place: helpPlace() } }
const undoHelp = store => { const { undo } = store.help.done; store.help.done = null; if (!undo()) note(L('This has changed since, so there’s nothing to do here any more.')) }

/// Takes the whole task, with the steps its owner had left. The responsibility stays with its owner.
function takeTask(store, task) {
  const { owner, doing } = task, steps = openSteps(task, owner)
  for (const s of steps) s.owner = store.me
  Object.assign(task, { owner: store.me, helping: owner, doing: null })
  helpTook(store, task.id, L('You’re on “%@”. %@ can see it.', task.title, owner), () => {
    if (task.completed || task.owner !== store.me || task.helping !== owner) return false
    Object.assign(task, { owner, doing, helping: null })
    for (const s of steps) if (!s.done && s.owner === store.me) s.owner = owner
    return true
  })
}
function takeOneStep(store, task, item) {
  const from = item.owner
  item.owner = store.me
  helpTook(store, task.id, L('You’re on “%@”. %@ can see it.', item.title, from), () => { if (item.done || item.owner !== store.me) return false; item.owner = from; return true })
}
/// Something that helps becomes a task.
function takePiece(store, duty, title) {
  const task = newTask(title, store.me, { duty: duty.id, helping: duty.owner }), made = JSON.stringify(task)
  store.board.tasks.push(task)
  helpTook(store, duty.id, L('You’re on “%@”. %@ can see it.', title, duty.owner), () => { if (!store.board.tasks.includes(task) || JSON.stringify(task) !== made) return false; store.board.tasks = store.board.tasks.filter(t => t !== task); return true })
}
function takeRoutine(store, routine) {
  const from = routine.owner
  Object.assign(routine, { owner: store.me, helping: from })
  helpTook(store, routine.id, L('You’re on “%@” this time. %@ can see it.', routine.title, from), () => { if (routine.owner !== store.me || routine.helping !== from) return false; Object.assign(routine, { owner: from, helping: null }); return true })
}
/// Says what weighs this week. Only this person's own are marked.
function tellWeek(store, { heavy, routines, words }) {
  for (const a of store.board.duties) if (a.owner === store.me && !a.own) a.heavy = heavy.includes(a.id)
  for (const r of store.board.routines) if (r.owner === store.me && !r.helping) r.heavy = !routines.includes(r.id) ? null : r.heavy && isToday(r.heavy) ? r.heavy : now()
  const mine = store.board.weekNotes.filter(n => n.by === store.me).sort((a, b) => b.at - a.at)[0]
  if (mine) Object.assign(mine, { words, at: now() })
  else store.board.weekNotes.push({ id: uid(), by: store.me, words, at: now() })
}

// MARK: Pieces

const helpSwitch = (title, on, change, id, cls = 's16') => `<button class="h m44 ${cls} w4" role="switch" aria-checked="${!!on}" ${tap(change, id)}><span class="grow">${esc(title)}</span><span class="toggle ${on ? 'on' : ''}"></span></button>`
/// What the last tap took, with Undo. With `about`, only when it's about that.
const helpDone = (store, about) => { const { done } = store.help; return when(done && done.place === helpPlace() && (!about || done.about === about), () => `<div class="h base g12" style="padding-bottom:8px"><span class="w22 muted">${icon('checkmark', 14, '', 2)}</span><span class="grow s15 w4 muted">${esc(done.text)}</span><button class="violet s15 m44" ${tap(() => undoHelp(store), 'help.undo')}>${T('Undo')}</button></div>`) }
/// Takes a task on. One with steps asks which part.
function takeHelp(store, task) {
  const steps = openSteps(task, task.owner)
  return little(steps.length ? L('Take a part') : L('I’ll do this'), () => steps.length ? menu([{ section: L('Which part will you take?') }, ...steps.map(s => ({ t: s.title, icon: 'checkmark.circle', id: 'help.step', on: () => takeOneStep(store, task, s) })), { line: true }, { t: L('All of it'), icon: 'checkmark', id: 'help.all', on: () => takeTask(store, task) }]) : takeTask(store, task), { dark: true, id: 'help.take' })
}
const helpCardText = (ic, title, detail) => `<span class="w22 violet" style="padding-top:2px">${icon(ic, 17)}</span><span class="v g4 grow"><span class="s17 w4">${esc(title)}</span><span class="detail">${esc(detail)}</span></span>`
function helpCard({ task, duty, text }) {
  const { store } = A
  return `<div class="v g10" style="padding:10px 0"><button class="h top g14" style="width:100%" ${tap(() => store.open({ kind: 'task', id: task.id }), 'help.open')}>${helpCardText(duty?.icon ?? 'checkmark.circle', task.title, [text, duty?.title].filter(Boolean).join(' · '))}</button>
    <div class="h g8" style="padding-left:36px">${takeHelp(store, task)}${little(L('Not now'), () => { store.help.later[task.id] = true }, { id: 'help.later' })}</div></div>`
}
function heavyCard(r) {
  const { store } = A
  return `<div class="v g10" style="padding:10px 0"><div class="h top g14">${helpCardText('sparkles', r.title, [L('Heavy for %@ this week', r.owner), L('%lld min', r.minutes)].join(' · '))}</div>
    <div class="h g8" style="padding-left:36px">${little(L('I’ll do it this time'), () => takeRoutine(store, r), { dark: true, id: 'help.routine' })}${little(L('Not now'), () => { store.help.later[r.id] = true }, { id: 'help.later' })}</div></div>`
}

/// On Home: what the other one has taken on.
function helpHome(store) {
  const tasks = store.board.tasks.filter(t => !t.completed && (t.helping === store.me || (t.owner === store.me && openSteps(t, store.partner).length))), routines = store.board.routines.filter(r => r.helping === store.me)
  const row = (title, detail, on) => `<button class="row" ${tap(on, 'help.taken')}><span class="w22 violet">${icon('checkmark.circle', 17)}</span>${rowText({ title, detail, owner: store.partner })}</button>`
  return when(store.help.everything, () => nowHome(store)) + when(tasks.length || routines.length, () => `<div class="v">${heading(L('%@ is helping', store.partner))}${each(tasks, t => row(t.helping ? t.title : openSteps(t, store.partner).map(s => s.title).join(', '), t.helping ? areaOf(store, t.duty)?.title : t.title, () => store.open({ kind: 'task', id: t.id })))}${each(routines, r => row(r.title, L('This time'), () => store.open({ kind: 'routine', id: r.id })))}</div>`)
}
/// First among the suggestions on Home, in the same list as everything else Huushold brings up.
function helpAhead(store) {
  const tasks = helpful(store), routines = heavyRoutines(store), done = helpDone(store)
  return when(tasks.length || routines.length || done, () => `<div class="v" style="padding-bottom:10px"><div class="h between s15 muted"><span>${T('You could help')}</span><button class="m36" ${tap(() => { store.tab = 'household'; store.path = [{ name: 'duties' }] }, 'help.more')}>${tasks.length > 2 ? T('%lld more', tasks.length - 2) : T('See all')}</button></div>${done}${each(tasks.slice(0, 2), helpCard)}${each(routines.slice(0, 2), heavyCard)}</div>`)
}
const helpLinks = store => linkRow(L('Responsibilities'), 'person.2', () => store.path.push({ name: 'duties' }), 'duties.open') + linkRow(L('What’s heavy this week?'), 'heart', () => A.present('helpweek'), 'help.week') + linkRow(L('Messages together'), 'bubble.left', () => store.path.push({ name: 'messages' }), 'letters.open')

/// On a task's page: taking it, or for its owner how much the other one is asked in. An everyday task has nothing here.
function helpTask(store, task) {
  const duty = areaOf(store, task.duty), mine = task.owner === store.me, done = helpDone(store, task.id)
  if (task.completed || !(duty || task.help === 'ask' || task.waiting || task.doing || task.helping || done)) return ''
  const link = when(duty, () => `<button class="h g8 s15 w4 muted m36" ${tap(() => A.push('duty', duty.id), 'duty.open')}>${icon(duty.icon, 15)}${esc(duty.title)}</button>`)
  const doing = mine ? helpSwitch(L('I’m on it now'), task.doing, () => { task.doing = task.doing ? null : true }, 'task.doing') : when(task.doing, `<span class="h g8 s15 violet">${icon('clock', 15)}${T('%@ is on it now', task.owner)}</span>`)
  const write = `<div>${little(L('Write a message together'), () => startMessage(store, { to: '', about: task.title, duty: duty?.id ?? null }), { id: 'letter.fromTask' })}</div>`, why = helpReason(store, task)
  const wishes = () => `<div class="panel v g10"><span class="s15">${T('Would you like help?')}</span>${segments([['show', L('Can help')], ['ask', L('I’d like help')], ['own', L('I’ll do it')]], task.help ?? 'show', v => { task.help = v }, 'help.choose')}
    ${helpSwitch(L('Waiting for a reply'), task.waiting, () => { task.waiting = task.waiting ? null : now() }, 'help.waiting', 's15')}<p class="detail">${T('%@ always sees what’s open, whichever you choose.', store.partner)}</p></div>`
  return `<div class="v g18">${link}${doing}${done}${task.helping ? `<p class="s15 w4 muted">${T('%@ is helping %@.', task.owner, task.helping)}</p>`
    : !mine ? when(why, () => `<div class="panel v g12">${when(why.text, () => `<p class="s15 w4">${esc(why.text)}</p>`)}<div>${takeHelp(store, task)}</div></div>`) + write
    : !duty || duty.owner === store.me ? wishes() + write : ''}</div>`
}

// MARK: Pages

PAGES.duties = (route, { back, key }) => {
  const { store } = A, { duties } = store.board
  const row = duty => {
    const open = openIn(store, duty)
    const detail = [open.length ? L('%lld open', open.length) : L('Nothing open'), open.some(t => t.waiting) && L('waiting for a reply'), duty.own && L('no help needed')].filter(Boolean).join(' · ')
    return `<button class="row" ${tap(() => A.push('duty', duty.id), 'duty.open')}><span class="w22 ${duty.heavy ? 'violet' : 'muted'}">${icon(duty.icon, 17)}</span>${rowText({ title: duty.title, detail })}${when(duty.heavy, `<span class="s14 violet fix">${T('Heavy now')}</span>`)}</button>`
  }
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g4"><h1 class="t-page">${T('Responsibilities')}</h1><p class="s15 w4 muted">${T('Each keeps their own. Both see what’s going on, so either can lend a hand early.')}</p></div>
    ${each([store.partner, store.me], name => { const list = duties.filter(a => a.owner === name); return when(list.length, () => `<div class="v">${heading(name, avatar(name))}${each(list, row)}</div>`) })}
    ${addRow(duties.length ? L('Add a responsibility') : L('Add your first responsibility'), () => A.present('duty'), 'duty.add')}</div>`)
}

PAGES.duty = ({ id }, { back, key }) => {
  const { store } = A, duty = areaOf(store, id), s = A.state('duty' + id, { line: null, draft: '' })
  if (!duty) return navBar({ back }) + emptyView(L('Responsibility removed'), 'person.2')
  const mine = duty.owner === store.me, open = openIn(store, duty), tags = { ask: L('Would like help'), own: L('No help needed') }
  const row = t => { const waited = t.waiting ? between(t.waiting, now()) : 0; return `<button class="row" ${tap(() => A.push('task', t.id), 'duty.task')}>${rowText({ title: t.title, detail: upper([t.doing && L('In progress'), tags[t.help], t.waiting && (waited < 1 ? L('waiting for a reply') : waited === 1 ? L('no reply in a day') : L('no reply in %lld days', waited)), t.due && dueDay(t.due)].filter(Boolean).join(' · ')), owner: t.owner })}</button>` }
  const piece = text => `<div class="h g14" style="min-height:56px"><span class="grow s16 w4">${esc(text)}</span>${mine ? '' : little(L('I’ll do this'), () => takePiece(store, duty, text), { id: 'duty.piece', off: open.some(t => t.title === text) })}</div>`
  // One or the other: what's heavy isn't handled alone.
  const set = (k, other) => () => { duty[k] = !duty[k]; if (duty[k]) duty[other] = false }
  return navBar({ back, end: mine ? iconButton('pencil', L('Edit'), () => A.present('duty', { id }), { id: 'duty.edit' }) : '' }) + scroll(key, `<div class="page edge v g24"><div class="v g10"><h1 class="t-page">${esc(duty.title)}</h1><span class="h g7 s14 w4 muted">${avatar(duty.owner)}${esc(duty.owner)}${when(duty.heavy, `<span class="violet"> · ${T('Heavy now')}</span>`)}</span>${when(duty.about, () => `<p class="s16 w4">${esc(duty.about)}</p>`)}</div>
    ${when(mine, () => `<div class="panel v">${helpSwitch(L('This is heavy right now'), duty.heavy, set('heavy', 'own'), 'duty.heavy')}${helpSwitch(L('I’ll handle this alone'), duty.own, set('own', 'heavy'), 'duty.own')}</div>`)}
    ${helpDone(store, id)}
    <div class="v">${heading(L('Still open'))}${when(!open.length && !s.line, () => `<div class="h s15 w4 muted m44">${T('Nothing open')}</div>`)}${each(open, row)}${when(mine, () => s.line ? newTaskField(s, null, id) : addRow(L('Add a task'), () => { s.line = uid(); s.draft = ''; A.focus = 'newtask' }, 'duty.newtask'))}</div>
    ${when(duty.pieces.length, () => `<div class="v">${heading(L('What helps'))}${each(duty.pieces, piece)}</div>`)}
    ${when(duty.know, () => `<div class="v">${heading(L('Good to know'))}<p class="s16 w4 pre">${esc(duty.know)}</p></div>`)}</div>`)
}

/// The few pictures a responsibility can have.
const DUTY_ICONS = [['house', 'Home'], ['tshirt', 'Clothes'], ['backpack', 'School'], ['gift', 'Gifts'], ['bag', 'Hobbies'], ['heart', 'Health'], ['sun.max', 'Mornings and evenings'], ['sparkles', 'Cleaning'], ['car', 'Car'], ['leaf', 'Garden'], ['pawprint', 'Pets'], ['frying.pan', 'Food'], ['banknote', 'Money'], ['person', 'Person']]

SHEETS.duty = { view: ({ id }, sheet) => {
  const { store } = A, known = id && areaOf(store, id), from = known || newDuty('', DUTY_ICONS[0][0], store.me)
  const s = A.state(sheet.id, { title: from.title, icon: from.icon, owner: from.owner, about: from.about, pieces: from.pieces.join('\n'), know: from.know })
  const save = () => {
    const values = { ...s, title: s.title.trim(), about: s.about.trim(), know: s.know.trim(), pieces: s.pieces.split('\n').map(t => t.trim()).filter(Boolean) }
    known ? Object.assign(known, values) : store.board.duties.push(newDuty(values.title, values.icon, values.owner, values))
    A.dismiss()
  }
  const labelled = (label, content) => `<div class="v g6"><span class="s14 muted">${esc(label)}</span>${content}</div>`
  const box = (k, label, hint, rows) => labelled(label, field({ k: 'duty.' + k, id: 'duty.' + k, multi: rows > 1, rows, cls: 'list-field', value: s[k], hint, on: v => { s[k] = v } }))
  const icons = `<div class="duty-icons">${each(DUTY_ICONS, ([symbol, name]) => `<button class="${s.icon === symbol ? 'on' : ''}" aria-label="${esc(L(name))}" aria-pressed="${s.icon === symbol}" ${tap(() => { s.icon = symbol }, 'duty.icon.' + symbol)}>${icon(symbol, 19)}</button>`)}</div>`
  return libraryFrame(sheet.id, known ? L('Edit responsibility') : L('New responsibility'), box('title', L('Name'), L('Hobbies'), 1) + icons + labelled(L('Whose is it?'), segments([[store.me, store.me], [store.partner, store.partner]], s.owner, v => { s.owner = v }, 'duty.owner'))
    + box('about', L('What it includes'), L('Signing up, absences, gear'), 2) + box('pieces', L('What would help, one per line'), L('Pack the bag the night before'), 3) + box('know', L('Good to know'), L('Contacts, sizes, habits'), 2)
    + when(known, () => `<button class="h g8 red s15 m44" ${tap(() => confirmBox(L('Delete this responsibility?'), L('Delete responsibility'), () => { store.board.duties = store.board.duties.filter(a => a !== known); A.dismiss() }, L('Its tasks stay.')), 'duty.delete')}>${icon('trash', 16)}${T('Delete responsibility')}</button>`), L('Save'), save, !s.title.trim(), 'duty.save')
} }

/// Once a week. One marks what weighs, and the other then sees the parts worth taking.
SHEETS.helpweek = { view: (props, sheet) => {
  const { store } = A, duties = store.board.duties.filter(a => a.owner === store.me && !a.own), routines = store.board.routines.filter(r => r.owner === store.me && !r.helping && !r.paused)
  const s = A.state(sheet.id, { heavy: duties.filter(a => a.heavy).map(a => a.id), routines: routines.filter(isHeavy).map(r => r.id), words: weekNote(store, store.me)?.words ?? '' })
  const said = weekNote(store, store.partner), things = heavyThings(store, store.partner), tasks = helpful(store).slice(0, 3), heavy = heavyRoutines(store), done = helpDone(store)
  const chip = (k, item, ic, tid) => { const on = s[k].includes(item.id); return `<button class="cap ${on ? 'on' : ''}" aria-pressed="${on}" ${tap(() => { s[k] = on ? s[k].filter(x => x !== item.id) : [...s[k], item.id] }, tid)}>${icon(ic, 14)}${esc(item.title)}</button>` }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(L('This week'))}
    ${when(said || things.length, () => `<div class="panel v g10"><span class="h g8 s15">${avatar(store.partner)}${T('%@: what’s heavy now', store.partner)}</span><p class="d20">${things.length ? esc(things.join(' · ')) : T('Nothing in particular')}</p>${when(said?.words, () => `<p class="s16 w4">“${esc(said.words)}”</p>`)}</div>`)}
    ${when(tasks.length || heavy.length || done, () => `<div class="v">${heading(L('Choose what you’ll take'))}${done}${each(tasks, helpCard)}${each(heavy, heavyCard)}</div>`)}
    <div class="v g12">${heading(L('What’s heavy for you right now?'))}${when(duties.length, () => `<div class="h wrap g8">${each(duties, a => chip('heavy', a, a.icon, 'week.duty'))}</div>`)}${when(routines.length, () => `<span class="detail">${T('Routines')}</span><div class="h wrap g8">${each(routines, r => chip('routines', r, 'sparkles', 'week.routine'))}</div>`)}${field({ k: 'week.words', id: 'week.words', multi: true, rows: 2, cls: 'list-field', value: s.words, hint: L('What would help most? (optional)'), on: v => { s.words = v } })}<p class="detail">${T('%@ sees this. Your responsibilities stay yours.', store.partner)}</p></div>
    ${primary(L('Done'), () => { tellWeek(store, { ...s, words: s.words.trim() }); A.dismiss() }, { ic: 'checkmark', id: 'week.send' })}</div>`)
} }
