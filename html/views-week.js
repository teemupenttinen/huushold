// The week as a house, and the morning and evening briefings: UI/WeekViews, UI/BriefingViews.
'use strict'

// MARK: The week as a house (also a draft)
// Every day something got done lights a window. Any number of days will do, even one: it shows what there was, without a goal. After a week with
// nothing done it stays quiet. It never compares the two.

/// `who` is null for something done together. `off` is what nobody has to remember any more, `min` is cleaning.
function sampleRecap(store, count = 6) {
  const some = { 0: [], 1: [5], 3: [0, 2, 5] }[count]
  const did = (day, title, icon, who, more = {}) => ({ day, title, icon, who, min: 0, off: false, thanked: false, ...more })
  const monday = addDays(startOf(now()), -((now().getDay() + 6) % 7) - 7)
  store.recap = {
    monday, count, fresh: [41, { 0: 41, 1: 52, 3: 68 }[count] ?? 86], moment: '', moments: [D('Ella’s first winter concert song', 'Ellan ensimmäinen konserttilaulu'), D('Mopping the floors together', 'Lattianpesu yhdessä'), D('A Friday with no plans', 'Perjantai ilman suunnitelmia')], saved: false, opened: false,
    done: [
      did(0, D('Cleaned the toilet', 'Vessa siivottu'), 'shower', 'Mikko', { min: 15 }), did(0, D('Called about the leaking tap', 'Vuotavasta hanasta soitettu'), 'house', 'Mikko', { off: true }),
      did(1, D('Vacuumed', 'Imuroitu'), 'wind', 'Mikko', { min: 15 }), did(1, D('Signed up for swimming', 'Uimakouluun ilmoitettu'), 'bag', 'Anna', { off: true }),
      did(2, D('Kitchen and table wiped', 'Keittiö ja ruokapöytä pyyhitty'), 'frying.pan', 'Mikko', { min: 15 }), did(2, D('Daycare meeting booked', 'Vasukeskustelu varattu'), 'backpack', 'Anna', { off: true }),
      did(3, D('Dusted and tidied', 'Pölyt ja tavarat'), 'sparkles', 'Mikko', { min: 10 }), did(3, D('Winter boots ordered', 'Talvikengät tilattu'), 'tshirt', 'Mikko', { off: true }),
      did(5, D('Mopped the floors together', 'Lattiat pesty yhdessä'), 'sofa', null, { min: 30 }),
      did(6, D('Changed the sheets', 'Lakanat vaihdettu'), 'bed.double', 'Anna', { min: 10 }), did(6, D('Party invitations sent', 'Synttärikutsut lähetetty'), 'gift', 'Anna', { off: true }),
    ].filter(d => !some || some.includes(d.day)),
    earlier: [[0, 1, 3, 5, 6], [2, 5], [0, 1, 2, 4, 5]],
  }
}
const litDays = recap => [...new Set(recap.done.map(d => d.day))].sort()
const litText = n => n === 1 ? D('A light was on for one day', 'Valo syttyi yhtenä päivänä') : D(`Lights were on for ${n} days`, `Valo syttyi ${n} päivänä`)
function weekNumber(date) { const d = new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate())); d.setUTCDate(d.getUTCDate() + 3 - (d.getUTCDay() + 6) % 7); return 1 + Math.round(((d - Date.UTC(d.getUTCFullYear(), 0, 4)) / DAY - 3 + (new Date(Date.UTC(d.getUTCFullYear(), 0, 4)).getUTCDay() + 6) % 7) / 7) }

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

const openRecap = app => { const { recap } = app.store; recap.opened = true; app.local.recap = { page: 0, day: null, shown: -1 }; app.special = SPECIAL.recap }
SPECIAL.recap = () => {
  const { store } = A, app = A, { recap } = store, s = A.state('recap', { page: 0, day: null, shown: -1 }), days = litDays(recap), { done } = recap
  const fresh = s.shown !== s.page && !A.frame, close = () => { app.special = null }
  s.shown = s.page
  const icons = Object.fromEntries(days.map(d => [d, done.find(x => x.day === d).icon])), cleaned = done.filter(d => d.min), minutes = cleaned.reduce((sum, d) => sum + d.min, 0), started = new Set(cleaned.filter(d => d.who !== store.partner).map(d => d.day)).size
  const left = recap.fresh[1] >= 80, people = who => who ? avatar(who) : memberPair(24), title = text => `<h1 class="d30">${esc(text)}</h1>`, say = text => `<p class="s17 w4 muted">${esc(text)}</p>`
  const pages = [
    () => `${weekHouse(days, { icons, picked: s.day, fresh, pick: day => { s.day = s.day === day ? null : day } })}<div class="v g10">${s.day === null ? title(litText(days.length)) + say(days.length === 1 ? D('Even one window shows in the dark. Tap it.', 'Yksikin ikkuna näkyy pimeässä. Napauta sitä.') : D('Each window is a day when you got something done. Tap one.', 'Jokainen ikkuna on päivä, jona saitte jotain tehtyä. Napauta ikkunaa.'))
      : `${title(dayName(s.day))}${each(done.filter(d => d.day === s.day), d => `<div class="h g12 m36"><span class="w22 violet">${icon(d.icon, 17)}</span><span class="grow s17 w4">${esc(d.title)}</span>${people(d.who)}</div>`)}${when(!days.includes(s.day), () => say(D('A day off. Those are part of the week too.', 'Vapaapäivä. Nekin kuuluvat viikkoon.')))}`}</div>`,
    cleaned.length && (() => `<div class="bunny-path ${fresh ? 'fresh' : ''} ${left ? '' : 'stays'}">${dustBunny}</div><div class="v g10">${title(left ? D('The dust bunny packed its bags', 'Pölypupu pakkasi laukkunsa') : D('The dust bunny made some room', 'Pölypupu teki vähän tilaa'))}${say(started === 1 ? D('You got started once. That’s the hardest part.', 'Aloitit kerran. Se on vaikein osa.') : started ? D(`You got started ${started} times. That’s the hardest part.`, `Aloitit ${started} kertaa. Se on vaikein osa.`) : D('The home was looked after this week.', 'Kodista pidettiin tällä viikolla huolta.'))}</div>
      <div class="v g8 ${fresh ? 'fresh' : ''}"><div class="h between s15"><span class="muted w4">${X('Fresh home', 'Kodin raikkaus')}</span><span class="num">${recap.fresh[0]} → ${recap.fresh[1]} %</span></div><div class="fresh-bar" style="--from:${recap.fresh[0]}%;--to:${recap.fresh[1]}%"><i></i></div><p class="detail">${X(`${minutes} minutes of cleaning in all, a little at a time.`, `Siivousta yhteensä ${minutes} minuuttia, vähän kerrallaan.`)}</p></div>`),
    done.some(d => d.off) && (() => `<div class="v g10">${title(D('You can forget these now', 'Nämä saa jo unohtaa'))}${say(D('Taken care of, so nobody has to keep them in mind.', 'Hoidettu, joten kenenkään ei tarvitse pitää niitä mielessä.'))}</div><div class="v">${each(done.filter(d => d.off), d => `<div class="h g14 off-row">${tickMark(true)}<span class="grow s17 w4">${esc(d.title)}</span>${avatar(d.who)}${d.who === store.partner ? `<button class="tick ${d.thanked ? 'violet' : 'muted'}" style="width:32px" aria-label="${T('Thank %@', store.partner)}" aria-pressed="${d.thanked}" ${tap(() => { d.thanked = !d.thanked }, 'recap.thank')}>${icon(d.thanked ? 'heart.fill' : 'heart', 19)}</button>` : '<span style="width:32px"></span>'}</div>`)}</div>${when(done.some(d => d.thanked), () => say(D(`${store.partner} will see your thanks.`, `${store.partner} näkee kiitoksesi.`)))}`),
    () => `<div class="v g10">${title(D('What stayed with you?', 'Mikä jäi mieleen?'))}${say(D('Pick one moment for the week’s card.', 'Valitse yksi hetki viikon korttiin.'))}</div><div class="v g10">${each(recap.moments, m => `<button class="moment ${recap.moment === m ? 'on' : ''}" aria-pressed="${recap.moment === m}" ${tap(() => { recap.moment = recap.moment === m ? '' : m }, 'recap.moment')}>${esc(m)}</button>`)}${field({ k: 'recap.own', id: 'recap.own', multi: true, rows: 2, cls: 'list-field', value: recap.moments.includes(recap.moment) ? '' : recap.moment, hint: D('Or write your own', 'Tai kirjoita oma'), on: v => { recap.moment = v } })}</div>`,
    () => `<div class="week-card">${weekHouse(days, { icons })}<div class="v g6"><span class="detail">${X('Week', 'Viikko')} ${weekNumber(recap.monday)}</span><p class="d26">${esc(recap.moment.trim() || litText(days.length))}</p><span class="h g8 s14 w4 muted">${memberPair(24)}${esc(L('%@ & %@', store.board.household.first, store.board.household.second))}</span></div></div>${say(D('Next week just needs one small thing at a time.', 'Ensi viikollakin riittää yksi pieni asia kerrallaan.'))}`,
  ].filter(Boolean)
  const last = s.page === pages.length - 1
  const keep = () => { if (!recap.saved) { recap.saved = true; if (recap.moment.trim()) store.board.memories.push(newMemory(recap.moment.trim(), D(`Week ${weekNumber(recap.monday)}`, `Viikko ${weekNumber(recap.monday)}`), { added: now() })) } close(); store.tab = 'household'; store.path = [{ name: 'weeks' }] }
  return `<div class="recap"><div class="recap-bar">${each(pages, (_, i) => `<i class="${i <= s.page ? 'on' : ''}"></i>`)}</div><div class="h between" style="padding:10px 24px 0"><span class="s15 w4 muted">${X('Your week', 'Teidän viikkonne')}</span>${closeButton(close)}</div>
    ${scroll('recap' + s.page, `<div class="recap-page">${pages[s.page]()}</div>`)}
    <div class="h g10" style="padding:8px 24px 40px">${when(s.page, () => `<button class="recap-back" aria-label="${X('Back', 'Takaisin')}" ${tap(() => { s.page-- }, 'recap.back')}>${icon('chevron.left', 17, '', 2)}</button>`)}<div class="grow">${primary(last ? D('Keep this week', 'Tallenna viikko') : D('Continue', 'Jatka'), () => { last ? keep() : s.page++ }, { id: 'recap.next', ic: last ? 'bookmark' : undefined })}</div></div></div>${statusBar()}<div class="home-bar"></div>`
}

/// On Home after a week with anything done, until it's been opened.
function recapHome(store) {
  const { recap } = store, app = A
  if (!recap || recap.opened || !litDays(recap).length) return ''
  return `<button class="recap-card" ${tap(() => openRecap(app), 'recap.open')}><span class="v g4 grow"><span class="d24">${X('Your week', 'Teidän viikkonne')}</span><span class="s15 w4 muted">${esc(litText(litDays(recap).length))}</span></span><span class="mini">${weekHouse(litDays(recap))}</span></button>`
}
const recapLink = store => when(store.recap, () => linkRow(D('Our weeks', 'Viikkomme'), 'house', () => store.path.push({ name: 'weeks' }), 'weeks.open'))

PAGES.weeks = (route, { back, key }) => {
  const { store } = A, app = A, { recap } = store, { monday } = recap
  const week = (days, n, on) => `<${on ? 'button' : 'div'} class="week-tile" ${on ? tap(on, 'weeks.week') : ''}>${weekHouse(days)}<span class="s15">${X('Week', 'Viikko')} ${weekNumber(addDays(monday, -7 * n))}</span><span class="detail">${esc([days.length === 1 ? D('1 day', '1 päivä') : D(`${days.length} days`, `${days.length} päivää`), !n && recap.moment.trim()].filter(Boolean).join(' · '))}</span></${on ? 'button' : 'div'}>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g4"><h1 class="t-page">${X('Our weeks', 'Viikkomme')}</h1><p class="s15 w4 muted">${X('A new house for every week.', 'Jokaisesta viikosta oma talonsa.')}</p></div><div class="week-grid">${week(litDays(recap), 0, () => openRecap(app))}${recap.earlier.map((days, i) => week(days, i + 1)).join('')}</div></div>`)
}

// MARK: The morning and evening briefing (also a draft)

const openBrief = (app, part) => { app.local.brief = { part, playing: false }; app.special = SPECIAL.brief }
function briefLines(store, part) {
  const line = (ic, title, text) => ({ ic, title, text }), { bring } = store.kitchen, out = [], evening = part === 'evening', date = evening ? addDays(now(), 1) : now()
  const tasks = store.board.tasks.filter(t => !t.completed), due = store.board.routines.filter(r => isDue(r) && r.owner === store.me && r.id !== store.plan.round), done = [...store.board.routines.filter(doneToday).map(r => r.title), ...store.board.tasks.filter(t => t.completed && isToday(t.completed)).map(t => t.title)]
  if (evening) out.push(line('checkmark.circle', D('Today', 'Tänään'), done.length ? D(`You two got done: ${done.join(', ')}.`, `Saitte tehtyä: ${done.join(', ')}.`) : D('It was an ordinary day, and that’s enough.', 'Tavallinen päivä, ja se riittää.')))
  for (const e of store.eventsOn(date)) out.push(line('calendar', e.title, `${e.allDay ? '' : D(`At ${fmt(e.start, 'time')}`, `Klo ${fmt(e.start, 'time')}`)}, ${e.members.join(D(' and ', ' ja '))}.${bring[e.id] ? D(` Bring: ${bring[e.id]}.`, ` Mukaan: ${bring[e.id]}.`) : ''}`))
  const waiting = tasks.filter(t => t.waiting).sort((a, b) => a.waiting - b.waiting)[0]
  if (waiting) out.push(line('bubble.left', D('Waiting for a reply', 'Odottaa vastausta'), D(`${waiting.title}: ${between(waiting.waiting, now())} days.`, `${waiting.title}: ${between(waiting.waiting, now())} päivää.`)))
  if (!evening && due[0]) out.push(line('sparkles', D('One small thing', 'Päivän pieni siivous'), `${due[0].title}, ${L('%lld min', due[0].minutes)}.`))
  const ask = tasks.find(t => t.owner === store.partner && t.help === 'ask')
  if (!evening && ask) out.push(line('heart', D(`${store.partner} would like help`, `${store.partner} toivoo apua`), `${ask.title}.`))
  return out
}
function speak(lines, done) {
  const voice = self.speechSynthesis
  if (!voice || !self.SpeechSynthesisUtterance) return
  voice.cancel()
  if (!lines) return
  const say = new SpeechSynthesisUtterance(lines.map(l => `${l.title}. ${l.text}`).join(' '))
  say.lang = LANG === 'fi' ? 'fi-FI' : 'en-US'; say.onend = done
  voice.speak(say)
}
SPECIAL.brief = () => {
  const { store } = A, app = A, s = A.state('brief', { part: 'morning', playing: false }), evening = s.part === 'evening', lines = briefLines(store, s.part), close = () => { speak(null); app.special = null }
  const play = () => { s.playing = !s.playing; speak(s.playing ? lines : null, () => app.run(() => { s.playing = false })) }
  return `<div class="recap ${evening ? '' : 'dawn'}"><div class="h between" style="padding:10px 24px"><span class="s15 w4 muted">${esc(clockText(evening ? 1230 : 435))} · ${evening ? X('two minutes', 'kaksi minuuttia') : X('one minute', 'yksi minuutti')}</span>${closeButton(close)}</div>
    ${scroll('brief' + s.part, `<div class="page edge v g24" style="padding-top:12px"><div class="v g16"><h1 class="t-page">${evening ? X('Good evening', 'Hyvää iltaa') : X('Good morning', 'Hyvää huomenta')}, ${esc(store.me)}</h1><div>${little(s.playing ? D('Stop', 'Lopeta') : D('Listen', 'Kuuntele'), play, { dark: true, id: 'brief.play' })}</div></div>
      <div class="v g24">${each(lines, l => `<div class="h g14 top"><span class="w22 brief-ic">${icon(l.ic, 19)}</span><span class="v g3 grow"><span class="d20">${esc(l.title)}</span><span class="s17 w4 muted">${esc(l.text)}</span></span></div>`)}</div>
      ${when(evening, () => `<div class="panel v g12"><span class="s17 w4">${X('Is something on your mind?', 'Pyöriikö jokin mielessä?')}</span><div>${little(D('Say it out loud', 'Sano se ääneen'), () => { speak(null); openDump(app) }, { id: 'brief.dump' })}</div></div>`)}</div>`)}
    <div class="v g6" style="padding:8px 24px 34px">${primary(evening ? D('Good night', 'Hyvää yötä') : D('Off we go', 'Päivä käyntiin'), close, { id: 'brief.done' })}<button class="s15 muted m44 center" ${tap(() => { close(); app.present('briefset') }, 'brief.settings')}>${X('When does this come?', 'Milloin tämä tulee?')}</button></div></div>${statusBar()}<div class="home-bar"></div>`
}
SHEETS.briefset = { view: (props, sheet) => {
  const { store } = A, b = store.briefs, time = (k, title, ic) => [cellToggle(title, b[k].on, v => { b[k].on = v }, { ic, id: 'brief.' + k }), b[k].on && cellStepper(D(`At ${clockText(b[k].at)}`, `Klo ${clockText(b[k].at)}`), b[k].at, v => { b[k].at = v }, { min: 300, max: 1425, by: 15 })]
  return navBar({ title: D('Briefing', 'Briefaus'), end: navText(L('Done'), () => A.dismiss(), { bold: true, id: 'briefset.done' }) }) + scroll(sheet.id, `<div class="form">${cells(time('morning', D('In the morning', 'Aamulla'), 'sun.max'))}${cells(time('evening', D('In the evening', 'Illalla'), 'moon'), { foot: D('Comes as a notification to this iPhone. Each of you chooses your own times.', 'Tulee ilmoituksena tähän iPhoneen. Kumpikin valitsee omat aikansa.') })}</div>`)
} }
const dayHome = store => !store.briefs ? '' : `<div class="h g8 day-cards"><button ${tap(() => openBrief(A, 'morning'), 'brief.morning')}>${icon('sun.max', 20)}<span>${X('Morning', 'Aamu')}</span></button><button ${tap(() => openBrief(A, 'evening'), 'brief.evening')}>${icon('moon', 20)}<span>${X('Evening', 'Ilta')}</span></button><button ${tap(() => openDump(A), 'dump.open')}>${icon('mic', 20)}<span>${X('Empty my head', 'Kaada ajatukset')}</span></button></div>`
const sampleBriefs = store => { store.briefs = { morning: { on: true, at: 435 }, evening: { on: true, at: 1230 } } }
