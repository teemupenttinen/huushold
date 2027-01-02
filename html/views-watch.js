// The Apple Watch app (HuusholdWatch/): say something, and what came of it. Today, notes, the watch face, the Smart Stack
// and reminders are only a design so far: they have no SwiftUI views, and screens.js marks them as planned.
'use strict'

/// Texts of the parts that are only a design. Once built, they go to Localizable.xcstrings, like the rest.
const N = (en, fi) => LANG === 'fi' ? fi : en
const NT = (en, fi) => esc(N(en, fi))

/// `entries` are the things said, newest first, as WatchLine keeps them. `phase` is where Siri is.
const watchState = (app = A) => app.local.watch ??= { page: 'face', phase: 'call', said: '', from: 'siri', turn: 0, entries: [], shown: null, away: false, note: null, more: false, ticked: [] }
const watchExample = () => N('Book the dentist tomorrow at 9:00 and buy milk', 'Varaa hammaslääkäri huomenna klo 9.00 ja osta maitoa')

// MARK: Saying it

/// Runs later, unless something else has started on the watch by then. Stills on the canvas stay as they are.
function watchSoon(app, delay, work) {
  if (app.frame) return
  const w = watchState(app), { turn } = w
  setTimeout(() => { if (app.local.watch === w && w.turn === turn) app.run(() => work(w)) }, delay)
}
function watchStop(w) { w.turn++; w.speech?.abort(); w.speech = null }

/// Holding the Digital Crown opens Siri. Siri knows the app's phrase and then asks what to add.
function watchHold(app) {
  const w = watchState(app)
  watchStop(w)
  Object.assign(w, { page: 'say', from: 'siri', phase: 'call', said: '' })
  watchSoon(app, 2200, () => watchAsk(app, 'siri'))
}
/// Straight to the question: from Siri, the Action button, the watch face or the app.
function watchAsk(app, from) {
  const w = watchState(app)
  watchStop(w)
  Object.assign(w, { page: 'say', from, phase: 'ask', said: '' })
  if (app.frame) return
  const heard = words => { w.said = words; w.phase = 'heard'; w.turn++; watchSoon(app, 1700, () => watchSend(app)) }
  w.speech = dictate(words => { if (words && w.phase !== 'sending') heard(words) })
  // Without a microphone here, an example shows what comes next.
  watchSoon(app, 2600, () => { if (!w.speech || w.speech.deaf) { w.speech?.abort(); w.speech = null; heard(watchExample()) } })
}
/// The words are saved on the watch first. The app opens to show what comes of them.
function watchSend(app) {
  const w = watchState(app), text = w.said.trim()
  watchStop(w)
  if (!text) return
  const entry = { id: uid(), text, state: 'sending' }
  w.entries = [entry, ...w.entries].slice(0, 12)
  Object.assign(w, { page: 'entry', shown: entry.id })
  return watchWork(app, entry)
}
/// The iPhone asks the connected AI, as when its middle button is held. Whatever can't be done waits on its Home.
async function watchWork(app, entry) {
  const w = watchState(app), { store } = app, { text } = entry
  if (w.away) { entry.state = 'away'; return }
  if (!store.started) { entry.state = 'setup'; return }
  // The permission to send household notes to an AI is given once, on the iPhone. The mock AI sends nothing.
  const source = AI.remote(store)
  if (!source || !(store.prefs.agreed || source === 'mock')) { watchKeep(store, entry); entry.state = source ? 'consent' : 'review'; return }
  entry.state = 'sending'
  // The watch isn't kept waiting for long. The work goes on in the iPhone.
  setTimeout(() => { if (app.local.watch === w && entry.state === 'sending') app.run(() => { entry.state = 'working' }) }, 8000)
  const { line } = await AI.ask(app, text, { intake: 'spoken' })
  if (app.local.watch !== w) return
  app.run(() => {
    if (!line) { watchKeep(store, entry); entry.state = 'failed'; return }
    Object.assign(entry, { line, reply: plainReply(line.text).trim(), state: line.actions ? 'done' : 'answer' })
  })
}
/// It waits on the iPhone's Home, like anything shared, so nothing said is lost.
function watchKeep(store, { id, text }) { store.shared.push({ id, title: '', text, link: null, spoken: true }) }
/// Unless someone has dealt with it on the iPhone since.
function watchAgain(app, entry) {
  const { shared } = app.store, at = shared.findIndex(s => s.id === entry.id)
  if (at < 0) { Object.assign(entry, { state: 'answer', reply: L('This was already taken care of on your iPhone.') }); return }
  shared.splice(at, 1)
  return watchWork(app, entry)
}
const entryState = entry => entry.line?.actions?.undone ? 'undone' : entry.state

// MARK: Pieces

const watchTime = () => `<span class="w-time num">${esc(fmt(now(), 'time'))}</span>`
const watchTop = (title, back) => `<div class="w-top">${back ? `<button class="w-round" aria-label="${T('Close')}" ${tap(back, 'watch.back')}>${icon('chevron.left', 15, '', 2.4)}</button>` : ''}<span class="w-title one">${esc(title)}</span>${watchTime()}</div>`
const watchPage = (title, inner, { back, foot = '', key = title } = {}) => `${watchTop(title, back)}<div class="scroll w-scroll ${foot ? 'has-foot' : ''}" data-scroll="watch.${esc(key)}">${inner}</div>${foot ? `<div class="w-foot">${foot}</div>` : ''}`
const watchTo = (page, more = {}) => () => { const w = watchState(); watchStop(w); Object.assign(w, { page, ...more }) }
const watchButton = (title, on, { id = '', main = false } = {}) => `<button class="w-button ${main ? 'main' : ''}" ${tap(on, id)}>${esc(title)}</button>`
/// The watch's own dictation opens from here. An app on a watch can't listen by itself.
const sayButton = (title, main) => `<button class="w-button ${main ? 'main h g8' : ''}" ${tap(() => watchAsk(A, 'app'), 'watch.say')}>${main ? icon('mic.fill', 16) : ''}${esc(title)}</button>`
const watchFoot = () => `<button class="w-round" aria-label="${T('Notes')}" ${tap(watchTo('notes'), 'watch.notes')}>${icon('note.text', 18)}</button><button class="w-round main" aria-label="${T('Add')}" ${tap(() => watchAsk(A, 'app'), 'watch.add')}>${icon('mic.fill', 18)}</button>`

/// A row that ticks. A ticked one stays, so a slip can be taken back.
function watchRow({ title, detail = '', owner, done, toggle }) {
  return `<button class="w-row-b" role="checkbox" aria-checked="${!!done}" ${tap(toggle, 'watch.tick')}>${tickMark(done)}<span class="v g2 grow"><span class="w-name ${done ? 'faint strike' : ''}">${esc(title)}</span>${when(detail, `<span class="s13 w4 muted">${esc(detail)}</span>`)}</span>${owner ? avatar(owner, 20) : ''}</button>`
}

// MARK: The pages

/// Today's tasks and routines: yours first. The rest is one tap away, so it never opens to a long list.
function watchThings(store, w) {
  const tomorrow = addDays(startOf(now()), 1), { board } = store, ticked = new Set(w.ticked)
  const tasks = board.tasks.filter(t => !t.completed || ticked.has(t.id)).map(t => ({ id: t.id, title: t.title, due: t.due, owner: t.owner, done: !!t.completed, detail: widgetDay({ kind: 'task', due: t.due }), toggle: () => { if (t.completed) store.reopen(t.id); else { w.ticked.push(t.id); store.complete(t); store.finished = null } } }))
  const routines = board.routines.filter(r => isDue(r) || ticked.has(r.id)).map(r => ({ id: r.id, title: r.title, due: startOf(now()), owner: w.owners?.[r.id] ?? r.owner, done: ticked.has(r.id), detail: r.room, toggle: () => { if (ticked.has(r.id)) return; (w.owners ??= {})[r.id] = r.owner; w.ticked.push(r.id); store.finishRoutine(r) } }))
  const mine = (a, b) => (a.owner === store.me ? 0 : 1) - (b.owner === store.me ? 0 : 1)
  const all = [...tasks, ...routines], today = all.filter(x => x.due && x.due < tomorrow).sort(mine), later = all.filter(x => !(x.due && x.due < tomorrow)).sort((a, b) => (a.due ?? Infinity) - (b.due ?? Infinity))
  return { today, later }
}
const watchList = (rows, store) => each(rows, r => watchRow({ ...r, owner: r.owner === store.me ? null : r.owner }))

const WATCH = {
  home: w => watchPage('Huushold', sayButton(L('Add to Huushold'), true) + (w.entries.length
    ? `<p class="w-head">${T('Said lately')}</p>${each(w.entries, e => `<button class="w-row-b" ${tap(() => { w.shown = e.id; w.page = 'entry' }, 'watch.entry')}><span class="w20">${saidMark(entryState(e))}</span><span class="w-line grow ${entryState(e) === 'undone' ? 'faint' : ''}">${esc(e.text)}</span></button>`)}`
    : `<p class="w-hint">${T('Say it all at once, in your own words.')}</p>`)),
  entry: w => {
    const e = w.entries.find(e => e.id === w.shown) ?? w.entries[0], state = entryState(e), quote = `<p class="w-said ${state === 'sending' ? '' : 'one'}">“${esc(e.text)}”</p>`
    const inner = state === 'sending' ? `<p class="h g8 s16 w5" style="padding:0 8px">${spinner}${T('Sorting it out…')}</p>`
      : e.line?.actions ? changesCard(e.line)
      : state === 'answer' ? `<p class="w-reply">${esc(e.reply)}</p>${sayButton(L('Say more'))}`
      : saidCard(state) + when(state === 'failed', () => watchButton(L('Try again'), () => watchAgain(A, e), { main: true, id: 'watch.again' }))
    return watchPage('Huushold', quote + inner + when(state !== 'sending', () => watchButton(L('Done'), watchTo('home'), { id: 'watch.done' })), { back: watchTo('home'), key: 'entry' })
  },
  face: w => {
    const { board } = A.store, due = dueCount(board), next = watchThings(A.store, w).today.filter(r => !r.done)
    return `<div class="w-face"><div class="h between"><button class="w-comp" aria-label="${T('Add to Huushold')}" ${tap(() => watchAsk(A, 'face'), 'watch.face.add')}>${icon('mic.fill', 18)}</button><span class="s13 w6 muted">${esc(fmt(now(), 'taskDay'))}</span></div><span class="w-clock num">${esc(fmt(now(), 'time'))}</span>
      <button class="w-card v g3" ${tap(watchTo('today'), 'watch.face.today')}><span class="h g6 s13 w6 violet">${icon('checklist', 13, '', 2.2)}${due ? T('%lld to do today', due) : T('Nothing due today')}</span>${each(next.slice(0, 2), r => `<span class="s15 w4 one">${esc(r.title)}</span>`)}</button></div>`
  },
  today: w => {
    const { store } = A, { today, later } = watchThings(store, w), left = today.filter(r => !r.done).length
    const waits = w.entries.filter(e => e.state === 'away').length
    const said = waits ? `<div class="w-note h g8">${icon('iphone', 15)}<span class="grow">${waits === 1 ? NT('1 thing you said waits for your iPhone', '1 sanomasi asia odottaa iPhonea') : NT(`${waits} things you said wait for your iPhone`, `${waits} sanomaasi asiaa odottaa iPhonea`)}</span></div>` : ''
    const rows = today.length ? watchList(today, store) : `<div class="w-empty"><span class="violet">${icon('checkmark', 26, '', 2)}</span>${T('Nothing left to do')}</div>`
    const rest = later.length ? `<button class="w-more" ${tap(() => { w.more = !w.more }, 'watch.later')}><span class="grow">${T('Later')}</span><span class="muted">${later.length}</span><span class="chev ${w.more ? 'open' : ''}">${icon('chevron.right', 12, 'muted', 2.2)}</span></button>${w.more ? watchList(later, store) : ''}` : ''
    return watchPage(L('Today'), said + rows + when(today.length && !left, `<p class="center s14 w4 muted">${NT('That’s everything for today.', 'Siinä kaikki tältä päivältä.')}</p>`) + rest, { foot: watchFoot(), key: 'today' })
  },
  notes: () => {
    const lists = [...A.store.board.lists.filter(l => !l.archived && ['groceries', 'checklist', 'packing'].includes(l.kind))].sort((a, b) => (b.kind === 'groceries') - (a.kind === 'groceries') || b.pinned - a.pinned)
    return watchPage(L('Notes'), lists.length ? each(lists, l => `<button class="w-row-b" ${tap(watchTo('note', { note: l.id }), 'watch.note')}><span class="w22 muted">${icon(LIST_KINDS[l.kind].icon, 17)}</span><span class="w-name grow">${esc(l.title)}</span><span class="s14 w4 muted num">${remaining(l) || ''}</span></button>`) : `<div class="w-empty">${T('No notes with things to tick off yet.')}</div>`, { back: watchTo('today') })
  },
  note: w => {
    const list = A.store.find('list', w.note) ?? A.store.board.lists[0], items = checksOf(list).filter(i => !i.checked || w.ticked.includes(i.id))
    const headings = [...new Set(items.map(i => i.section))]
    const rows = each(headings, h => when(h, `<p class="w-head">${esc(h)}</p>`) + each(items.filter(i => i.section === h), i => watchRow({ title: i.title, detail: i.detail, done: i.checked, toggle: () => { i.checked = !i.checked; if (i.checked) w.ticked.push(i.id) } })))
    return watchPage(list.title, rows || `<div class="w-empty">${T('Nothing left')}</div>`, { back: watchTo('notes'), key: 'note' + list.id, foot: `<span></span><button class="w-round main" aria-label="${T('Add')}" ${tap(() => watchAsk(A, 'app'), 'watch.add')}>${icon('mic.fill', 18)}</button>` })
  },
  stack: w => {
    const rows = watchThings(A.store, w).today
    return `${watchTop('')}<div class="w-stack"><div class="w-card v g4"><span class="h g6 s13 w6 violet">${icon('checklist', 13, '', 2.2)}${T('Today')}</span>${each(rows.slice(0, 2), r => `<button class="h g8" style="min-height:34px" ${tap(r.toggle, 'watch.stack.tick')}>${tickMark(r.done)}<span class="s15 w4 one grow ${r.done ? 'faint strike' : ''}">${esc(r.title)}</span></button>`)}</div><button class="w-card h g8" ${tap(() => watchAsk(A, 'face'), 'watch.stack.add')}><span class="violet">${icon('mic.fill', 17)}</span><span class="s15 w5">${T('Add to Huushold')}</span></button></div>`
  },
  alert: w => {
    const task = A.store.board.tasks[0]
    return `${watchTop('')}<div class="scroll w-scroll" data-scroll="watch.alert"><div class="w-card v g4"><span class="s13 w6 violet">Huushold</span><b class="w-name w6">${esc(task.title)}</b><span class="s14 w4 muted">${T('Due now')}</span></div>${watchButton(L('Mark as done'), () => { w.ticked.push(task.id); A.store.complete(task); A.store.finished = null; w.page = 'today' }, { main: true, id: 'watch.alert.done' })}${watchButton(S('Dismiss', 'Ohita'), watchTo('face'))}</div>`
  },
  say: w => WATCH_SAY[w.phase](w),
}

/// What Siri, or the watch's dictation, draws. It belongs to watchOS and is only sketched here.
const orb = on => `<span class="w-orb ${on ? 'on' : ''}"></span>`
const saidTop = w => watchTop(w.from === 'siri' ? 'Siri' : 'Huushold')
const WATCH_SAY = {
  call: w => `${saidTop(w)}<div class="w-siri"><p class="w-big">“${T('Add to Huushold')}”</p>${orb(true)}</div>`,
  ask: w => `${saidTop(w)}<div class="w-siri"><p class="w-big">${T('What should I add?')}</p>${orb(true)}</div>`,
  heard: w => `${saidTop(w)}<button class="w-siri" ${tap(() => watchSend(A), 'watch.heard')}><p class="w-big">${esc(w.said)}</p>${orb(true)}</button>`,
}

// MARK: What came of it

const saidMark = state => ['sending', 'working'].includes(state) ? spinner : `<span class="${['done', 'undone'].includes(state) ? 'violet' : 'muted'}">${icon({ done: 'checkmark.circle.fill', undone: 'arrow.uturn.backward.circle', answer: 'bubble.left', failed: 'info.circle' }[state] ?? 'iphone', 16)}</span>`
/// What the AI changed, with Undo.
function changesCard(line) {
  const log = line.actions
  return `<div class="w-card v g8"><div class="h between s14 w6 violet"><span class="h g7">${icon(log.undone ? 'arrow.uturn.backward.circle' : 'checkmark.circle.fill', 16)}${log.undone ? T('Undone') : log.lines.length === 1 ? T('1 change') : T('%lld changes', log.lines.length)}</span>${when(!log.undone, () => `<button class="w-undo" ${tap(() => AgentRun.undo(A.store, line), 'watch.undo')}>${T('Undo')}</button>`)}</div>${each(log.lines, text => `<span class="s15 w4 ${log.undone ? 'muted strike' : ''}">${esc(text)}</span>`)}</div>`
}
/// Where the words are when nothing was changed yet.
function saidCard(state) {
  const title = { away: L('Saved on your watch'), working: L('Got it'), failed: L('Couldn’t sort this out'), setup: L('Open Huushold on your iPhone') }[state] ?? L('Waiting on your iPhone')
  const detail = {
    away: L('It’s sorted out once your iPhone is nearby.'), working: L('Your iPhone is still sorting this out. You can lower your wrist.'), failed: L('What you said is kept on your iPhone’s Home.'), setup: L('Set up your household there first, then say this again.'),
    consent: L('Ask something in Huushold on your iPhone once and allow the AI. After that this works from the watch.'), locked: L('Unlock your iPhone and open Huushold to sort this out.'),
  }[state] ?? L('No AI is connected, so check the suggestions on Home first.')
  return `<div class="w-card v g6"><span class="h g7 s15 w6">${saidMark(state)}<span class="grow">${esc(title)}</span></span><span class="s14 w4 muted">${esc(detail)}</span></div>`
}

/// The watch itself. The Digital Crown takes a hold and the Action button (Apple Watch Ultra) a press.
SPECIAL.watch = () => {
  const w = watchState()
  return `<button class="w-action" aria-label="${S('Action button', 'Toimintopainike')}" ${tap(() => watchAsk(A, 'action'), 'watch.action')}></button><button class="w-crown" data-hold aria-label="Digital Crown" ${tap(() => watchTo(w.page === 'face' ? 'home' : 'face')(), 'watch.crown')}></button><span class="w-side"></span><div class="w-case"><div class="w-screen">${WATCH[w.page](w)}</div></div>`
}
