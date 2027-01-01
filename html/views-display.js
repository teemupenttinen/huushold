// The home’s display and who’s in the home: UI/DisplayViews.swift and Core/HomeDisplay.swift.
'use strict'

// An old iPhone in the kitchen with its own Apple account. The home has two adults and may have a display. It's nobody: it can't be given tasks,
// and a tick on it asks who did it. Events aren't synced by Huushold, so its account needs the family calendar too.
// What the home has chosen is `store.board.setup.display`. `store.isDisplay` says that this phone is the one on the wall.

const newDisplay = (board, more = {}) => ({ stage: 'invited', events: true, doing: true, waiting: true, cleaning: true, hidden: board.duties.filter(d => d.icon.startsWith('heart')).map(d => d.id), dim: true, ...more })
const displayOf = store => store.board.setup?.display ?? null
function changeDisplay(store, more) { const { board } = store; board.setup ??= { detailsToAI: false, display: null, bridge: null }; board.setup.display = more && { ...(board.setup.display ?? newDisplay(board)), ...more } }

/// A display in the home, and a day to show on it. `stage: 'none'` leaves it out.
function sampleKitchen(store, { stage = 'on', bring, ...more } = {}) {
  const tomorrow = addDays(startOf(now()), 1)
  store.addedEvents.push({ id: 'sample-library', title: S('Ella’s library day', 'Ellan kirjastopäivä'), start: at(tomorrow, 9), end: at(tomorrow, 10), allDay: false, location: S('Daycare', 'Päiväkoti'), guests: ['Mikko'], members: ['Mikko'], calendar: 'Huushold', alert: null, notes: S('Bring: library books', 'Mukaan: kirjaston kirjat'), eventID: null })
  changeDisplay(store, stage === 'none' ? null : { stage, ...more })
  // Still read by the briefing.
  store.kitchen = { bring: bring ?? { 'sample-concert': S('white shirt, indoor shoes', 'valkoinen paita, sisäkengät'), 'sample-library': S('library books', 'kirjaston kirjat') } }
}
/// From an ordinary phone this only looks, and can be closed.
const openKitchen = app => { app.local.display = null; app.special = SPECIAL.display }
const membersLink = store => linkRow(L('Who’s in this home'), 'person.crop.circle', () => store.path.push({ name: 'members' }), 'members.open')
const displayMark = (size = 30) => `<span class="display-mark" style="width:${size}px;height:${size}px">${icon('iphone', size * 0.55)}</span>`

// MARK: What it shows (DisplayBoard in Core/HomeDisplay.swift)

const displayPart = (date, dim) => { const hour = date.getHours(); return dim && (hour >= 22 || hour < 6) ? 'night' : hour >= 18 ? 'evening' : 'day' }
const windowOf = date => (date.getDay() + 6) % 7
/// The days of this week something got done, Monday 0 to Sunday 6.
function litThisWeek(board, date) {
  const monday = addDays(startOf(date), -windowOf(date))
  return [...new Set([...board.tasks.filter(t => !t.personal).map(t => t.completed), ...board.routines.map(r => r.lastDone)].filter(d => d && d >= monday && d <= date).map(windowOf))].sort()
}
const bringOf = event => /^\s*(?:bring|mukaan)\s*:\s*(.+)$/im.exec(event.notes ?? '')?.[1].trim()
/// One small thing a day: the quickest of what's due.
const displayRoutine = board => board.routines.filter(isDue).reduce((best, r) => !best || r.minutes < best.minutes ? r : best, null)

/// A tick on the display, for whoever did it. Null means together.
function kitchenTick(store, routine, who) {
  const { first, second } = store.board.household, s = A.state('display', {})
  s.done = { id: routine.id, who, before: { lastDone: routine.lastDone, owner: routine.owner, helping: routine.helping, heavy: routine.heavy } }
  routine.lastDone = now()
  routine.heavy = null
  if (routine.helping) { routine.owner = routine.helping; routine.helping = null } else if (routine.alternating && who) routine.owner = who === first ? second : first
  // History names who did it, never the display.
  store.record(who ?? L('%@ & %@', first, second))
  s.asking = s.how = false
}
function kitchenUndo(store) {
  const s = A.state('display', {}), { first, second } = store.board.household
  Object.assign(store.find('routine', s.done.id), s.done.before)
  store.record(s.done.who ?? L('%@ & %@', first, second))
  s.done = null
}

SPECIAL.display = () => {
  const { store } = A, app = A, { board } = store, { first, second } = board.household, shows = displayOf(store) ?? newDisplay(board), s = A.state('display', { at: null, asking: false, done: null, how: !!store.kitchen?.how, awake: false, old: null })
  const clock = s.at ?? now(), part = displayPart(clock, shows.dim && !s.awake), tomorrow = clock.getHours() >= 18, events = store.eventsOn(addDays(clock, tomorrow ? 1 : 0)), time = date => esc(fmt(date, 'time'))
  const close = when(!store.isDisplay, () => `<span class="kitchen-close"><button class="close" aria-label="${T('Close')}" ${tap(() => { app.special = null }, 'display.close')}>${icon('xmark', 13, '', 2.4)}</button></span>`), over = each(app.sheets, sheetView) + menuView(app) + alertView(app)
  if (store.isDisplay && !displayOf(store)) return `<div class="kitchen"><div class="v g14 mid center" style="flex:1;justify-content:center;padding:24px"><h1 class="d26">${T('This phone is no longer the home’s display')}</h1>${spinner}</div></div>`
  if (part === 'night') return `<div class="kitchen night"><button class="kitchen-night" ${tap(() => { s.awake = true }, 'display.wake')}><span class="kitchen-clock">${time(clock)}</span>${when(shows.events && events[0], () => `<span>${tomorrow ? T('Tomorrow') : T('Today')} ${events[0].allDay ? '' : time(events[0].start)} · ${esc(events[0].title)}</span>`)}</button>${close}${over}</div>`
  const open = board.tasks.filter(t => !t.completed && !t.personal && !shows.hidden.includes(t.duty)), doing = open.filter(t => t.doing)
  const waiting = [...open.filter(t => t.waiting).map(t => [t.title, t.waiting]), ...board.letters.filter(m => m.sent && m.waiting && !shows.hidden.includes(m.duty)).map(m => [[m.to, m.about].filter(x => x.trim()).join(': '), m.sent])]
  const finished = s.done && store.find('routine', s.done.id), routine = finished || displayRoutine(board), steps = routine?.guide?.steps ?? []
  const section = (title, inner) => `<section><h2>${esc(title)}</h2>${inner}</section>`, calm = text => `<p class="big muted">${esc(text)}</p>`
  const event = e => `<div class="kitchen-event"><b class="num">${e.allDay ? '' : time(e.start)}</b><span class="v g3 grow"><span class="big">${esc(e.title)}</span>${when(bringOf(e), text => `<span class="bring">${T('Bring: %@', bringOf(e))}</span>`)}</span><span class="h g4">${each(e.members, m => avatar(m, 30))}</span></div>`
  const clean = !routine ? calm(L('Nothing today. Enjoy.'))
    : finished ? `<div class="kitchen-clean done"><span class="tick-big">${icon('checkmark', 22, '', 3)}</span><span class="v g3 grow"><span class="big">${esc(routine.title)}</span><span class="bring">${s.done.who ? T('%@ did it. Thank you!', s.done.who) : T('Done together. Thank you!')}</span></span>${little(L('Undo'), () => kitchenUndo(store), { id: 'display.undo' })}</div>`
    : s.asking ? `<div class="kitchen-who"><div class="h between"><span class="big">${T('Who did it?')}</span><button class="s16 muted m44" ${tap(() => { s.asking = false }, 'display.cancel')}>${T('Cancel')}</button></div><div class="who-row">${each([first, second], name => `<button ${tap(() => kitchenTick(store, routine, name), 'display.who.' + name)}>${avatar(name, 40)}${esc(name)}</button>`)}<button ${tap(() => kitchenTick(store, routine, null), 'display.who.both')}>${memberPair(40)}${T('Together')}</button></div></div>`
    : `<button class="kitchen-clean" ${tap(() => { s.asking = true }, 'display.clean')}><span class="tick-big"></span><span class="v g3 grow"><span class="big">${esc(routine.title)}</span><span class="bring">${T('%@ · %lld min', routine.room, routine.minutes)}</span></span></button>${when(steps.length, () => `<div class="kitchen-how">${s.how ? each(steps, x => `<p>${esc(x.title)} <span>${esc(x.how)}</span></p>`) : ''}<button class="s16 violet m44" style="text-align:left" ${tap(() => { s.how = !s.how }, 'display.how')}>${s.how ? T('Hide') : T('With what and how?')}</button></div>`)}`
  return `<div class="kitchen ${store.isDisplay ? '' : 'looking'}"><header><div class="v" ${store.isDisplay ? context(() => app.present('displayphone')) : ''}><span class="kitchen-clock">${time(clock)}</span><span class="kitchen-date">${esc(upper(fmt(clock, 'weekday')))} ${esc(fmt(clock, 'short'))}</span></div><div class="kitchen-house">${weekHouse(litThisWeek(board, clock))}</div></header>
    ${when(s.old, () => `<p class="kitchen-off">${icon('wifi', 16)}${T('No connection. Last updated at %@.', fmt(s.old, 'time'))}</p>`)}
    ${scroll('display', `<div class="kitchen-body">
      ${when(shows.events, () => section(tomorrow ? L('Ready for tomorrow') : L('Today'), !store.calendarReady ? calm(L('No calendar is chosen on this phone yet.')) + when(store.isDisplay, () => `<div>${little(L('Choose calendars'), () => app.present('displayphone'), { id: 'display.choose' })}</div>`) : events.length ? each(events, event) : calm(L('Nothing in the calendar.'))))}
      ${when(shows.cleaning, () => section(L('One small thing'), clean))}
      ${when(shows.doing && doing.length, () => section(L('In progress now'), each(doing, t => `<div class="kitchen-line">${avatar(t.owner, 30)}<span class="big">${esc(t.title)}</span></div>`)))}
      ${when(shows.waiting && waiting.length, () => section(L('Waiting for a reply'), each(waiting, ([title, since]) => `<div class="kitchen-line"><span class="big grow">${esc(title)}</span><span class="bring num">${T('%lld d', between(since, now()))}</span></div>`)))}</div>`)}${close}${over}</div>`
}

// MARK: On the old phone

/// The invitation, opened on the phone that becomes the display.
SPECIAL.displayjoin = () => {
  const { store } = A, app = A
  const line = (ic, title, detail) => `<div class="h g14 top"><span class="w22 violet" style="padding-top:2px">${icon(ic, 19)}</span><span class="v g3"><span class="s17">${esc(title)}</span><span class="s15 w4 muted">${esc(detail)}</span></span></div>`
  return `<div class="kitchen join">${scroll('displayjoin', `<div class="page edge v g24" style="padding-top:24px"><div style="width:210px;margin:0 auto">${weekHouse([0, 2, 3, 5])}</div><div class="v g8"><h1 class="t-page">${T('This phone becomes the home’s display')}</h1><p class="s17 w4 muted">${T('Invited by %@.', 'Anna')}</p></div>
    ${line('house', L('Shows the day'), L('What’s on, what to bring and what each is doing.'))}${line('checkmark.circle', L('Anyone can tick'), L('It asks who did it.'))}${line('lock', L('Keeps the rest away'), L('No chats, memory or messages on the screen.'))}
    <div class="panel v g10"><span class="s16">${T('Two things on this phone')}</span><p class="s15 w4 muted">${T('Accept the family calendar invitation too, or the day stays empty. Then keep the phone on its charger.')}</p></div></div>`)}
    <div class="v g6" style="padding:10px 24px 40px">${primary(L('Start showing'), () => { store.isDisplay = true; changeDisplay(store, { stage: 'on' }); openKitchen(app) }, { id: 'display.start' })}<button class="s15 muted m44 center" ${tap(() => { app.special = null }, 'display.later')}>${T('Not now')}</button></div></div>${statusBar()}`
}

/// Behind a long press on the display's clock.
SHEETS.displayphone = { view: () => {
  const { store } = A, app = A
  const stop = () => alertBox({ title: L('What is this phone from now on?'), text: L('Nothing changes on your other phones.'), sheet: true, buttons: [
    { t: L('Not part of this home'), danger: true, on: () => { app.sheets = []; changeDisplay(store, null) } },
    { t: L('%@’s own phone', store.me), on: () => { app.sheets = []; store.isDisplay = false; changeDisplay(store, null); app.special = null } }, cancelButton()] })
  return navBar({ title: L('This phone'), end: navText(L('Done'), () => app.dismiss(), { bold: true, id: 'form.done' }) }) + `<div class="body">${scroll('displayphone', `<div class="form">
    ${cells([cellButton(L('Calendars on the display'), () => app.present('calendars'), { ic: 'calendar', chevron: true, id: 'display.calendars' })], { foot: L('The day’s events come from this phone’s own calendars.') })}
    ${cells([cell(T('Synced with iCloud')), cellButton(L('Sync now'), () => {}, { color: 'violet', id: 'display.sync' })], { head: 'iCloud' })}
    ${cells([cellButton(L('Stop being the display'), stop, { color: 'red', id: 'display.stop' })])}</div>`)}</div>`
} }

// MARK: Who's in this home

PAGES.members = (route, { back, key }) => {
  const { store } = A, app = A, display = displayOf(store), adult = name => `<div class="h g14" style="min-height:64px">${avatar(name, 40)}<span class="v g3 grow"><span class="s17">${esc(name)}${name === store.me ? ` <span class="muted w4">${T('(you)')}</span>` : ''}</span><span class="detail">${T('Adult · sees and does everything')}</span></span></div>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><h1 class="t-page">${T('Who’s in this home')}</h1><div class="v">${adult(store.me)}${adult(store.partner)}</div>
    <div class="v">${heading(L('The home’s display'))}${!display ? `<p class="s15 w4 muted" style="padding-bottom:6px">${T('An old iPhone in the kitchen can show the day to everyone at home.')}</p>${addRow(L('Add a display'), () => app.present('displayadd'), 'display.add')}`
      : `<button class="h g14" style="min-height:64px;width:100%" ${tap(() => store.path.push({ name: 'display' }), 'display.settings')}>${displayMark(40)}<span class="v g3 grow"><span class="s17">${T('Kitchen')}</span><span class="detail">${display.stage === 'on' ? T('Display · connected') : T('Invited, not opened yet')}</span></span>${icon('chevron.right', 13, 'muted', 2)}</button>`}</div></div>`)
}

/// Only the one whose iCloud the home is in can invite: the household's first. The sample home isn't in iCloud, and here it can be tried anyway.
SHEETS.displayadd = { view: (props, sheet) => {
  const { store } = A, owner = store.board.household.first, mine = store.me === owner
  const stepRow = (n, title, text) => `<div class="h g14 top"><span class="step-no">${n}</span><span class="v g4"><span class="s17">${esc(title)}</span><span class="s15 w4 muted">${esc(text)}</span></span></div>`
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(L('Add a display'))}
    ${stepRow(1, L('Give the phone its own Apple account'), L('Then neither one’s messages or photos are in the kitchen. The phone needs iOS 18: iPhone XS, XR or newer.'))}
    ${stepRow(2, L('Share the family calendar with it'), L('In the iPhone’s Calendar app. Huushold doesn’t send calendars between phones.'))}
    ${stepRow(3, L('Send it the invitation'), L('Open the invitation on the old phone and choose “Use as the home’s display”.'))}
    ${mine ? primary(L('Invite the display'), () => { if (!displayOf(store)) changeDisplay(store, { stage: 'invited' }); A.dismiss() }, { ic: 'square.and.arrow.up', id: 'display.invite' })
      : `<p class="panel s15 w4 muted" data-id="display.owner">${T('Only %@ can send the invitation, because the home is in their iCloud. Ask them to do it on their own phone.', owner)}</p>`}</div>`)
} }

PAGES.display = (route, { back, key }) => {
  const { store } = A, app = A, display = displayOf(store) ?? newDisplay(store.board), show = (name, title, ic) => cellToggle(title, display[name], v => changeDisplay(store, { [name]: v }), { ic, id: 'display.show.' + name })
  const remove = () => confirmBox(L('Remove the display from this home?'), L('Remove'), () => { changeDisplay(store, null); back.on() }, L('The old phone stops showing your home once it’s online. If you no longer have it, also remove its Apple account in Household settings, where you manage sharing.'))
  const chip = duty => { const off = display.hidden.includes(duty.id); return `<button class="cap ${off ? 'on' : ''}" aria-pressed="${off}" ${tap(() => changeDisplay(store, { hidden: off ? display.hidden.filter(x => x !== duty.id) : [...display.hidden, duty.id] }), 'display.hide')}>${icon(duty.icon, 14)}${esc(duty.title)}</button>` }
  return navBar({ back, title: L('Kitchen') }) + scroll(key, `<div class="form">
    ${cells([cell(`${displayMark(42)}<span class="v g3"><span class="s17">${T('The home’s display')}</span><span class="s13 muted">${display.stage === 'on' ? T('Connected') : T('Invited, not opened yet')}</span></span>`), cellButton(L('See what it shows'), () => openKitchen(app), { color: 'violet', id: 'display.open' }), display.stage === 'invited' && cellButton(L('Show the steps and invite again'), () => app.present('displayadd'), { color: 'violet', id: 'display.again' })])}
    ${cells([show('events', L('The day’s events'), 'calendar'), show('cleaning', L('One small thing to clean'), 'sparkles'), show('doing', L('In progress now'), 'clock'), show('waiting', L('Waiting for a reply'), 'bubble.left')], { head: L('On the display'), foot: L('Chats, memory and what messages say are never shown. A line such as “Bring: library books” in an event’s notes shows under the event.') })}
    ${when(store.board.duties.length, () => `<div class="section"><div class="sec-head">${T('Not in the kitchen')}</div><div class="h wrap g8">${each(store.board.duties, chip)}</div><div class="sec-foot">${T('Guests see the kitchen too. On your own phones you both still see everything.')}</div></div>`)}
    ${cells([show('dim', L('Dim at night'), 'moon')])}
    ${cells([cellButton(L('Remove the display'), remove, { color: 'red', id: 'display.remove' })])}</div>`)
}
