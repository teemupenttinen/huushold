// The home’s display and who’s in the home: UI/DisplayViews.
'use strict'

// MARK: The home’s display (also a draft)
// An old iPhone in the kitchen with its own Apple account. The home has two adults and may have a display. It's nobody: it can't be given tasks,
// and a tick on it asks who did it. Events aren't synced by Huushold, so its account needs the family calendar too.

function sampleKitchen(store, more = {}) {
  const tomorrow = addDays(startOf(now()), 1)
  store.addedEvents.push({ id: 'draft-library', title: D('Ella’s library day', 'Ellan kirjastopäivä'), start: at(tomorrow, 9), end: at(tomorrow, 10), allDay: false, location: D('Daycare', 'Päiväkoti'), guests: ['Mikko'], members: ['Mikko'], calendar: 'Huushold', alert: null, notes: '', eventID: null })
  store.kitchen = {
    stage: 'on', part: 'day', asking: false, done: null, shows: { events: true, doing: true, waiting: true, cleaning: true }, dim: true, hidden: store.board.duties.filter(a => a.icon === 'heart').map(a => a.id),
    lit: [0, 2], bring: { 'sample-concert': D('white shirt, indoor shoes', 'valkoinen paita, sisäkengät'), 'draft-library': D('library books', 'kirjaston kirjat') }, ...more,
  }
}
const openKitchen = app => { app.special = app.store.kitchen.stage === 'on' ? SPECIAL.kitchen : SPECIAL.kitchenjoin }
const membersLink = store => when(store.kitchen, () => linkRow(D('Who’s in this home', 'Kodin väki'), 'person.2', () => store.path.push({ name: 'members' }), 'members.open'))
const displayMark = (size = 30) => `<span class="display-mark" style="width:${size}px;height:${size}px">${icon('iphone', size * 0.55)}</span>`

/// A tick on the display, for whoever did it. Both means together.
function kitchenTick(store, routine, who) {
  const { kitchen: k } = store, { first, second } = store.board.household
  k.done = { id: routine.id, who, before: { lastDone: routine.lastDone, owner: routine.owner }, lit: k.lit }
  routine.lastDone = now()
  if (routine.alternating && who) routine.owner = who === first ? second : first
  k.lit = [...new Set([...k.lit, (now().getDay() + 6) % 7])].sort()
  k.asking = false
}
function kitchenUndo(store) {
  const { kitchen: k } = store
  Object.assign(store.board.routines.find(r => r.id === k.done.id), k.done.before)
  k.lit = k.done.lit
  k.done = null
}

SPECIAL.kitchen = () => {
  const { store } = A, app = A, { kitchen: k, board } = store, { first, second } = board.household, { part, shows } = k, evening = part === 'evening', night = part === 'night' && k.dim
  const clock = part === 'day' ? now() : part === 'offline' ? now() : at(now(), part === 'night' ? 23 : 19, 30), date = evening || night ? addDays(now(), 1) : now(), events = store.eventsOn(date)
  const strip = `<div class="kitchen-draft"><span class="detail">${X('Draft: what time is it?', 'Vedos: mikä hetki?')}</span><button class="detail" ${tap(() => { app.special = null }, 'kitchen.close')}>${X('Back to the phone', 'Takaisin puhelimeen')}</button>${segments([['day', D('Day', 'Päivä')], ['evening', D('Evening', 'Ilta')], ['night', D('Night', 'Yö')], ['offline', D('Offline', 'Ei verkkoa')]], part, v => { k.part = v; k.asking = false }, 'kitchen.part')}</div>`
  if (night) return `<div class="kitchen night"><button class="kitchen-night" ${tap(() => { k.part = 'day' }, 'kitchen.wake')}><span class="kitchen-clock">${esc(fmt(clock, 'time'))}</span>${when(shows.events && events[0], () => `<span>${X('Tomorrow', 'Huomenna')} ${esc(fmt(events[0].start, 'time'))} · ${esc(events[0].title)}</span>`)}</button>${strip}</div>`
  const seen = board.tasks.filter(t => !t.completed && !k.hidden.includes(t.duty)), doing = seen.filter(t => t.doing)
  const waiting = [...seen.filter(t => t.waiting).map(t => [t.title, t.waiting]), ...store.board.letters.filter(m => m.sent && m.waiting && !k.hidden.includes(m.duty)).map(m => [`${m.to}: ${m.about}`, m.sent])]
  const routine = board.routines.find(r => r.id === k.done?.id) ?? board.routines.find(isDue)
  const part_ = (title, inner) => `<section><h2>${esc(title)}</h2>${inner}</section>`
  const event = e => `<div class="kitchen-event"><b class="num">${e.allDay ? '' : esc(fmt(e.start, 'time'))}</b><span class="v g3 grow"><span class="big">${esc(e.title)}</span>${when(k.bring[e.id], () => `<span class="bring">${X('Bring', 'Mukaan')}: ${esc(k.bring[e.id])}</span>`)}</span><span class="h g4">${each(e.members, m => avatar(m, 30))}</span></div>`
  const clean = !routine ? `<p class="big muted">${X('Nothing today. Enjoy.', 'Tänään ei mitään. Nauttikaa.')}</p>`
    : k.done ? `<div class="kitchen-clean done"><span class="tick-big">${icon('checkmark', 22, '', 3)}</span><span class="v g3 grow"><span class="big">${esc(routine.title)}</span><span class="bring">${k.done.who ? X(`${k.done.who} did it. Thank you!`, `Tekijä: ${k.done.who}. Kiitos!`) : X('Done together. Thank you!', 'Teitte yhdessä. Kiitos!')}</span></span><button class="little" ${tap(() => kitchenUndo(store), 'kitchen.undo')}>${T('Undo')}</button></div>`
    : k.asking ? `<div class="kitchen-who"><div class="h between"><span class="big">${X('Who did it?', 'Kuka teki?')}</span><button class="s16 muted m44" ${tap(() => { k.asking = false }, 'kitchen.cancel')}>${T('Cancel')}</button></div><div class="who-row">${each([first, second], name => `<button ${tap(() => kitchenTick(store, routine, name), 'kitchen.who.' + name)}>${avatar(name, 40)}${esc(name)}</button>`)}<button ${tap(() => kitchenTick(store, routine, null), 'kitchen.who.both')}>${memberPair(40)}${X('Together', 'Yhdessä')}</button></div></div>`
    : `<button class="kitchen-clean" ${tap(() => { k.asking = true }, 'kitchen.clean')}><span class="tick-big"></span><span class="v g3 grow"><span class="big">${esc(routine.title)}</span><span class="bring">${esc(routine.room)} · ${esc(L('%lld min', routine.minutes))}</span></span></button>` + when(store.guides?.[routine.id], () => `<div class="kitchen-how">${k.how ? each(store.guides[routine.id].steps, x => `<p>${esc(x.title)} <span>${esc(x.how)}</span></p>`) : ''}<button class="s16 violet m44" style="text-align:left" ${tap(() => { k.how = !k.how }, 'kitchen.how')}>${k.how ? X('Hide', 'Piilota') : X('With what and how?', 'Millä ja miten?')}</button></div>`)
  return `<div class="kitchen"><header><div class="v"><span class="kitchen-clock">${esc(fmt(clock, 'time'))}</span><span class="kitchen-date">${esc(upper(fmt(clock, 'weekday')))} ${esc(fmt(clock, 'short'))}</span></div><div class="kitchen-house">${weekHouse(k.lit)}</div></header>
    ${when(part === 'offline', () => `<p class="kitchen-off">${icon('wifi', 16)}${X('No connection. This is from 8:12.', 'Ei verkkoa. Tiedot ovat klo 8.12.')}</p>`)}
    ${scroll('kitchen', `<div class="kitchen-body">
      ${when(shows.events, () => part_(evening ? D('Ready for tomorrow', 'Valmiiksi huomiseen') : L('Today'), events.length ? each(events, event) : `<p class="big muted">${X('Nothing in the calendar.', 'Kalenterissa ei ole mitään.')}</p>`))}
      ${when(shows.cleaning, () => part_(D('One small thing', 'Päivän pieni siivous'), clean))}
      ${when(shows.doing && doing.length, () => part_(D('In progress now', 'Työn alla nyt'), each(doing, t => `<div class="kitchen-line">${avatar(t.owner, 30)}<span class="big">${esc(t.title)}</span></div>`)))}
      ${when(shows.waiting && waiting.length, () => part_(D('Waiting for a reply', 'Odottaa vastausta'), each(waiting, ([title, since]) => `<div class="kitchen-line"><span class="big grow">${esc(title)}</span><span class="bring num">${between(since, now())} ${X('d', 'pv')}</span></div>`)))}</div>`)}${strip}</div>`
}

/// On the old phone, after the invitation was opened with its own account.
SPECIAL.kitchenjoin = () => {
  const { store } = A, app = A, { kitchen: k } = store
  const line = (ic, title, detail) => `<div class="h g14 top"><span class="w22 violet" style="padding-top:2px">${icon(ic, 19)}</span><span class="v g3"><span class="s17">${esc(title)}</span><span class="s15 w4 muted">${esc(detail)}</span></span></div>`
  return `<div class="kitchen join">${scroll('kitchenjoin', `<div class="page edge v g24" style="padding-top:24px"><div style="width:210px;margin:0 auto">${weekHouse([0, 2, 3, 5])}</div><div class="v g8"><h1 class="t-page">${X('This phone becomes the home’s display', 'Tästä puhelimesta tulee kodin näyttö')}</h1><p class="s17 w4 muted">${X(`${store.me} invited it to Anna and Mikko’s home.`, `Kutsuja: ${store.me}. Koti: Anna ja Mikko.`)}</p></div>
    <div class="v g24">${line('house', D('Shows the day', 'Näyttää päivän'), D('What’s on, what to bring and what each is doing.', 'Mitä tänään on, mitä otetaan mukaan ja mitä kumpikin tekee.'))}${line('checkmark.circle', D('Anyone can tick', 'Kuka tahansa voi kuitata'), D('It asks who did it.', 'Näyttö kysyy, kuka teki.'))}${line('lock', D('Keeps the rest away', 'Pitää muun poissa'), D('No chats, memory or messages on the screen.', 'Keskustelut, muisti ja viestien sisältö eivät näy.'))}</div>
    <div class="panel v g10"><span class="s16">${X('Two things on this phone', 'Kaksi asiaa tässä puhelimessa')}</span><p class="s15 w4 muted">${X('Accept the family calendar invitation too, or the day stays empty. Then keep the phone on its charger.', 'Hyväksy myös perhekalenterin kutsu, muuten päivän menot eivät näy. Jätä puhelin sitten laturiin.')}</p></div></div>`)}
    <div class="v g6" style="padding:10px 24px 40px">${primary(D('Start showing', 'Aloita näyttäminen'), () => { k.stage = 'on'; k.part = 'day'; app.special = SPECIAL.kitchen }, { id: 'kitchen.start' })}<button class="s15 muted m44 center" ${tap(() => { app.special = null }, 'kitchen.close')}>${X('Draft: back to the phone', 'Vedos: takaisin puhelimeen')}</button></div></div>${statusBar()}`
}

PAGES.members = (route, { back, key }) => {
  const { store } = A, app = A, { kitchen: k } = store, adult = name => `<div class="h g14" style="min-height:64px">${avatar(name, 40)}<span class="v g3 grow"><span class="s17">${esc(name)}${name === store.me ? ` <span class="muted w4">${X('(you)', '(sinä)')}</span>` : ''}</span><span class="detail">${X('Adult · sees and does everything', 'Aikuinen · näkee ja tekee kaiken')}</span></span></div>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><h1 class="t-page">${X('Who’s in this home', 'Kodin väki')}</h1><div class="v">${adult(store.me)}${adult(store.partner)}</div>
    <div class="v">${heading(D('The home’s display', 'Kodin näyttö'))}${k.stage === 'none' ? `<p class="s15 w4 muted" style="padding-bottom:6px">${X('An old iPhone in the kitchen can show the day to everyone at home.', 'Vanha iPhone keittiössä voi näyttää päivän kaikille kotona.')}</p>${addRow(D('Add a display', 'Lisää näyttö'), () => app.present('kitchenadd'), 'kitchen.add')}`
      : `<button class="h g14" style="min-height:64px;width:100%" ${tap(() => store.path.push({ name: 'kitchen' }), 'kitchen.settings')}>${displayMark(40)}<span class="v g3 grow"><span class="s17">${X('Kitchen', 'Keittiö')}</span><span class="detail">${k.stage === 'on' ? X('Display · connected', 'Näyttö · yhdistetty') : X('Invited, not opened yet', 'Kutsuttu, ei vielä avattu')}</span></span>${icon('chevron.right', 13, 'muted', 2)}</button>`}</div></div>`)
}

SHEETS.kitchenadd = { view: (props, sheet) => {
  const { store } = A, { kitchen: k } = store
  const stepRow = (n, title, text) => `<div class="h g14 top"><span class="step-no">${n}</span><span class="v g4"><span class="s17">${esc(title)}</span><span class="s15 w4 muted">${esc(text)}</span></span></div>`
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(D('Add a display', 'Lisää näyttö'))}
    <div class="v g24">${stepRow(1, D('Give the phone its own Apple account', 'Tee puhelimelle oma Apple-tili'), D('Then neither one’s messages or photos are in the kitchen. The phone needs iOS 18: iPhone XS, XR or newer.', 'Silloin kummankaan viestit ja kuvat eivät ole keittiössä. Puhelin tarvitsee iOS 18:n: iPhone XS, XR tai uudempi.'))}
      ${stepRow(2, D('Share the family calendar with it', 'Jaa sille perhekalenteri'), D('In the iPhone’s Calendar app. Huushold doesn’t send calendars between phones.', 'iPhonen Kalenteri-sovelluksessa. Huushold ei siirrä kalentereita puhelimesta toiseen.'))}
      ${stepRow(3, D('Send it the invitation', 'Lähetä sille kutsu'), D('Open the invitation on the old phone. It works only as a display.', 'Avaa kutsu vanhassa puhelimessa. Kutsu toimii vain näyttönä.'))}</div>
    ${primary(D('Invite the display', 'Kutsu näyttö'), () => { k.stage = 'invited'; A.dismiss() }, { ic: 'square.and.arrow.up', id: 'kitchen.invite' })}</div>`)
} }

PAGES.kitchen = (route, { back, key }) => {
  const { store } = A, app = A, { kitchen: k } = store, show = (name, title, ic) => cellToggle(title, k.shows[name], v => { k.shows[name] = v }, { ic, id: 'kitchen.show.' + name })
  const remove = () => confirmBox(D('Remove the display from this home?', 'Poistetaanko näyttö kodista?'), L('Remove'), () => { k.stage = 'none'; back.on() }, D('The old phone stops showing your home.', 'Vanha puhelin ei enää näytä kotianne.'))
  return navBar({ back, title: D('Kitchen', 'Keittiö') }) + scroll(key, `<div class="form">
    ${cells([cell(`${displayMark(42)}<span class="v g3"><span class="s17">${X('The home’s display', 'Kodin näyttö')}</span><span class="s13 muted">${k.stage === 'on' ? X('Connected', 'Yhdistetty') : X('Invited, not opened yet', 'Kutsuttu, ei vielä avattu')}</span></span>`), cellButton(k.stage === 'on' ? D('See what it shows', 'Katso, mitä se näyttää') : D('Draft: open the invitation on the old phone', 'Vedos: avaa kutsu vanhassa puhelimessa'), () => openKitchen(app), { color: 'violet', id: 'kitchen.open' })])}
    ${cells([show('events', D('The day’s events', 'Päivän menot'), 'calendar'), show('cleaning', D('One small thing to clean', 'Päivän pieni siivous'), 'sparkles'), show('doing', D('In progress now', 'Työn alla nyt'), 'clock'), show('waiting', D('Waiting for a reply', 'Odottaa vastausta'), 'bubble.left')], { head: D('On the display', 'Näytöllä'), foot: D('Chats, memory and what messages say are never shown.', 'Keskustelut, muisti ja viestien sisältö eivät näy koskaan.') })}
    <div class="section"><div class="sec-head">${X('Not in the kitchen', 'Ei keittiöön')}</div><div class="h wrap g8">${each(store.board.duties, a => { const off = k.hidden.includes(a.id); return `<button class="cap ${off ? 'on' : ''}" aria-pressed="${off}" ${tap(() => { k.hidden = off ? k.hidden.filter(x => x !== a.id) : [...k.hidden, a.id] }, 'kitchen.hide')}>${icon(a.icon, 14)}${esc(a.title)}</button>` })}</div><div class="sec-foot">${X('Guests see the kitchen too. On your own phones you both still see everything.', 'Vieraatkin näkevät keittiön. Omista puhelimistanne näette molemmat yhä kaiken.')}</div></div>
    ${cells([cellToggle(D('Dim at night', 'Himmennä yöksi'), k.dim, v => { k.dim = v }, { ic: 'moon', id: 'kitchen.dim' })])}
    ${cells([cellButton(D('Remove the display', 'Poista näyttö'), remove, { color: 'red', id: 'kitchen.remove' })])}</div>`)
}
