// A DRAFT, not in the app yet: responsibilities ("Vastuut"), where one keeps theirs and the other sees early where a hand is useful.
// Everything open is always visible to both. “I’ll do it” only means that no help is needed.
// It shows only in the Draft views of screens.js, which set store.help. Its texts are here, not in the app's catalog, until it's approved.
'use strict'

const D = (en, fi) => LANG === 'fi' ? fi : en
const X = (en, fi) => esc(D(en, fi))

// MARK: Sample data

const newArea = (title, icon, owner, more = {}) => ({ id: uid(), title, icon, owner, about: '', pieces: [], know: '', heavy: false, own: false, ...more })

function sampleHelp(store, viewer = 'Mikko') {
  const day = n => at(addDays(now(), n), 9), created = addDays(now(), -5)
  const areas = {
    clothes: newArea(D('Ella’s clothes', 'Ellan vaatteet'), 'tshirt', 'Anna', { about: D('Sizes, what’s missing, buying, and passing on what’s too small.', 'Koot, puuttuvat vaatteet, hankinnat ja pieneksi jääneiden kierrätys.'), pieces: [D('Measure Ella’s height and feet', 'Mittaa Ellan pituus ja jalat'), D('Take the small ones to the flea market', 'Vie pienet vaatteet kirpparille')], know: D('Size 128, shoes 32.', 'Koko 128, kengät 32.') }),
    school: newArea(D('Daycare and school', 'Päiväkoti ja koulu'), 'backpack', 'Anna', { about: D('Messages, absences, meetings and forms.', 'Viestit, poissaolot, tapaamiset ja lomakkeet.'), pieces: [D('Read this week’s messages', 'Lue viikon viestit'), D('Tell them about absences', 'Ilmoita poissaolot')], know: D('Both of you can be contact persons. Messages then reach both.', 'Molemmat voivat olla yhteyshenkilöitä. Silloin viestit tulevat kummallekin.') }),
    party: newArea(D('Parties and gifts', 'Juhlat ja lahjat'), 'gift', 'Anna', { about: D('Invitations, food, gift ideas and the place.', 'Kutsut, tarjoilut, lahjaideat ja tila.'), pieces: [D('Bake for the party', 'Leivo juhliin'), D('Ask who’s coming', 'Kysy, ketkä tulevat')] }),
    hobbies: newArea(D('Hobbies', 'Harrastukset'), 'bag', 'Anna', { about: D('Finding them, signing up, absences and gear.', 'Etsiminen, ilmoittautumiset, poissaolot ja varusteet.'), pieces: [D('Pack the bag the night before', 'Pakkaa kassi edellisenä iltana')] }),
    home: newArea(D('Home repairs and insurance', 'Kodin huolto ja vakuutukset'), 'house', 'Anna', { about: D('The housing company, faults, claims and insurance.', 'Taloyhtiö, viat, korvaukset ja vakuutukset.'), pieces: [D('Call about what’s waiting', 'Soita avoimista asioista'), D('Compare insurance offers', 'Vertaa vakuutustarjouksia')], know: D('The service number is in Household memory.', 'Huollon numero on kodin muistissa.') }),
    health: newArea(D('My own health', 'Omat terveysasiat'), 'heart', 'Anna', { own: true }),
    days: newArea(D('Mornings and evenings', 'Aamut ja illat'), 'sun.max', 'Mikko', { about: D('Breakfast, daycare run, dinner and bedtime.', 'Aamupala, viennit ja haut, päivällinen ja nukutus.') }),
    cleaning: newArea(D('Cleaning', 'Siivous'), 'sparkles', 'Mikko', { about: D('The routines under Household.', 'Kodin rutiinit.') }),
  }
  const add = (area, title, more = {}) => { const task = newTask(title, areas[area].owner, { created, area: areas[area].id, help: 'show', waiting: null, ...more }); store.board.tasks.push(task); return task }
  store.board.tasks[0].area = areas.school.id
  store.board.tasks[0].help = 'show'
  add('home', D('Report the leaking tap', 'Ilmoita vuotavasta hanasta'), { waiting: addDays(now(), -6) })
  add('clothes', D('Buy winter boots for Ella, size 32', 'Osta Ellalle talvikengät, koko 32'), { due: day(5), why: D('The old ones are getting small', 'Vanhat käyvät pieniksi') })
  add('party', D('Ella’s birthday party', 'Ellan synttärit'), { due: day(18), help: 'ask', steps: [step(D('Send the invitations', 'Lähetä kutsut'), 'Anna'), step(D('Book the place', 'Varaa tila'), 'Anna', true), step(D('Order the cake', 'Tilaa kakku'), 'Anna'), step(D('Gift ideas for grandparents', 'Lahjaideat isovanhemmille'), 'Anna')] })
  add('hobbies', D('Sign up for spring swimming', 'Ilmoita kevään uimakouluun'), { due: day(11) })
  add('health', D('Book my own doctor’s appointment', 'Varaa oma lääkäriaika'), { help: 'own' })
  add('days', D('Take the bike in for service', 'Vie pyörä huoltoon'), { doing: true })
  store.board.tasks.find(t => t.area === areas.hobbies.id).doing = true
  store.letters = sampleMessages(areas)
  store.viewer = viewer
  store.help = { areas: Object.values(areas), done: null, later: {}, week: { sent: null, words: '' } }
  return areas
}

// MARK: What it does

const areaOf = (store, id) => store.help.areas.find(a => a.id === id)
const openIn = (store, area) => store.board.tasks.filter(t => t.area === area.id && !t.completed)
const openSteps = (task, name) => task.steps.filter(s => !s.done && s.owner === name)

/// Why a task of the other one is worth bringing up now, or null. The most useful has the lowest rank.
function helpReason(store, task) {
  const area = areaOf(store, task.area)
  if (!area || area.own || task.completed || (task.doing && task.help !== 'ask') || task.help === 'own' || task.helping || task.owner !== store.partner || task.steps.some(s => !s.done && s.owner === store.me)) return null
  const waited = task.waiting ? between(task.waiting, now()) : 0, left = task.due ? between(now(), task.due) : null
  const text = [
    task.help === 'ask' && D(`${task.owner} would like help`, `${task.owner} toivoo apua`),
    waited >= 5 && D(`No reply in ${waited} days`, `Ei vastausta ${waited} päivään`),
    task.why,
    left !== null && left <= 21 && (left < 0 ? L('Overdue') : left < 2 ? dueDay(task.due) : D(`${left} days left`, `${left} päivää aikaa`)),
  ].filter(Boolean)
  if (!text.length && !area.heavy) return null
  return { task, area, text: text.slice(0, 2).join(' · '), rank: (task.help === 'ask' ? 0 : waited >= 5 ? 20 : 40 + (left ?? 50)) - (area.heavy ? 15 : 0) }
}
const helpful = store => store.board.tasks.filter(t => !store.help.later[t.id]).map(t => helpReason(store, t)).filter(Boolean).sort((a, b) => a.rank - b.rank)

/// Takes the whole task or one step. The responsibility stays with its owner.
function takeHelp(store, task, item) {
  const thing = item ?? task, from = thing.owner, { help } = task
  thing.owner = store.me
  task.doing = item ? task.doing : false
  if (!item) task.helping = from
  store.help.done = {
    text: D(`You’re on “${thing.title}”. ${from} can see it.`, `Hoidat: ${thing.title}. ${from} näkee tämän.`),
    undo: () => { thing.owner = from; if (!item) delete task.helping; task.help = help },
  }
}
function offerHelp(store, task) {
  const steps = openSteps(task, task.owner)
  if (!steps.length) { takeHelp(store, task); return }
  menu([{ section: D('Which part will you take?', 'Minkä osan otat?') }, ...steps.map(s => ({ t: s.title, icon: 'checkmark.circle', id: 'help.step', on: () => takeHelp(store, task, s) })), { line: true }, { t: D('All of it', 'Koko tehtävän'), icon: 'checkmark', id: 'help.all', on: () => { for (const s of steps) s.owner = store.me; const all = steps, from = task.owner; takeHelp(store, task); const { undo } = store.help.done; store.help.done.undo = () => { undo(); for (const s of all) s.owner = from } } }])
}

// MARK: Pieces

const helpDone = store => when(store.help.done, () => `<div class="h g12" style="padding:4px 0 12px"><span class="w22 muted">${icon('checkmark', 14, '', 2)}</span><span class="grow s15 w4 muted">${esc(store.help.done.text)}</span><button class="violet s15 m44" ${tap(() => { store.help.done.undo(); store.help.done = null }, 'help.undo')}>${T('Undo')}</button></div>`)
function helpCard({ task, area, text }) {
  const { store } = A, part = openSteps(task, task.owner).length > 0
  return `<div class="v g10" style="padding:10px 0"><button class="h top g14" style="width:100%" ${tap(() => store.open({ kind: 'task', id: task.id }), 'help.open')}><span class="w22 violet" style="padding-top:2px">${icon(area.icon, 17)}</span><span class="v g4 grow"><span class="s17 w4">${esc(task.title)}</span><span class="detail">${esc([text, area.title].filter(Boolean).join(' · '))}</span></span></button>
    <div class="h g8" style="padding-left:36px">${little(part ? D('Take a part', 'Otan osan') : D('I’ll do this', 'Hoidan tämän'), () => offerHelp(store, task), { dark: true, id: 'help.take' })}${little(L('Not now'), () => { store.help.later[task.id] = true }, { id: 'help.later' })}</div></div>`
}
const draftStrip = store => `<div class="panel v g8" style="margin-bottom:12px;border-radius:16px"><span class="detail">${X('Draft. Whose phone are you looking at?', 'Vedos. Kenen puhelinta katsot?')}</span>${segments([...[store.board.household.second, store.board.household.first].map(n => [n, n]), ...(store.kitchen && store.kitchen.stage !== 'none' ? [['kitchen', D('Kitchen', 'Keittiö')]] : [])], store.me, name => { if (name === 'kitchen') return openKitchen(A); store.viewer = name; store.help.done = null }, 'help.viewer')}${when(store.recap, () => `<span class="detail" style="padding-top:6px">${X('How many days did something get done last week?', 'Monenako päivänä viime viikolla tehtiin jotain?')}</span>${segments([0, 1, 3, 6].map(n => [n, String(n)]), store.recap.count, n => sampleRecap(store, n), 'recap.count')}`)}${ideasLink(store)}</div>`

/// At the top of Home: where a hand is useful, or what the other one has taken on.
function helpHome(store) {
  if (!store.help) return ''
  const taken = store.board.tasks.filter(t => !t.completed && (t.helping === store.me || t.steps.some(s => !s.done && s.owner === store.partner && t.owner === store.me)))
  return draftStrip(store) + nowHome(store) + when(taken.length, () => `<div class="v">${heading(D(`${store.partner} is helping`, `${store.partner} auttaa`))}${each(taken, t => `<button class="row" ${tap(() => store.open({ kind: 'task', id: t.id }), 'help.taken')}><span class="w22 violet">${icon('checkmark.circle', 17)}</span>${rowText({ title: t.helping ? t.title : openSteps(t, store.partner).map(s => s.title).join(', '), detail: t.helping ? areaOf(store, t.area)?.title : t.title, owner: store.partner })}</button>`)}</div>`)
}
/// First among the suggestions on Home, in the same list as everything else Huushold brings up.
const helpAhead = store => !store.help ? '' : when(helpful(store).length || heavyRoutines(store).length || store.help.done, () => { const list = helpful(store), more = list.length - 2; return `<div class="v" style="padding-bottom:10px"><div class="h between s15 muted"><span>${X('You could help', 'Voisit auttaa')}</span><button class="m36" ${tap(() => { store.tab = 'household'; store.path = [{ name: 'areas' }] }, 'areas.open')}>${more > 0 ? X(`${more} more`, `${more} muuta`) : T('See all')}</button></div>${helpDone(store)}${each(list.slice(0, 2), helpCard)}${each(heavyRoutines(store).slice(0, 2), heavyCard)}</div>` })
/// Routines the other one has marked as heavy this week. Taking one is for this time only.
const heavyRoutines = store => (store.help?.week.routines ?? []).map(id => store.find('routine', id)).filter(r => r && r.owner === store.partner && !doneToday(r) && !store.help.later[r.id])
function heavyCard(r) {
  const { store } = A
  return `<div class="v g10" style="padding:10px 0"><div class="h top g14"><span class="w22 violet" style="padding-top:2px">${icon('sparkles', 17)}</span><span class="v g4 grow"><span class="s17 w4">${esc(r.title)}</span><span class="detail">${esc([D(`Heavy for ${r.owner} this week`, `${r.owner}: painaa tällä viikolla`), L('%lld min', r.minutes)].join(' · '))}</span></span></div>
    <div class="h g8" style="padding-left:36px">${little(D('I’ll do it this time', 'Hoidan tällä kertaa'), () => { const from = r.owner; r.owner = store.me; store.help.done = { text: D(`You’re on “${r.title}” this time. ${from} can see it.`, `Hoidat tällä kertaa: ${r.title}. ${from} näkee tämän.`), undo: () => { r.owner = from } } }, { dark: true, id: 'help.routine' })}${little(L('Not now'), () => { store.help.later[r.id] = true }, { id: 'help.later' })}</div></div>`
}
const helpLinks = store => !store.help ? '' : planLink(store) + laundryLink(store) + homefileLink(store) + brainLink(store) + canuseLink(store) + membersLink(store) + linkRow(D('Messages together', 'Viestit yhdessä'), 'bubble.left', () => store.path.push({ name: 'messages' }), 'messages.open') + linkRow(D('Responsibilities', 'Vastuut'), 'person.2', () => store.path.push({ name: 'areas' }), 'areas.open') + linkRow(D('What’s heavy this week?', 'Mikä painaa tällä viikolla?'), 'heart', () => A.present('helpweek'), 'help.week')

/// On a task's page: taking it, or for its owner how much the other one is asked in.
function helpTask(store, task) {
  const area = store.help && areaOf(store, task.area)
  if (!area || task.completed) return ''
  const open = `<button class="h g8 s15 w4 muted m36" ${tap(() => A.push('area', area.id), 'area.open')}>${icon(area.icon, 15)}${esc(area.title)}</button>`
  const doing = task.owner === store.me ? `<button class="h m44 s16 w4" role="switch" aria-checked="${!!task.doing}" ${tap(() => { task.doing = !task.doing }, 'task.doing')}><span class="grow">${X('I’m on it now', 'Työn alla nyt')}</span><span class="toggle ${task.doing ? 'on' : ''}"></span></button>` : task.doing ? `<span class="h g8 s15 violet">${icon('clock', 15)}${X(`${task.owner} is on it now`, `${task.owner} tekee tätä nyt`)}</span>` : ''
  const write = `<div>${little(D('Write a message together', 'Kirjoittakaa viesti yhdessä'), () => startMessage(store, { to: '', about: task.title, area: area.id }), { id: 'message.fromTask' })}</div>`
  if (task.helping) return `${open}${doing}<p class="s15 w4 muted">${X(`${task.owner} is helping ${task.helping}.`, `${task.owner} hoitaa tämän. Vastuu: ${task.helping}.`)}</p>`
  if (task.owner !== store.me) {
    const why = helpReason(store, task)
    return open + doing + helpDone(store) + (why ? `<div class="panel v g12">${when(why.text, `<p class="s15 w4">${esc(why.text)}</p>`)}<div>${little(openSteps(task, task.owner).length ? D('Take a part', 'Otan osan') : D('I’ll do this', 'Hoidan tämän'), () => offerHelp(store, task), { dark: true, id: 'help.take' })}</div></div>` : '') + write
  }
  if (area.owner !== store.me) return open + doing
  return `${open}${doing}<div class="panel v g10"><span class="s15">${X('Would you like help?', 'Kaipaatko apua?')}</span>${segments([['show', D('Can help', 'Voi auttaa')], ['ask', D('I’d like help', 'Toivon apua')], ['own', D('I’ll do it', 'Hoidan itse')]], task.help, v => { task.help = v }, 'help.choose')}
    <button class="h m44 s15 w4" role="switch" aria-checked="${!!task.waiting}" ${tap(() => { task.waiting = task.waiting ? null : now() }, 'help.waiting')}><span class="grow">${X('Waiting for a reply', 'Odottaa vastausta')}</span><span class="toggle ${task.waiting ? 'on' : ''}"></span></button><p class="detail">${X(`${store.partner} always sees what’s open, whichever you choose.`, `${store.partner} näkee keskeneräiset aina, valitsitpa minkä tahansa.`)}</p></div>${write}`
}

// MARK: Pages

PAGES.areas = (route, { back, key }) => {
  const { store } = A, { areas } = store.help
  const row = area => {
    const open = openIn(store, area), waiting = open.filter(t => t.waiting).length
    const detail = [open.length ? D(`${open.length} open`, `${open.length} kesken`) : D('Nothing open', 'Ei mitään kesken'), waiting && D('waiting for a reply', 'odottaa vastausta'), area.own && D('no help needed', 'ei tarvitse apua')].filter(Boolean).join(' · ')
    return `<button class="row" ${tap(() => A.push('area', area.id), 'area.open')}><span class="w22 ${area.heavy ? 'violet' : 'muted'}">${icon(area.icon, 17)}</span>${rowText({ title: area.title, detail })}${when(area.heavy, `<span class="s14 violet fix">${X('Heavy now', 'Painaa nyt')}</span>`)}</button>`
  }
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g4"><h1 class="t-page">${X('Responsibilities', 'Vastuut')}</h1><p class="s15 w4 muted">${X('Each keeps their own. Both see what’s going on, so either can lend a hand early.', 'Kumpikin pitää omansa. Molemmat näkevät, mitä on kesken, joten toinen ehtii auttaa ajoissa.')}</p></div>
    ${each([store.partner, store.me], name => { const list = areas.filter(a => a.owner === name); return when(list.length, () => `<div class="v">${heading(name, avatar(name))}${each(list, row)}</div>`) })}
    ${addRow(areas.length ? D('Add a responsibility', 'Lisää vastuu') : D('Add your first responsibility', 'Lisää ensimmäinen vastuu'), () => A.present('area'), 'area.add')}</div>`)
}

PAGES.area = ({ id }, { back, key }) => {
  const { store } = A, area = areaOf(store, id)
  if (!area) return navBar({ back })
  const mine = area.owner === store.me, open = openIn(store, area), tags = { ask: D('Would like help', 'Toivoo apua'), own: D('No help needed', 'Ei tarvitse apua') }
  const row = t => { const waited = t.waiting && between(t.waiting, now()); return `<button class="row" ${tap(() => A.push('task', t.id), 'area.task')}>${rowText({ title: t.title, detail: [t.doing && D('In progress', 'Työn alla'), tags[t.help], t.waiting && (waited ? D(`no reply in ${waited} days`, `ei vastausta ${waited} päivään`) : D('waiting for a reply', 'odottaa vastausta')), t.due && dueDay(t.due)].filter(Boolean).join(' · '), owner: t.owner })}</button>` }
  const piece = text => `<div class="row"><span class="grow s16 w4">${esc(text)}</span>${mine ? '' : little(D('I’ll do this', 'Hoidan tämän'), () => { const task = newTask(text, store.me, { area: area.id, helping: area.owner, help: 'show', waiting: null }); store.board.tasks.push(task); store.help.done = { text: D(`You’re on “${text}”.`, `Hoidat: ${text}.`), undo: () => { store.board.tasks = store.board.tasks.filter(t => t !== task) } } }, { id: 'area.piece', off: open.some(t => t.title === text) })}</div>`
  const toggle = (title, k, tid) => `<button class="h m44 s16 w4" role="switch" aria-checked="${area[k]}" ${tap(() => { area[k] = !area[k]; if (area[k]) area[k === 'own' ? 'heavy' : 'own'] = false }, tid)}><span class="grow">${esc(title)}</span><span class="toggle ${area[k] ? 'on' : ''}"></span></button>`
  return navBar({ back, end: mine ? iconButton('pencil', L('Edit'), () => A.present('area', { id }), { id: 'area.edit' }) : '' }) + scroll(key, `<div class="page edge v g24"><div class="v g10"><h1 class="t-page">${esc(area.title)}</h1><span class="h g7 s14 w4 muted">${avatar(area.owner)}${esc(area.owner)}${when(area.heavy, `<span class="violet"> · ${X('Heavy now', 'Painaa nyt')}</span>`)}</span>${when(area.about, `<p class="s16 w4">${esc(area.about)}</p>`)}</div>
    ${when(mine, () => `<div class="panel v">${toggle(D('This is heavy right now', 'Tämä painaa juuri nyt'), 'heavy', 'area.heavy')}${toggle(D('I’ll handle this alone', 'Hoidan tämän itse'), 'own', 'area.own')}</div>`)}
    ${helpDone(store)}
    <div class="v">${heading(D('Open', 'Kesken'))}${open.length ? each(open, row) : `<div class="h s15 w4 muted m44">${X('Nothing open', 'Ei mitään kesken')}</div>`}</div>
    ${when(area.pieces.length, () => `<div class="v">${heading(D('What helps', 'Mikä auttaa'))}${each(area.pieces, piece)}</div>`)}
    ${when(area.know, () => `<div class="v">${heading(D('Good to know', 'Hyvä tietää'))}<p class="s16 w4 pre">${esc(area.know)}</p></div>`)}</div>`)
}

SHEETS.area = { view: ({ id }, sheet) => {
  const { store } = A, known = id && areaOf(store, id), s = A.state(sheet.id, known ? { title: known.title, about: known.about, pieces: known.pieces.join('\n'), know: known.know } : { title: '', about: '', pieces: '', know: '' })
  const save = () => { const values = { ...s, title: s.title.trim(), pieces: s.pieces.split('\n').map(t => t.trim()).filter(Boolean) }; known ? Object.assign(known, values) : store.help.areas.push(newArea('', 'person', store.me, values)); A.dismiss() }
  const box = (k, label, hint, rows) => `<div class="v g6"><span class="s14 muted">${esc(label)}</span>${field({ k: 'area.' + k, id: 'area.' + k, multi: rows > 1, rows, cls: 'list-field', value: s[k], hint, on: v => { s[k] = v } })}</div>`
  return libraryFrame(sheet.id, known ? L('Edit') : D('New responsibility', 'Uusi vastuu'), box('title', D('Name', 'Nimi'), D('Hobbies', 'Harrastukset'), 1) + box('about', D('What it includes', 'Mitä siihen kuuluu'), D('Signing up, absences, gear', 'Ilmoittautumiset, poissaolot, varusteet'), 2) + box('pieces', D('What would help, one per line', 'Mikä auttaisi, yksi riville'), D('Pack the bag the night before', 'Pakkaa kassi edellisenä iltana'), 3) + box('know', D('Good to know', 'Hyvä tietää'), D('Contacts, sizes, habits', 'Yhteystiedot, koot, tavat'), 2), L('Save'), save, !s.title.trim(), 'area.save')
} }

/// Once a week. One marks what weighs, and the other then sees the parts worth taking.
SHEETS.helpweek = { view: (props, sheet) => {
  const { store } = A, { help } = store, mine = help.areas.filter(a => a.owner === store.me && !a.own), s = A.state(sheet.id, { heavy: mine.filter(a => a.heavy).map(a => a.id), words: help.week.by === store.me ? help.week.words : '', routines: help.week.by === store.me ? help.week.routines ?? [] : [] }), own = store.board.routines.filter(r => r.owner === store.me && !r.paused)
  const theirs = help.week.by === store.partner, heavy = help.areas.filter(a => a.owner === store.partner && a.heavy), list = helpful(store)
  const send = () => { for (const a of mine) a.heavy = s.heavy.includes(a.id); help.week = { by: store.me, words: s.words.trim(), routines: s.routines }; A.dismiss() }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(D('This week', 'Tämä viikko'))}
    ${when(theirs, () => `<div class="panel v g10"><span class="h g8 s15">${avatar(store.partner)}${X(`${store.partner}: what’s heavy now`, `${store.partner}: mikä painaa nyt`)}</span><p class="d20">${esc(heavy.length || heavyRoutines(store).length ? [...heavy, ...heavyRoutines(store)].map(a => a.title).join(' · ') : D('Nothing in particular', 'Ei mikään erityisesti'))}</p>${when(help.week.words, `<p class="s16 w4">“${esc(help.week.words)}”</p>`)}</div>`)}
    ${when(list.length || heavyRoutines(store).length || help.done, () => `<div class="v">${heading(D('Choose what you’ll take', 'Valitse, mihin tartut'))}${helpDone(store)}${each(list.slice(0, 3), helpCard)}${each(heavyRoutines(store), heavyCard)}</div>`)}
    <div class="v g12">${heading(D('What’s heavy for you right now?', 'Mikä sinua painaa juuri nyt?'))}<div class="h wrap g8">${each(mine, a => { const on = s.heavy.includes(a.id); return `<button class="cap ${on ? 'on' : ''}" aria-pressed="${on}" ${tap(() => { s.heavy = on ? s.heavy.filter(x => x !== a.id) : [...s.heavy, a.id] }, 'week.area')}>${icon(a.icon, 14)}${esc(a.title)}</button>` })}</div>${when(own.length, () => `<span class="detail">${X('Routines', 'Rutiinit')}</span><div class="h wrap g8">${each(own, r => { const on = s.routines.includes(r.id); return `<button class="cap ${on ? 'on' : ''}" aria-pressed="${on}" ${tap(() => { s.routines = on ? s.routines.filter(x => x !== r.id) : [...s.routines, r.id] }, 'week.routine')}>${icon('sparkles', 14)}${esc(r.title)}</button>` })}</div>`)}${field({ k: 'week.words', id: 'week.words', multi: true, rows: 2, cls: 'list-field', value: s.words, hint: D('What would help most? (optional)', 'Mikä auttaisi eniten? (ei pakollinen)'), on: v => { s.words = v } })}<p class="detail">${X(`${store.partner} sees this. Your responsibilities stay yours.`, `${store.partner} näkee tämän. Vastuusi pysyvät sinulla.`)}</p></div>
    ${primary(L('Done'), send, { ic: 'checkmark', id: 'week.send' })}</div>`)
} }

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

// MARK: Everything open, whoever has it (also a draft)

/// Tasks, parts of them, routines due and messages not finished, each with who has it and how it stands.
function openThings(store) {
  const all = [], add = (who, title, state, detail, ic, open) => all.push({ who, title, state, detail, ic, open })
  const stands = t => t.doing ? 'doing' : t.waiting ? 'waiting' : 'next'
  for (const t of store.board.tasks.filter(t => !t.completed)) {
    const area = areaOf(store, t.area), open = () => store.open({ kind: 'task', id: t.id }), waited = t.waiting ? between(t.waiting, now()) : 0
    add(t.owner, t.title, stands(t), [waited > 0 && D(`${waited} days`, `${waited} päivää`), t.due && dueDay(t.due), area?.title].filter(Boolean).join(' · '), area?.icon ?? 'checkmark.circle', open)
    for (const s of t.steps) if (!s.done && s.owner !== t.owner) add(s.owner, s.title, 'next', t.title, area?.icon ?? 'checkmark.circle', open)
  }
  for (const m of store.letters.filter(m => !isBlank(m) && (!m.sent || m.waiting))) add(m.sent ? m.sentBy : m.by, D(`Message: ${m.to || m.about}`, `Viesti: ${m.to || m.about}`), m.sent ? 'waiting' : 'doing', m.about, 'bubble.left', () => { store.path.push({ name: 'message', id: m.id }) })
  for (const r of store.board.routines.filter(isDue)) add(r.owner, r.title, 'next', `${r.room} · ${L('%lld min', r.minutes)}`, 'sparkles', () => A.present(routineSheet(store), { id: r.id }))
  return all
}
function nowHome(store) {
  const all = openThings(store), looks = store.letters.filter(m => m.look === store.me && !m.sent)
  const row = name => {
    const theirs = all.filter(x => x.who === name), now = theirs.filter(x => x.state === 'doing'), rest = theirs.length - now.length
    return `<button class="h top g14" style="width:100%;padding:9px 0" ${tap(() => { A.state('open', { who: '' }).who = name; store.path.push({ name: 'open' }) }, 'open.person')}><span style="width:30px" class="fix">${avatar(name, 30)}</span><span class="v g4 grow">${now.length ? each(now, x => `<span class="s17 w4">${esc(x.title)}</span>`) : `<span class="s17 w4 muted">${X('Nothing in progress', 'Ei mitään työn alla')}</span>`}<span class="detail">${rest ? X(`${rest} more open`, `${rest} muuta kesken`) : X('Nothing else open', 'Ei muuta kesken')}</span></span></button>`
  }
  return `<div class="v">${heading(D('In progress now', 'Työn alla nyt'), `<button ${tap(() => { A.state('open', { who: '' }).who = ''; store.path.push({ name: 'open' }) }, 'open.all')}>${T('See all')}</button>`)}${row(store.partner)}${row(store.me)}</div>`
    + when(looks.length, () => `<div class="v">${each(looks, m => `<button class="panel h g14" style="width:100%" ${tap(() => store.path.push({ name: 'message', id: m.id }), 'message.look')}><span class="w22 violet">${icon('bubble.left', 18)}</span><span class="v g3 grow"><span class="s16 w4">${X(`${store.partner} asks: does this look right?`, `${store.partner} kysyy: onko tämä hyvä?`)}</span><span class="detail">${esc([m.to, m.about].filter(Boolean).join(' · '))}</span></span>${icon('chevron.right', 13, 'muted', 2)}</button>`)}</div>`)
}
PAGES.open = (route, { back, key }) => {
  const { store } = A, s = A.state('open', { who: '' }), all = openThings(store).filter(x => !s.who || x.who === s.who)
  const groups = [['doing', D('In progress', 'Työn alla')], ['waiting', D('Waiting for a reply', 'Odottaa vastausta')], ['next', D('Not started', 'Aloittamatta')]].map(([state, title]) => [title, all.filter(x => x.state === state)]).filter(g => g[1].length)
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g12"><h1 class="t-page">${X('Open', 'Kesken')}</h1><p class="s15 w4 muted">${X('Everything unfinished, whoever has it. You both see the same.', 'Kaikki keskeneräinen, olipa se kummalla tahansa. Näette molemmat saman.')}</p>${segments([['', L('Everyone')], [store.partner, store.partner], [store.me, store.me]], s.who, v => { s.who = v }, 'open.who')}</div>
    ${each(groups, ([title, list]) => `<div class="v">${heading(title, `<span>${list.length}</span>`)}${each(list, x => `<button class="row" ${tap(x.open, 'open.thing')}><span class="w22 muted">${icon(x.ic, 17)}</span>${rowText({ title: x.title, detail: x.detail, owner: x.who })}</button>`)}</div>`)}
    ${when(!groups.length, `<p class="s15 w4 muted">${T('Nothing open. Nice.')}</p>`)}</div>`)
}

// MARK: Messages written together (also a draft)

const newMessage = (by, more = {}) => ({ id: uid(), to: '', about: '', area: null, by, ideas: [], text: '', edited: null, look: null, sent: null, sentBy: null, waiting: false, old: [], ...more })
const isBlank = m => !m.to.trim() && !m.text.trim() && !m.ideas.length
const signed = () => D('Best regards,\nAnna and Mikko', 'Terveisin\nAnna ja Mikko')
function sampleMessages(areas) {
  return [
    newMessage('Anna', { to: D('Daycare', 'Päiväkoti'), about: D('Ella’s meeting', 'Ellan vasukeskustelu'), area: areas.school.id, look: 'Mikko', ideas: [{ who: 'Anna', text: D('Tuesday afternoon works for both', 'Tiistai-iltapäivä sopii molemmille') }, { who: 'Mikko', text: D('Thursday doesn’t work', 'Torstai ei käy') }], text: D('Hi!\n\nTuesday afternoon works for both of us for Ella’s meeting. Unfortunately Thursday doesn’t work.\n\n', 'Hei!\n\nEllan vasukeskusteluun sopii meille molemmille tiistai-iltapäivä. Torstai ei valitettavasti käy.\n\n') + signed(), edited: { who: 'Anna', at: new Date(now() - 25 * 60000) } }),
    newMessage('Anna', { to: D('Guests’ parents', 'Vieraiden vanhemmat'), about: D('Ella’s birthday party', 'Ellan synttärit'), area: areas.party.id, ideas: [{ who: 'Anna', text: D('the party is on Saturday from 2 to 4', 'juhlat ovat lauantaina klo 14–16') }, { who: 'Mikko', text: D('please tell us about allergies', 'kertokaa allergioista') }, { who: 'Anna', text: D('no need to bring a big present', 'isoa lahjaa ei tarvitse tuoda') }] }),
    newMessage('Anna', { to: D('Housing company', 'Huoltoyhtiö'), about: D('Leaking tap', 'Vuotava hana'), area: areas.home.id, text: D('Hi!\n\nOur kitchen tap is leaking. When could someone come and look at it?\n\n', 'Hei!\n\nKeittiön hanamme vuotaa. Milloin joku pääsisi katsomaan sitä?\n\n') + signed(), edited: { who: 'Mikko', at: addDays(now(), -2) }, sent: addDays(now(), -2), sentBy: 'Mikko', waiting: true }),
  ]
}
function startMessage(store, values) { const m = newMessage(store.me, values); store.letters.unshift(m); A.focus = 'message.to'; A.push('message', m.id) }

/// Stands in for the AI here: joins the ideas into a message, and changes the tone without touching what was written by hand.
const sentence = text => upper(text.trim()).replace(/([^.!?])$/, '$1.')
const fromIdeas = m => `${D('Hi!', 'Hei!')}\n\n${m.ideas.map(i => sentence(i.text)).join(' ')}\n\n${signed()}`
const KIND = () => [D('We hope your week has gone well.', 'Toivottavasti viikkonne on sujunut mukavasti.'), D('Thank you in advance!', 'Kiitos jo etukäteen!')]
function toned(text, kind) {
  const [open, close] = KIND()
  const plain = text.replace(open + ' ', '').replace('\n\n' + close, '')
  if (!kind) return plain
  const parts = plain.split('\n\n')
  if (parts.length < 2) return `${open} ${plain}\n\n${close}`
  parts[1] = `${open} ${parts[1]}`
  parts.splice(parts.length > 2 ? -1 : parts.length, 0, close)
  return parts.join('\n\n')
}
function rewrite(store, m, text) { if (text === m.text) return; if (m.text) m.old.push({ text: m.text, edited: m.edited }); m.text = text; m.edited = { who: store.me, at: now() } }

PAGES.messages = (route, { back, key }) => {
  const { store } = A, list = store.letters.filter(m => !isBlank(m)), open = list.filter(m => !m.sent), sent = list.filter(m => m.sent)
  const stand = m => m.sent ? (m.waiting ? D(`Waiting for a reply, ${between(m.sent, now())} days`, `Odottaa vastausta, ${between(m.sent, now())} päivää`) : D('Sent', 'Lähetetty')) : m.look === store.me ? D(`${store.partner} asks you to look`, `${store.partner} pyytää sinua katsomaan`) : m.look ? D(`${store.partner} will look`, `${store.partner} katsoo vielä`) : m.text ? D('Draft', 'Luonnos') : D('Ideas', 'Ideoita')
  const row = m => `<button class="row" ${tap(() => A.push('message', m.id), 'message.open')}>${rowText({ title: m.to || m.about || D('New message', 'Uusi viesti'), detail: [stand(m), m.to && m.about].filter(Boolean).join(' · '), owner: m.edited?.who ?? m.by })}${when(m.look === store.me && !m.sent, '<i class="look-dot"></i>')}</button>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g4"><h1 class="t-page">${X('Messages together', 'Viestit yhdessä')}</h1><p class="s15 w4 muted">${X('Think out loud here. Either of you can edit and send.', 'Ideoikaa täällä. Kumpi tahansa voi muokata ja lähettää.')}</p></div>
    <div class="v">${each(open, row)}${addRow(D('New message', 'Uusi viesti'), () => startMessage(store, {}), 'message.add')}</div>${when(sent.length, () => `<div class="v">${heading(D('Sent', 'Lähetetyt'))}${each(sent, row)}</div>`)}</div>`)
}

PAGES.message = ({ id }, { back, key }) => {
  const { store } = A, app = A, m = store.letters.find(x => x.id === id)
  if (!m) return navBar({ back })
  const s = A.state('message' + id, { idea: '', before: null }), addIdea = () => { const text = s.idea.trim(); s.idea = ''; if (text) { m.ideas.push({ who: store.me, text }); app.focus = 'message.idea' } }
  const sending = name => () => alertBox({ title: D('Did you send it?', 'Lähetitkö viestin?'), text: D(`The app would open ${name} with the text ready. It can’t see whether you sent it.`, `Sovellus avaisi kohteen ${name} teksti valmiina. Se ei näe, lähetitkö viestin.`), buttons: [{ t: D('Not yet', 'En vielä') }, { t: D('Yes', 'Kyllä'), main: true, on: () => Object.assign(m, { sent: now(), sentBy: store.me, waiting: true, look: null }) }] })
  const send = () => menu([{ t: S('Messages', 'Viestit'), icon: 'bubble.left', on: sending(S('Messages', 'Viestit')) }, { t: 'WhatsApp', icon: 'bubble.left', on: sending('WhatsApp') }, { t: S('Mail', 'Mail'), icon: 'square.and.arrow.up', on: sending('Mail') }, { t: D('Copy, for a daycare app for example', 'Kopioi, esim. päiväkodin sovellukseen'), icon: 'doc.on.doc', on: () => { navigator.clipboard?.writeText(m.text).catch(() => {}); sending(D('the other app', 'toinen sovellus'))() } }])
  const chip = (title, ic, on, tid) => `<button class="cap" ${tap(on, tid)}>${icon(ic, 14)}${esc(title)}</button>`
  const remove = () => confirmBox(D('Delete this message?', 'Poistetaanko viesti?'), L('Delete'), () => { store.letters = store.letters.filter(x => x !== m); back.on() })
  return navBar({ back, end: iconButton('trash', L('Delete'), remove, { id: 'message.delete' }) }) + scroll(key, `<div class="page edge v g24">
    <div class="v g6">${m.sent ? `<h1 class="t-page">${esc(m.to)}</h1>` : field({ k: 'message.to', id: 'message.to', cls: 't-page', value: m.to, hint: D('Who is it to?', 'Kenelle?'), on: v => { m.to = v } })}${m.sent ? `<p class="s16 w4 muted">${esc(m.about)}</p>` : field({ k: 'message.about', id: 'message.about', value: m.about, hint: D('What is it about?', 'Mitä asia koskee?'), on: v => { m.about = v } })}</div>
    ${when(m.sent, () => `<div class="panel v g10"><span class="h g8 s15">${avatar(m.sentBy)}${X(`${m.sentBy} sent this`, `${m.sentBy} lähetti`)} · ${esc(dueDay(m.sent))}</span><button class="h m44 s16 w4" role="switch" aria-checked="${m.waiting}" ${tap(() => { m.waiting = !m.waiting }, 'message.waiting')}><span class="grow">${X('Waiting for a reply', 'Odottaa vastausta')}</span><span class="toggle ${m.waiting ? 'on' : ''}"></span></button></div><p class="s17 w4 pre select">${esc(m.text)}</p>`)}
    ${when(!m.sent, () => `
    ${when(m.look === store.me, () => `<div class="panel v g12"><span class="h g8 s16 w4">${avatar(store.partner)}${X(`${store.partner} asks: does this look right?`, `${store.partner} kysyy: onko tämä hyvä?`)}</span><div>${little(D('Looks good', 'Hyvä näin'), () => { m.look = null; m.ok = store.me }, { dark: true, id: 'message.ok' })}</div></div>`)}
    <div class="v">${heading(D('What should it say?', 'Mitä pitäisi sanoa?'))}${each(m.ideas, (i, n) => `<div class="h g12" style="min-height:42px">${avatar(i.who, 22)}<span class="grow s16 w4">${esc(i.text)}</span><button class="sq faint" aria-label="${T('Remove')}" ${tap(() => { m.ideas.splice(n, 1) }, 'message.idea.remove')}>${icon('xmark', 12)}</button></div>`)}
      <div class="h g12 m44">${icon('plus', 17, 'muted')}${field({ k: 'message.idea', id: 'message.idea', value: s.idea, hint: D('Add an idea', 'Lisää idea'), on: v => { s.idea = v }, enter: addIdea, blur: () => { addIdea(); app.focus = null } })}</div>
      ${when(m.ideas.length && !m.text, () => `<div style="padding-top:10px">${primary(D('Write it from these', 'Kirjoita näistä viesti'), () => rewrite(store, m, fromIdeas(m)), { ic: 'sparkles', id: 'message.write' })}</div>`)}</div>
    ${when(m.text || !m.ideas.length, () => `<div class="v g12">${heading(D('The message', 'Viesti'), m.old.length ? `<button ${tap(() => { const last = m.old.pop(); m.text = last.text; m.edited = last.edited }, 'message.previous')}>${X('Previous version', 'Edellinen versio')}</button>` : '')}
      ${field({ k: 'message.text', id: 'message.text', multi: true, rows: 7, cls: 'list-field', value: m.text, hint: D('Write here', 'Kirjoita tähän'), focus: () => { s.before = { text: m.text, edited: m.edited } }, on: v => { m.text = v; m.edited = { who: store.me, at: now() } }, blur: () => { if (s.before?.text && s.before.text !== m.text) m.old.push(s.before); s.before = null } })}
      ${when(m.edited, () => `<span class="h g7 detail">${avatar(m.edited.who, 18)}${X(`Edited by ${m.edited.who}`, `Muokkasi ${m.edited.who}`)} · ${esc(ago(m.edited.at))}${m.ok ? ` · ${X(`${m.ok} says it’s good`, `Hyvä näin: ${m.ok}`)}` : ''}</span>`)}
      ${when(m.text, () => `<div class="h wrap g8">${m.ideas.length ? chip(D('Rewrite from ideas', 'Kirjoita ideoista uudelleen'), 'sparkles', () => rewrite(store, m, fromIdeas(m)), 'message.rewrite') : ''}${chip(D('Warmer', 'Ystävällisempi'), 'heart', () => rewrite(store, m, toned(toned(m.text), true)), 'message.warmer')}${chip(D('Shorter', 'Lyhyempi'), 'minus', () => rewrite(store, m, toned(m.text)), 'message.shorter')}</div>`)}</div>`)}
    ${when(m.text, () => `<div class="v g10">${primary(D('Send', 'Lähetä'), send, { ic: 'square.and.arrow.up', id: 'message.send' })}${m.look === store.partner ? `<p class="s15 w4 muted center m36">${X(`${store.partner} has been asked to look.`, `${store.partner} sai pyynnön katsoa.`)}</p>` : m.look ? '' : primary(D(`Ask ${store.partner} to look`, `Kysy vielä: ${store.partner}`), () => { m.look = store.partner; m.ok = null }, { plain: true, id: 'message.ask' })}</div>`)}`)}</div>`)
}

// MARK: The home’s display (also a draft)
// An old iPhone in the kitchen with its own Apple account. The home has two adults and may have a display. It's nobody: it can't be given tasks,
// and a tick on it asks who did it. Events aren't synced by Huushold, so its account needs the family calendar too.

function sampleKitchen(store, more = {}) {
  const tomorrow = addDays(startOf(now()), 1)
  store.addedEvents.push({ id: 'draft-library', title: D('Ella’s library day', 'Ellan kirjastopäivä'), start: at(tomorrow, 9), end: at(tomorrow, 10), allDay: false, location: D('Daycare', 'Päiväkoti'), guests: ['Mikko'], members: ['Mikko'], calendar: 'Huushold', alert: null, notes: '', eventID: null })
  store.kitchen = {
    stage: 'on', part: 'day', asking: false, done: null, shows: { events: true, doing: true, waiting: true, cleaning: true }, dim: true, hidden: store.help.areas.filter(a => a.icon === 'heart').map(a => a.id),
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
  const seen = board.tasks.filter(t => !t.completed && !k.hidden.includes(t.area)), doing = seen.filter(t => t.doing)
  const waiting = [...seen.filter(t => t.waiting).map(t => [t.title, t.waiting]), ...store.letters.filter(m => m.sent && m.waiting && !k.hidden.includes(m.area)).map(m => [`${m.to}: ${m.about}`, m.sent])]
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
    <div class="section"><div class="sec-head">${X('Not in the kitchen', 'Ei keittiöön')}</div><div class="h wrap g8">${each(store.help.areas, a => { const off = k.hidden.includes(a.id); return `<button class="cap ${off ? 'on' : ''}" aria-pressed="${off}" ${tap(() => { k.hidden = off ? k.hidden.filter(x => x !== a.id) : [...k.hidden, a.id] }, 'kitchen.hide')}>${icon(a.icon, 14)}${esc(a.title)}</button>` })}</div><div class="sec-foot">${X('Guests see the kitchen too. On your own phones you both still see everything.', 'Vieraatkin näkevät keittiön. Omista puhelimistanne näette molemmat yhä kaiken.')}</div></div>
    ${cells([cellToggle(D('Dim at night', 'Himmennä yöksi'), k.dim, v => { k.dim = v }, { ic: 'moon', id: 'kitchen.dim' })])}
    ${cells([cellButton(D('Remove the display', 'Poista näyttö'), remove, { color: 'red', id: 'kitchen.remove' })])}</div>`)
}

// MARK: With what and how (also a draft)
// Opening a routine tells what to take out and what each surface is washed with, so nothing has to be worked out before starting.

const PRODUCTS = () => ({
  dish: [D('Dish soap', 'Astianpesuaine'), D('Such as Fairy. Takes off grease, not limescale.', 'Esim. Fairy. Irrottaa rasvan, ei kalkkia.')],
  acid: [D('Bathroom cleaner', 'Kylpyhuoneen puhdistusaine'), D('Acidic. For limescale.', 'Hapan. Kalkkiin.')],
  wc: [D('Toilet cleaner', 'WC-puhdistusaine'), D('For the inside of the toilet only.', 'Vain pöntön sisäpintaan.')],
  soda: [D('Baking soda', 'Ruokasooda'), D('Scours gently.', 'Hankaa kevyesti.')],
})
const SURFACES = () => ({ tiles: D('Glazed tiles', 'Lasitetut kaakelit'), grout: D('Grout', 'Saumat'), taps: D('Taps', 'Hanat'), glass: D('Shower glass', 'Suihkun lasi'), sink: D('Porcelain sink', 'Posliinilavuaari'), toilet: D('Toilet', 'WC-pönttö'), stone: D('Marble and limestone', 'Marmori ja kalkkikivi') })
/// yes, care or no, and why.
const CAN_USE = () => {
  const only = ['no', D('Made for the toilet only', 'Tarkoitettu vain pönttöön')]
  return {
    dish: { tiles: ['yes', D('A drop in warm water, then rinse', 'Tippa lämpimään veteen, huuhtele lopuksi')], grout: ['yes', D('Rinse well', 'Huuhtele hyvin')], taps: ['yes', D('Wipe dry so no marks stay', 'Kuivaa, niin ei jää jälkiä')], glass: ['yes', D('Only a drop, then wipe dry', 'Vain tippa, kuivaa lopuksi')], sink: ['yes', D('Rinse', 'Huuhtele')], toilet: ['care', D('Fine outside. Toilet cleaner inside', 'Käy ulkopintaan. Sisälle WC-puhdistusaine')], stone: ['care', D('Very mild, rinse well and dry', 'Hyvin mietona, huuhtele hyvin ja kuivaa')] },
    acid: { tiles: ['yes', D('Takes off limescale. Rinse well', 'Irrottaa kalkin. Huuhtele hyvin')], grout: ['care', D('Wet the grout first, rinse soon', 'Kastele sauma ensin, huuhtele pian')], taps: ['care', D('A short while only, rinse at once', 'Vain hetki, huuhtele heti')], glass: ['yes', D('Rinse and wipe dry', 'Huuhtele ja kuivaa')], sink: ['yes', D('Rinse well', 'Huuhtele hyvin')], toilet: ['yes', D('Not together with other cleaners', 'Ei yhdessä muiden aineiden kanssa')], stone: ['no', D('Acid eats into the stone', 'Happo syövyttää kiveä')] },
    wc: { tiles: only, grout: only, taps: only, glass: only, sink: only, toilet: ['yes', D('Leave it in for as long as the label says', 'Anna vaikuttaa pakkauksen ohjeen mukaan')], stone: ['no', D('Can eat into the stone', 'Voi syövyttää kiveä')] },
    soda: { tiles: ['care', D('Can scratch a shiny tile. Try a hidden spot', 'Voi naarmuttaa kiiltävää. Kokeile piiloon')], grout: ['yes', D('With a brush and a little water', 'Harjalla ja pienellä vesimäärällä')], taps: ['no', D('Can scratch the chrome', 'Voi naarmuttaa kromia')], glass: ['no', D('Can scratch the glass', 'Voi naarmuttaa lasia')], sink: ['care', D('Rub gently', 'Hankaa kevyesti')], toilet: ['yes', D('With a brush', 'Harjan kanssa')], stone: ['no', D('Can scratch the stone', 'Voi naarmuttaa kiveä')] },
  }
}

/// `quick` is what's done when there are only five minutes.
function sampleGuides(store) {
  const bath = newRoutine(D('Clean the bathroom', 'Siivoa kylpyhuone'), L('Bathroom'), 'Mikko', { minutes: 15, interval: 7 })
  store.board.routines.unshift(bath)
  const step = (title, how, quick = false) => ({ id: uid(), title, how, quick })
  const shower = store.board.routines.find(r => r.title === L('Clean the shower')), sheets = store.board.routines.find(r => r.title === L('Change the sheets'))
  store.guides = { [bath.id]: {
    take: [D('Dish soap', 'Astianpesuaine'), D('Toilet cleaner', 'WC-puhdistusaine'), D('2 cloths', '2 liinaa'), D('Toilet brush', 'WC-harja'), D('Mop', 'Moppi')],
    steps: [
      step(D('Toilet, inside', 'Pöntön sisäpinta'), D('Toilet cleaner in. Leave it while you do the rest.', 'WC-puhdistusaine sisään. Anna vaikuttaa muun ajan.'), true),
      step(D('Sink and tap', 'Lavuaari ja hana'), D('A drop of dish soap in warm water. Rinse and wipe dry.', 'Tippa astianpesuainetta lämpimään veteen. Huuhtele ja kuivaa.'), true),
      step(D('Mirror', 'Peili'), D('A damp cloth, then a dry one.', 'Kostea liina, sitten kuiva.')),
      step(D('Tiles and shower', 'Kaakelit ja suihku'), D('The same dish soap water. Rinse well, it gets slippery.', 'Sama astianpesuvesi. Huuhtele hyvin, pinta on liukas.')),
      step(D('Finish the toilet', 'Pönttö loppuun'), D('Brush and flush. Wipe the outside with its own cloth.', 'Harjaa ja huuhdo. Pyyhi ulkopinta omalla liinalla.'), true),
      step(D('Floor', 'Lattia'), D('A damp mop, from the back towards the door.', 'Nihkeä moppi, perältä ovelle päin.')),
    ], kid: D('Take the towels to the laundry. Cleaners stay with the adults.', 'Viedä pyyhkeet pyykkiin. Pesuaineet pysyvät aikuisilla.'), own: '',
  } }
  store.suggested = {
    [shower?.id]: { take: [D('Bathroom cleaner', 'Kylpyhuoneen puhdistusaine'), D('Squeegee', 'Lasta'), D('Gloves', 'Hanskat')], steps: [step(D('Open the door', 'Avaa ovi'), D('So the air moves.', 'Ilma pääsee vaihtumaan.'), true), step(D('Glass and tiles', 'Lasi ja kaakelit'), D('Bathroom cleaner on limescale. Not on marble.', 'Kylpyhuoneen puhdistusaine kalkkiin. Ei marmorille.'), true), step(D('Rinse and dry', 'Huuhtele ja kuivaa'), D('Lots of water, then the squeegee.', 'Runsaasti vettä, sitten lasta.'), true), step(D('Drain', 'Lattiakaivo'), D('Lift out the hair.', 'Poista hiukset.'))], kid: '', own: '' },
    [sheets?.id]: { take: [D('Clean sheets', 'Puhtaat lakanat')], steps: [step(D('Strip the bed', 'Riisu sänky'), D('Straight into the washing machine.', 'Suoraan pesukoneeseen.'), true), step(D('Put on the clean ones', 'Laita puhtaat'), D('Sheet first, then pillows and duvets.', 'Ensin aluslakana, sitten tyynyt ja peitot.'), true)], kid: D('Put the pillows in place.', 'Laittaa tyynyt paikoilleen.'), own: '' },
  }
}
/// Which sheet a routine opens: how to do it here, the editor in the app as it is now.
const routineSheet = store => store.guides ? 'clean' : 'routine'
const neverMix = () => `<p class="never h g10 top"><span class="fix" style="padding-top:2px">${icon('exclamationmark.triangle', 16)}</span><span>${X('Never mix chlorine with other cleaners, acids above all. It makes a poisonous gas.', 'Älä koskaan sekoita klooria muihin pesuaineisiin, etenkään happamiin. Siitä syntyy myrkyllistä kaasua.')}</span></p>`

SHEETS.clean = { view: ({ id }, sheet) => {
  const { store } = A, app = A, r = store.board.routines.find(x => x.id === id), g = store.guides[id], s = A.state(sheet.id, { quick: false, done: [] })
  if (!r) return ''
  const edit = `<button class="s15 muted m44" ${tap(() => app.present('routine', { id }), 'clean.edit')}>${X('Edit the routine', 'Muokkaa rutiinia')}</button>`
  const finish = () => { if (!doneToday(r)) store.finishRoutine(r); A.dismiss() }, top = `<div class="v g4">${sheetTop(r.title)}<span class="s15 w4 muted">${esc(r.room)} · ${esc(L('%lld min', r.minutes))}</span></div>`
  if (!g) return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${top}<div class="panel v g12"><p class="s16 w4">${X('No instructions yet. Write them once, and neither of you has to think about it again.', 'Ohjetta ei vielä ole. Kun se on kerran tehty, kummankaan ei tarvitse enää miettiä.')}</p>${primary(D('Suggest instructions', 'Ehdota ohjetta'), () => { store.guides[id] = store.suggested[id] ?? { take: [], steps: [], kid: '', own: '' } }, { ic: 'sparkles', id: 'clean.suggest' })}</div>${primary(L('Done'), finish, { plain: true, id: 'clean.done' })}${edit}</div>`)
  const steps = g.steps.filter(x => x.quick || !s.quick), all = steps.length && steps.every(x => s.done.includes(x.id))
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${top}
    ${when(g.steps.some(x => !x.quick), () => segments([[false, D('All of it', 'Koko siivous')], [true, D('Only 5 minutes', 'Vain 5 minuuttia')]], s.quick, v => { s.quick = v }, 'clean.quick'))}
    ${when(g.take.length, () => `<div class="v g10"><h2 class="s15 w4 muted">${X('Take these', 'Ota nämä esiin')}</h2><div class="h wrap g8">${each(g.take, x => `<span class="take">${esc(x)}</span>`)}</div></div>`)}
    <div class="v">${each(steps, x => { const on = s.done.includes(x.id); return `<button class="clean-step ${on ? 'on' : ''}" aria-pressed="${on}" ${tap(() => { s.done = on ? s.done.filter(d => d !== x.id) : [...s.done, x.id] }, 'clean.step')}>${tickMark(on)}<span class="v g3 grow"><span class="s17">${esc(x.title)}</span><span class="s15 w4 muted">${esc(x.how)}</span></span></button>` })}</div>
    ${primary(all ? D('All done', 'Kaikki tehty') : D('This is enough for today', 'Tämä riittää tänään'), finish, { ic: 'checkmark', id: 'clean.done', plain: !all, off: !s.done.length })}
    ${when(g.kid, () => `<div class="panel h g12 top"><span class="w22 violet">${icon('heart', 17)}</span><span class="v g3"><span class="s16">${X('Ella can help', 'Ella voi auttaa')}</span><span class="s15 w4 muted">${esc(g.kid)}</span></span></div>`)}
    <div class="v g10">${linkRow(D('Can I use this here?', 'Käykö tämä aine tähän?'), 'questionmark.circle', () => app.present('canuse'), 'clean.canuse')}${neverMix()}</div>
    <div class="v g8">${heading(D('Our own notes', 'Omat huomiot'))}${field({ k: 'clean.own', id: 'clean.own', multi: true, rows: 2, cls: 'list-field', value: g.own, hint: D('Such as where the cloths are', 'Esim. missä liinat ovat'), on: v => { g.own = v } })}</div>${edit}</div>`)
} }

SHEETS.canuse = { view: (props, sheet) => {
  const s = A.state(sheet.id, { product: 'dish' }), products = PRODUCTS(), surfaces = SURFACES(), answers = CAN_USE()[s.product]
  const word = { yes: D('Yes', 'Käy'), care: D('With care', 'Varoen'), no: D('No', 'Ei') }, mark = { yes: 'checkmark', care: 'exclamationmark.triangle', no: 'xmark' }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(D('Can I use this here?', 'Käykö tämä aine tähän?'))}
    <div class="h wrap g8">${each(Object.entries(products), ([key, [name]]) => `<button class="cap ${s.product === key ? 'on' : ''}" aria-pressed="${s.product === key}" ${tap(() => { s.product = key }, 'canuse.' + key)}>${esc(name)}</button>`)}</div><p class="s16 w4 muted">${esc(products[s.product][1])}</p>
    <div class="v">${each(Object.entries(surfaces), ([key, name]) => { const [verdict, why] = answers[key]; return `<div class="use-row"><span class="use ${verdict}">${icon(mark[verdict], 14, '', 2.6)}</span><span class="v g3 grow"><span class="s17">${esc(name)}</span><span class="s15 w4 muted">${esc(why)}</span></span><span class="s15 use-word ${verdict}">${esc(word[verdict])}</span></div>` })}</div>
    ${neverMix()}<p class="detail">${X('The label on the bottle and the surface’s own care instructions come first.', 'Pakkauksen ohje ja pinnan oma hoito-ohje menevät aina tämän edelle.')}</p></div>`)
} }
const canuseLink = store => when(store.guides, () => linkRow(D('Cleaners and surfaces', 'Pesuaineet ja pinnat'), 'sparkles', () => A.present('canuse'), 'canuse.open'))

// MARK: Days, reminders and the cleaning plan (also a draft)
// A routine can have weekdays instead of a number of days, and a time when whoever's turn it is gets a reminder. `remind` is minutes from midnight.

const WEEK = [0, 1, 2, 3, 4, 5, 6], weekdayOf = date => (date.getDay() + 6) % 7
const dayShort = day => upper(fmt(new Date(2026, 0, 5 + day), 'narrow'))
const clockText = minutes => fmt(at(now(), Math.floor(minutes / 60), minutes % 60), 'time')
/// Due since its latest day, until ticked. A missed one waits and isn't counted twice.
function dueOnDays(r) {
  const today = startOf(now()), back = WEEK.find(n => r.days.includes(weekdayOf(addDays(today, -n)))), since = addDays(today, -back), from = [r.lastDone, r.started].filter(Boolean).sort((a, b) => b - a)[0]
  return !from || from < since
}
const rhythmText = r => {
  const time = r.remind != null ? D(` at ${clockText(r.remind)}`, ` klo ${clockText(r.remind)}`) : ''
  return (r.days?.length === 7 || (!r.days?.length && r.interval === 1) ? L('Daily') : r.days?.length ? r.days.map(dayShort).join(', ') : L('Every %lld days', r.interval)) + time
}
const rhythmKeys = store => store.plan ? ['days', 'remind'] : []
function rhythmFields(store, r, step) {
  const byDay = !!r.days?.length
  return `<div class="v g10">${segments([[true, D('On weekdays', 'Viikonpäivinä')], [false, D('Every so many days', 'Päivien välein')]], byDay, v => { r.days = v ? [weekdayOf(now())] : [] }, 'routine.rhythm')}
    ${byDay ? `<div class="day-row">${each(WEEK, d => { const on = r.days.includes(d); return `<button class="${on ? 'on' : ''}" aria-pressed="${on}" aria-label="${esc(dayName(d))}" ${tap(() => { const next = on ? r.days.filter(x => x !== d) : [...r.days, d].sort(); if (next.length) r.days = next }, 'routine.day')}>${esc(dayShort(d))}</button>` })}</div>`
      : step(r.interval === 1 ? L('Every day') : L('Every %lld days', r.interval), r.interval, v => { r.interval = v }, 1, 1, 365) + `<p class="detail">${X('Counted from when it was last ticked. Good for things that run out.', 'Lasketaan siitä, kun se viimeksi kuitattiin. Sopii asioille, jotka loppuvat.')}</p>`}
    <button class="h" style="min-height:40px" role="switch" aria-checked="${r.remind != null}" ${tap(() => { r.remind = r.remind == null ? 1200 : null }, 'routine.remind')}><span class="grow">${X('Remind me', 'Muistuta')}</span><span class="toggle ${r.remind != null ? 'on' : ''}"></span></button>
    ${when(r.remind != null, () => step(D(`At ${clockText(r.remind)}`, `Klo ${clockText(r.remind)}`), r.remind, v => { r.remind = v }, 15, 300, 1425) + `<p class="detail">${X('The reminder goes to whoever’s turn it is, from Huushold.', 'Muistutus tulee Huusholdista sille, jonka vuoro on.')}</p>`)}</div>`
}

function samplePlan(store) {
  const ago = n => addDays(now(), -n), add = (title, room, owner, minutes, more) => { const r = newRoutine(title, room, owner, { minutes, days: [], remind: null, lastDone: ago(3), ...more }); store.board.routines.push(r); return r }
  const bath = store.board.routines[0]
  Object.assign(bath, { days: [3], remind: 1200 })
  store.board.routines = [bath]
  const kids = D('Ella’s room', 'Ellan huone'), all = L('Whole home')
  const round = add(D('Evening round', 'Iltakierros'), all, 'Mikko', 15, { days: WEEK, remind: 1110, lastDone: ago(1) })
  const step = (title, how, quick = false) => ({ id: uid(), title, how, quick })
  store.guides[round.id] = { take: [], own: '', kid: D('Toys into the boxes, racing the timer.', 'Lelut laatikoihin kilpaa ajastimen kanssa.'), steps: [step(D('Kitchen tops and table', 'Tasot ja ruokapöytä'), D('A damp cloth, a drop of dish soap', 'Kostea liina, tippa astianpesuainetta'), true), step(D('Crumbs under the table', 'Murut pöydän alta'), D('Brush and dustpan', 'Harja ja rikkalapio'), true), step(D('Bathroom sink', 'Lavuaari'), D('One wipe', 'Yksi pyyhkäisy')), step(D('Shower glass', 'Suihkun lasit'), D('Dry with the squeegee', 'Kuivaksi lastalla')), step(D('Toys and shoes', 'Lelut ja kengät'), D('Into their boxes and rack', 'Laatikoihin ja telineeseen'), true)] }
  store.plan = { round: round.id }
  add(D('Dust', 'Pyyhi pölyt'), L('Living room'), 'Mikko', 15, { days: [0], remind: 1200 })
  add(D('Hob, hood and nearest cabinets', 'Liesi, tuuletin ja lähikaapit'), L('Kitchen'), 'Mikko', 15, { days: [1], remind: 1200, lastDone: ago(2) })
  add(D('Dust and tidy', 'Pölyt ja tavarat'), kids, 'Anna', 15, { days: [2], remind: 1200, lastDone: ago(1) })
  add(D('Vacuum and mop', 'Imuroi ja pese lattiat'), all, 'Mikko', 60, { days: [5], remind: 600, lastDone: ago(5) })
  add(D('Change the sheets', 'Vaihda lakanat'), L('Bedroom'), 'Anna', 10, { interval: 14, alternating: true, lastDone: ago(11) })
  add(D('Change the toilet freshener', 'Vaihda WC-raikastin'), L('Bathroom'), 'Mikko', 5, { interval: 28, remind: 1080, lastDone: ago(22) })
  add(D('Dishwasher filter', 'Tiskikoneen suodatin'), L('Kitchen'), 'Mikko', 5, { interval: 14, lastDone: ago(9) })
  add(D('Shower glass and drain', 'Suihkun lasit ja lattiakaivo'), L('Bathroom'), 'Mikko', 15, { interval: 28, lastDone: ago(12) })
  add(D('Cabinet doors', 'Kaapinovet'), L('Kitchen'), 'Anna', 20, { interval: 28, lastDone: ago(19) })
}
const planLink = store => when(store.plan, () => linkRow(D('Cleaning plan', 'Siivousohjelma'), 'calendar', () => store.path.push({ name: 'plan' }), 'plan.open'))

PAGES.plan = (route, { back, key }) => {
  const { store } = A, app = A, s = A.state('plan', { by: 'week' }), { routines } = store.board, today = weekdayOf(now()), round = routines.find(r => r.id === store.plan.round)
  const edit = r => () => app.present('routine', { id: r.id }), row = (r, detail) => `<button class="row" ${tap(edit(r), 'plan.routine')}>${rowText({ title: r.title, detail, owner: r.owner })}</button>`
  const weekly = routines.filter(r => r.days?.length && r !== round), rest = routines.filter(r => !r.days?.length && !r.paused).sort((a, b) => a.interval - elapsed(a) - b.interval + elapsed(b)), minutes = weekly.reduce((sum, r) => sum + r.minutes * r.days.length, 0)
  const left = r => { const n = r.interval - elapsed(r); return n <= 0 ? L('Today') : D(`in ${n} days`, `${n} päivän päästä`) }
  const week = () => `${when(round, () => `<button class="panel v g8" style="width:100%;text-align:left" ${tap(() => app.present(routineSheet(store), { id: round.id }), 'plan.round')}><span class="h between"><span class="s17">${X('Every day, along the way', 'Joka päivä muun ohessa')}</span><span class="s14 muted num">${esc(L('%lld min', round.minutes))}</span></span><span class="s15 w4 muted">${esc((store.guides[round.id]?.steps ?? []).map(x => x.title).join(' · '))}</span></button>`)}
    <div class="v">${each(WEEK, d => { const list = weekly.filter(r => r.days.includes(d)); return `<div class="plan-day ${d === today ? 'today' : ''}"><span class="plan-name">${esc(dayShort(d))}</span><div class="v grow">${list.length ? each(list, r => row(r, [r.room, L('%lld min', r.minutes), r.remind != null && clockText(r.remind)].filter(Boolean).join(' · '))) : `<span class="s16 w4 muted m44 h">${X('Free', 'Vapaa')}</span>`}</div></div>` })}</div>
    <p class="s15 w4 muted">${X(`${minutes} minutes a week, besides the daily things.`, `Viikossa ${minutes} minuuttia päivittäisten lisäksi.`)}</p>
    <div class="v">${heading(D('Less often', 'Harvemmin'))}${each(rest, r => row(r, `${left(r)} · ${L('Every %lld days', r.interval)}`))}</div>`
  const rooms = () => each([...new Set(routines.map(r => r.room))].sort((a, b) => a.localeCompare(b, LANG)), name => `<div class="v">${heading(name)}${each(routines.filter(r => r.room === name), r => row(r, `${rhythmText(r)} · ${L('%lld min', r.minutes)}`))}</div>`)
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g12"><h1 class="t-page">${X('Cleaning plan', 'Siivousohjelma')}</h1>${segments([['week', D('By day', 'Päivittäin')], ['rooms', D('By room', 'Huoneittain')]], s.by, v => { s.by = v }, 'plan.by')}</div>${s.by === 'week' ? week() : rooms()}${addRow(L('Add a routine'), () => app.present('routine', { room: '' }), 'plan.add')}</div>`)
}

/// What comes to the lock screen. Everything is reminded by Huushold, nothing by Apple's Reminders.
const NOTICES = store => {
  const bath = store.board.routines[0], fresh = store.board.routines.find(r => r.interval === 28 && r.remind != null), act = [D('Done', 'Tehty'), D('In an hour', 'Tunnin päästä'), D('Tomorrow', 'Huomenna')]
  return {
    routine: { time: 1200, title: bath.title, text: D('15 min, or only 5. Everything you need is listed.', '15 min tai vain 5. Ohje kertoo, mitä tarvitset.'), acts: act },
    refill: { time: 1080, title: fresh?.title ?? '', text: D('The last one was changed 4 weeks ago.', 'Edellinen vaihdettiin 4 viikkoa sitten.'), acts: [act[0], D('Still some left', 'Vielä jäljellä'), D('Add to groceries', 'Lisää ostoksiin')] },
    ...(store.laundry && { laundry: { time: store.laundry.ready, title: D('The laundry is done', 'Pyykit ovat valmiit'), text: D(`${store.laundry.owner} put the machine on. Could you hang it?`, `${store.laundry.owner} laittoi koneen päälle. Ehditkö ripustaa?`), acts: [D('I’ll hang it', 'Minä ripustan'), D('In 30 min', '30 min päästä'), D('Can’t now', 'En ehdi')] } }),
    morning: { time: 435, title: D('Good morning. One minute for the day?', 'Huomenta. Minuutti päivälle?'), text: D('Concert at 17:00, bring indoor shoes.', 'Konsertti klo 17.00, mukaan sisäkengät.'), acts: [D('Read', 'Lue'), D('Listen', 'Kuuntele')] },
  }
}
SPECIAL.notice = () => {
  const { store } = A, app = A, s = A.state('notice', { kind: 'routine', did: '' }), n = NOTICES(store)[s.kind]
  const act = (title, i) => { if (s.kind === 'morning') { openBrief(app, 'morning'); if (i) app.local.brief.playing = true } else { s.did = title; if (s.kind === 'laundry' && !i) takeStep(store, 'hang', store.me) } }
  return `<div class="wall" style="padding-top:104px;gap:4px"><span class="s18">${esc(upper(fmt(now(), 'full')))}</span><span style="font:600 104px/1.05 var(--system)">${esc(clockText(n.time))}</span>
    <div class="note-card"><div class="h g10"><span class="display-mark" style="width:36px;height:36px;border-radius:9px">${icon('house', 19)}</span><span class="v grow"><span class="s16">${esc(n.title)}</span><span class="s15 w4">${esc(n.text)}</span></span></div>${s.did ? `<p class="s15 w4 h g8">${icon('checkmark', 14, '', 2.4)}${esc(s.did)}</p>` : `<div class="h g8">${each(n.acts, (title, i) => `<button ${tap(() => act(title, i), 'notice.act')}>${esc(title)}</button>`)}</div>`}</div>
    <div class="notice-draft v g8"><span class="detail">${X('Draft: which reminder?', 'Vedos: mikä muistutus?')}</span>${segments([['routine', D('Cleaning', 'Siivous')], ['refill', D('Runs out', 'Loppuva')], ...(store.laundry ? [['laundry', D('Laundry', 'Pyykki')]] : []), ['morning', D('Morning', 'Aamu')]], s.kind, v => { s.kind = v; s.did = '' }, 'notice.kind')}<button class="detail m44" ${tap(() => { app.special = null }, 'notice.close')}>${X('Back to the app', 'Takaisin sovellukseen')}</button></div></div><div class="home-bar"></div>`
}

// MARK: Emptying your head (also a draft)
// Holding the middle button already does this in the app. New here: it locks so the finger can go, and what came of it is shown piece by piece.

const KINDS_OF = () => ({ task: [D('Task', 'Tehtävä'), 'checkmark.circle'], event: [D('Calendar', 'Kalenteri'), 'calendar'], note: [D('Groceries', 'Ruokaostokset'), 'note.text'], message: [D('Message draft', 'Viestiluonnos'), 'bubble.left'], routine: [D('Routine', 'Rutiini'), 'sparkles'], unclear: [D('What about this?', 'Mitä tästä tehdään?'), 'questionmark.circle'] })
const sampleSaid = () => D('Ella needs a new raincoat, and swimming gear for Tuesday. We’re out of milk and dish soap. Someone should ask daycare if Thursday could be a shorter day. The freshener in the toilet, every four weeks or so. And that thing with granny.', 'Ellalle pitäisi ostaa uusi sadetakki, ja tiistaiksi uimakamat. Maito ja astianpesuaine on loppu. Päiväkodilta pitäisi kysyä, voisiko torstai olla lyhyempi päivä. Vessan raikastin joku neljän viikon välein. Ja sitten se juttu mummin kanssa.')
function openDump(app, phase = 'recording') {
  const { store } = app, item = (kind, title, more = {}) => ({ id: uid(), kind, title, owner: store.me, ...more })
  app.local.dump = { phase, items: [item('task', D('Buy Ella a raincoat', 'Osta Ellalle sadetakki')), item('task', D('Pack the swimming gear for Tuesday', 'Pakkaa uimakamat tiistaiksi')), item('note', D('Milk, dish soap', 'Maito, astianpesuaine')), item('message', D('Daycare: could Thursday be a shorter day?', 'Päiväkoti: voisiko torstai olla lyhyempi päivä?')), item('routine', D('Change the toilet freshener, every 28 days', 'Vaihda WC-raikastin, 28 päivän välein')), item('unclear', D('The thing with granny', 'Se juttu mummin kanssa'))] }
  app.special = SPECIAL.dump
}
function keepDump(store, items) {
  for (const i of items) {
    if (i.kind === 'task' || i.kind === 'unclear') store.board.tasks.push(newTask(i.title, i.owner, { help: 'show', waiting: null }))
    if (i.kind === 'note') store.board.lists[0]?.items.push(...i.title.split(', ').map(x => newItem(upper(x))))
    if (i.kind === 'message') { const [to, text] = i.title.split(': '); store.letters?.unshift(newMessage(store.me, { to, about: '', ideas: [{ who: store.me, text }] })) }
    if (i.kind === 'routine') store.board.routines.push(newRoutine(i.title.split(',')[0], L('Bathroom'), i.owner, { interval: 28, minutes: 5, started: now(), days: [], remind: null }))
  }
}
SPECIAL.dump = () => {
  const { store } = A, app = A, s = A.state('dump', { phase: 'recording', items: [] }), kinds = KINDS_OF(), close = () => { app.special = null }, clear = s.items.filter(i => i.kind !== 'unclear'), unclear = s.items.filter(i => i.kind === 'unclear')
  if (s.phase === 'recording') return `<div class="recap"><div class="h between" style="padding:10px 24px"><span class="s15 w4 muted h g8">${icon('lock', 15)}${X('Locked. You can put the phone down.', 'Lukittu. Voit laskea puhelimen kädestä.')}</span>${closeButton(close)}</div>${scroll('dump', `<div class="recap-page"><div class="waves" aria-hidden="true">${each(Array.from({ length: 21 }, (_, i) => i), i => `<i style="--h:${18 + Math.round(46 * Math.abs(Math.sin(i * 1.7)))}px;--n:${i}"></i>`)}</div><p class="d24">${esc(sampleSaid())}</p><p class="s15 w4 muted">${X('Say it in any order. Nothing has to be sorted now.', 'Sano missä järjestyksessä vain. Mitään ei tarvitse lajitella nyt.')}</p></div>`)}<div style="padding:8px 24px 40px">${primary(D('That’s everything', 'Siinä kaikki'), () => { s.phase = 'sorted' }, { ic: 'checkmark', id: 'dump.stop' })}</div></div>${statusBar()}<div class="home-bar"></div>`
  const drop = i => { s.items = s.items.filter(x => x !== i) }, other = name => name === store.me ? store.partner : store.me
  const row = i => `<div class="h g12 dump-row"><span class="w22 violet">${icon(kinds[i.kind][1], 17)}</span><span class="v g3 grow"><span class="s17 w4">${esc(i.title)}</span><span class="detail">${esc(kinds[i.kind][0])}</span></span>${when(i.kind === 'task' || i.kind === 'routine', () => `<button class="sq" style="justify-content:center;width:40px" aria-label="${X('Change who', 'Vaihda tekijä')}: ${esc(i.owner)}" ${tap(() => { i.owner = other(i.owner) }, 'dump.owner')}>${avatar(i.owner, 28)}</button>`)}<button class="sq faint" style="width:30px" aria-label="${T('Remove')}" ${tap(() => drop(i), 'dump.remove')}>${icon('xmark', 13)}</button></div>`
  return `<div class="recap"><div class="h between" style="padding:10px 24px"><span class="s15 w4 muted">${X('Nothing is saved yet', 'Mitään ei ole vielä tallennettu')}</span>${closeButton(close)}</div>${scroll('dumped', `<div class="page edge v g24" style="padding-top:12px"><h1 class="d30">${X('Off your mind', 'Nyt ne ovat poissa päästä')}</h1><div class="v">${each(clear, row)}</div>
    ${each(unclear, i => `<div class="panel v g12"><span class="v g3"><span class="detail">${esc(kinds.unclear[0])}</span><span class="s17 w4">“${esc(i.title)}”</span></span><div class="h wrap g8">${little(D('Make it a task', 'Tee tehtävä'), () => { i.kind = 'task' }, { dark: true, id: 'dump.task' })}${little(D('Forget it', 'Unohda'), () => drop(i), { id: 'dump.forget' })}</div><p class="detail">${X('If you leave it, it’s kept as a task to sort out later.', 'Jos jätät tämän, se säilyy tehtävänä myöhempää varten.')}</p></div>`)}</div>`)}
    <div style="padding:8px 24px 40px">${primary(D(`Save ${s.items.length}`, `Tallenna ${s.items.length}`), () => { keepDump(store, s.items); close() }, { ic: 'checkmark', id: 'dump.save', off: !s.items.length })}</div></div>${statusBar()}<div class="home-bar"></div>`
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

// MARK: Every idea in one list, to choose from (also a draft)
// Ticks stay in this browser, outside the sample household, so looking at a view doesn't lose them.

const IDEAS = () => [
  [D('Doing it together', 'Yhdessä tekeminen'), [
    ['help', D('You could help', 'Voisit auttaa'), D('The suggestions show early where a hand is useful, and why.', 'Ehdotukset näyttävät ajoissa, missä voi auttaa ja miksi.'), 'draft-home'],
    ['areas', D('Responsibilities', 'Vastuut'), D('Who looks after what, and what it includes.', 'Kumpi huolehtii mistäkin ja mitä siihen kuuluu.'), 'draft-areas'],
    ['open', D('Everything open', 'Kaikki keskeneräinen'), D('Both always see what each is doing.', 'Molemmat näkevät aina, mitä kumpikin tekee.'), 'draft-now-all'],
    ['weighs', D('What weighs this week', 'Mikä painaa tällä viikolla'), D('Mark a responsibility or a routine, and the other can take it.', 'Merkitse vastuu tai rutiini, niin toinen voi ottaa osan.'), 'draft-week'],
    ['messages', D('Messages together', 'Viestit yhdessä'), D('Ideas from both, one text, then send.', 'Molempien ideat, yhteinen teksti, sitten lähetys.'), 'draft-messages'],
  ]],
  [D('Cleaning', 'Siivous'), [
    ['plan', D('Cleaning plan', 'Siivousohjelma'), D('The week by day and by room.', 'Viikko päivittäin ja huoneittain.'), 'draft-plan'],
    ['days', D('Weekdays and reminders', 'Viikonpäivät ja muistutukset'), D('Such as Thursdays at 20, from Huushold.', 'Esim. torstaisin klo 20, suoraan Huusholdista.'), 'draft-rhythm'],
    ['refill', D('Things that run out', 'Loppuvat tarvikkeet'), D('Such as the toilet freshener every four weeks.', 'Esim. WC-raikastin neljän viikon välein.'), 'draft-notice-refill'],
    ['how', D('With what and how', 'Millä ja miten'), D('What to take out, in which order, and a 5-minute version.', 'Mitä otat esiin, järjestys ja 5 minuutin versio.'), 'draft-clean'],
    ['laundry', D('Laundry', 'Pyykit'), D('One looks after it, the other is reminded to help.', 'Toinen hoitaa, toinen saa muistutuksen auttaa.'), 'draft-laundry'],
    ['canuse', D('Can I use this here?', 'Käykö tämä aine tähän?'), D('Cleaners and surfaces, yes or no.', 'Aineet ja pinnat, käy tai ei.'), 'draft-canuse'],
  ]],
  [D('Rhythm of the day', 'Päivän rytmi'), [
    ['morning', D('Morning briefing', 'Aamun briefaus'), D('The day in a minute, read or heard.', 'Päivä minuutissa, lukien tai kuunnellen.'), 'draft-brief'],
    ['evening', D('Evening briefing', 'Illan briefaus'), D('What got done and what tomorrow needs.', 'Mitä saatiin tehtyä ja mitä huominen vaatii.'), 'draft-brief-evening'],
    ['dump', D('Emptying your head', 'Ajatusten kaato'), D('Speak hands-free and see what came of it.', 'Puhu kädet vapaina ja näe, mitä siitä syntyi.'), 'draft-dump'],
    ['recap', D('The week as a house', 'Viikkokooste talona'), D('A window for every day something got done.', 'Ikkuna jokaiselle päivälle, jona tehtiin jotain.'), 'draft-recap-house'],
  ]],
  [D('The home’s affairs', 'Kodin asiat'), [
    ['homefile', D('Insurance, bills and contracts', 'Vakuutukset, laskut ja sopimukset'), D('What you have, where, for how much and until when.', 'Mitä teillä on, missä, mihin hintaan ja mihin asti.'), 'draft-homefile'],
    ['scan', D('Add from a photo', 'Lisää kuvasta'), D('Photograph a bill or contract and the details fill in.', 'Kuvaa lasku tai sopimus, niin tiedot täyttyvät.'), 'draft-homefile-scan'],
    ['places', D('Where things are', 'Missä mikäkin on'), D('The water valve, the fuse box, the receipts.', 'Veden pääsulku, sähkötaulu, kuitit.'), 'draft-homefile-home'],
    ['people', D('The family’s details', 'Perheen tiedot'), D('Birthdays, allergies, passports and sizes.', 'Syntymäpäivät, allergiat, passit ja koot.'), 'draft-homefile-people'],
  ]],
  [D('The kitchen', 'Keittiö'), [
    ['kitchen', D('The home’s display', 'Keittiönäyttö'), D('The day on an old iPhone.', 'Päivä vanhan iPhonen ruudulla.'), 'draft-kitchen'],
    ['account', D('Its own account', 'Oma tili näytölle'), D('A third account that is nobody.', 'Kolmas tili, joka ei ole kukaan teistä.'), 'draft-members'],
  ]],
  [D('The AI', 'Tekoäly'), [
    ['brain', D('Claude from home', 'Claude kotikoneelta'), D('Pair a computer once with the whole home.', 'Tietokone paritetaan kerran koko kotiin.'), 'draft-brain'],
    ['relay', D('Through the kitchen display', 'Keittiönäytön kautta'), D('Claude at home answers when you’re away too.', 'Kodin Claude vastaa myös, kun olette muualla.'), 'draft-brain-away'],
    ['spare', D('OpenAI as the spare', 'OpenAI varalla'), D('Answers when the computer can’t be reached.', 'Vastaa, kun tietokoneeseen ei saa yhteyttä.'), 'draft-brain-asleep'],
  ]],
  [D('Left to simmer', 'Hautumassa'), [
    ['kids', D('A child’s view', 'Lapsen näkymä'), D('Own tasks and the day. No draft yet.', 'Omat tehtävät ja päivä. Ei vielä vedosta.'), null],
    ['wardrobe', D('A link to the wardrobe app', 'Yhteys Vaatekaappiin'), D('What’s getting small or missing. No draft yet.', 'Mikä käy pieneksi tai puuttuu. Ei vielä vedosta.'), null],
    ['photo', D('Cleaners from a photo', 'Pesuaineet kuvasta'), D('Photograph the bottles, get the instructions. No draft yet.', 'Kuvaa pullot, saat ohjeet. Ei vielä vedosta.'), null],
  ]],
]
const chosen = { ids: saved.get('ideas', []), words: saved.get('ideas.words', ''), looking: false }
const keepChosen = () => { saved.set('ideas', chosen.ids); saved.set('ideas.words', chosen.words) }
const chosenText = () => [D('I want these in Huushold:', 'Haluan nämä Huusholdiin:'), ...IDEAS().flatMap(g => g[1]).filter(i => chosen.ids.includes(i[0])).map(i => `- ${i[1]}`), ...(chosen.words.trim() ? ['', D('Also: ', 'Lisäksi: ') + chosen.words.trim()] : [])].join('\n')
const lookAt = id => { chosen.looking = id !== 'draft-ideas'; open(id, 'app') }
/// The way back to the list, on top of any view opened from it.
const ideasPill = app => app.frame || !chosen.looking || app.store.path.at(-1)?.name === 'ideas' ? '' : `<button class="ideas-pill" ${tap(() => lookAt('draft-ideas'), 'ideas.back')}>${icon('chevron.left', 13, '', 2.4)}${X('Ideas', 'Ideat')}</button>`

PAGES.ideas = (route, { key }) => {
  const app = A, ids = app.frame ? app.state('ideas', { ids: [] }).ids : chosen.ids, all = IDEAS()
  const row = ([id, title, text, view]) => { const on = ids.includes(id); return `<div class="idea"><button class="h g14 top grow" role="checkbox" aria-checked="${on}" ${tap(() => { chosen.ids = on ? ids.filter(x => x !== id) : [...ids, id]; keepChosen() }, 'ideas.' + id)}>${tickMark(on)}<span class="v g3 grow"><span class="s17">${esc(title)}</span><span class="s15 w4 muted">${esc(text)}</span></span></button>${view ? little(D('Look', 'Katso'), () => lookAt(view), { id: 'look.' + id }) : ''}</div>` }
  return scroll(key, `<div class="page edge v g24"><div class="v g8">${pageHeader(D('Ideas', 'Ideat'))}<p class="s16 w4 muted">${X('Look at each one and tick what you want in the app. There’s no hurry.', 'Katso rauhassa ja täppää, mitä haluat sovellukseen. Kiirettä ei ole.')}</p></div>
    ${each(all, ([title, list]) => `<div class="v">${heading(title, `<span class="num">${list.filter(i => ids.includes(i[0])).length}/${list.length}</span>`)}${each(list, row)}</div>`)}
    <div class="v g10">${heading(D('Something else?', 'Muuta mielessä?'))}${field({ k: 'ideas.words', id: 'ideas.words', multi: true, rows: 3, cls: 'list-field', value: app.frame ? '' : chosen.words, hint: D('What would you change or add?', 'Mitä muuttaisit tai lisäisit?'), on: v => { chosen.words = v; keepChosen() } })}</div>
    ${primary(ids.length ? D(`Show my ${ids.length} choices`, `Näytä valintani (${ids.length})`) : D('Nothing chosen yet', 'Ei vielä valintoja'), () => app.present('chosen'), { ic: 'checkmark', id: 'ideas.done', off: !ids.length })}</div>`)
}
SHEETS.chosen = { view: (props, sheet) => {
  const app = A, s = A.state(sheet.id, { copied: false }), text = app.frame ? D('I want these in Huushold:\n- Cleaning plan\n- Morning briefing', 'Haluan nämä Huusholdiin:\n- Siivousohjelma\n- Aamun briefaus') : chosenText()
  const copy = () => { navigator.clipboard?.writeText(text).then(() => app.run(() => { s.copied = true })).catch(() => {}) }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(D('My choices', 'Valintani'))}<p class="s17 w4 pre select panel">${esc(text)}</p>${primary(s.copied ? D('Copied', 'Kopioitu') : D('Copy', 'Kopioi'), copy, { ic: s.copied ? 'checkmark' : 'doc.on.doc', id: 'chosen.copy' })}<p class="detail">${X('Paste this to Claude when you’re ready. If copying doesn’t work, press the text and copy it yourself.', 'Liitä tämä Claudelle, kun olet valmis. Jos kopiointi ei onnistu, paina tekstiä pohjassa ja kopioi se itse.')}</p></div>`)
} }
const ideasLink = store => when(store.briefs, () => `<button class="detail m44 violet" style="text-align:left" ${tap(() => lookAt('draft-ideas'), 'ideas.open')}>${X('All ideas in one list', 'Kaikki ideat yhdessä listassa')}</button>`)

// MARK: The home's AI: Claude on a computer at home, OpenAI as the spare (also a draft)
// An iPhone can't run Claude Code, so the computer answers. It's paired once with the home, not with each phone, and the kitchen display can carry questions to it from elsewhere.

const sampleBrain = (store, more) => { store.brain = { paired: true, place: 'home', relay: true, spare: true, ...more } }
const brainLink = store => when(store.brain, () => linkRow(D('The home’s AI', 'Kodin tekoäly'), 'desktopcomputer', () => store.path.push({ name: 'brain' }), 'brain.open'))
/// Who answers now: the computer directly, through the kitchen display, OpenAI, or only the phone itself.
function whoAnswers({ paired, place, relay, spare }) {
  if (paired && place === 'home') return { who: 'claude', title: D('Claude at home answers', 'Claude vastaa kotoa'), text: D('Straight from the computer, over the home’s Wi-Fi.', 'Suoraan tietokoneelta kodin wifin kautta.'), via: D('Claude at home', 'Claude kotoa') }
  if (paired && place === 'away' && relay) return { who: 'claude', title: D('Claude at home answers', 'Claude vastaa kotoa'), text: D('The kitchen display carries the question. It takes a little longer.', 'Keittiönäyttö välittää kysymyksen. Vastaus kestää vähän kauemmin.'), via: D('Claude at home, through the kitchen display', 'Claude kotoa keittiönäytön kautta') }
  const why = !paired ? D('No computer has been paired.', 'Tietokonetta ei ole paritettu.') : place === 'asleep' ? D('The computer is asleep.', 'Tietokone nukkuu.') : D('You’re away from home.', 'Et ole kotona.')
  return spare ? { who: 'openai', title: D('OpenAI answers', 'OpenAI vastaa'), text: why, via: !paired ? 'OpenAI' : place === 'asleep' ? D('OpenAI, because the computer was asleep', 'OpenAI, koska tietokone nukkui') : D('OpenAI, because you weren’t home', 'OpenAI, koska et ollut kotona') }
    : { who: 'phone', title: D('Only simple answers now', 'Nyt vain yksinkertaisia vastauksia'), text: `${why} ${D('This iPhone answers by itself.', 'Tämä iPhone vastaa itse.')}`, via: L('On this iPhone') }
}
const answeredBy = (store, line) => when(store.brain && line.via, () => `<span class="detail">${esc(line.via)}</span>`)
function tryBrain(app) {
  const { store } = app, asked = newLine(store.me, D('What’s on tomorrow?', 'Mitä huomenna on?')), now = whoAnswers(store.brain)
  store.board.messages.push(asked, newLine('Huushold', D('Ella has library day at 9:00. Pack the library books tonight.', 'Ellalla on kirjastopäivä klo 9.00. Pakkaa kirjaston kirjat jo illalla.'), { assistant: true, via: now.via, replyTo: asked.id }))
  store.path = []; store.tab = 'ask'
}

PAGES.brain = (route, { back, key }) => {
  const { store } = A, app = A, { brain: b } = store, now = whoAnswers(b), look = { claude: 'desktopcomputer', openai: 'bubble.left', phone: 'iphone' }
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><h1 class="t-page">${X('The home’s AI', 'Kodin tekoäly')}</h1>
    <div class="panel v g16"><div class="h g14 top"><span class="w22 brief-ic">${icon(look[now.who], 21)}</span><span class="v g3 grow"><span class="d20">${esc(now.title)}</span><span class="s15 w4 muted">${esc(now.text)}</span></span></div><div>${little(D('Try a question', 'Kokeile kysymystä'), () => tryBrain(app), { dark: true, id: 'brain.try' })}</div></div>
    ${when(b.paired, () => `<div class="v g8"><span class="detail">${X('Draft: where are you?', 'Vedos: missä olet?')}</span>${segments([['home', D('At home', 'Kotona')], ['asleep', D('PC asleep', 'Kone nukkuu')], ['away', D('Away', 'Muualla')]], b.place, v => { b.place = v }, 'brain.place')}</div>`)}
    ${b.paired ? cells([cellToggle(D('Through the kitchen display', 'Keittiönäytön kautta'), b.relay, v => { b.relay = v }, { ic: 'house', id: 'brain.relay' })], { head: D('When you’re away', 'Kun olette muualla'), foot: D('The display is always on at home, so it can pass your question to the computer and the answer back.', 'Näyttö on aina päällä kotona, joten se voi viedä kysymyksen tietokoneelle ja tuoda vastauksen.') })
      : `<div class="v g12"><p class="s16 w4 muted">${X('Claude can answer from a computer at home. Pair it once, and both of your phones and the kitchen display can use it.', 'Claude voi vastata kotona olevalta tietokoneelta. Parita se kerran, niin molempien puhelimet ja keittiönäyttö voivat käyttää sitä.')}</p>${primary(D('Pair a computer', 'Parita tietokone'), () => app.present('pair'), { ic: 'desktopcomputer', id: 'brain.pair' })}</div>`}
    ${cells([cellToggle(D('OpenAI as the spare', 'OpenAI varalla'), b.spare, v => { if (v) app.present('spare'); else b.spare = false }, { ic: 'bubble.left', id: 'brain.spare' })], { head: D('When Claude can’t be reached', 'Kun Claudeen ei saa yhteyttä'), foot: b.spare ? D('OpenAI then sees the question and what it needs from your home. Each answer says who gave it.', 'Silloin OpenAI näkee kysymyksen ja siihen tarvittavat kodin tiedot. Vastauksessa lukee aina, kumpi vastasi.') : D('Nothing is sent to OpenAI.', 'OpenAI:lle ei lähetetä mitään.') })}
    ${when(b.paired, () => cells([cell(`<span class="w22">${icon('desktopcomputer', 17)}</span><span class="v g3 grow"><span>${X('Computer at home', 'Kodin tietokone')}</span><span class="detail">${b.place === 'asleep' ? X('Asleep', 'Nukkuu') : X('Awake', 'Hereillä')}</span></span>`), cellButton(D('Unpair', 'Poista paritus'), () => { b.paired = false; b.place = 'home' }, { id: 'brain.unpair', color: 'red' })], { head: D('Paired with this home', 'Paritettu tähän kotiin'), foot: D('Only the devices of this home can use it. The computer has to be on and awake.', 'Vain tämän kodin laitteet voivat käyttää sitä. Tietokoneen pitää olla päällä ja hereillä.') }))}</div>`)
}
/// A made-up code to look at, not one that can be read.
const pairCode = () => { const n = 17, eye = (x, y) => `<path d="M${x} ${y}h5v5h-5zM${x + 1} ${y + 1}v3h3v-3z" fill-rule="evenodd"/><path d="M${x + 2} ${y + 2}h1v1h-1z"/>`, inEye = (x, y) => (x < 6 && y < 6) || (x > 10 && y < 6) || (x < 6 && y > 10); let dots = ''; for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (!inEye(x, y) && (x * 7 + y * 13 + x * y * 3) % 5 < 2) dots += `M${x} ${y}h1v1h-1z`; return `<svg viewBox="0 0 17 17" aria-hidden="true"><path d="${dots}"/>${eye(0, 0)}${eye(12, 0)}${eye(0, 12)}</svg>` }
SHEETS.pair = { view: (props, sheet) => {
  const app = A, { brain: b } = A.store, s = A.state(sheet.id, { found: props.found ?? false })
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(s.found ? D('Found it', 'Tietokone löytyi') : D('Pair a computer', 'Parita tietokone'))}
    ${s.found ? `<div class="panel h g14">${icon('desktopcomputer', 24, 'violet')}<span class="v g3 grow"><span class="s17">${X('Computer at home', 'Kodin tietokone')}</span><span class="detail">${X('Claude is ready', 'Claude on valmiina')}</span></span></div><p class="s16 w4 muted">${X('It will be paired with the whole home. The other phone and the kitchen display don’t have to do anything.', 'Se paritetaan koko kotiin. Toisen puhelimen ja keittiönäytön ei tarvitse tehdä mitään.')}</p>${primary(D('Pair with our home', 'Parita kotiimme'), () => { b.paired = true; b.place = 'home'; app.dismiss() }, { ic: 'checkmark', id: 'pair.done' })}`
      : `<p class="s16 w4 muted">${X('Start Huushold’s bridge on the computer. It shows a code. Point the camera at it.', 'Käynnistä tietokoneella Huusholdin silta. Se näyttää koodin. Osoita koodia kameralla.')}</p><button class="pair-view" aria-label="${X('Draft: scan the code', 'Vedos: lue koodi')}" ${tap(() => { s.found = true }, 'pair.scan')}>${pairCode()}</button><p class="detail center">${X('Draft: tap the code to scan it', 'Vedos: lue koodi napauttamalla sitä')}</p>`}</div>`)
} }
SHEETS.spare = { view: (props, sheet) => {
  const app = A, { brain: b } = A.store
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(D('OpenAI as the spare?', 'OpenAI varalle?'))}<p class="s17 w4">${X('When Claude at home can’t be reached, your question and the tasks, notes and dates it needs go to OpenAI.', 'Kun kodin Claudeen ei saa yhteyttä, kysymys ja siihen tarvittavat tehtävät, muistiot ja päivät menevät OpenAI:lle.')}</p><p class="s16 w4 muted">${X('It uses your own OpenAI key or ChatGPT account. You can turn this off at any time.', 'Käytössä on oma OpenAI-avaimesi tai ChatGPT-tilisi. Voit ottaa tämän pois milloin vain.')}</p><div class="v g6">${primary(D('Allow', 'Salli'), () => { b.spare = true; app.dismiss() }, { id: 'spare.allow' })}<button class="s16 muted m44 center" ${tap(() => app.dismiss(), 'spare.no')}>${X('Not now', 'Ei nyt')}</button></div></div>`)
} }

// MARK: Laundry: one looks after it, the other is there at the right moment (also a draft)
// The owner keeps the whole and says where help is welcome. The other gets the reminder, so the owner doesn't have to ask.

const sampleLaundry = (store, more) => { store.laundry = { owner: 'Anna', helper: 'Mikko', days: [1, 3, 5], ready: 690, stage: 'washing', steps: [
  { id: 'wash', title: D('Sort and wash', 'Lajittelu ja pesu'), welcome: false, by: null }, { id: 'hang', title: D('Hang up to dry', 'Ripustus'), welcome: true, by: null },
  { id: 'fold', title: D('Fold', 'Viikkaus'), welcome: true, by: null }, { id: 'away', title: D('Put away', 'Paikoilleen vienti'), welcome: true, by: null }], tell: { day: false, ready: true, fold: true }, ...more } }
const laundryLink = store => when(store.laundry, () => linkRow(D('Laundry', 'Pyykit'), 'tshirt', () => store.path.push({ name: 'laundry' }), 'laundry.open'))
const laundryText = l => l.stage === 'none' ? D('Nothing in the machine.', 'Kone on tyhjä.') : l.stage === 'washing' ? D(`The machine is done around ${clockText(l.ready)}.`, `Kone on valmis noin klo ${clockText(l.ready)}.`) : D('The machine is done.', 'Kone on valmis.')
const takeStep = (store, id, name) => { const step = store.laundry.steps.find(x => x.id === id); step.by = step.by === name ? null : name }
/// On the helper's Home on laundry day, until something has been taken.
const laundryHome = store => {
  const l = store.laundry, hang = l?.steps[1]
  if (!l || l.stage === 'none') return ''
  if (store.me === l.owner) return hang.by ? `<div class="panel h g14">${avatar(hang.by, 32)}<span class="v g3 grow"><span class="s17">${X(`${hang.by} will hang the laundry`, `${hang.by} ripustaa pyykit`)}</span><span class="detail">${esc(laundryText(l))}</span></span></div>` : ''
  return `<div class="panel v g12"><button class="h g14 top" style="text-align:left" ${tap(() => store.path.push({ name: 'laundry' }), 'laundry.home')}><span class="w22 brief-ic">${icon('tshirt', 20)}</span><span class="v g3 grow"><span class="s17">${X(`${l.owner}’s laundry day`, `${l.owner} pesee tänään pyykkiä`)}</span><span class="s15 w4 muted">${esc(laundryText(l))}</span></span></button><div>${hang.by === store.me ? `<button class="s15 h g8 m36" ${tap(() => takeStep(store, 'hang', store.me), 'laundry.undo')}><span class="violet">${icon('checkmark', 14, '', 2.4)}</span>${X('You’ll hang it. Change', 'Sinä ripustat. Muuta')}</button>` : little(D('I’ll hang it', 'Minä ripustan'), () => takeStep(store, 'hang', store.me), { dark: true, id: 'laundry.take' })}</div></div>`
}

PAGES.laundry = (route, { back, key }) => {
  const { store } = A, app = A, { laundry: l } = store, mine = store.me === l.owner
  const step = x => `<div class="h g12 dump-row"><span class="v g3 grow"><span class="s17 w4">${esc(x.title)}</span><span class="detail">${esc(x.by ? D(`${x.by} does this`, `${x.by} hoitaa tämän`) : x.welcome ? D('Help is welcome', 'Apu on tervetullutta') : D(`${l.owner} likes to do this`, `${l.owner} tekee tämän mielellään itse`))}</span></span>${x.by ? avatar(x.by, 28) : ''}${mine ? when(!x.by, () => little(x.welcome ? D('I’ll do it', 'Teen itse') : D('Help welcome', 'Apu käy'), () => { x.welcome = !x.welcome }, { id: 'laundry.welcome.' + x.id })) : when(x.welcome && l.stage !== 'none', () => little(x.by === store.me ? D('Undo', 'Peru') : D('I’ll take it', 'Otan tämän'), () => takeStep(store, x.id, store.me), { id: 'laundry.step.' + x.id }))}</div>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g8"><h1 class="t-page">${X('Laundry', 'Pyykit')}</h1><p class="s16 w4 muted">${mine ? X(`This is yours. ${l.helper} is reminded of the parts where help is welcome.`, `Tämä on sinun. ${l.helper} saa muistutuksen kohdista, joihin apu käy.`) : X(`${l.owner} looks after this. You’re reminded when a hand is useful.`, `${l.owner} huolehtii tästä. Saat muistutuksen, kun avusta on hyötyä.`)}</p></div>
    <div class="panel v g12"><div class="h g14"><span class="w22 brief-ic">${icon('tshirt', 20)}</span><span class="s17 grow">${esc(laundryText(l))}</span></div>${when(mine, () => `<div>${l.stage === 'none' ? little(D('Machine on', 'Kone päälle'), () => { l.stage = 'washing' }, { dark: true, id: 'laundry.start' }) : little(D('All put away', 'Kaikki paikoillaan'), () => { l.stage = 'none'; l.steps.forEach(x => { x.by = null }) }, { id: 'laundry.end' })}</div>`)}</div>
    <div class="v">${heading(D('This load', 'Tämä koneellinen'))}${each(l.steps, step)}</div>
    <div class="v g12">${heading(D('Laundry days', 'Pyykkipäivät'))}<div class="day-row">${each(WEEK, d => { const on = l.days.includes(d); return `<button class="${on ? 'on' : ''}" aria-pressed="${on}" aria-label="${esc(dayName(d))}" ${mine ? '' : 'disabled'} ${tap(() => { l.days = on ? l.days.filter(x => x !== d) : [...l.days, d].sort() }, 'laundry.day')}>${esc(dayShort(d))}</button>` })}</div>${when(!mine, () => `<p class="detail">${X(`${l.owner} chooses the days.`, `${l.owner} valitsee päivät.`)}</p>`)}</div>
    ${when(!mine, () => cells([['day', D('In the morning of a laundry day', 'Pyykkipäivän aamuna')], ['ready', D('When the machine is done', 'Kun kone on valmis')], ['fold', D('When it’s dry and can be folded', 'Kun pyykit ovat kuivia')]].map(([k, title]) => cellToggle(title, l.tell[k], v => { l.tell[k] = v }, { id: 'laundry.tell.' + k })), { head: D('Remind me', 'Muistuta minua'), foot: D(`Only you get these. If ${l.owner} has already done it, nothing comes.`, `Muistutus tulee vain sinulle. Jos ${l.owner} on jo ehtinyt, sitä ei tule.`) }))}</div>`)
}

// MARK: The home's details: insurance, bills, contracts, the home and its people (also a draft)
// Renewals become ordinary dates to remember, so they come up on Home in time and nothing is saved twice.

const AFFAIRS = () => ({ insurance: [D('Insurance', 'Vakuutukset'), 'umbrella', D('Home insurance', 'Kotivakuutus')], bill: [D('Bills', 'Laskut'), 'doc.plaintext', D('Electricity', 'Sähkö')], contract: [D('Contracts and subscriptions', 'Sopimukset ja tilaukset'), 'repeat', D('Phone plan', 'Puhelinliittymä')] })
const newAffair = (group, title, more = {}) => ({ id: uid(), group, title, company: '', price: '', per: 'month', due: null, owner: A?.store?.me ?? 'Mikko', notes: '', auto: false, ...more })
function sampleHomefile(store, more) {
  const ahead = n => dayText(addDays(now(), n)), mutual = D('Insurance company', 'Vakuutusyhtiö')
  store.homefile = { ai: false, things: [
    newAffair('insurance', D('Home insurance', 'Kotivakuutus'), { company: mutual, price: '264', per: 'year', due: ahead(41), owner: 'Mikko' }),
    newAffair('insurance', D('Car insurance', 'Autovakuutus'), { company: mutual, price: '612', per: 'year', due: ahead(152), owner: 'Mikko' }),
    newAffair('insurance', D('Ella’s accident insurance', 'Ellan tapaturmavakuutus'), { company: D('Another company', 'Toinen yhtiö'), price: '96', per: 'year', due: ahead(210), owner: 'Anna' }),
    newAffair('bill', D('Electricity', 'Sähkö'), { company: D('Electricity company', 'Sähköyhtiö'), price: '74', owner: 'Mikko', auto: true }),
    newAffair('bill', D('Water', 'Vesi'), { company: D('Housing company', 'Taloyhtiö'), price: '48', owner: 'Anna' }),
    newAffair('bill', D('After-school club', 'Iltapäiväkerho'), { company: D('City', 'Kaupunki'), price: '120', owner: 'Anna', auto: true }),
    newAffair('contract', D('Home internet', 'Kodin netti'), { company: D('Operator', 'Operaattori'), price: '30', due: ahead(18), owner: 'Mikko', auto: true, notes: D('The fixed price ends, so ask for a new offer.', 'Määräaikainen hinta päättyy. Kysy uusi tarjous.') }),
    newAffair('contract', D('Streaming', 'Suoratoisto'), { company: '', price: '14', owner: 'Anna', auto: true }),
  ],
    places: [[D('Main water valve', 'Veden pääsulku'), D('Cabinet in the hall', 'Eteisen kaappi')], [D('Fuse box', 'Sähkötaulu'), D('Behind the front door', 'Ulko-oven takana')], [D('Receipts and warranties', 'Kuitit ja takuut'), D('Folder in the study', 'Työhuoneen kansio')], [D('Maintenance number', 'Huoltoyhtiön numero'), '']],
    people: [{ name: 'Ella', facts: [[D('Born', 'Syntynyt'), store.board.dates[0] ? fmt(dayDate(store.board.dates[0].day), 'digits') : ''], [D('School', 'Koulu'), D('First grade', '1. luokka')], [D('Allergies', 'Allergiat'), D('Nuts', 'Pähkinä')], [D('Size', 'Koko'), '128']] }, { name: 'Anna', facts: [[D('Passport expires', 'Passi vanhenee'), '']] }, { name: 'Mikko', facts: [[D('Passport expires', 'Passi vanhenee'), fmt(addDays(now(), 84), 'digits')]] }], ...more }
  for (const x of store.homefile.things) linkRenewal(store, x)
}
/// A renewal day lives among the dates to remember, a month ahead.
function linkRenewal(store, x) {
  store.board.dates = store.board.dates.filter(d => d.affair !== x.id)
  if (x.due) store.board.dates.push(newDate(x.title, x.group === 'insurance' ? 'insurance' : 'other', x.due, { years: 1, lead: 30, affair: x.id }))
}
const priceOf = x => Number(String(x.price).replace(',', '.')) || 0, monthly = x => x.per === 'year' ? priceOf(x) / 12 : priceOf(x)
const euros = n => D(`€${Math.round(n)}`, `${Math.round(n)} €`)
const affairText = x => [x.company, priceOf(x) && `${euros(priceOf(x))}/${x.per === 'year' ? D('year', 'vuosi') : D('month', 'kk')}`, x.due ? D(`ends ${fmt(dayDate(x.due), 'taskDay')}`, `päättyy ${fmt(dayDate(x.due), 'taskDay')}`) : x.auto && D('paid automatically', 'maksu hoituu itsestään')].filter(Boolean).join(' · ')
const homefileLink = store => when(store.homefile, () => linkRow(D('The home’s details', 'Kodin tiedot'), 'umbrella', () => store.path.push({ name: 'homefile' }), 'homefile.open'))

PAGES.homefile = (route, { back, key }) => {
  const { store } = A, app = A, { homefile: f } = store, s = A.state('homefile', { part: 'money' }), groups = AFFAIRS(), total = f.things.reduce((sum, x) => sum + monthly(x), 0)
  const soon = f.things.filter(x => x.due && between(now(), dayDate(x.due)) >= 0 && between(now(), dayDate(x.due)) <= 45).sort((a, b) => a.due.localeCompare(b.due)), taskFor = x => D(`Get offers: ${x.title}`, `Kilpailuta: ${x.title}`)
  const money = () => !f.things.length ? `<div class="v g16"><p class="s16 w4 muted">${X('Start with one, such as the home insurance. You’ll be reminded a month before it ends.', 'Aloita yhdestä, vaikka kotivakuutuksesta. Saat muistutuksen kuukautta ennen kuin se päättyy.')}</p>${primary(D('Add the first', 'Lisää ensimmäinen'), () => app.present('affair', { group: 'insurance' }), { ic: 'plus', id: 'homefile.first' })}${primary(D('Add from a photo', 'Lisää kuvasta'), () => app.present('scan'), { plain: true, ic: 'doc.viewfinder', id: 'homefile.scan' })}</div>`
    : `<div class="panel v g4"><span class="detail">${X('Altogether a month', 'Yhteensä kuukaudessa')}</span><span class="t-page">${esc(euros(total))}</span><span class="s15 w4 muted">${esc(D(`${euros(total * 12)} a year`, `${euros(total * 12)} vuodessa`))}</span></div>${primary(D('Add from a photo', 'Lisää kuvasta'), () => app.present('scan'), { plain: true, ic: 'doc.viewfinder', id: 'homefile.scan' })}
    ${when(soon.length, () => `<div class="v">${heading(D('Worth a look now', 'Nyt ajankohtaista'))}${each(soon, x => { const made = store.board.tasks.some(t => t.title === taskFor(x)); return `<div class="h g12 dump-row"><span class="v g3 grow"><span class="s17">${esc(x.title)}</span><span class="detail">${esc(D(`Ends in ${between(now(), dayDate(x.due))} days`, `Päättyy ${between(now(), dayDate(x.due))} päivän päästä`))}</span></span>${made ? `<span class="s15 w4 muted h g6">${icon('checkmark', 13, '', 2.4)}${X('Task added', 'Tehtävä lisätty')}</span>` : little(D('Make a task', 'Tee tehtävä'), () => store.board.tasks.push(newTask(taskFor(x), x.owner, { due: addDays(dayDate(x.due), -14), help: 'show', waiting: null })), { id: 'homefile.task' })}</div>` })}</div>`)}
    ${each(Object.entries(groups), ([g, [title]]) => `<div class="v">${heading(title)}${each(f.things.filter(x => x.group === g), x => `<button class="row" ${tap(() => app.present('affair', { id: x.id }), 'homefile.thing')}>${rowText({ title: x.title, detail: affairText(x), owner: x.owner })}</button>`)}${addRow(D('Add', 'Lisää'), () => app.present('affair', { group: g }), 'homefile.add.' + g)}</div>`)}`
  const fact = ([name, value], set, id) => cell(`<span class="grow">${esc(name)}</span>${field({ k: id, id, value, cls: 'fact', hint: D('Add', 'Lisää'), on: set })}`)
  const home = () => `${cells(f.places.map((p, i) => fact(p, v => { p[1] = v }, 'place.' + i)), { head: D('Where things are', 'Missä mikäkin on'), foot: D('Useful in a hurry, and for someone looking after your home.', 'Hyödyksi, kun on kiire tai joku muu katsoo kotinne perään.') })}`
  const people = () => each(f.people, (p, i) => cells(p.facts.map((x, n) => fact(x, v => { x[1] = v }, `person.${i}.${n}`)), { head: p.name })) + `<p class="detail">${X('From these, Huushold can bring up a passport, a birthday or a clothing size in good time.', 'Näistä Huushold osaa muistuttaa ajoissa esimerkiksi passista, syntymäpäivästä tai vaatekoosta.')}</p>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g12"><h1 class="t-page">${X('The home’s details', 'Kodin tiedot')}</h1>${segments([['money', D('Payments', 'Maksut')], ['home', D('Home', 'Koti')], ['people', D('People', 'Perhe')]], s.part, v => { s.part = v }, 'homefile.part')}</div>${{ money, home, people }[s.part]()}
    ${cells([cellToggle(D('The AI may use these', 'Tekoäly saa käyttää näitä'), f.ai, v => { f.ai = v }, { ic: 'sparkles', id: 'homefile.ai' })], { foot: f.ai ? D('When you ask something, these details can go to the AI that answers.', 'Kun kysyt jotain, nämä tiedot voivat mennä vastaavalle tekoälylle.') : D('Both of you see these. Only the name and end day go to the AI you use, like other dates to remember. Don’t save passwords or card numbers here.', 'Näette nämä molemmat. Tekoälylle menevät vain nimi ja päättymispäivä, kuten muutkin tärkeät päivät. Älä tallenna tänne salasanoja tai korttien numeroita.') })}</div>`)
}
SHEETS.affair = { view: ({ id, group, read }, sheet) => {
  const { store } = A, { homefile: f } = store, known = id && f.things.find(x => x.id === id), groups = AFFAIRS(), s = A.state(sheet.id, {}), x = s.item ??= known ? { ...known } : read ? { ...read } : newAffair(group, '')
  const save = () => { x.title = x.title.trim(); known ? Object.assign(known, x) : f.things.push(x); linkRenewal(store, x); A.dismiss() }
  const sw = (title, on, set, id) => `<button class="h" style="min-height:40px" role="switch" aria-checked="${on}" ${tap(set, id)}><span class="grow">${esc(title)}</span><span class="toggle ${on ? 'on' : ''}"></span></button>`
  return libraryFrame(sheet.id, known ? D('Edit', 'Muokkaa') : read ? D('Check these', 'Tarkista tiedot') : D('New', 'Uusi'), `${when(read, () => `<div class="panel h g12 top"><span class="w22 violet">${icon('doc.viewfinder', 18)}</span><span class="s15 w4 grow">${X('Filled in from the photo. Nothing is saved yet.', 'Täytetty kuvasta. Mitään ei ole vielä tallennettu.')}${priceOf(x) ? '' : ` ${X('The paper had no monthly price.', 'Kuukausihintaa paperissa ei ollut.')}`}</span></div>`)}${choiceLine(D('What', 'Mikä'), Object.entries(groups).map(([k, [t, ic]]) => [k, t, ic]), x.group, k => { x.group = k }, 'affair.group')}
    ${field({ k: 'title', id: 'affair.title', cls: 'list-field', value: x.title, hint: groups[x.group][2], on: v => { x.title = v } })}
    ${field({ k: 'company', id: 'affair.company', cls: 'list-field', value: x.company, hint: D('Which company?', 'Missä yhtiössä?'), on: v => { x.company = v } })}
    <div class="v g10">${field({ k: 'price', id: 'affair.price', cls: 'list-field', value: String(x.price), hint: D('Price in euros', 'Hinta euroina'), on: v => { x.price = v } })}${segments([['month', D('A month', 'Kuukaudessa')], ['year', D('A year', 'Vuodessa')]], x.per, v => { x.per = v }, 'affair.per')}</div>
    <div class="v g6">${sw(D('Ends or renews on a day', 'Päättyy tai uusiutuu tiettynä päivänä'), !!x.due, () => { x.due = x.due ? null : dayText(addDays(now(), 60)) }, 'affair.renews')}${when(x.due, () => `<div class="h between" style="min-height:48px"><span>${X('Day', 'Päivä')}</span>${field({ k: 'due', id: 'affair.due', type: 'date', value: x.due, cls: 'date-pill', on: v => { if (dayDate(v)) x.due = v } })}</div><p class="s14 violet">${X('Comes up on Home a month before.', 'Nousee Kotiin kuukautta ennen.')}</p>`)}${sw(D('Paid automatically', 'Maksu hoituu itsestään'), x.auto, () => { x.auto = !x.auto }, 'affair.auto')}</div>
    <div class="v g6"><span class="detail">${X('Who looks after it?', 'Kumpi huolehtii?')}</span>${segments([[store.me, store.me], [store.partner, store.partner]], x.owner, v => { x.owner = v }, 'affair.owner')}</div>
    ${field({ k: 'notes', cls: 'list-field', multi: true, rows: 2, value: x.notes, hint: D('Good to know', 'Hyvä tietää'), on: v => { x.notes = v } })}
    ${when(known, () => `<button class="h g8 red s15" ${tap(() => { f.things = f.things.filter(y => y.id !== id); linkRenewal(store, { id }); A.dismiss() }, 'affair.delete')}>${icon('trash', 15)}${X('Delete', 'Poista')}</button>`)}`, D('Save', 'Tallenna'), save, !x.title.trim())
} }

// A photo of a bill or a policy fills the details in. Nothing is saved before it has been checked.
const sampleRead = () => newAffair('contract', D('Electricity contract', 'Sähkösopimus'), { company: D('Electricity company', 'Sähköyhtiö'), due: dayText(addDays(now(), 74)), notes: D('Fixed price, 7.9 cents a kWh. Two weeks’ notice.', 'Määräaikainen, 7,9 snt/kWh. Irtisanomisaika 2 viikkoa.') })
const paper = () => `<div class="paper" aria-hidden="true"><b>${X('Electricity contract', 'Sähkösopimus')}</b><i style="width:55%"></i><i></i><i style="width:80%"></i><span>${esc(`${fmt(addDays(now(), -291), 'digits')} – ${fmt(addDays(now(), 74), 'digits')}`)}</span><i style="width:70%"></i><i style="width:40%"></i></div>`
SHEETS.scan = { view: (props, sheet) => {
  const app = A, s = A.state(sheet.id, { stage: 'pick' })
  const read = () => { s.stage = 'reading'; if (!app.frame) setTimeout(() => app.run(() => { if (s.stage !== 'reading' || app.sheets.at(-1)?.id !== sheet.id) return; app.dismiss(); app.present('affair', { read: sampleRead() }) }), 1400) }
  const pick = (retry = false) => `<div class="v g6">${primary(retry ? D('Take a new photo', 'Ota uusi kuva') : D('Take a photo', 'Ota kuva'), read, { ic: 'doc.viewfinder', id: 'scan.photo' })}${primary(D('Choose a photo or PDF', 'Valitse kuva tai PDF'), read, { plain: true, id: 'scan.file' })}${when(!retry, () => `<button class="s15 muted m44 center" ${tap(() => { s.stage = 'failed' }, 'scan.fail')}>${X('Draft: what if it can’t be read?', 'Vedos: entä jos siitä ei saa selvää?')}</button>`)}</div>`
  const body = { pick: () => `${paper()}<p class="s16 w4 muted">${X('Photograph a bill, a policy or a contract. Huushold fills in the details and you check them.', 'Kuvaa lasku, vakuutuskirja tai sopimus. Huushold täyttää tiedot, ja sinä tarkistat ne.')}</p>${pick()}<p class="detail">${X('The photo goes to the AI you use. Huushold doesn’t keep it. Cover your personal identity code and account numbers.', 'Kuva menee käyttämällesi tekoälylle. Huushold ei säilytä sitä. Peitä henkilötunnus ja tilinumerot.')}</p>`,
    reading: () => `${paper()}<div class="h g10 s16 w4 muted" style="justify-content:center">${spinner}${X('Reading the details…', 'Luetaan tietoja…')}</div>`,
    failed: () => `<div class="panel v g6"><span class="s17">${X('The text wasn’t clear enough', 'Tekstistä ei saanut selvää')}</span><span class="s15 w4 muted">${X('Put the paper on a table in good light and fit all of it in the picture.', 'Laita paperi pöydälle hyvään valoon ja ota koko sivu kuvaan.')}</span></div>${pick(true)}<button class="s16 muted m44 center" ${tap(() => { app.dismiss(); app.present('affair', { group: 'contract' }) }, 'scan.write')}>${X('Fill it in yourself', 'Täytä itse')}</button>` }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(D('From a photo', 'Lisää kuvasta'))}${body[s.stage]()}</div>`)
} }
