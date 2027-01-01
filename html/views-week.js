// The week as a house, and the morning and evening briefings: UI/WeekViews, UI/BriefingViews, Core/WeekDone, Core/BriefingLines.
'use strict'

// MARK: What was done in a week (Core/WeekDone)
// Every day something got done lights a window. Any number of days will do, even one: it shows what there was, without a goal. After a week with
// nothing done it stays quiet. It never compares the two.

const mondayOf = date => addDays(startOf(date), -weekdayOf(date))
/// The week Home brings up: the one ending from Sunday evening on, and until Friday.
function offeredWeek() {
  const day = weekdayOf(now()), monday = mondayOf(now())
  return day < 5 ? addDays(monday, -7) : day === 6 && now().getHours() >= 18 ? monday : null
}
const SIGNS = [['bed.double', ['sheet', 'lakan', 'bed', 'makuu']], ['tshirt', ['laundry', 'pyyk']], ['wind', ['vacuum', 'imuro']], ['shower', ['shower', 'toilet', 'bath', 'suihku', 'vessa', 'kylp', 'wc']], ['frying.pan', ['kitchen', 'keittiö', 'oven', 'uuni', 'fridge', 'jääkaap']], ['sofa', ['living', 'olohuone', 'floor', 'lattia']]]
const routineIcon = r => { const text = `${r.title} ${r.room}`.toLowerCase(); return SIGNS.find(([, words]) => words.some(w => text.includes(w)))?.[0] ?? 'sparkles' }
/// The routine's name in a line of the history that says it was done, in either language.
const didTitle = text => /^(?:did|teki rutiinin) [“”"](.*)[“”"]$/.exec(text)?.[1]
/// Each time a routine was done. A routine itself only knows the latest.
function routineRounds(board) {
  const names = [board.household.first, board.household.second], found = []
  for (const h of board.history) {
    const title = h.key.startsWith('routine') && didTitle(h.summary), id = h.key.slice(7)
    if (title) found.push({ id, at: h.at, routine: board.routines.find(r => r.id === id) ?? { id, title, room: '', minutes: 0 }, who: names.includes(h.author) ? [h.author] : names.filter(n => h.author.includes(n)) })
  }
  for (const r of board.routines) if (r.lastDone && !found.some(f => f.id === r.id && Math.abs(f.at - r.lastDone) < 180000)) found.push({ id: r.id, at: r.lastDone, routine: r, who: [] })
  return found
}
/// What was done between two moments, in order. `min` is only in cleaning, and `gone` is what nobody has to remember any more.
function weekDeeds(board, from, to) {
  const names = [board.household.first, board.household.second], found = []
  for (const t of board.tasks) {
    if (!t.completed || t.completed < from || t.completed >= to) continue
    const ticked = t.autoDone ?? [], hands = [t.completedBy ?? t.owner, ...t.steps.filter(s => s.done && !ticked.includes(s.id)).map(s => s.doneBy)]
    found.push({ id: 'task-' + t.id, task: t.id, at: t.completed, title: t.title, icon: board.duties.find(d => d.id === t.duty)?.icon ?? 'checkmark', who: names.filter(n => hands.includes(n)), gone: !t.repeatDays })
  }
  for (const r of routineRounds(board)) {
    if (r.at < from || r.at >= to) continue
    const id = `routine-${r.id}-${dayText(r.at)}`, same = found.find(d => d.id === id)
    if (same) same.who = names.filter(n => same.who.includes(n) || r.who.includes(n))
    else found.push({ id, at: r.at, title: r.routine.title, icon: routineIcon(r.routine), who: r.who, min: r.routine.minutes, gone: false })
  }
  return found.sort((a, b) => a.at - b.at).map(d => ({ ...d, day: weekdayOf(d.at) }))
}
/// How fresh the home would be at the end of the week without this week's cleaning, and with it. Null when it can't be known.
function weekFresh(board, monday) {
  const last = new Date(Math.min(now(), addDays(monday, 7) - 1000)), rounds = routineRounds(board), on = board.routines.filter(r => !r.paused)
  const at = (r, before) => {
    const all = rounds.filter(x => x.id === r.id).map(x => x.at), known = all.filter(d => d <= before).sort((a, b) => b - a)[0]
    if (!known && all.length) return null
    const from = [known, r.started].filter(d => d && d <= last).sort((a, b) => b - a)[0]
    return from ? Math.max(0, 1 - between(from, last) / (r.days?.length ? Math.max(1, Math.floor(7 / r.days.length)) : Math.max(1, r.interval))) : 0
  }
  const pairs = on.map(r => [at(r, monday - 1), at(r, last)])
  return !pairs.length || pairs.flat().includes(null) ? null : [0, 1].map(n => Math.round(pairs.reduce((sum, p) => sum + p[n], 0) / pairs.length * 100))
}
function weekOf(store, monday) {
  const { board } = store, id = dayText(monday), deeds = weekDeeds(board, monday, addDays(monday, 7)), kept = board.weeks.find(w => w.id === id), cleaned = deeds.filter(d => d.min != null)
  return { id, monday, deeds, kept, cleaned, gone: deeds.filter(d => d.gone), lit: [...new Set([...deeds.map(d => d.day), ...kept?.lit ?? []])].sort(), moment: kept?.moment.trim() ?? '', icons: Object.fromEntries([...deeds.filter(d => d.icon === 'checkmark'), ...deeds.filter(d => d.icon !== 'checkmark').reverse()].map(d => [d.day, d.icon])), fresh: cleaned.length ? weekFresh(board, monday) : null }
}
/// The weeks with a light in them, latest first.
function weeksOf(store) {
  const latest = offeredWeek() ?? addDays(mondayOf(now()), -7), mondays = Array.from({ length: 12 }, (_, n) => addDays(latest, -7 * n))
  const earlier = store.board.weeks.map(w => dayDate(w.id)).filter(d => d < mondays[11]).sort((a, b) => b - a)
  return [...mondays, ...earlier].map(m => weekOf(store, m)).filter(w => w.lit.length)
}
/// What could have stayed with them. Only things that really happened.
function weekMoments(store, week) {
  const past = store.events.filter(e => e.start >= week.monday && e.start < addDays(week.monday, 7)), titles = list => list.map(x => x.title.trim())
  return [...new Set([...titles(past.filter(e => e.members.length > 1)).slice(0, 2), ...titles(week.deeds.filter(d => d.who.length > 1)).slice(0, 2), ...titles(past.filter(e => e.members.length < 2))])].filter(Boolean).slice(0, 3)
}
function keepRecord(store, week, change) {
  let record = store.board.weeks.find(w => w.id === week.id)
  if (!record) store.board.weeks.push(record = { id: week.id, lit: [], moment: '', thanks: [] })
  record.lit = [...new Set([...record.lit, ...week.lit])].sort()
  change(record)
}
function keepWeek(store, week, moment) {
  keepRecord(store, week, r => { r.moment = moment })
  if (!moment || moment === week.moment) return
  const id = 'week-' + week.id, memory = store.board.memories.find(m => m.id === id)
  if (memory) memory.text = moment; else store.board.memories.push(newMemory(moment, L('Week %lld', weekNumber(week.monday)), { id, added: now() }))
}
const isThanked = (store, deed, week) => !!store.find('task', deed.task)?.thankedBy || !!week.kept?.thanks.includes(deed.id)
function thankDeed(store, deed, week, on) {
  keepRecord(store, week, r => { r.thanks = r.thanks.filter(id => id !== deed.id); if (on) r.thanks.push(deed.id) })
  const task = store.find('task', deed.task)
  if (!task) return
  if (on) store.thank(task.id); else if (task.thankedBy === store.me) task.thankedBy = null
}

/// A made-up week for the canvas, with something done on `count` days of it. It writes what the app would have written.
function sampleRecap(store, count = 6) {
  const { board } = store, monday = addDays(mondayOf(now()), -7), days = { 0: [], 1: [5], 3: [0, 2, 5] }[count] ?? [0, 1, 2, 3, 5, 6], [first, second] = [board.household.first, board.household.second]
  store.addedEvents = store.addedEvents.filter(e => !e.recap)
  for (const key of ['tasks', 'routines', 'history']) board[key] = board[key].filter(x => !String(x.id).startsWith('recap-'))
  const when = (day, hour) => at(addDays(monday, day), hour)
  const task = (day, title, by, icon) => { if (days.includes(day)) board.tasks.push({ ...newTask(title, by, { completed: when(day, 17), completedBy: by }), id: 'recap-' + day + by }) }
  task(0, fi('Soita vuotavasta hanasta', 'Call about the leaking tap'), second)
  task(1, fi('Ilmoita Ella uimakouluun', 'Sign Ella up for swimming'), first)
  task(2, fi('Varaa vasukeskustelu', 'Book the daycare meeting'), first)
  task(3, fi('Tilaa talvikengät', 'Order winter boots'), second)
  task(6, fi('Lähetä synttärikutsut', 'Send the party invitations'), first)
  board.routines.push({ ...newRoutine(fi('Pese lattiat', 'Mop the floors'), L('Living room'), second, { interval: 14, minutes: 30, alternating: true }), id: 'recap-floors' })
  const did = (title, day, by, hour = 18) => {
    const r = board.routines.find(x => x.title === title)
    if (!r || day >= 0 && !days.includes(day)) return
    board.history.push({ id: `recap-${title}${day}${by}`, kind: 'edited', key: 'routine' + r.id, summary: L('did %@', `“${title}”`), at: when(day, hour), author: by, undo: null })
    if (!r.lastDone || r.lastDone < when(day, hour)) r.lastDone = when(day, hour)
  }
  const [sheets, shower, counters, vacuum, floors] = [L('Change the sheets'), L('Clean the shower'), L('Wipe the counters'), L('Vacuum'), fi('Pese lattiat', 'Mop the floors')]
  for (const [title, day, by] of [[sheets, -4, second], [shower, -3, first], [counters, -1, first], [vacuum, -2, second], [floors, -6, first], [counters, 0, second], [shower, 1, first], [counters, 2, first], [counters, 3, second], [floors, 5, first], [floors, 5, second], [vacuum, 5, second], [sheets, 6, second], [counters, 6, first]]) did(title, day, by, by === first ? 18 : 19)
  if (count) store.addedEvents.push({ id: 'recap-event', recap: true, title: fi('Leffailta kotona', 'A film night at home'), start: when(4, 18), end: when(4, 20), allDay: false, location: '', guests: [first, second], members: [first, second], calendar: 'Huushold', alert: null, notes: '', eventID: null })
  board.weeks = [[0, 1, 3, 5, 6], [2, 5], [0, 1, 2, 4, 5]].map((lit, n) => ({ id: dayText(addDays(monday, -7 * (n + 1))), lit, moment: n ? '' : fi('Ellan ensimmäinen konserttilaulu', 'Ella’s first concert song'), thanks: [] }))
}
/// The days with a light in the week a screen is about: the one on now in the home's display, or any given one.
const litDays = (week, store = A.store) => week?.lit ?? weekOf(store, mondayOf(now())).lit
const litText = n => n === 1 ? L('A light was on for one day') : L('Lights were on for %lld days', n)
function weekNumber(date) { const d = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate())); d.setUTCDate(d.getUTCDate() + 3 - (d.getUTCDay() + 6) % 7); return 1 + Math.round(((d - Date.UTC(d.getUTCFullYear(), 0, 4)) / DAY - 3 + (new Date(Date.UTC(d.getUTCFullYear(), 0, 4)).getUTCDay() + 6) % 7) / 7) }

// MARK: The house (WeekHouse) and the dust bunny

/// The house, with Monday to Saturday on two floors and Sunday in the attic. `pick` makes the windows answer to a tap.
function weekHouse(days, { icons = {}, pick, picked = null, fresh = false } = {}) {
  const spots = [[104, 164], [170, 164], [236, 164], [104, 234], [170, 234], [236, 234], [170, 94]]
  const pane = ([x, y], day) => {
    const on = days.includes(day), shape = ICONS[icons[day]]
    return `<g class="win ${on ? 'on' : ''} ${picked === day ? 'picked' : ''}" style="--n:${days.indexOf(day)}" ${pick ? `${tap(() => pick(day), 'recap.window')} role="button" aria-label="${esc(dayName(day))}"` : ''}><rect class="glow" x="${x - 9}" y="${y - 9}" width="58" height="62" rx="14"/><rect class="pane" x="${x}" y="${y}" width="40" height="44" rx="5"/>${on && shape ? `<svg x="${x + 9}" y="${y + 11}" width="22" height="22" viewBox="0 0 24 24" class="what">${shape}</svg>` : on ? '' : `<path class="curtain" d="M${x + 4} ${y + 4}h32M${x + 13} ${y + 4}v36M${x + 27} ${y + 4}v36"/>`}</g>`
  }
  const stars = [[30, 40], [76, 88], [58, 22], [320, 120], [352, 64], [128, 30], [262, 44], [24, 150], [358, 176]]
  return `<svg class="week-house ${fresh ? 'fresh' : ''}" viewBox="0 0 380 340" aria-hidden="${!pick}">${stars.map(([x, y], i) => `<circle class="star" cx="${x}" cy="${y}" r="${i % 3 ? 1.3 : 2}"/>`).join('')}<path class="moon" d="M318 34a21 21 0 1 0 17 33 17 17 0 0 1-17-33z"/>
    <path class="hill far" d="M0 280q90-46 190-20t190-16v96H0z"/><path class="tree" d="M40 292l20-58 20 58zM44 268l16-46 16 46zM318 296l17-50 17 50zM321 274l14-40 14 40z"/>
    <path class="smoke" d="M257 62q-9-11 0-20t0-20"/><path class="roof" d="M246 68h22v44h-22z"/><path class="wall" d="M84 146h212v150H84z"/><path class="roof" d="M190 46 66 150h248z"/>
    ${spots.map(pane).join('')}<path class="hill" d="M0 294q110-18 200-6t180-4v56H0z"/></svg>`
}
const dayName = (day, style = 'weekday') => upper(fmt(new Date(2026, 0, 5 + day), style))
const dustBunny = `<svg class="bunny" viewBox="0 0 240 170" aria-hidden="true"><ellipse class="shade" cx="112" cy="156" rx="72" ry="7"/><g class="fluff"><ellipse cx="88" cy="38" rx="12" ry="34" transform="rotate(-14 88 38)"/><ellipse cx="124" cy="36" rx="12" ry="34" transform="rotate(12 124 36)"/><circle cx="106" cy="102" r="50"/>${Array.from({ length: 22 }, (_, i) => { const a = i / 22 * 6.283; return `<circle cx="${(106 + 47 * Math.cos(a)).toFixed(1)}" cy="${(102 + 47 * Math.sin(a)).toFixed(1)}" r="9"/>` }).join('')}</g><circle class="eye" cx="92" cy="94" r="5"/><circle class="eye" cx="122" cy="94" r="5"/><path class="smile" d="M100 110q7 6 14 0"/><rect class="case" x="164" y="112" width="52" height="38" rx="7"/><path class="handle" d="M180 112v-8q0-5 5-5h10q5 0 5 5v8M164 130h52"/></svg>`

// MARK: The week, page by page (WeekView)

const openRecap = (app, monday = offeredWeek() ?? addDays(mondayOf(now()), -7)) => {
  const id = dayText(monday)
  app.local.recap = { id, page: 0, day: null, shown: -1, moment: null }
  if (id > (app.store.weekOpened ?? '')) app.store.weekOpened = id
  app.special = SPECIAL.recap
}
const doers = who => who.length > 1 ? memberPair(24) : who.length ? avatar(who[0]) : ''
SPECIAL.recap = () => {
  const { store } = A, app = A, s = A.state('recap', { id: dayText(addDays(mondayOf(now()), -7)), page: 0, day: null, shown: -1, moment: null }), week = weekOf(store, dayDate(s.id)), { lit, icons, cleaned, gone } = week
  const fresh = s.shown !== s.page && !A.frame, close = () => { app.special = null }, moment = s.moment ?? week.moment, moments = weekMoments(store, week)
  s.shown = s.page
  const minutes = cleaned.reduce((sum, d) => sum + d.min, 0), started = new Set(cleaned.filter(d => d.who.includes(store.me)).map(d => d.day)).size
  const packed = !week.fresh || week.fresh[1] >= 80, title = text => `<h1 class="d30">${esc(text)}</h1>`, say = text => `<p class="s17 w4 muted">${esc(text)}</p>`
  const day = () => { const deeds = week.deeds.filter(d => d.day === s.day); return title(dayName(s.day)) + (deeds.length ? each(deeds, d => `<div class="h g12 m36"><span class="w22 violet">${icon(d.icon, 17)}</span><span class="grow s17 w4">${esc(d.title)}</span>${doers(d.who)}</div>`) : say(lit.includes(s.day) ? L('Something got done that day.') : L('A day off. Those are part of the week too.'))) }
  const pages = [
    () => `${weekHouse(lit, { icons, picked: s.day, fresh, pick: d => { s.day = s.day === d ? null : d } })}<div class="v g10">${s.day === null ? title(litText(lit.length)) + say(lit.length === 1 ? L('Even one window shows in the dark. Tap it.') : L('Each window is a day when you got something done. Tap one.')) : day()}</div>`,
    cleaned.length && (() => `<div class="bunny-path ${fresh ? 'fresh' : ''} ${packed ? '' : 'stays'}">${dustBunny}</div><div class="v g10">${title(packed ? L('The dust bunny packed its bags') : L('The dust bunny made some room'))}${say(started === 1 ? L('You got started once. That’s the hardest part.') : started ? L('You got started %lld times. That’s the hardest part.', started) : L('The home was looked after this week.'))}</div>
      <div class="v g8 ${fresh ? 'fresh' : ''}">${when(week.fresh, () => `<div class="h between s15"><span class="muted w4">${T('Fresh home')}</span><span class="num">${week.fresh[0]} → ${week.fresh[1]} %</span></div><div class="fresh-bar" style="--from:${week.fresh[0]}%;--to:${week.fresh[1]}%"><i></i></div>`)}<p class="detail">${T('%lld minutes of cleaning in all, a little at a time.', minutes)}</p></div>`),
    gone.length && (() => `<div class="v g10">${title(L('You can forget these now'))}${say(L('Taken care of, so nobody has to keep them in mind.'))}</div><div class="v">${each(gone, d => { const theirs = d.who.includes(store.partner), on = theirs && isThanked(store, d, week); return `<div class="h g14 off-row">${tickMark(true)}<span class="grow s17 w4">${esc(d.title)}</span>${doers(d.who)}${theirs ? `<button class="tick ${on ? 'violet' : 'muted'}" style="width:32px" aria-label="${T('Thank %@', store.partner)}" aria-pressed="${on}" ${tap(() => thankDeed(store, d, week, !on), 'recap.thank')}>${icon(on ? 'heart.fill' : 'heart', 19)}</button>` : '<span style="width:32px"></span>'}</div>` })}</div>${when(gone.some(d => d.who.includes(store.partner) && isThanked(store, d, week)), () => say(L('%@ will see your thanks.', store.partner)))}`),
    () => `<div class="v g10">${title(L('What stayed with you?'))}${say(L('Pick one moment for the week’s card.'))}</div><div class="v g10">${each(moments, m => `<button class="moment ${moment === m ? 'on' : ''}" aria-pressed="${moment === m}" ${tap(() => { s.moment = moment === m ? '' : m }, 'recap.moment')}>${esc(m)}</button>`)}${field({ k: 'recap.own', id: 'recap.own', multi: true, rows: 2, cls: 'list-field', value: moments.includes(moment) ? '' : moment, hint: moments.length ? L('Or write your own') : L('Write it in your own words'), on: v => { s.moment = v } })}</div>`,
    () => `<div class="week-card">${weekHouse(lit, { icons })}<div class="v g6"><span class="detail">${T('Week %lld', weekNumber(week.monday))}</span><p class="d26">${esc(moment.trim() || litText(lit.length))}</p><span class="h g8 s14 w4 muted">${memberPair(24)}${esc(L('%@ & %@', store.board.household.first, store.board.household.second))}</span></span></div></div><div class="h g16"><span class="grow">${say(L('Next week just needs one small thing at a time.'))}</span><button class="recap-share" aria-label="${T('Share')}" ${tap(() => note(S('Opens Apple’s sharing sheet on iPhone, with the card as a picture.', 'Avaa iPhonessa Applen jakoikkunan, jossa kortti on kuvana.')), 'recap.share')}>${icon('square.and.arrow.up', 17, '', 2)}</button></div>`,
  ].filter(Boolean)
  const page = Math.min(s.page, pages.length - 1), last = page === pages.length - 1
  const keep = () => { keepWeek(store, week, moment.trim()); close(); store.tab = 'household'; store.path = [{ name: 'weeks' }] }
  return `<div class="recap"><div class="recap-bar">${each(pages, (_, i) => `<i class="${i <= page ? 'on' : ''}"></i>`)}</div><div class="h between" style="padding:10px 24px 0"><span class="s15 w4 muted">${T('Your week')}</span>${closeButton(close)}</div>
    ${scroll('recap' + page, `<div class="recap-page">${pages[page]()}</div>`)}
    <div class="h g10" style="padding:8px 24px 40px">${when(page, () => `<button class="recap-back" aria-label="${T('Back')}" ${tap(() => { s.page = page - 1 }, 'recap.back')}>${icon('chevron.left', 17, '', 2)}</button>`)}<div class="grow">${primary(last ? L('Keep this week') : L('Continue'), () => { last ? keep() : s.page = page + 1 }, { id: 'recap.next', ic: last ? 'bookmark' : undefined })}</div></div></div>${statusBar()}<div class="home-bar"></div>`
}

/// On Home after a week with anything done, until it's been opened on this phone.
function recapHome(store) {
  const monday = offeredWeek(), app = A
  if (!monday || (store.weekOpened ?? '') >= dayText(monday)) return ''
  const { lit } = weekOf(store, monday)
  return !lit.length ? '' : `<button class="recap-card" ${tap(() => openRecap(app, monday), 'recap.open')}><span class="v g4 grow"><span class="d24">${T('Your week')}</span><span class="s15 w4 muted">${esc(litText(lit.length))}</span></span><span class="mini">${weekHouse(lit)}</span></button>`
}
const recapLink = store => linkRow(L('Our weeks'), 'house', () => store.path.push({ name: 'weeks' }), 'weeks.open')

PAGES.weeks = (route, { back, key }) => {
  const { store } = A, app = A, weeks = weeksOf(store)
  const tile = w => `<button class="week-tile" ${tap(() => openRecap(app, w.monday), 'weeks.week')}>${weekHouse(w.lit)}<span class="s15">${T('Week %lld', weekNumber(w.monday))}</span><span class="detail">${esc([w.lit.length === 1 ? L('1 day') : L('%lld days', w.lit.length), w.moment].filter(Boolean).join(' · '))}</span></button>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g4"><h1 class="t-page">${T('Our weeks')}</h1><p class="s15 w4 muted">${T('A new house for every week.')}</p></div>${weeks.length ? `<div class="week-grid">${weeks.map(tile).join('')}</div>` : `<p class="s15 w4 muted">${T('When a week with anything done is over, its house appears here.')}</p>`}</div>`)
}

// MARK: The morning and evening briefing (Core/BriefingLines)

const BRIEF_TIMES = { morning: 435, evening: 1230 }
/// When they come, on this phone. Off until chosen.
const briefTimes = store => store.prefs.briefs ??= { morning: { on: false, at: BRIEF_TIMES.morning }, evening: { on: false, at: BRIEF_TIMES.evening } }
const clockOf = date => fmt(date, 'time')
/// What the event's notes say to take along, when they say it in so many words: "Bring: indoor shoes".
const bringOf = notes => (notes ?? '').split('\n').map(line => /^\s*(?:bring along|bring|remember|mukaan|ota mukaan|muista mukaan|muista)\s*:\s*(.+?)[\s.!]*$/i.exec(line)?.[1]).find(Boolean)
const atMostThree = titles => titles.slice(0, 3).join(', ') + '.' + (titles.length > 3 ? ' ' + L('And %lld more.', titles.length - 3) : '')
function briefLines(store, part) {
  const line = (ic, title, text) => ({ ic, title, text }), { board, me, partner } = store, evening = part === 'evening', today = startOf(now()), day = evening ? addDays(today, 1) : today, end = addDays(day, 1)
  const open = board.tasks.filter(t => !t.completed), theirs = open.filter(t => t.owner === partner), all = store.eventsOn(day), events = evening ? all : all.filter(e => e.end > now()), out = []
  if (evening) { const done = weekDeeds(board, today, day).map(d => d.title); out.push(line('checkmark.circle', L('Today'), done.length ? L('You two got done: %@', atMostThree(done)) : L('It was an ordinary day, and that’s enough.'))) }
  for (const e of events.slice(0, 4)) out.push(line('calendar', e.title, [`${[e.allDay ? L('All day') : L('At %@', clockOf(e.start)), e.members.length && joined(e.members)].filter(Boolean).join(', ')}.`, !evening && bringOf(e.notes) && L('Bring: %@.', bringOf(e.notes))].filter(Boolean).join(' ')))
  const bring = all.map(e => bringOf(e.notes)).filter(Boolean)
  if (evening && bring.length) out.push(line('backpack', L('Good to do tonight'), L('Set out for tomorrow: %@.', bring.join(', '))))
  const mine = open.filter(t => t.owner === me && !t.waiting && t.due && t.due < end && (!evening || t.due >= day)).sort((a, b) => a.due - b.due)
  if (mine.length) out.push(line('checkmark.circle', L('On your list'), atMostThree(mine.map(t => t.title))))
  const waiting = open.filter(t => t.waiting && t.owner === me).sort((a, b) => a.waiting - b.waiting)[0], days = waiting && between(waiting.waiting, now())
  if (waiting) out.push(line('bubble.left', L('Waiting for a reply'), days < 1 ? `${waiting.title}.` : days === 1 ? L('%@: since yesterday.', waiting.title) : L('%@: %lld days.', waiting.title, days)))
  if (!evening) {
    const small = board.routines.filter(r => isDue(r) && r.owner === me).sort((a, b) => a.minutes - b.minutes || a.title.localeCompare(b.title))[0], ask = theirs.find(t => t.help === 'ask'), doing = theirs.filter(t => t.doing && t.help !== 'ask')
    if (small) out.push(line('sparkles', L('One small thing'), `${small.title}, ${L('%lld min', small.minutes)}.`))
    if (ask) out.push(line('heart', L('%@ would like help', partner), `${ask.title}.`))
    if (doing.length) out.push(line('person', L('%@ is on it', partner), atMostThree(doing.map(t => t.title))))
  }
  const laundry = laundryLine(board.laundry, day, evening)
  if (laundry) out.push(line('tshirt', L('Laundry'), laundry))
  const soon = comingDates(store).filter(i => !i.mine && !i.skipped && !i.source.event && i.date >= day && between(now(), i.date) <= 7)
  for (const i of soon.slice(0, 2)) out.push(line(KINDS[i.kind].icon, i.title, `${upper(distance(between(now(), i.date)))}.`))
  return out.length ? out.slice(0, 8) : [line('sun.max', L('A calm day'), L('Nothing is waiting for you today.'))]
}
function laundryLine(laundry, day, evening) {
  if (!laundry) return null
  if (laundry.stage === 'washing') return !laundry.ready ? null : laundry.ready > now() ? L('The machine is done at %@.', clockOf(laundry.ready)) : L('It’s ready to be hung up.')
  if (laundry.stage === 'drying') return laundry.hung && new Date(+laundry.hung + laundry.dries * 3600000) > now() ? L('It’s hanging to dry.') : L('It’s dry and ready to fold.')
  return !laundry.days.includes(weekdayOf(day)) ? null : evening ? L('Tomorrow is laundry day.') : L('Today is laundry day.')
}
/// How long it takes to hear, in whole minutes.
const briefMinutes = lines => Math.max(1, Math.round(lines.reduce((sum, l) => sum + `${l.title}. ${l.text}`.split(' ').length, 0) / 110))

// MARK: Reading or hearing it (BriefingView)

const openBrief = (app, part) => { app.local.brief = { part, playing: false, line: null }; app.special = SPECIAL.brief }
/// One line at a time, so the page can show which one is read. Without lines it stops.
function speak(lines, { on = () => {}, done = () => {} } = {}) {
  const voice = self.speechSynthesis
  if (!voice || !self.SpeechSynthesisUtterance) return
  voice.cancel()
  lines?.forEach((l, n) => {
    const say = new SpeechSynthesisUtterance(`${l.title}. ${l.text}`)
    say.lang = LANG === 'fi' ? 'fi-FI' : 'en-US'
    say.onstart = () => on(n)
    if (n === lines.length - 1) say.onend = done
    voice.speak(say)
  })
}
SPECIAL.brief = () => {
  const { store } = A, app = A, s = A.state('brief', { part: 'morning', playing: false, line: null }), evening = s.part === 'evening', lines = briefLines(store, s.part), time = briefTimes(store)[s.part], minutes = briefMinutes(lines)
  const close = () => { speak(null); app.special = null }, settings = () => { close(); app.present('briefset') }, length = minutes === 1 ? L('one minute') : L('%lld minutes', minutes)
  const play = () => { s.playing = !s.playing; s.line = s.playing ? 0 : null; speak(s.playing ? lines : null, { on: n => { if (s.playing) app.run(() => { s.line = n }) }, done: () => app.run(() => { s.playing = false; s.line = null }) }) }
  return `<div class="recap ${evening ? '' : 'dawn'}"><div class="h between" style="padding:10px 24px"><span class="s15 w4 muted">${esc(time.on ? `${clockText(time.at)} · ${length}` : upper(length))}</span>${closeButton(close)}</div>
    ${scroll('brief' + s.part, `<div class="page edge v g24" style="padding-top:12px"><div class="v g16"><h1 class="t-page brief-title">${evening ? T('Good evening, %@', store.me) : T('Good morning, %@', store.me)}</h1><div>${little(s.playing ? L('Stop') : L('Listen'), play, { dark: true, id: 'brief.play' })}</div></div>
      <div class="v g24">${each(lines, (l, n) => `<div class="h g14 top brief-line ${s.playing && s.line != null && s.line !== n ? 'quiet' : ''}"><span class="w22 brief-ic">${icon(l.ic, 19)}</span><span class="v g3 grow"><span class="d20">${esc(l.title)}</span><span class="s17 w4 muted">${esc(l.text)}</span></span></div>`)}</div>
      ${when(evening, () => `<div class="panel v g12"><span class="s17 w4">${T('Is something on your mind?')}</span><div>${little(L('Say it out loud'), () => { speak(null); openDump(app) }, { id: 'brief.dump' })}</div></div>`)}</div>`)}
    <div class="v g6" style="padding:8px 24px 34px">${primary(evening ? L('Good night') : L('Off we go'), close, { id: 'brief.done' })}${time.on ? `<button class="s15 muted m44 center" ${tap(settings, 'brief.settings')}>${T('When does this come?')}</button>` : `<button class="s15 muted m44 center" ${tap(() => { time.on = true; if (!store.prefs.reminders) settings() }, 'brief.on')}>${evening ? T('Bring this every evening at %@', clockText(time.at)) : T('Bring this every morning at %@', clockText(time.at))}</button>`}</div></div>${statusBar()}<div class="home-bar"></div>`
}
/// When they come (BriefingSettings). A page of the settings, and a sheet over a briefing.
function briefForm() {
  const { store } = A, b = briefTimes(store), { prefs } = store
  const time = (k, title, ic) => [cellToggle(title, b[k].on, v => { b[k].on = v }, { ic, id: 'briefset.' + k }), b[k].on && cellStepper(L('At %@', clockText(b[k].at)), b[k].at, v => { b[k].at = v }, { min: 300, max: 1425, by: 15 })]
  return when(!prefs.reminders, () => cells([cellButton(L('Turn on reminders'), () => { prefs.reminders = true }, { color: 'violet', id: 'briefset.reminders' })], { foot: L('Reminders are off on this iPhone, so a briefing can’t come either.') }))
    + cells(time('morning', L('In the morning'), 'sun.max')) + cells(time('evening', L('In the evening'), 'moon'), { foot: L('Comes as a notification to this iPhone. Each of you chooses your own times.') })
}
SHEETS.briefset = { view: (props, sheet) => navBar({ title: L('Briefing'), end: navText(L('Done'), () => A.dismiss(), { bold: true, id: 'briefset.done' }) }) + scroll(sheet.id, `<div class="form">${briefForm()}</div>`) }
/// On Home: the way to both (BriefingHome).
const dayHome = () => `<div class="h g8 day-cards"><button ${tap(() => openBrief(A, 'morning'), 'brief.morning')}>${icon('sun.max', 20)}<span>${T('Morning')}</span></button><button ${tap(() => openBrief(A, 'evening'), 'brief.evening')}>${icon('moon', 20)}<span>${T('Evening')}</span></button><button ${tap(() => openDump(A), 'dump.home')}>${icon('waveform', 20)}<span>${T('Empty your head')}</span></button></div>`
/// Both on, and something to take along tomorrow.
const sampleBriefs = store => {
  store.prefs.briefs = { morning: { on: true, at: 435 }, evening: { on: true, at: 1230 } }
  const day = addDays(startOf(now()), 1), { first } = store.board.household
  store.addedEvents = [...store.addedEvents.filter(e => e.id !== 'brief-event'), { id: 'brief-event', title: fi('Ellan metsäretki', 'Ella’s forest trip'), start: at(day, 8, 30), end: at(day, 13), allDay: false, location: '', guests: [first], members: [first], calendar: 'Huushold', alert: null, notes: fi('Mukaan: eväät ja villasukat', 'Bring: packed lunch and woolly socks'), eventID: null }]
}
