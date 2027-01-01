// Responsibilities, where a hand is useful, and what’s heavy this week: UI/DutyViews.
'use strict'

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
  const add = (area, title, more = {}) => { const task = newTask(title, areas[area].owner, { created, duty: areas[area].id, help: 'show', waiting: null, ...more }); store.board.tasks.push(task); return task }
  store.board.tasks[0].duty = areas.school.id
  store.board.tasks[0].help = 'show'
  add('home', D('Report the leaking tap', 'Ilmoita vuotavasta hanasta'), { waiting: addDays(now(), -6) })
  add('clothes', D('Buy winter boots for Ella, size 32', 'Osta Ellalle talvikengät, koko 32'), { due: day(5), why: D('The old ones are getting small', 'Vanhat käyvät pieniksi') })
  add('party', D('Ella’s birthday party', 'Ellan synttärit'), { due: day(18), help: 'ask', steps: [step(D('Send the invitations', 'Lähetä kutsut'), 'Anna'), step(D('Book the place', 'Varaa tila'), 'Anna', true), step(D('Order the cake', 'Tilaa kakku'), 'Anna'), step(D('Gift ideas for grandparents', 'Lahjaideat isovanhemmille'), 'Anna')] })
  add('hobbies', D('Sign up for spring swimming', 'Ilmoita kevään uimakouluun'), { due: day(11) })
  add('health', D('Book my own doctor’s appointment', 'Varaa oma lääkäriaika'), { help: 'own' })
  add('days', D('Take the bike in for service', 'Vie pyörä huoltoon'), { doing: true })
  store.board.tasks.find(t => t.duty === areas.hobbies.id).doing = true
  store.board.letters = sampleMessages(areas)
  store.viewer = viewer
  store.board.duties = Object.values(areas)
  store.help = { done: null, later: {}, week: { sent: null, words: '' } }
  return areas
}

// MARK: What it does

const areaOf = (store, id) => store.board.duties.find(a => a.id === id)
const openIn = (store, area) => store.board.tasks.filter(t => t.duty === area.id && !t.completed)
const openSteps = (task, name) => task.steps.filter(s => !s.done && s.owner === name)

/// Why a task of the other one is worth bringing up now, or null. The most useful has the lowest rank.
function helpReason(store, task) {
  const area = areaOf(store, task.duty)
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
  return draftStrip(store) + nowHome(store) + when(taken.length, () => `<div class="v">${heading(D(`${store.partner} is helping`, `${store.partner} auttaa`))}${each(taken, t => `<button class="row" ${tap(() => store.open({ kind: 'task', id: t.id }), 'help.taken')}><span class="w22 violet">${icon('checkmark.circle', 17)}</span>${rowText({ title: t.helping ? t.title : openSteps(t, store.partner).map(s => s.title).join(', '), detail: t.helping ? areaOf(store, t.duty)?.title : t.title, owner: store.partner })}</button>`)}</div>`)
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
const helpLinks = store => !store.help ? '' : linkRow(L('Responsibilities'), 'person.2', () => store.path.push({ name: 'areas' }), 'duties.open') + linkRow(L('What’s heavy this week?'), 'heart', () => A.present('helpweek'), 'help.week') + linkRow(L('Messages together'), 'bubble.left', () => store.path.push({ name: 'messages' }), 'letters.open')

/// On a task's page: taking it, or for its owner how much the other one is asked in.
function helpTask(store, task) {
  const area = store.help && areaOf(store, task.duty)
  if (!area || task.completed) return ''
  const open = `<button class="h g8 s15 w4 muted m36" ${tap(() => A.push('area', area.id), 'area.open')}>${icon(area.icon, 15)}${esc(area.title)}</button>`
  const doing = task.owner === store.me ? `<button class="h m44 s16 w4" role="switch" aria-checked="${!!task.doing}" ${tap(() => { task.doing = !task.doing }, 'task.doing')}><span class="grow">${X('I’m on it now', 'Työn alla nyt')}</span><span class="toggle ${task.doing ? 'on' : ''}"></span></button>` : task.doing ? `<span class="h g8 s15 violet">${icon('clock', 15)}${X(`${task.owner} is on it now`, `${task.owner} tekee tätä nyt`)}</span>` : ''
  const write = `<div>${little(D('Write a message together', 'Kirjoittakaa viesti yhdessä'), () => startMessage(store, { to: '', about: task.title, duty: area.id }), { id: 'message.fromTask' })}</div>`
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
  const { store } = A, areas = store.board.duties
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
  const piece = text => `<div class="row"><span class="grow s16 w4">${esc(text)}</span>${mine ? '' : little(D('I’ll do this', 'Hoidan tämän'), () => { const task = newTask(text, store.me, { duty: area.id, helping: area.owner, help: 'show', waiting: null }); store.board.tasks.push(task); store.help.done = { text: D(`You’re on “${text}”.`, `Hoidat: ${text}.`), undo: () => { store.board.tasks = store.board.tasks.filter(t => t !== task) } } }, { id: 'area.piece', off: open.some(t => t.title === text) })}</div>`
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
  const save = () => { const values = { ...s, title: s.title.trim(), pieces: s.pieces.split('\n').map(t => t.trim()).filter(Boolean) }; known ? Object.assign(known, values) : store.board.duties.push(newArea('', 'person', store.me, values)); A.dismiss() }
  const box = (k, label, hint, rows) => `<div class="v g6"><span class="s14 muted">${esc(label)}</span>${field({ k: 'area.' + k, id: 'area.' + k, multi: rows > 1, rows, cls: 'list-field', value: s[k], hint, on: v => { s[k] = v } })}</div>`
  return libraryFrame(sheet.id, known ? L('Edit') : D('New responsibility', 'Uusi vastuu'), box('title', D('Name', 'Nimi'), D('Hobbies', 'Harrastukset'), 1) + box('about', D('What it includes', 'Mitä siihen kuuluu'), D('Signing up, absences, gear', 'Ilmoittautumiset, poissaolot, varusteet'), 2) + box('pieces', D('What would help, one per line', 'Mikä auttaisi, yksi riville'), D('Pack the bag the night before', 'Pakkaa kassi edellisenä iltana'), 3) + box('know', D('Good to know', 'Hyvä tietää'), D('Contacts, sizes, habits', 'Yhteystiedot, koot, tavat'), 2), L('Save'), save, !s.title.trim(), 'area.save')
} }

/// Once a week. One marks what weighs, and the other then sees the parts worth taking.
SHEETS.helpweek = { view: (props, sheet) => {
  const { store } = A, { help } = store, mine = store.board.duties.filter(a => a.owner === store.me && !a.own), s = A.state(sheet.id, { heavy: mine.filter(a => a.heavy).map(a => a.id), words: help.week.by === store.me ? help.week.words : '', routines: help.week.by === store.me ? help.week.routines ?? [] : [] }), own = store.board.routines.filter(r => r.owner === store.me && !r.paused)
  const theirs = help.week.by === store.partner, heavy = store.board.duties.filter(a => a.owner === store.partner && a.heavy), list = helpful(store)
  const send = () => { for (const a of mine) a.heavy = s.heavy.includes(a.id); help.week = { by: store.me, words: s.words.trim(), routines: s.routines }; A.dismiss() }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(D('This week', 'Tämä viikko'))}
    ${when(theirs, () => `<div class="panel v g10"><span class="h g8 s15">${avatar(store.partner)}${X(`${store.partner}: what’s heavy now`, `${store.partner}: mikä painaa nyt`)}</span><p class="d20">${esc(heavy.length || heavyRoutines(store).length ? [...heavy, ...heavyRoutines(store)].map(a => a.title).join(' · ') : D('Nothing in particular', 'Ei mikään erityisesti'))}</p>${when(help.week.words, `<p class="s16 w4">“${esc(help.week.words)}”</p>`)}</div>`)}
    ${when(list.length || heavyRoutines(store).length || help.done, () => `<div class="v">${heading(D('Choose what you’ll take', 'Valitse, mihin tartut'))}${helpDone(store)}${each(list.slice(0, 3), helpCard)}${each(heavyRoutines(store), heavyCard)}</div>`)}
    <div class="v g12">${heading(D('What’s heavy for you right now?', 'Mikä sinua painaa juuri nyt?'))}<div class="h wrap g8">${each(mine, a => { const on = s.heavy.includes(a.id); return `<button class="cap ${on ? 'on' : ''}" aria-pressed="${on}" ${tap(() => { s.heavy = on ? s.heavy.filter(x => x !== a.id) : [...s.heavy, a.id] }, 'week.area')}>${icon(a.icon, 14)}${esc(a.title)}</button>` })}</div>${when(own.length, () => `<span class="detail">${X('Routines', 'Rutiinit')}</span><div class="h wrap g8">${each(own, r => { const on = s.routines.includes(r.id); return `<button class="cap ${on ? 'on' : ''}" aria-pressed="${on}" ${tap(() => { s.routines = on ? s.routines.filter(x => x !== r.id) : [...s.routines, r.id] }, 'week.routine')}>${icon('sparkles', 14)}${esc(r.title)}</button>` })}</div>`)}${field({ k: 'week.words', id: 'week.words', multi: true, rows: 2, cls: 'list-field', value: s.words, hint: D('What would help most? (optional)', 'Mikä auttaisi eniten? (ei pakollinen)'), on: v => { s.words = v } })}<p class="detail">${X(`${store.partner} sees this. Your responsibilities stay yours.`, `${store.partner} näkee tämän. Vastuusi pysyvät sinulla.`)}</p></div>
    ${primary(L('Done'), send, { ic: 'checkmark', id: 'week.send' })}</div>`)
} }
