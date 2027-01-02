// Home, tasks, calendar, dates and Quick capture: UI/TodayView, TasksView, TaskViews, CreditViews, CalendarViews, CalendarMonthView, DatesView.
'use strict'

// MARK: Home (TodayView)

PAGES.home = () => {
  const { store } = A, { board } = store, s = A.state('home', { done: false, tasks: false, routines: false, line: null, draft: '' })
  const tasks = homeTasks(board, store.me, !!s.line), routines = homeRoutines(board, store.me)
  const pinned = store.openLists.filter(l => l.pinned).slice(0, 3)
  const done = [...board.tasks.filter(t => t.completed && isToday(t.completed)).map(t => [t.completed, () => taskRow(t)]), ...board.routines.filter(doneToday).map(r => [r.lastDone, () => homeRoutine(r, true)])].sort((a, b) => b[0] - a[0])
  const more = (section, key) => section.hidden ? `<button class="h g14 m44 s15 w4 muted" ${tap(() => { s[key] = !s[key] }, key + '.more')}><span class="w22"><span class="chev ${s[key] ? 'open' : ''}">${icon('chevron.right', 12, '', 2.2)}</span></span>${s[key] ? T('Show fewer') : T('Show all · %lld more', section.hidden)}</button>` : ''
  const rows = (section, key, draw) => each(section.hidden && !s[key] ? section.items.slice(0, section.items.length - section.hidden) : section.items, draw) + more(section, key)
  const today = now(), events = store.eventsOn(today)
  return scroll('home', `<div class="page edge"><div class="v gap">
    ${pageHeader(upper(fmt(today, 'weekday')), fmt(today, 'dayMonth'))}
    ${dayHome(store)}${laundryHome(store)}${letterAsks(store)}${recapHome(store)}${helpHome(store)}
    ${when(store.shared.length, () => `<button class="h g14 m44" style="width:100%" ${tap(() => store.shared[0].dump ? openDump(A, { item: store.shared[0] }) : A.present('review', { item: store.shared[0] }), 'shared.waiting')}><span class="w22 violet">${icon('tray.and.arrow.down', 17)}</span><span class="v g2 grow"><span class="s16 w4">${store.shared.length === 1 ? T('1 thing to review') : T('%lld things to review', store.shared.length)}</span><span class="detail one">${esc(headline(store.shared[0]))}</span></span><span class="faint">${icon('chevron.right', 12, '', 2.2)}</span></button>`)}
    <div class="v">${linkHeading(L('Calendar'), () => store.path.push({ name: 'calendar' }), 'calendar.open', L('Add event'), () => A.present('event', {}), 'event.add')}
      ${!store.calendarReady ? chooseCalendars() : events.length ? each(events, eventRow) : `<div class="m36 h s15 w4 muted">${T('No events today')}</div>`}</div>
    <div class="v">
      ${linkHeading(L('Tasks'), () => store.path.push({ name: 'tasks' }), 'tasks.open', L('Add a task'), () => { s.line = uid(); s.draft = ''; A.focus = 'newtask' }, 'capture', true)}
      ${when(!tasks.items.length && !s.line, `<div class="m36 h s15 w4 muted">${T('No open tasks')}</div>`)}
      ${rows(tasks, 'tasks', t => taskRow(t, true))}${when(s.line, () => newTaskField(s))}
      ${when(routines.items.length, () => `<div class="line" style="margin:6px 0"></div><div class="h between muted"><button ${tap(() => { store.tab = 'household' }, 'routines.open')}>${sectionLink(L('Routines'))}</button><span class="s14">${T('%lld min total', minutesOf(routines.items))}</span></div>${rows(routines, 'routines', r => homeRoutine(r, false))}`)}
      ${when(done.length, () => folded(L('%lld done today', done.length), s.done, () => { s.done = !s.done }, () => each(done, d => d[1]()), 'home.done'))}
    </div>
    ${when(pinned.length, () => `<div class="v">${heading(L('Pinned notes'), `<button class="sq" aria-label="${T('New pinned note')}" ${tap(() => store.startNote(true), 'pinned.add')}>${icon('plus', 16)}</button>`)}${each(pinned, l => libraryRow(l.title, listSubtitle(l), LIST_KINDS[l.kind].icon, () => store.path.push({ name: 'list', id: l.id }), 'pinned.note'))}</div>`)}
  ${aheadSection()}</div></div>`) + taskBars()
}

function homeRoutine(routine, done) {
  return `<div class="h g14">${tickButton(done, routine.title, () => A.store.finishRoutine(routine), { off: done, id: 'routine.tick' })}<button class="h g14 grow" style="min-height:46px" ${tap(() => A.present(routineSheet(A.store), { id: routine.id }), 'routine.open')}><span class="title grow ${done ? 'muted' : ''}">${esc(routine.title)}</span><span class="s14 w4 muted num fix">${T('%lld min', routine.minutes)}</span>${done ? '' : avatar(routine.owner)}</button></div>`
}

function taskDetailToday(task) {
  if (task.completed || !task.due || !isToday(task.due)) return ''
  if (task.steps.length) return L('%lld of %lld done', task.steps.filter(s => s.done).length, task.steps.length)
  return +task.due === +startOf(task.due) ? '' : fmt(task.due, 'time')
}
function taskRow(task, onHome = false) {
  const { store } = A, done = !!task.completed, recent = done && now() - task.completed < 7 * DAY
  const detail = task.due && !done && !isToday(task.due) ? dueDay(task.due) : ''
  const heart = !recent ? '' : canThank(task, store.partner) ? `<button class="tick muted" style="width:32px" aria-label="${T('Thank %@', store.partner)}" ${tap(() => store.thank(task.id), 'task.thank')}>${icon('heart', 17)}</button>` : task.thankedBy && task.completedBy ? `<span class="tick violet" style="width:32px">${icon('heart.fill', 17)}</span>` : ''
  return swipeRow('task' + task.id, [{ t: L('Delete'), icon: 'trash', on: () => store.deleteTask(task.id), id: 'task.delete' }], `<div class="row">${tickButton(done, task.title, () => done ? store.reopen(task.id) : store.complete(task), { id: 'task.tick' })}<button class="grow" ${tap(() => store.path.push({ name: 'task', id: task.id }), 'task.open')}>${rowText({ title: task.title, detail, owner: doer(task), done, trailing: onHome ? '' : taskDetailToday(task) })}</button>${heart}</div>`)
}
/// The row being typed in: Return starts the next one, and an empty row ends it. `duty` is the responsibility it's for.
function newTaskField(s, owner = null, duty = null) {
  const { store } = A
  const save = () => { const title = s.draft.trim(); s.draft = ''; if (!title) return null; const task = newTask(title, owner ?? store.me, { duty }); store.board.tasks.push(task); return task }
  const end = () => { save(); s.line = null }
  return `<div class="h g14" style="min-height:52px">${tickMark(false)}${field({ k: 'newtask', id: 'newtask.field', value: s.draft, hint: L('New task'), cls: 's17', on: v => { s.draft = v }, enter: () => { save() ? A.focus = 'newtask' : end() }, blur: end, empty: end })}${owner ? avatar(owner) : ''}${when(s.draft.trim(), () => `<button class="violet" aria-label="${T('Details')}" ${tap(() => { const task = save(); s.line = null; if (task) A.push('task', task.id) }, 'newtask.details')}>${icon('info.circle', 20)}</button>`)}</div>`
}
function taskBars() {
  const { store } = A, finished = store.finished && store.find('task', store.finished)
  return `<div class="bars">${when(store.removedTask, () => undoBar(L('“%@” deleted', store.removedTask.task.title), () => store.undoRemovedTask(), 'tasks.undo'))}${when(finished, () => undoBar(L('“%@” done', finished.title), () => store.reopen(finished.id), 'tasks.reopen'))}${when(store.savedDump, () => undoBar(store.savedDump.items.length === 1 ? L('1 thing saved') : L('%lld things saved', store.savedDump.items.length), () => undoDump(store), 'dump.undo'))}</div>`
}

// MARK: Suggestions (AheadSection in DatesView.swift)

function aheadSection() {
  const { store } = A, app = A, { ahead, prefs } = store, list = store.suggestions, s = A.state('ahead', { refreshed: false })
  const intro = !store.introduced && !AI.tailored(store) && !store.board.dates.length && !list.length
  const offers = !!AI.route(store) && !AI.tailored(store) && !(AI.atHome(store) ? store.prefs.homeAhead !== null : store.aiOffered)
  const refresh = `<button class="h g6 m44 s14 ${ahead.writing ? 'muted' : 'violet'}" ${ahead.writing ? 'disabled' : ''} aria-label="${T('Refresh suggestions')}" ${tap(() => { s.refreshed = true; AI.tailored(store) ? AI.lookAhead(app) : store.lookAgain() }, 'ahead.refresh')}>${ahead.writing ? '' : icon('arrow.clockwise', 13, '', 2)}${ahead.writing ? T('Looking…') : T('Refresh')}</button>`
  return `<div class="v">${heading(L('Suggestions'), refresh)}
    ${when(ahead.done, () => `<div class="h base g12" style="padding-bottom:12px"><span class="w22 muted">${icon('checkmark', 14, '', 2)}</span><span class="grow s15 w4 muted">${esc(ahead.done.text)}</span><button class="violet s15 m44" ${tap(() => { const { undo } = ahead.done; ahead.done = null; undo() }, 'ahead.undo')}>${T('Undo')}</button></div>`)}
    ${helpAhead(store)}${when(!list.length && !helpful(store).length && !heavyRoutines(store).length, () => ahead.writing ? `<div class="h g10 m44 s15 w4 muted">${spinner}${T('Seeing what’s coming…')}</div>` : `<div class="h s15 w4 muted" style="min-height:36px">${T('No suggestions')}</div>`)}
    <div class="v g4">${each(list, aheadCard)}</div>
    ${when(s.refreshed && AI.tailored(store) && !ahead.writing && ahead.problem, () => `<p class="detail">${T('The last try didn’t work. %@', ahead.problem)}</p>`)}
    ${when(intro && !ahead.writing, () => `<div class="panel v g12" style="margin-top:8px"><p class="s15 w4 muted">${T('Save birthdays, the car inspection, insurance renewals and passports. Huushold brings each one up early enough to act on.')}</p><div class="h g8">${little(L('Add a date'), () => A.present('date', {}), { dark: true })}${little(L('Not now'), () => { store.introduced = true })}</div></div>`)}
    ${when(offers, () => `<button class="h g8 violet s15 m44" style="margin-top:4px" ${tap(aheadConsent, 'ahead.ai')}>${icon('sparkles', 15)}${T('Let AI suggest things for us')}</button>`)}</div>`
}
function aheadConsent() {
  const { store } = A, service = AI.service(store), app = A
  alertBox({
    title: L('Let %@ suggest things for you?', service),
    text: L('Once a day and when you open the app with new tasks, Huushold sends %@ your tasks, notes, archived notes, routines, memory and dates. It also sends how often tasks were put off and groceries bought, which suggestions you took or turned down, and the next four months of the calendars you chose. Nothing changes until you tap a suggestion. You can turn this off under Dates to remember.', service),
    buttons: [{ t: L('Not now'), on: () => { if (!AI.atHome(store)) store.aiOffered = true; else store.prefs.homeAhead ??= false } }, { t: L('Continue'), main: true, on: () => { AI.tailor(store, true); if (!AI.atHome(store)) store.aiOffered = true; AI.lookAhead(app) } }],
  })
}
function aheadCard(s) {
  const { store } = A, people = s.owner === store.partner ? [store.partner, store.me] : [store.me, store.partner]
  const details = s.options ? s.options.map(o => o.map(c => c.summary).join('. ')) : [[L('“%@” by %@', s.task, s.timed ? `${fmt(s.by, 'short')} ${fmt(s.by, 'time')}` : fmt(s.by, 'short')), s.origin].filter(Boolean).join(' · ')]
  const link = s.link && store.find(s.link.kind, s.link.id)
  return `<div class="v g12" style="padding:12px 0" data-id="ahead.card"><div class="h top g14"><span class="w22 violet" style="padding-top:2px">${icon(s.options?.[0]?.[0]?.icon ?? KINDS[s.kind].icon, 17)}</span><div class="v g6 grow"><p class="s16 w4">${esc(s.message)}</p>${each(details, d => `<p class="detail">${esc(d)}</p>`)}${each(s.steps, t => `<p class="detail">• ${esc(t)}</p>`)}</div>
    <button class="sq muted" style="width:36px;height:28px" aria-label="${T('More about %@', s.title)}" ${tap(() => menu([{ t: L('Remind me later'), icon: 'clock', on: () => store.postpone(s) }, { t: s.options ? L('No thanks') : L('Not needed this time'), icon: 'xmark', on: () => store.decline(s) }, link && { t: s.link.kind === 'date' ? L('Edit the date') : L('Open where it’s from'), icon: 'arrow.up.right', on: () => store.open(s.link) }]), 'ahead.more')}>${icon('ellipsis', 15)}</button></div>
    ${s.options ? `<div class="h wrap g8" style="padding-left:36px">${each(s.options, (o, i) => `<button class="little" ${tap(() => store.choose(s, o), 'ahead.option.' + i)}>${esc(o.length > 1 && s.options.length === 1 ? L('Do it') : o[0].label)}</button>`)}</div>`
      : `<div class="v g8" style="padding-left:36px"><span class="s14">${T('Create a task for')}</span><div class="h g8">${each(people, name => `<button class="little g8" style="padding:0 14px 0 8px!important" ${tap(() => store.take(s, name), 'ahead.take')}>${avatar(name, 22)}${esc(name)}</button>`)}</div></div>`}</div>`
}

// MARK: Tasks (TasksView)

PAGES.tasks = (route, { back, key }) => {
  const { store } = A, s = A.state('tasks', { owner: '', choice: '', done: false, line: null, draft: '', addFor: null })
  const visible = store.board.tasks.filter(t => !s.owner || t.owner === s.owner)
  const open = visible.filter(t => !t.completed).sort((a, b) => (a.due ?? FAR) - (b.due ?? FAR) || a.created - b.created), done = visible.filter(t => t.completed).sort((a, b) => b.completed - a.completed)
  const today = startOf(now()), week = addDays(today, 7)
  const bucket = t => !t.due ? 'No date' : t.due < today ? 'Overdue' : isToday(t.due) ? 'Today' : t.due < week ? 'This week' : 'Later'
  const groups = ['Overdue', 'Today', 'This week', 'Later', 'No date'].map(name => [name, open.filter(t => bucket(t) === name)]).filter(g => g[1].length)
  const assignee = s.owner || s.choice || store.me
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g4"><h1 class="t-page">${T('Tasks')}</h1><p class="s14 w4 muted" style="padding-bottom:10px">${T('%lld open', open.length)}</p>
    ${segments([['', L('Everyone')], [store.me, store.me], [store.partner, store.partner]], s.owner, v => { s.owner = v; s.choice = '' }, 'tasks.owner')}
    ${s.line ? newTaskField(s, s.addFor) : `<div class="h g10"><span class="grow">${addRow(L('Add a task'), () => { s.line = uid(); s.draft = ''; s.addFor = assignee; A.focus = 'newtask' }, 'capture')}</span><button class="h g6 s14 muted m44 fix" ${tap(() => menu([store.me, store.partner].map(name => ({ t: name, on: () => { s.owner ? s.owner = name : s.choice = name } }))), 'tasks.newOwner')}>${T('Assigned to %@', assignee)}${icon('chevron.down', 12, '', 2.2)}</button></div>`}
    <div class="line"></div></div><div class="v">
    ${each(groups, ([name, tasks], i) => `<div class="v" ${i ? 'style="padding-top:var(--section-gap)"' : ''}>${heading(L(name), name === 'Overdue' ? `<span class="violet" style="color:var(--violet)">${tasks.length}</span>` : '')}${each(tasks, t => taskRow(t))}</div>`)}
    ${when(!open.length, `<div class="h s15 w4 muted" style="min-height:52px">${s.owner ? T('Nothing open for %@.', s.owner) : T('Nothing open. Nice.')}</div>`)}
    ${when(done.length, () => `<div ${open.length ? 'style="padding-top:var(--section-gap)"' : ''}>${folded(L('%lld completed', done.length), s.done, () => { s.done = !s.done }, () => each(done, t => taskRow(t)), 'tasks.done')}</div>`)}
  </div></div>`) + taskBars()
}

// MARK: One task (TaskDetailView)

PAGES.task = ({ id }, { back, key }) => {
  const { store } = A, task = store.find('task', id)
  if (!task) return navBar({ back }) + emptyView(L('Task removed'), 'checkmark.circle')
  const s = A.state('task' + id, { step: '', adding: false, describing: false, notes: null }), done = !!task.completed, list = task.listID && store.find('list', task.listID)
  const options = () => menu([
    { t: L('Edit'), icon: 'pencil', on: () => A.present('task', { id }), id: 'task.edit' }, { t: L('Add to Calendar'), icon: 'calendar.badge.plus', on: () => A.present('event', { task: id }) },
    { t: L('Add a link'), icon: 'link', on: () => alertBox({ title: L('Add a link'), field: { hint: L('Web address') }, buttons: [cancelButton(), { t: L('Add'), on: text => { const link = typedLink(text); link ? store.saveLink(link, 'task', id) : note(L('That isn’t a web address.')) } }] }) },
    { t: L('History'), icon: 'clock.arrow.circlepath', on: () => A.present('history', { title: task.title, key: 'task' + id }) },
  ])
  const saveNotes = value => { s.describing = false; s.adding = null; if (value.trim() !== task.notes.trim()) task.notes = value.trim() }
  const finish = `<button class="m44 h s14 ${s.describing ? 'faint' : 'violet'}" ${s.describing ? 'disabled' : ''} ${tap(() => done ? store.reopen(id) : store.complete(task), 'task.done')}>${done ? T('Reopen') : T('Mark as done')}</button>`
  const taskAdd = (title, ic, on, tid) => `<button class="h g12" style="min-height:50px;width:100%" ${tap(on, tid)}><span class="w22 muted">${icon(ic, 17)}</span><span class="grow s16 w4">${esc(title)}</span><span class="violet">${icon('plus', 17)}</span></button>`
  return navBar({ back, end: finish + iconButton('ellipsis', L('Task options'), options, { id: 'task.options' }) }) + scroll(key, `<div class="page edge v g22">
    <div class="v g12"><h1 class="t-page">${esc(task.title)}</h1><div class="h wrap s14 w4 muted" style="gap:6px 18px"><span class="h g7">${avatar(task.owner)}<span>${T('Assigned to')}</span><b class="w5 ink">${esc(task.owner)}</b></span>${when(task.due, () => `<span class="h g6">${icon('calendar', 14)}${esc(dueDay(task.due))} ${esc(fmt(task.due, 'time'))}</span>`)}${when(rhythm(task), () => `<span class="h g6">${icon('repeat', 14)}${esc(rhythmName(rhythm(task)))}</span>`)}</div>${when(done, () => taskCredit(task))}</div>
    ${helpTask(store, task)}
    ${taskLetter(store, task)}
    <div class="v"><div class="line"></div>
      ${task.notes || s.adding === 'notes' || s.describing ? `<div style="padding:12px 0;min-height:50px">${field({ k: 'description', id: 'task.description', multi: true, value: s.describing ? s.notes : task.notes, hint: L('Add a description'), focus: () => { s.describing = true; s.notes = task.notes }, on: v => { s.notes = v }, blur: saveNotes })}</div>` : taskAdd(L('Add a description'), 'text.alignleft', () => { s.adding = 'notes'; s.describing = true; s.notes = ''; A.focus = 'description' }, 'task.describe')}
      <div class="line"></div>
      ${when(task.steps.length, () => `<div style="padding-top:10px">${heading(L('Steps'), `<span>${T('%lld of %lld done', task.steps.filter(x => x.done).length, task.steps.length)}</span>`)}</div>${each(task.steps, item => `<div class="row">${tickButton(item.done, item.title, () => { item.done = !item.done; item.doneBy = item.done ? store.me : null }, { id: 'step.tick' })}${rowText({ title: item.title, done: item.done })}<button aria-label="${esc(item.owner)}" ${tap(() => menu([{ t: store.me, on: () => { item.owner = store.me } }, { t: store.partner, on: () => { item.owner = store.partner } }, { t: L('Delete step'), danger: true, on: () => { task.steps = task.steps.filter(x => x !== item) } }]), 'step.owner')}>${avatar(item.owner)}</button></div>`)}`)}
      ${s.adding === 'step' ? `<div class="h g12" style="min-height:50px"><span class="w22 muted">${icon('plus', 17)}</span>${field({ k: 'step', id: 'task.step', value: s.step, hint: L('Add a step'), on: v => { s.step = v }, enter: () => { addStep(task, s); A.focus = 'step' }, blur: () => { if (!s.step.trim()) s.adding = null } })}${when(s.step.trim(), () => `<button class="violet" aria-label="${T('Add step')}" ${tap(() => { addStep(task, s); A.focus = 'step' })}>${icon('arrow.up.circle.fill', 24)}</button>`)}</div>` : taskAdd(L('Add a step'), 'checklist', () => { s.adding = 'step'; A.focus = 'step' }, 'task.addStep')}
    </div>
    ${when(task.links.length, () => `<div class="v g8">${heading(L('Links'))}${each(task.links, link => webCard(link, `<button class="card-ic muted" aria-label="${T('Options for %@', link.title)}" ${tap(() => menu([...linkMenu(link), { t: L('Remove'), icon: 'trash', danger: true, on: () => store.removeLink(link.id, 'task', id) }]), 'task.link.options')}>${icon('ellipsis', 16)}</button>`))}</div>`)}
    ${when(list, () => libraryRow(list.title, '', LIST_KINDS[list.kind].icon, () => A.push('list', list.id), 'task.note'))}
    ${chatView({ task: id }, 'inline', 'chat-t' + id)}</div>`)
}
function addStep(task, s) { if (s.step.trim()) task.steps.push(step(s.step.trim(), A.store.me)); s.step = '' }
function taskCredit(task) {
  const { store } = A
  return `<div class="v s15 w4" style="align-items:flex-start"><button class="h g7 m36" ${tap(() => menu([store.me, store.partner].map(name => ({ t: name, checked: doer(task) === name, on: () => store.credit(task, name) }))), 'done.by')}>${icon('checkmark.circle', 16)}${T('Completed by %@', doer(task))}<span class="muted">${icon('chevron.up.chevron.down', 11, '', 2.2)}</span></button>
    ${canThank(task, store.partner) ? `<button class="h g7 m36 violet" ${tap(() => store.thank(task.id), 'done.thank')}>${icon('heart', 16)}${T('Thank %@', store.partner)}</button>` : task.thankedBy === store.me ? `<span class="h g7 m36 muted">${icon('heart.fill', 16)}${T('Thanks sent to %@', store.partner)}</span>` : task.thankedBy ? `<span class="h g7 m36">${icon('heart.fill', 16)}${T('%@ said thanks', task.thankedBy)}</span>` : ''}</div>`
}

SHEETS.task = { view: ({ id }, sheet) => {
  const { store } = A, task = store.find('task', id), s = A.state(sheet.id, { task: null, custom: false })
  if (!task) return ''
  s.task ??= structuredClone(task)
  const t = s.task, common = ['', 'd1', 'd7', 'd14', 'm1', 'm12'], value = rhythm(t)
  const choices = [...common, ...(value[0] === 'm' && !common.includes(value) ? [value] : [])]
  if (value[0] === 'd' && !common.includes(value)) s.custom = true
  return formSheet(sheet.id, { title: L('Edit task'), save: { t: L('Save'), off: !t.title.trim(), on: () => { if (t.owner !== task.owner) t.helping = null; Object.assign(task, t) } }, form: cells([
    cellField({ k: 'title', value: t.title, hint: L('Title'), on: v => { t.title = v } }), cellField({ k: 'notes', value: t.notes, hint: L('Description'), multi: true, rows: 3, on: v => { t.notes = v } }),
    cellPicker(L('Owner'), [[store.me, store.me], [store.partner, store.partner]], t.owner, v => { t.owner = v }),
    store.board.duties.length && cellPicker(L('Responsibility'), [[null, L('None')], ...store.board.duties.map(a => [a.id, a.title])], areaOf(store, t.duty)?.id ?? null, v => { t.duty = v }, { id: 'task.duty' }),
    cellPicker(L('Note'), [[null, L('None')], ...store.board.lists.filter(l => !l.archived || l.id === t.listID).map(l => [l.id, l.title])], t.listID, v => { t.listID = v }),
    cellToggle(L('Set a due date'), t.due, on => { t.due = on ? nextHour() : null }, { id: 'task.due' }), t.due && cellDate(L('Due'), 'due', t.due, v => { t.due = v }),
  ]) + when(!t.completed, () => cells([
    cellPicker(L('Repeat'), [...choices.map(c => [c, rhythmName(c)]), ['custom', L('Another interval')]], s.custom ? 'custom' : value, v => { s.custom = v === 'custom'; setRhythm(t, s.custom ? (value[0] === 'd' ? value : 'd3') : v) }, { id: 'task.repeat' }),
    s.custom && cellStepper(rhythmName(value), t.repeatDays, v => { setRhythm(t, 'd' + v) }),
  ], { foot: value ? L('It comes back when it’s marked as done.') : '' })) + when(t.steps.length, () => cells(t.steps.map((item, i) => cell(field({ k: 'step' + item.id, value: item.title, hint: L('Step'), on: v => { item.title = v } }) + `<button class="muted" aria-label="${T('Delete step')}" ${tap(() => { t.steps.splice(i, 1) })}>${icon('minus.circle', 17)}</button>`)), { head: L('Steps') }))
    + cells([cellButton(L('Delete task'), () => confirmBox(L('Delete this task?'), L('Delete'), () => { store.board.tasks = store.board.tasks.filter(x => x.id !== id); A.dismiss() }), { color: 'red', id: 'task.delete' })]) })
} }

// MARK: Calendar

const chooseCalendars = () => `<button class="m36 h s15 w4 muted" style="width:100%" ${tap(() => A.present('calendars'), 'calendar.choose')}>${T('Choose calendars to see their events here')}</button>`
function eventRow(event, open = () => A.push('event', event.id)) {
  const comments = A.store.comments(event).length, end = event.allDay ? '' : fmt(event.end, 'time')
  return `<button class="event ${event.end < now() ? 'over' : ''}" ${tap(typeof open === 'function' ? open : () => A.push('event', event.id), 'event.open')}><span class="times v g3">${event.allDay ? `<span class="s14">${T('All day')}</span>` : `<span class="s15">${fmt(event.start, 'time')}</span><span class="s12 w4 muted">${end}</span>`}</span><span class="stripe"></span><span class="v g3 grow"><span class="title">${esc(event.title)}</span>${when(event.location, `<span class="detail one">${esc(event.location)}</span>`)}</span>${when(comments, `<span class="h g4 detail">${icon('bubble.left', 13)}${comments}</span>`)}<span class="h">${each(event.members, (name, i) => avatar(name, 24, true, i ? -6 : 0))}</span></button>`
}
function eventTimes(event) {
  if (!event.allDay) return `${fmt(event.start, 'time')}–${fmt(event.end, 'time')}`
  const last = addDays(event.end, -1)
  return between(event.start, last) > 0 ? `${fmt(event.start, 'short')} – ${fmt(last, 'short')}` : L('All day')
}
const alertText = m => m === 0 ? L('At start') : m % 1440 === 0 ? (m === 1440 ? L('1 day before') : L('%lld days before', m / 1440)) : m % 60 === 0 ? L('%lld h before', m / 60) : L('%lld min before', m)

PAGES.event = ({ id, event: given }, { back, key }) => {
  const { store } = A, found = store.find('event', id), event = found ?? given, s = A.state('event' + id, { draft: '', all: false })
  if (!event) return navBar({ back }) + emptyView(L('No events today'), 'calendar')
  const comments = store.comments(event), visible = s.all ? comments : comments.slice(-8), over = A.sheets.at(-1)?.type === 'peek'
  const row = (ic, text) => text ? `<div class="h g14 s16 w4" style="min-height:46px"><span class="w22 muted">${icon(ic, 16)}</span>${esc(text)}</div>` : ''
  const send = () => { if (!s.draft.trim()) return; store.board.eventComments.push({ event: id, comment: { id: uid(), author: store.me, text: s.draft.trim(), created: now() } }); s.draft = '' }
  return navBar({ back, end: found?.eventID ? navText(L('Edit'), () => A.present('event', { id })) : '' }) + scroll(key, `<div class="page edge v g22"><div class="v g10"><h1 class="t-page">${esc(event.title)}</h1><div class="v g4 s16 w4"><span>${esc(upper(fmt(event.start, 'full')))}</span><span class="muted">${esc(eventTimes(event))}</span></div></div>
    <div class="v">${row('mappin', event.location)}${row('person.2', event.guests?.length ? joined(event.guests) : '')}${event.alert != null ? row('bell', alertText(event.alert)) : ''}${row('calendar', event.calendar)}</div>
    ${when(event.notes, `<p class="s15 w4 muted pre">${esc(event.notes)}</p>`)}
    ${found ? `<div class="v g12">${heading(L('Discussion'))}${when(comments.length > visible.length, () => `<button class="violet s14 m36" ${tap(() => { s.all = true })}>${T('Show %lld earlier', comments.length - visible.length)}</button>`)}${each(visible, c => commentRow(c, () => { store.board.eventComments = store.board.eventComments.filter(x => x.comment !== c) }))}
      <p class="s14 w4 muted">${T('Messages stay in Huushold. %@ can see them if the same event is on their calendar too.', store.partner)}</p>
      <div class="talk">${field({ k: 'event.comment', id: 'event.comment', multi: true, value: s.draft, hint: L('Write a message…'), on: v => { s.draft = v }, enter: send })}<div class="h between"><span>${over ? '' : `<button class="h g6 violet s14 m44" ${tap(() => { const topic = uid(); store.draft('o' + topic).text = L('Help us get ready for %@ on %@', event.title, `${fmt(event.start, 'full')} ${fmt(event.start, 'time')}`); A.present('chat', { thread: { topic } }) }, 'event.discussion.invite')}>${icon('sparkles', 14)}${T('Open Ask')}</button>`}</span><span class="h">${micButton('event.comment', s.draft, v => { s.draft = v })}${when(s.draft.trim(), () => `<button class="s15 w6 m44" style="padding:0 9px" ${tap(send, 'event.discussion.send')}>${T('Send')}</button>`)}</span></div></div>
      ${when(!over, `<p class="detail">${T('Ask opens a new household chat. Only the event title and time go into the draft.')}</p>`)}</div>` : `<p class="s14 w4 muted">${T('Discussion is available when this event is on a calendar you’ve selected.')}</p>`}
    ${actionLink(L('Open in Apple Calendar'), 'arrow.up.right.square', () => note('Opens the Calendar app on iPhone.'))}</div>`)
}

PAGES.calendar = (route, { back, key }) => {
  const { store } = A, s = A.state('calendar', { mode: 'month', day: null })
  s.day ??= startOf(now())
  const first = LANG === 'fi' ? 1 : 0, weekStart = d => addDays(startOf(d), -((d.getDay() - first + 7) % 7)), month = new Date(s.day.getFullYear(), s.day.getMonth(), 1)
  const start = weekStart(s.mode === 'month' ? month : s.day), end = s.mode === 'month' ? addDays(weekStart(new Date(month.getFullYear(), month.getMonth() + 1, 0)), 7) : addDays(start, 7)
  const days = Array.from({ length: between(start, end) }, (_, i) => addDays(start, i))
  const move = by => { s.day = s.mode === 'week' ? addDays(s.day, by * 7) : new Date(s.day.getFullYear(), s.day.getMonth() + by, Math.min(s.day.getDate(), new Date(s.day.getFullYear(), s.day.getMonth() + by + 1, 0).getDate())) }
  const agenda = date => { const events = store.eventsOn(date), selected = sameDay(date, s.day); return `<div class="v" ${s.mode === 'week' && events.length ? 'style="padding-bottom:12px"' : ''}><div class="h g10"><span class="grow s15 ${isToday(date) ? 'violet' : selected || events.length ? '' : 'muted'}">${esc(upper(fmt(date, 'full')))}</span><span class="s14 w4 muted">${events.length === 1 ? T('1 event') : events.length ? T('%lld events', events.length) : T('No events')}</span><button class="sq muted" aria-label="${T('Add event')}" ${tap(() => { s.day = date; A.present('event', { day: date }) }, 'event.add')}>${icon('plus', 16)}</button></div>${each(events, eventRow)}</div>` }
  return navBar({ back }) + scroll(key, `<div class="page edge v"><div class="h base between g12"><h1 class="t-page one">${esc(upper(fmt(month, 'monthYear')))}</h1><span class="h muted fix" style="gap:20px">${when(!isToday(s.day), () => `<button class="s15" ${tap(() => { s.day = startOf(now()) }, 'calendar.today')}>${T('Today')}</button>`)}<button aria-label="${s.mode === 'month' ? T('Previous month') : T('Previous week')}" ${tap(() => move(-1), 'calendar.previous')}>${icon('chevron.left', 16, '', 2)}</button><button aria-label="${s.mode === 'month' ? T('Next month') : T('Next week')}" ${tap(() => move(1), 'calendar.next')}>${icon('chevron.right', 16, '', 2)}</button></span></div>
    <div style="max-width:236px;padding-top:10px">${segments([['month', L('Month')], ['week', L('Week')]], s.mode, v => { s.mode = v }, 'calendar')}</div>
    <div class="grid7 s11 muted center" style="padding:16px 0 6px;letter-spacing:.6px">${each(days.slice(0, 7), d => `<span>${esc(fmt(d, 'narrow').toUpperCase())}</span>`)}</div>
    <div class="grid7">${each(days, d => `<button class="day ${d.getMonth() !== month.getMonth() && s.mode === 'month' ? 'out' : ''} ${isToday(d) ? 'today' : ''} ${sameDay(d, s.day) ? 'sel' : ''}" ${tap(() => { s.day = d }, 'calendar.day')}><b>${d.getDate()}</b><span class="dots">${'<i></i>'.repeat(Math.min(3, store.eventsOn(d).length))}</span></button>`)}</div><div style="height:18px"></div>
    ${!store.calendarReady ? chooseCalendars() : s.mode === 'month' ? agenda(s.day) : each(days, agenda)}</div>`)
}

/// Stands in for Apple's own event editor.
SHEETS.event = { view: ({ id, day, task: taskID }, sheet) => {
  const { store } = A, known = id && store.find('event', id), task = taskID && store.find('task', taskID), s = A.state(sheet.id, {})
  if (!s.start) { const start = known?.start ?? task?.due ?? at(day ?? now(), (day && !isToday(day) ? 9 : now().getHours() + 1)); Object.assign(s, { title: known?.title ?? task?.title ?? '', location: known?.location ?? '', allDay: known?.allDay ?? false, start, end: known?.end ?? new Date(+start + (task ? 1800000 : 3600000)), notes: known?.notes ?? task?.notes ?? '' }) }
  const save = () => { const values = { title: s.title.trim() || S('New Event', 'Uusi tapahtuma'), location: s.location, allDay: s.allDay, start: s.start, end: s.end, notes: s.notes }; if (known) Object.assign(known, values); else { const eid = uid(); store.addedEvents.push({ id: eid, eventID: eid, guests: [], members: [store.me], calendar: 'Huushold', alert: null, ...values }) } }
  return formSheet(sheet.id, { title: known ? S('Edit Event', 'Muokkaa tapahtumaa') : S('New Event', 'Uusi tapahtuma'), save: { t: known ? L('Save') : L('Add'), on: save }, form: cells([cellField({ k: 'title', value: s.title, hint: L('Title'), on: v => { s.title = v } }), cellField({ k: 'location', value: s.location, hint: L('Location'), on: v => { s.location = v } })])
    + cells([cellToggle(L('All day'), s.allDay, v => { s.allDay = v; if (v) { s.start = startOf(s.start); s.end = addDays(s.start, 1) } }), cellDate(S('Starts', 'Alkaa'), 'start', s.start, v => { const length = s.end - s.start; s.start = v; s.end = new Date(+v + length) }, !s.allDay), !s.allDay && cellDate(S('Ends', 'Päättyy'), 'end', s.end, v => { s.end = v })])
    + cells([cellField({ k: 'notes', value: s.notes, hint: L('Notes'), multi: true, rows: 4, on: v => { s.notes = v } })]) })
} }

// MARK: Dates (DatesView, DateEditor)

PAGES.dates = (route, { back, key }) => {
  const { store } = A, app = A, coming = comingDates(store), past = store.board.dates.filter(d => !occurrence(d)).sort((a, b) => b.day.localeCompare(a.day)), ai = AI.route(store)
  const line = (ic, title, detail, date, on, id) => `<button class="row" ${tap(on, id)}><span class="w22 muted">${icon(ic, 17)}</span>${rowText({ title, detail })}<span class="s14 w4 muted fix">${esc(fmt(date, date.getFullYear() === now().getFullYear() ? 'short' : 'shortYear'))}</span></button>`
  const open = item => () => item.source.date ? A.present('date', { id: item.source.date }) : item.source.memory ? A.push('memory') : A.push('event', item.source.event)
  return navBar({ back }) + scroll(key, `<div class="page edge v gap"><div class="v g4"><h1 class="t-page">${T('Dates')}</h1><p class="s14 w4 muted">${T('Huushold brings these up on Home early enough to act on.')}</p></div>
    <div class="v">${each(coming, i => line(KINDS[i.kind].icon, i.title, [i.turns != null && L('Turns %lld', i.turns), upper(distance(between(now(), i.date))), i.source.date ? i.skipped && L('Not needed this time') : i.source.memory ? L('From a memory') : L('From your calendar')].filter(Boolean).join(' · '), i.date, open(i), 'dates.row'))}${addRow(L('Add a date'), () => A.present('date', {}), 'dates.add')}</div>
    ${when(past.length, () => `<div class="v">${heading(L('Passed'))}${each(past, i => line(KINDS[i.kind].icon, i.title, L('Change the date to use it again'), dayDate(i.day), () => A.present('date', { id: i.id })))}</div>`)}
    <div class="v g8">${when(ai, () => `<button class="h" style="min-height:44px" ${tap(() => AI.tailored(store) ? AI.tailor(store, false) : aheadConsent(), 'dates.ai')}><span class="grow">${T('Daily suggestions from %@', AI.service(store))}</span><span class="toggle ${AI.tailored(store) ? 'on' : ''}"></span></button>${when(AI.tailored(store) && store.ahead.problem, () => `<p class="detail">${T('The last try didn’t work. %@', store.ahead.problem)}</p>`)}${when(AI.tailored(store), () => `<div class="h g10">${little(store.ahead.writing ? L('Looking…') : L('Look again now'), () => AI.lookAhead(app), { off: store.ahead.writing, id: 'dates.again' })}${store.ahead.writing ? spinner : ''}</div>`)}`)}
      <p class="detail">${ai ? T('Once a day Huushold checks your tasks, notes, memory and calendar for what’s missing, what’s stuck and what’s coming up. You get up to three suggestions a day. Nothing changes until you tap one.') : T('Connect OpenAI in Household settings to get suggestions of things to add or do, from your notes, tasks and calendar.')}</p></div></div>`)
}

/// LibrarySheetFrame: a serif heading, the fields, and one button.
const libraryFrame = (key, title, content, action, on, off = false, id = 'sheet.action', ic = 'checkmark') => `<div class="h between g12" style="padding:12px 20px 12px"><h1 class="t-sheet">${esc(title)}</h1>${closeButton()}</div>${scroll(key, `<div class="v g18" style="padding:6px 20px 24px">${content}</div>`)}<div class="foot">${primary(action, on, { off, id, ic })}</div>`
const choiceLine = (title, choices, value, set, id = '') => `<button class="h between" style="min-height:48px;width:100%" ${tap(() => menu(choices.map(([v, t, ic]) => ({ t, icon: ic, checked: v === value, on: () => set(v) }))), id)}><span>${esc(title)}</span><span class="h g6 muted w4">${esc(choices.find(c => c[0] === value)?.[1] ?? '')}${icon('chevron.up.chevron.down', 12)}</span></button>`

SHEETS.date = { view: ({ id }, sheet) => {
  const { store } = A, known = id && store.find('date', id), s = A.state(sheet.id, {})
  if (!s.item) s.item = known ? { ...known } : newDate('', 'birthday', dayText(now()))
  const { item } = s, next = occurrence(item), start = next && addDays(next, -item.lead), skipped = next && item.skipped === dayText(next)
  const day = start && fmt(start, 'digits')
  const preview = !next ? L('Change the date to use it again') : skipped ? L('Not needed this time') : store.isMine(item) ? L('You won’t get a suggestion for your own birthday.') : start <= now() ? L('A suggestion can appear today (from %@).', day) : L('A suggestion can appear from %@.', day)
  const leads = [[7, L('1 week before')], [14, L('2 weeks before')], [21, L('3 weeks before')], [30, L('%lld days before', 30)], [42, L('6 weeks before')], [60, L('%lld days before', 60)], [90, L('%lld days before', 90)]]
  if (!leads.some(l => l[0] === item.lead)) leads.push([item.lead, L('%lld days before', item.lead)])
  const save = () => { item.title = item.title.trim(); item.notes = item.notes.trim(); known ? Object.assign(known, item) : store.board.dates.push(item); A.dismiss() }
  return libraryFrame(sheet.id, known ? L('Edit date') : L('New date'), `${choiceLine(L('What'), Object.entries(KINDS).map(([k, v]) => [k, L(v.name), v.icon]), item.kind, k => { Object.assign(item, { kind: k, lead: KINDS[k].lead, years: KINDS[k].years }) }, 'date.kind')}
    ${field({ k: 'title', id: 'date.title', cls: 'list-field', value: item.title, hint: L(KINDS[item.kind].example), on: v => { item.title = v } })}
    <div class="v"><div class="h between" style="min-height:48px"><span>${item.kind === 'birthday' ? T('Birthday') : T('Date')}</span>${field({ k: 'day', id: 'date.day', type: 'date', value: item.day, cls: 'date-pill', on: v => { if (dayDate(v)) item.day = v } })}</div>${when(item.kind === 'birthday', `<p class="detail" style="padding-bottom:6px">${T('With the year of birth, Huushold also knows the age.')}</p>`)}
    ${choiceLine(L('Comes round'), [[0, L('Once')], [1, L('Every year')], ...[2, 3, 5, 10].map(n => [n, L('Every %lld years', n)])], item.years, v => { item.years = v }, 'date.repeat')}${choiceLine(L('Show on Home'), leads, item.lead, v => { item.lead = v }, 'date.lead')}<p class="s14 violet">${esc(preview)}</p></div>
    ${field({ k: 'notes', cls: 'list-field', multi: true, rows: 2, value: item.notes, hint: L('Good to know, like sizes and wishes'), on: v => { item.notes = v } })}
    ${when(known, () => `${when(skipped, () => `<button class="h g8 violet s15" ${tap(() => { item.skipped = known.skipped = null; for (const k in store.ahead.answered) if (k.startsWith('date|' + id)) delete store.ahead.answered[k] })}>${icon('arrow.uturn.backward', 15)}${T('Bring it up this time after all')}</button>`)}<button class="h g8 red s15" ${tap(() => { store.board.dates = store.board.dates.filter(d => d.id !== id); A.dismiss() }, 'date.delete')}>${icon('trash', 15)}${T('Delete date')}</button>`)}`, L('Save date'), save, !item.title.trim())
} }

// MARK: Quick capture (CaptureView)

const cardBox = inner => `<div class="panel v g14">${inner}</div>`
SHEETS.capture = { view: ({ said }, sheet) => {
  const app = A, { store } = A, s = A.state(sheet.id, { note: said?.text ?? '', drafts: [], saved: 0, images: [], started: false }), ai = AI.route(store)
  const changed = v => { s.note = v; s.drafts = []; s.saved = 0 }
  const sort = async () => {
    const work = s.working = { progress: [], stop: new AbortController() }
    s.problem = null
    try { const line = await AI.capture(app, s.note, s.images, text => { work.progress.push(text); app.update() }, work.stop.signal); s.result = line; if (said) store.shared = store.shared.filter(i => i.id !== said.id) } catch (error) { if (error.name !== 'AbortError') s.problem = error.message }
    s.working = null
    app.run(() => {})
  }
  const begin = () => AI.agreed(store) ? sort() : alertBox({ title: L('Let %@ manage your household?', AI.service(store)), text: L('Huushold sends what you capture, any photos, and your tasks, notes, routines and memory to %@. It then files everything right away and shows each change with Undo.', AI.service(store)), buttons: [cancelButton(), { t: L('Continue'), main: true, on: () => { AI.agree(store); sort() } }] })
  if (said && ai && !s.started && !A.frame) { s.started = true; setTimeout(() => app.run(begin)) }
  let body
  if (s.result) {
    const line = s.result
    body = `${said ? `<div class="panel s16 w4 pre">${esc(s.note)}</div>` : `<div class="h g8 d24"><span class="violet">${icon('sparkles', 22)}</span>${T('Sorted')}</div>`}<div class="v g12">${replyText(line.text)}${line.actions ? actionsCard(line) : ''}</div><p class="s12 muted">${esc(line.via)}</p><p class="s13 muted">${T('This is also in your general household chat in Ask Huushold.')}</p>${primary(L('Done'), () => A.dismiss(), { ic: 'checkmark' })}${when(!said, () => `<button class="violet s15 w6 center" ${tap(() => { delete A.local[sheet.id] })}>${T('Capture more')}</button>`)}`
  } else {
    body = cardBox(`${field({ k: 'capture', id: 'capture.note', multi: true, rows: 3, cls: 's17', value: s.note, disabled: !!s.working, hint: ai ? L('Dump anything: to-dos, things to buy, facts to remember…') : L('One thought or task per line…'), on: changed })}${photoTray(s)}<div class="h between"><button class="sq" style="width:38px;justify-content:flex-start" aria-label="${T('Add')}" ${tap(() => attachMenu(s, ai))}>${icon('plus', 18)}</button>${micButton('capture', s.note, changed)}</div>`)
    if (s.working) body += `<div class="panel v g8"><span class="h g10 s15 w6">${spinner}${s.images.length ? T('Reading the photos…') : T('Sorting it out…')}</span>${each(s.working.progress.slice(-8), l => `<span class="s14">• ${esc(l)}</span>`)}</div><button class="s15 w6 violet" ${tap(() => s.working.stop.abort())}>${T('Stop')}</button>`
    else if (ai) body += `${when(s.problem, () => `<p class="red s14">${esc(s.problem)}</p>`)}<p class="s15 muted">${T('Huushold saves changes immediately. You can undo them after sorting.')}</p>${primary(L('Sort it out'), begin, { ic: 'sparkles', off: !s.note.trim() && !s.images.length, id: 'capture.sort' })}${when(said, () => `${when(s.problem, () => `<button class="h g8 violet s15 w6" ${tap(() => { A.dismiss(); A.present('review', { item: said }) }, 'capture.suggest')}>${icon('iphone', 15)}${T('Get suggestions on this iPhone')}</button>`)}<button class="muted s15 center m44" ${tap(() => confirmBox(L('Discard what you said?'), L('Discard'), () => A.dismiss()))}>${T('Discard')}</button>`)}`
    else if (s.drafts.length) body += `<div class="h g8 s18"><span>${icon('sparkles', 18)}</span>${T('%lld to review', s.drafts.length)}</div><div class="v">${each(s.drafts, t => `<div class="h g12" style="padding:12px 0;border-bottom:1px solid var(--hairline)"><button class="muted" aria-label="${T('Remove %@', t.title)}" ${tap(() => { s.drafts = s.drafts.filter(x => x !== t) })}>${icon('minus.circle', 17)}</button>${field({ k: 'draft' + t.id, multi: true, cls: 'w6', value: t.title, hint: L('Task'), on: v => { t.title = v } })}<button ${tap(() => menu([store.me, store.partner].map(n => ({ t: n, on: () => { t.owner = n } }))))}>${avatar(t.owner)}</button></div>`)}</div>${primary(L('Add to Tasks'), () => { store.board.tasks.push(...s.drafts.filter(t => t.title.trim())); A.dismiss() }, { ic: 'checkmark', off: !s.drafts.some(t => t.title.trim()), id: 'capture.add' })}`
    else {
      const lines = Planning.parse(s.note.replaceAll('; ', '\n').replaceAll(', then ', '\n').replaceAll(', sitten ', '\n'), 'checklist').map(i => i.title), n = lines.length
      const remember = () => { const fresh = s.note.split('\n').map(t => t.trim()).filter(t => t && !store.board.memories.some(m => listKey(m.text) === listKey(t))); store.board.memories.push(...fresh.map(t => newMemory(t, L('Quick capture · %@', store.me), { added: now() }))); s.saved = fresh.length || -1 }
      body += `${when(s.saved, () => `<div class="h g8 violet s15 w6">${icon('checkmark.circle.fill', 17)}${s.saved < 0 ? T('Already in memory') : T('Saved %lld to memory', s.saved)}</div>`)}<div class="h g10"><button class="primary s14" style="font-size:14px!important" ${n ? '' : 'disabled'} ${tap(() => { s.drafts = lines.map(t => newTask(t, store.me)) }, 'capture.review')}>${n === 0 ? T('Review tasks') : n === 1 ? T('Review 1 task') : T('Review %lld tasks', n)}</button><button class="plain-cap" style="font-size:14px!important" ${s.note.trim() && !s.saved ? '' : 'disabled'} ${tap(remember, 'capture.memory')}>${T('Save to household memory')}</button></div>`
    }
    if (!said && !s.working && !s.note && !s.images.length) body += dumpEntry()
  }
  return scroll(sheet.id, `<div class="page v g22" style="padding-top:8px">${sheetTop(said ? L('You said') : L('Quick capture'))}${body}</div>`)
} }

/// Photos waiting to be sent, and where they come from.
const photoTray = s => when(s.images?.length, () => `<div class="strip">${each(s.images, (src, i) => `<span style="position:relative"><span class="thumb"><img src="${esc(src)}" alt=""></span><button class="close" style="position:absolute;top:-6px;right:-6px;width:22px;height:22px" aria-label="${S('Remove photo', 'Poista kuva')}" ${tap(() => { s.images.splice(i, 1) })}>${icon('xmark', 9, '', 3)}</button></span>`)}</div>`)
function attachMenu(s, ai) {
  const app = A
  const pick = () => { const input = Object.assign(document.createElement('input'), { type: 'file', accept: 'image/*', multiple: true }); input.onchange = async () => { for (const file of [...input.files].slice(0, 4)) s.images.push(await shrink(file)); app.update() }; input.click() }
  menu([{ t: L('Choose photos'), icon: 'photo.on.rectangle', off: !ai, on: pick }, { t: L('Scan a document'), icon: 'doc.viewfinder', on: () => note('Scanning uses the iPhone’s camera.') }, { t: S('Paste', 'Liitä'), icon: 'doc.on.clipboard', on: async () => { try { const text = await navigator.clipboard.readText(); s.note = s.text = [s.note ?? s.text, text].filter(Boolean).join('\n'); app.update() } catch { /* not allowed */ } } }])
}
async function shrink(file) {
  const image = await createImageBitmap(file), scale = Math.min(1, 1600 / Math.max(image.width, image.height)), canvas = Object.assign(document.createElement('canvas'), { width: image.width * scale, height: image.height * scale })
  canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height)
  return canvas.toDataURL('image/jpeg', 0.8)
}
