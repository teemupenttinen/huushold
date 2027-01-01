// Insurance, bills, contracts and people’s facts: UI/HomeDetailsViews, with the logic of Core/HomeDetails.
'use strict'

// MARK: Prices

/// "264", "264,50" and "1 200,00 €" as people and papers write them. Null when it isn't a price.
function readEuros(text) {
  let rest = String(text).toLowerCase().replace(/euroa|euros|euro|eur|€|\s/g, '').replace(/[.,]-$/, '')
  if (!/^\d[\d.,]*$/.test(rest)) return null
  const marks = rest.replace(/\d/g, ''), last = rest.search(/[.,]\d*$/)
  let fraction = ''
  if (last >= 0) {
    const after = rest.slice(last + 1), mixed = new Set(marks).size > 1
    const thousands = mixed ? [...marks].filter(m => m === rest[last]).length > 1 : marks.length > 1 || (after.length === 3 && rest[0] !== '0')
    if (!thousands) { fraction = after; rest = rest.slice(0, last) }
  }
  const value = Number(`${rest.replace(/[.,]/g, '')}.${fraction || 0}`)
  return value < 1e7 ? value : null
}
const wholePrice = value => Math.round(value * 100) % 100 === 0
const euros = value => new Intl.NumberFormat(LANG === 'fi' ? 'fi-FI' : 'en-US', { style: 'currency', currency: 'EUR', minimumFractionDigits: wholePrice(value) ? 0 : 2, maximumFractionDigits: wholePrice(value) ? 0 : 2 }).format(value)
const plainEuros = value => value == null ? '' : value.toFixed(wholePrice(value) ? 0 : 2).replace('.', LANG === 'fi' ? ',' : '.')

// MARK: Insurance, bills and contracts

const AFFAIRS = () => ({ insurance: [L('Insurance policies'), 'umbrella', L('Home insurance')], bill: [L('Bills'), 'doc.plaintext', L('Electricity')], contract: [L('Contracts and subscriptions'), 'repeat', L('Phone plan')] })
const monthly = x => x.yearly ? (x.price ?? 0) / 12 : x.price ?? 0
/// The day it ends or renews next. It comes round every year, like its date to remember.
const affairEnds = x => x.due ? occurrence({ day: x.due, years: 1 }) : null
function affairText(x) {
  const end = affairEnds(x)
  return [x.company, x.price > 0 && (x.yearly ? L('%@/year', euros(x.price)) : L('%@/month', euros(x.price))), end ? L('ends %@', fmt(end, between(now(), end) < 300 ? 'taskDay' : 'shortYear')) : x.auto && L('paid automatically')].filter(Boolean).join(' · ')
}
const endsIn = days => days <= 0 ? L('Ends today') : days === 1 ? L('Ends tomorrow') : L('Ends in %lld days', days)
const affairsEndingSoon = store => store.board.affairs.filter(x => affairEnds(x) && between(now(), affairEnds(x)) <= 45).sort((a, b) => affairEnds(a) - affairEnds(b))
const affairKey = x => `date|${x.id}|${dayText(affairEnds(x))}`
/// Asks for offers two weeks before it ends. It's the same task Home would suggest for that day, so there's only ever one.
function offerTask(x) {
  const end = affairEnds(x), day = new Date(Math.min(Math.max(addDays(end, -14), addDays(startOf(now()), 1)), end))
  return newTask(L('Get offers: %@', x.title), x.owner, { due: at(day, 9), ahead: affairKey(x) })
}
/// Saves it and moves its date to remember along, as one change.
function saveAffair(store, x, known) {
  const { board } = store, before = known && { ...known }, saved = known ? Object.assign(known, x) : x
  if (!known) board.affairs.push(saved)
  const date = board.dates.find(d => d.id === saved.id), kind = saved.group === 'insurance' ? 'insurance' : 'other'
  if (!saved.due) board.dates = board.dates.filter(d => d.id !== saved.id)
  else if (!date) board.dates.push(newDate(saved.title, kind, saved.due, { id: saved.id, years: 1, lead: 30 }))
  else {
    if (before?.title !== saved.title) date.title = saved.title
    if (before?.group !== saved.group) date.kind = kind
    if (before?.due !== saved.due) Object.assign(date, { day: saved.due, skipped: null })
  }
}
function removeAffair(store, id) { const { board } = store; board.affairs = board.affairs.filter(x => x.id !== id); board.dates = board.dates.filter(d => d.id !== id) }
/// Whether the AI may read prices, companies and people's facts.
const sharesDetails = store => !!store.board.setup?.detailsToAI

const homefileLink = store => linkRow(L('The home’s details'), 'umbrella', () => store.path.push({ name: 'homefile' }), 'details.open')

PAGES.homefile = (route, { back, key }) => {
  const s = A.state('homefile', { part: 'money' }), { store } = A, on = sharesDetails(store)
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g12"><h1 class="t-page">${T('The home’s details')}</h1>${segments([['money', L('Payments')], ['people', L('Family')]], s.part, v => { s.part = v }, 'homefile.part')}</div>${s.part === 'money' ? affairsPart() : peoplePart()}
    ${cells([cellToggle(L('The AI may use these'), on, v => { (store.board.setup ??= {}).detailsToAI = v }, { ic: 'sparkles', id: 'homefile.ai' })], { foot: on ? L('When you ask something, these details can go to the AI that answers.') : L('Both of you see these. Only the name and end day go to the AI you use, like other dates to remember. Don’t save passwords or card numbers here.') })}</div>`)
}
function affairsPart() {
  const app = A, { store } = app, { affairs } = store.board, total = Math.round(affairs.reduce((sum, x) => sum + monthly(x), 0)), yearly = Math.round(affairs.reduce((sum, x) => sum + monthly(x), 0) * 12), soon = affairsEndingSoon(store)
  const scan = primary(L('Add from a photo'), () => app.present('scan'), { plain: true, ic: 'doc.viewfinder', id: 'homefile.scan' })
  if (!affairs.length) return `<div class="v g16"><p class="s16 w4 muted">${T('Start with one, such as the home insurance. You’ll be reminded a month before it ends.')}</p>${primary(L('Add the first'), () => app.present('affair', { group: 'insurance' }), { ic: 'plus', id: 'homefile.first' })}${scan}</div>`
  return `<div class="panel v g4"><span class="detail">${T('Altogether a month')}</span><span class="t-page num">${esc(euros(total))}</span><span class="s15 w4 muted">${T('%@ a year', euros(yearly))}</span></div>${scan}
    ${when(soon.length, () => `<div class="v">${heading(L('Worth a look now'))}${each(soon, x => `<div class="h g12 dump-row"><span class="v g3 grow"><span class="s17">${esc(x.title)}</span><span class="detail">${esc(endsIn(between(now(), affairEnds(x))))}</span></span>${store.board.tasks.some(t => t.ahead === affairKey(x)) ? `<span class="s15 w4 muted h g6">${icon('checkmark', 13, '', 2.4)}${T('Task added')}</span>` : little(L('Make a task'), () => store.board.tasks.push(offerTask(x)), { id: 'homefile.task' })}</div>`)}</div>`)}
    ${each(Object.entries(AFFAIRS()), ([group, [title]]) => `<div class="v">${heading(title)}${each(affairs.filter(x => x.group === group), x => `<button class="row" ${tap(() => app.present('affair', { id: x.id }), 'homefile.thing')}>${rowText({ title: x.title, detail: affairText(x), owner: x.owner })}</button>`)}${addRow(L('Add'), () => app.present('affair', { group }), 'homefile.add.' + group)}</div>`)}`
}

/// `id` edits one, `group` starts a new one, and `read` is what came of reading a paper: { affair, problem }.
SHEETS.affair = { view: ({ id, group, read }, sheet) => {
  const { store } = A, known = id && store.board.affairs.find(x => x.id === id), groups = AFFAIRS(), s = A.state(sheet.id, {})
  if (!s.item) { s.item = known ? { ...known, due: known.due && dayText(affairEnds(known)) } : read ? { ...read.affair } : newAffair(group, '', store.me); s.first = { ...s.item }; s.price = plainEuros(s.item.price) }
  const x = s.item, unclear = !!s.price.trim() && readEuros(s.price) === null, missing = read && missingFrom(read.affair)
  const save = () => {
    const edited = { ...x, title: x.title.trim(), company: x.company.trim(), notes: x.notes.trim(), price: s.price === plainEuros(x.price) ? x.price : readEuros(s.price) }
    // Only what was edited here, as in the app.
    saveAffair(store, known ? Object.fromEntries(Object.entries(edited).filter(([k, v]) => v !== s.first[k])) : edited, known)
    A.dismiss()
  }
  const sw = (title, on, set, id) => `<button class="h" style="min-height:40px" role="switch" aria-checked="${on}" ${tap(set, id)}><span class="grow">${esc(title)}</span><span class="toggle ${on ? 'on' : ''}"></span></button>`
  return libraryFrame(sheet.id, known ? L('Edit') : read ? L('Check these') : L('New'), `${when(read, () => `<div class="panel h g12 top"><span class="w22 violet">${icon('doc.viewfinder', 18)}</span><div class="v g6 s15 w4 grow"><span>${T('Filled in from the paper. Nothing is saved yet.')}</span>${when(missing.length, () => `<span>${T('Not on the paper: %@.', joined(missing))}</span>`)}${when(read.problem, () => `<span class="muted">${esc(read.problem)}</span>`)}</div></div>`)}${choiceLine(L('What kind'), Object.entries(groups).map(([k, [t, ic]]) => [k, t, ic]), x.group, k => { x.group = k }, 'affair.group')}
    ${field({ k: 'title', id: 'affair.title', cls: 'list-field', value: x.title, hint: groups[x.group][2], on: v => { x.title = v } })}
    ${field({ k: 'company', id: 'affair.company', cls: 'list-field', value: x.company, hint: L('Which company?'), on: v => { x.company = v } })}
    <div class="v g10">${field({ k: 'price', id: 'affair.price', cls: 'list-field', value: s.price, hint: L('Price in euros'), on: v => { s.price = v } })}${when(unclear, `<p class="s14 w4 violet">${T('Write the price in numbers, such as 264,50.')}</p>`)}${segments([[false, L('A month')], [true, L('A year')]], x.yearly, v => { x.yearly = v }, 'affair.per')}</div>
    <div class="v g6">${sw(L('Ends or renews on a day'), !!x.due, () => { x.due = x.due ? null : dayText(addDays(now(), 60)) }, 'affair.renews')}${when(x.due, () => `<div class="h between" style="min-height:48px"><span>${T('Day')}</span>${field({ k: 'due', id: 'affair.due', type: 'date', value: x.due, cls: 'date-pill', on: v => { if (dayDate(v)) x.due = v } })}</div><p class="s14 violet">${T('Comes up on Home a month before.')}</p>`)}${sw(L('Paid automatically'), x.auto, () => { x.auto = !x.auto }, 'affair.auto')}</div>
    <div class="v g6"><span class="detail">${T('Who looks after it?')}</span>${segments([[store.me, store.me], [store.partner, store.partner]], x.owner, v => { x.owner = v }, 'affair.owner')}</div>
    ${field({ k: 'notes', id: 'affair.notes', cls: 'list-field', multi: true, rows: 2, value: x.notes, hint: L('Good to know'), on: v => { x.notes = v } })}
    ${when(known, () => `<button class="h g8 red s15" ${tap(() => { removeAffair(store, id); A.dismiss() }, 'affair.delete')}>${icon('trash', 15)}${T('Delete')}</button>`)}`, L('Save'), save, !x.title.trim() || unclear)
} }

// MARK: From a photo

/// Identity codes and account numbers, which Huushold never keeps or sends on.
const IDENTITY_CODE = /(?<![0-9])(?:0[1-9]|[12][0-9]|3[01])(?:0[1-9]|1[0-2])[0-9]{2}[ \t\u00A0]?[-–+A-FU-Ya-fu-y][ \t\u00A0]?[0-9]{3}[0-9A-Za-z](?![0-9A-Za-z])/g
const ACCOUNT_NUMBER = /(?<![0-9A-Za-z])(?:[Ff][IiLl1][ \t\u00A0]?[0-9]{2}(?:[ \t\u00A0]?[0-9]){14}|[A-Z]{2}[0-9]{2}(?:[ \t\u00A0]?[A-Z0-9]{4}){2,7}(?:[ \t\u00A0]?[A-Z0-9]{1,3})?)(?![0-9A-Za-z])/g
const dropPrivate = text => text.replace(IDENTITY_CODE, ' ').replace(ACCOUNT_NUMBER, ' ').replace(/[ \t]{2,}/g, ' ')
const missingFrom = x => [!(x.price > 0) && L('price'), !x.company && L('company'), !x.due && x.group !== 'bill' && L('end day')].filter(Boolean)

const AFFAIR_KINDS = { insurance: /vakuutu|insurance|försäkring/i, contract: /sopimus(?!num|nro|ehdo)|contract|agreement|subscription|liittymä|tilaus/i, bill: /lasku(?!tus)|invoice|bill(?!ing)|faktura/i }
const PRICE = '(?:[0-9]{1,3}(?:[ .\\u00A0][0-9]{3})+(?:,[0-9]{1,2})?|[0-9]+(?:[.,][0-9]{1,2})?)'
const AMOUNT = new RegExp(`(?:(?:€|eur)[ \\u00A0]?(${PRICE})|(?<![0-9.,])(${PRICE})[ \\u00A0]?(?:€|euroa|eur(?![a-z])))(?![0-9]|[ ]?/[ ]?(?:[km]?wh|m3|m³|gb|min|kpl))`, 'gi')
const PAPER_DAY = /(?<![0-9.])(?:([0-9]{1,2})\.[ ]?([0-9]{1,2})\.[ ]?([0-9]{4})|([0-9]{4})-([0-9]{2})-([0-9]{2}))(?![0-9])/g
/// What the text of a paper evidently tells, as AffairFinder finds on the iPhone. Null when there's nothing to go by.
function findAffair(raw, owner) {
  const lines = dropPrivate(raw).split('\n').map(l => l.trim()).filter(Boolean), some = pattern => lines.some(l => pattern.test(l))
  const amounts = line => [...line.matchAll(AMOUNT)].map(m => readEuros(m[1] ?? m[2])).filter(v => v > 0)
  const days = line => [...line.matchAll(PAPER_DAY)].map(m => dayDate(m[4] ? m[0] : [m[3], pad(m[2]), pad(m[1])].join('-'))).filter(Boolean)
  const group = lines.map(l => Object.keys(AFFAIR_KINDS).find(k => AFFAIR_KINDS[k].test(l))).find(Boolean)
  const named = lines.findIndex((l, i) => /yhteensä|maksettava|kuukausimaksu|vuosimaksu|kuukausihinta|vuosihinta|total|amount due|monthly|annual/i.test(l) && (amounts(l).length || amounts(lines[i + 1] ?? '').length))
  const all = [...new Set(lines.flatMap(amounts))], price = named >= 0 ? amounts(lines[named]).at(-1) ?? amounts(lines[named + 1])[0] : all.length === 1 ? all[0] : null
  const ends = lines.filter(l => !/eräpäivä|maksupäivä|due date|pay by/i.test(l)).map(l => { const d = days(l); return (d.length > 1 && d[0] < d.at(-1)) || /päätty|voimassa|saakka|asti|uusiutu|ends|until|valid|renew|expire/i.test(l) ? d.at(-1) : null }).filter(d => d && d >= startOf(now())).sort((a, b) => b - a)
  if (!group && price === null && !ends.length) return null
  const kind = group ?? 'contract', company = lines.find(l => l.length <= 60 && /(?<![a-zåäö])(?:oy|oyj|ab|ky|ltd|inc|gmbh|osuuskunta)(?![a-zåäö])|yhtiö(?![a-zåäö])/i.test(l)) ?? '', short = lines.filter(l => l.length <= 60 && l !== company)
  const title = (short.find(l => AFFAIR_KINDS[kind].test(l)) ?? short.find(l => l.replace(/\P{L}/gu, '').length > 3) ?? '').replace(AMOUNT, ' ').replace(PAPER_DAY, ' ').replace(/\s{2,}/g, ' ').replace(/^[ .,:;–\-/|]+|[ .,:;–\-/|]+$/g, '')
  return newAffair(kind, upper(title === title.toUpperCase() ? title.toLowerCase() : title), owner, {
    company, price, yearly: price !== null && some(/vuosimaksu|vuosihinta|vuodessa|\/[ ]?(?:vuosi|year|v(?![a-zåäö]))|(?:per|a) year|annual|yearly/i), due: ends[0] ? dayText(ends[0]) : null,
    auto: some(/suoramaksu|suoraveloitus|direct debit|paid automatically/i), notes: lines.filter(l => l.length <= 160 && /irtisanomisaika|määräaikainen|notice|fixed[- ]term|fixed price/i.test(l)).slice(0, 2).join('\n'),
  })
}

/// The example paper. A browser can't read photos as the iPhone does, so any photo gives this one's text.
const samplePaper = () => {
  const start = fmtDigits(addDays(now(), -291)), end = fmtDigits(addDays(now(), 74))
  return LANG === 'fi' ? `Sähkösopimus\nSähköyhtiö Oy\nVoimassa ${start} – ${end}\nMääräaikainen, 7,9 snt/kWh\nIrtisanomisaika 2 viikkoa`
    : `Electricity contract\nElectricity company Ltd\nValid ${start} – ${end}\nFixed term, 7.9 cents a kWh\nNotice period 2 weeks`
}
const paper = () => `<div class="paper" aria-hidden="true"><b>${T('Electricity contract')}</b><i style="width:55%"></i><i></i><i style="width:80%"></i><span>${esc(`${fmt(addDays(now(), -291), 'digits')} – ${fmt(addDays(now(), 74), 'digits')}`)}</span><i style="width:70%"></i><i style="width:40%"></i></div>`

SHEETS.scan = { view: (props, sheet) => {
  const app = A, { store } = app, s = app.state(sheet.id, { stage: 'pick', onDevice: false }), route = AI.route(store), service = AI.service(store), agreed = () => AI.agreed(store) || store.prefs.papers?.[service]
  const read = async () => {
    s.stage = 'reading'
    if (app.frame) return
    app.update()
    const text = dropPrivate(samplePaper())
    let affair = null, problem = null
    if (route && agreed() && !s.onDevice) try { affair = await AI.affair(app, text) } catch (error) { if (error) problem = L('%@ This was read on your iPhone instead.', error.message) } else await new Promise(done => setTimeout(done, 1200))
    if (app.sheets.at(-1)?.id !== sheet.id) return
    affair ??= findAffair(text, store.me)
    app.run(() => { if (!affair) { s.stage = 'failed'; return } app.dismiss(); app.present('affair', { read: { affair, problem } }) })
  }
  const start = () => route && !agreed() && !s.onDevice ? alertBox({ title: L('Let %@ read this?', service), text: L('Huushold sends the paper to %@, which fills in the details. Nothing else from your home goes with it. Cover your personal identity code and account numbers first.', service), buttons: [{ t: L('Only on this iPhone'), on: () => { s.onDevice = true; read() } }, { t: L('Continue'), main: true, on: () => { (store.prefs.papers ??= {})[service] = true; read() } }] }) : read()
  const ways = camera => `<div class="v g6">${primary(camera, start, { ic: 'doc.viewfinder', id: 'scan.photo' })}${primary(L('Choose a photo or PDF'), () => menu([{ t: L('Photos'), icon: 'photo.on.rectangle', on: start }, { t: L('PDF file'), icon: 'doc.plaintext', on: start }]), { plain: true, id: 'scan.file' })}</div>`
  const body = {
    pick: () => `${paper()}<p class="s16 w4 muted">${T('Photograph a bill, a policy or a contract. Huushold fills in the details and you check them.')}</p>${ways(L('Take a photo'))}<p class="detail">${route && !s.onDevice ? T('The photo goes to the AI you use. Huushold doesn’t keep it. Cover your personal identity code and account numbers.') : T('The text is read on this iPhone, and the photo isn’t kept. Cover your personal identity code and account numbers.')}</p>`,
    reading: () => `${paper()}<div class="h g10 s16 w4 muted" style="justify-content:center">${spinner}${T('Reading the details…')}</div>`,
    failed: () => `<div class="panel v g6"><span class="s17">${T('The text wasn’t clear enough')}</span><span class="s15 w4 muted">${T('Put the paper on a table in good light and fit all of it in the picture.')}</span></div>${ways(L('Take a new photo'))}<button class="s16 muted m44 center" ${tap(() => { app.dismiss(); app.present('affair', { group: 'contract' }) }, 'scan.write')}>${T('Fill it in yourself')}</button>`,
  }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(L('From a photo'))}${body[s.stage]()}</div>`)
} }

// MARK: People

/// What's usually asked about a child, or about an adult.
const personFacts = child => (child ? [L('Born'), L('School or daycare'), L('Allergies'), L('Size')] : [L('Passport expires')]).map(name => [name])
function peoplePart() {
  const app = A, { store } = app, { board } = store, add = () => app.present('person')
  const fact = (p, f) => `${swipeRow('fact' + f.id, [{ t: L('Delete'), icon: 'trash', on: () => { p.facts = p.facts.filter(x => x !== f) }, id: 'fact.delete' }], `<label class="h g12 fact-row"><span class="s16 w4 grow">${esc(f.name)}</span>${field({ k: 'fact.' + f.id, id: 'fact.value', value: f.value, cls: 'fact', hint: L('Add'), on: v => { f.value = v } })}</label>`)}<div class="line"></div>`
  const person = p => `<div class="v"><div class="heading"><h2 class="t-head">${esc(p.name)}</h2>${iconButton('ellipsis', L('Options for %@', p.name), () => menu([{ t: L('Delete the details of %@', p.name), icon: 'trash', danger: true, on: () => confirmBox(L('Delete the details of %@?', p.name), L('Delete'), () => { board.people = board.people.filter(x => x !== p) }) }]), { id: 'person.more', size: 15, color: 'muted' })}</div>${each(p.facts, f => fact(p, f))}${addRow(L('Add a detail'), () => app.present('fact', { id: p.id }), 'fact.add')}</div>`
  return `${board.people.length ? each(board.people, person) + addRow(L('Add a person'), add, 'person.add') : `<p class="s16 w4 muted">${T('Birthdays, allergies, passports and sizes, where both of you find them.')}</p>${primary(L('Add a person'), add, { ic: 'plus', id: 'person.add' })}`}
    <p class="detail">${T('To be reminded of a birthday or a passport in good time, add it to Dates to remember.')}</p>`
}
SHEETS.person = { size: 'medium', view: (props, sheet) => {
  const { store } = A, { board } = store, s = A.state(sheet.id, { name: '', child: true }), { first, second } = board.household
  const members = [first, second].filter(n => n.trim() && !board.people.some(p => same(p.name, n))), add = (name, child) => { board.people.push(newPerson(name, personFacts(child))); A.dismiss() }
  return libraryFrame(sheet.id, L('Add a person'), `${when(members.length, () => `<div class="h g8">${each(members, n => `<button class="little h g8" style="padding:0 14px 0 8px" ${tap(() => add(n, false), 'person.member')}>${avatar(n, 22)}${esc(n)}</button>`)}</div>`)}
    ${field({ k: 'name', id: 'person.name', cls: 'list-field', value: s.name, hint: L('Name'), on: v => { s.name = v } })}${segments([[true, L('A child')], [false, L('An adult')]], s.child, v => { s.child = v }, 'person.kind')}`, L('Add'), () => add(s.name.trim(), s.child), !s.name.trim(), 'person.save', 'plus')
} }
SHEETS.fact = { size: 'medium', view: ({ id }, sheet) => {
  const { store } = A, s = A.state(sheet.id, { name: '', value: '' })
  const add = () => { store.board.people.find(p => p.id === id)?.facts.push({ id: uid(), name: s.name.trim(), value: s.value.trim() }); A.dismiss() }
  return libraryFrame(sheet.id, L('Add a detail'), `${field({ k: 'name', id: 'fact.name', cls: 'list-field', value: s.name, hint: L('What, like shoe size'), on: v => { s.name = v } })}${field({ k: 'value', id: 'fact.new', cls: 'list-field', value: s.value, hint: L('Detail'), on: v => { s.value = v } })}`, L('Add'), add, !s.name.trim(), 'fact.save', 'plus')
} }
