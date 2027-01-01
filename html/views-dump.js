// Emptying your head: UI/DumpView and Ask/DumpSorter.
'use strict'

const sampleSaid = () => LANG === 'fi' ? 'Ellalle pitäisi ostaa uusi sadetakki, ja tiistaiksi uimakamat. Maito ja astianpesuaine ovat loppu. Päiväkodilta pitäisi kysyä, voisiko torstai olla lyhyempi päivä. Vessan raikastin joku neljän viikon välein. Ja sitten se juttu mummin kanssa.' : 'Ella needs a new raincoat, and swimming gear for Tuesday. We’re out of milk and dish soap. Someone should ask daycare if Thursday could be a shorter day. The freshener in the toilet, every four weeks or so. And that thing with granny.'

// MARK: Sorting on this device (DumpFinder). Simpler than the app, which also uses iOS's own reader of dates.

const DUMP_EDGE = '(?:(?<![\\p{L}\\p{N}])(?=[\\p{L}\\p{N}])|(?<=[\\p{L}\\p{N}])(?![\\p{L}\\p{N}]))'
/// \b that knows ä and ö too.
const wordy = (pattern, flags = 'iu') => new RegExp(pattern.source.replaceAll('\\b', DUMP_EDGE), flags)
const DUMP_NUMBERS = { yhden: 1, kahden: 2, parin: 2, kolmen: 3, muutaman: 3, neljän: 4, viiden: 5, kuuden: 6, seitsemän: 7, kahdeksan: 8, yhdeksän: 9, kymmenen: 10, toinen: 2, kolmas: 3, neljäs: 4, other: 2, second: 2, third: 3, one: 1, two: 2, 'couple of': 2, few: 3, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10 }
const DUMP_DAYS = [/maanantaisin|joka\s+maanantai(?:na)?|every\s+monday|mondays/, /tiistaisin|joka\s+tiistai(?:na)?|every\s+tuesday|tuesdays/, /keskiviikkoisin|joka\s+keskiviikko(?:na)?|every\s+wednesday|wednesdays/, /torstaisin|joka\s+torstai(?:na)?|every\s+thursday|thursdays/, /perjantaisin|joka\s+perjantai(?:na)?|every\s+friday|fridays/, /lauantaisin|joka\s+lauantai(?:na)?|every\s+saturday|saturdays/, /sunnuntaisin|joka\s+sunnuntai(?:na)?|every\s+sunday|sundays/]
const newDump = (kind, title, owner, more = {}) => ({ id: uid(), kind, title, owner, start: null, timed: false, end: null, location: '', notes: '', to: '', interval: 0, days: [], remind: null, room: '', list: null, ...more })

function dumpLetter(said, store) {
  const must = '(?:(?:(?:meidän|minun|mun|jonkun)\\s+)?(?:(?:pitäisi|pitää|täytyy|voisi|muista)\\s+)?)', verb = '(kysyä|kysy|kysytään|ilmoittaa|ilmoita|kertoa|kerro|kirjoittaa|kirjoita|vastata|vastaa|(?:laittaa|laita|lähettää|lähetä)\\s+viesti(?:ä)?)', to = '(\\p{L}+(?:lta|ltä|lle))'
  const tries = [[`^${must}${verb}\\s+${to}[\\s,]+(?:että\\s+)?(.+)$`, 1, 2], [`^${to}\\s+${must}${verb}[\\s,]+(?:että\\s+)?(.+)$`, 2, 1], ["^(?:(?:someone|somebody|we|i)\\s+(?:should|needs?\\s+to|have\\s+to|has\\s+to|must)\\s+|(?:please|remember\\s+to)\\s+)?(ask|message|e-?mail|text|write\\s+to|tell|let)\\s+(?:the\\s+)?([\\p{L}’'\\-]+(?:\\s+(?:company|teacher|school|office|doctor))?)\\s+(?:know\\s+)?(?:(?:if|whether|that|about|for)\\s+)(.+)$", 1, 2]]
  for (const [pattern, v, t] of tries) {
    const m = new RegExp(pattern, 'iu').exec(said)
    if (!m) continue
    const name = m[t].replace(/(?<=\p{L}{2})(?:lta|ltä|lle)$/iu, '').replace(/kodi$/i, 'koti')
    if ([store.me, store.partner].some(p => p.slice(0, 3).toLowerCase() === name.slice(0, 3).toLowerCase()) || ['him', 'her', 'them', 'it', 'you', 'us', 'me', 'hä', 'he', 'si', 'se'].includes(name.toLowerCase())) return null
    const text = upper(m[3].replace(/^[ .,!]+|[ .,!]+$/g, ''))
    return newDump('letter', /^kysy/i.test(m[v]) && !text.endsWith('?') ? text + '?' : text, store.me, { to: upper(name) })
  }
  return null
}
const dumpUnclear = (said, store) => said.endsWith('?') || wordy(/\b(?:se|ne|sen|niiden)\s+(?:\p{L}+\s+)?(?:juttu|jutun|jutut|asia|asian|asiat)\b|\bthat\s+(?:\p{L}+\s+)?(?:thing|stuff|business)\b/).test(said) ? newDump('unclear', upper(said), store.me) : null
function dumpRoutine(said, store) {
  const words = Object.keys(DUMP_NUMBERS).sort((a, b) => b.length - a.length).join('|'), count = w => w ? +w || DUMP_NUMBERS[w.toLowerCase()] || 1 : 1
  const length = w => /^(?:päiv|da)/i.test(w) ? 1 : /^(?:viik|week)/i.test(w) ? 7 : /^(?:ku|month)/i.test(w) ? 30 : 365
  const days = DUMP_DAYS.flatMap((d, i) => wordy(new RegExp(`\\b(?:${d.source})\\b`)).test(said) ? [i] : [])
  let rest = said, interval = 0, remind = null
  const take = source => { const pattern = wordy(new RegExp(source)), m = pattern.exec(rest); if (m) rest = rest.replace(pattern, ' '); return m }
  if (days.length) rest = rest.replace(wordy(new RegExp(`(?:\\b(?:ja|and|on)\\s+)?\\b(?:${DUMP_DAYS.map(d => d.source).join('|')})\\b`), 'giu'), ' ')
  else {
    let m
    if ((m = take(`\\b(?:(\\d{1,3}|${words})\\s+)?(päivän|viikon|kuukauden|vuoden)\\s+välein\\b`) ?? take(`\\bevery\\s+(?:(\\d{1,3}|${words})\\s+)?(day|week|month|year)s?\\b`) ?? take('\\bjoka\\s+(?:(toinen|kolmas|neljäs)\\s+)?(päivä|viikko|kuukausi|vuosi)\\b'))) interval = count(m[1]) * length(m[2])
    else if ((m = take('\\b(päivittäin|viikoittain|viikottain|kuukausittain|vuosittain|daily|weekly|monthly|yearly)\\b') ?? take('\\b(?:kerran|once\\s+an?)\\s+(päivässä|viikossa|kuussa|kuukaudessa|vuodessa|day|week|month|year)\\b'))) interval = length(m[1])
  }
  if (!interval && !days.length) return null
  const time = take('\\b(?:klo|kello|at)\\s+(\\d{1,2})(?:[.:](\\d{2}))?\\b')
  if (time && +time[1] < 24) remind = +time[1] * 60 + Math.min(59, +(time[2] ?? 0))
  const title = rest.replace(wordy(/\b(?:noin|suunnilleen|joku|jokin|aina|or\s+so|about|around|roughly)\b/, 'giu'), ' ').replace(/\s+/g, ' ').replace(/\s+(?=[,.])|[\s,.]+$|^[\s,.]+/g, '').replace(/^(?:(?:meidän|minun|mun)\s+)?(?:pitäisi|pitää|täytyy|voisi)\s+|^(?:we|i|someone)\s+(?:should|must|need\s+to|have\s+to)\s+/i, '').trim()
  return title ? newDump('routine', upper(title), store.me, { interval: Math.min(365, interval), days, remind, room: dumpRoom(said, store) }) : null
}
function dumpRoom(said, store) {
  const named = store.board.routines.map(r => r.room).find(r => r.trim() && said.toLowerCase().includes(r.toLowerCase()))
  if (named) return named
  const known = [[/keittiö|jääkaap|jääkapi|pakast|uuni|tiski|astian|kahvin|kitchen|fridge|freezer|the\s+oven|dishwasher|counter/i, L('Kitchen')], [/vessa|(?<!\p{L})wc(?!\p{L})|kylppäri|kylpyh|suihku|lavuaari|toilet|bathroom|shower/iu, L('Bathroom')], [/makuuh|lakana|vuodevaat|petivaat|bedroom|sheets|bed\s?linen/i, L('Bedroom')], [/olohuon|sohva|living room|sofa|couch/i, L('Living room')]]
  return known.find(([pattern]) => pattern.test(said))?.[1] ?? L('Whole home')
}
function dumpDate(said, store) {
  const kind = Object.keys(KINDS).find(k => KINDS[k].words?.test(said)), when = kind && findDate(said)
  if (!when || when.timed || !wordy(/\b(?:birthday|inspection|insurance|passport|licen[cs]e)\b.*?\b(?:is|expires?|ends?|renews?)\b|(?:syntymäpäiv|synttäri|katsastus|vakuutus|passi|ajokortti)\p{L}*\s+(?:on|ovat|vanhenee|päättyy|loppuu|uusiutuu)\b/).test(said)) return null
  return newDump('date', upper(when.rest.replace(/(?:\s+(?:is|expires?|ends?|renews?|on|ovat|vanhenee|päättyy|loppuu|uusiutuu))+$/i, '')), store.me, { start: startOf(when.start) })
}
function findDump(text, store) {
  const found = [], groceries = store.board.lists.find(l => l.kind === 'groceries' && !l.archived), things = said => said.split(/,|\s+(?:and|ja)\s+/i).map(t => t.replace(/^(?:some|more)\s+/i, '').trim()).filter(Boolean)
  const add = item => {
    const same = item.kind === 'note' && found.find(x => x.kind === 'note' && x.list === item.list)
    if (same) same.title += ', ' + item.title.charAt(0).toLowerCase() + item.title.slice(1); else found.push(item)
  }
  for (const part of text.split(/(?<=[.!?])\s+(?=\p{Lu})|\n/u)) {
    const said = part.trim().replace(/^(?:(?:and|also|then|oh|well|ja|sitten|niin|myös)[\s,]+)+/i, '').replace(/^[ .,!]+|[ .,!]+$/g, '').replace(/\d\.\d{1,2}$/, '$&.')
    if (!/\p{L}/u.test(said)) continue
    const item = dumpLetter(said, store) ?? dumpUnclear(said, store) ?? dumpDate(said, store) ?? dumpRoutine(said, store)
    if (item) { add(item); continue }
    const out = /^(?:we(?:['’]re| are)?\s+)?(?:out of|running out of)\s+(.+)$/i.exec(said)?.[1] ?? /^(.+?)\s+(?:on|ovat)\s+(?:loppu|lopussa|loppumaan)$/i.exec(said)?.[1]
    if (out && groceries) { add(newDump('note', things(out).map((t, i) => i ? t : upper(t)).join(', '), store.me, { list: groceries.id })); continue }
    for (const d of spokenDrafts(said, store)) add(newDump(store.find('list', d.kind) ? 'note' : d.kind === 'task' && d.timed ? 'event' : d.kind, d.title.replace(/\s+(?:for|on|by|at)$/i, ''), d.owner, { start: d.date, timed: d.timed, end: d.end, list: store.find('list', d.kind)?.id ?? null }))
  }
  return found.slice(0, 60)
}

// MARK: Sorting by the connected AI (DumpSorter)

const dumpNotes = store => store.openLists.filter(l => l.kind !== 'schedule' && l.kind !== 'template')
async function sortDump(text, store) {
  const word = { type: 'string' }, number = { type: 'integer' }, list = items => ({ type: 'array', items }), rooms = [...new Set(store.board.routines.map(r => r.room.trim()).filter(Boolean))]
  const properties = { kind: { type: 'string', enum: ['task', 'event', 'item', 'message', 'routine', 'date', 'memory', 'unclear'] }, title: word, note: word, items: list(word), owner: word, start: word, end: word, location: word, to: word, every_days: number, weekdays: list(number), remind: word, room: word, notes: word }
  const notes = dumpNotes(store).map((l, i) => `n${i + 1} “${l.title}” ${l.kind}`)
  const answer = await AI.structured({
    instructions: fill(PROMPTS.dump, { 'store.me': store.me, 'store.partner': store.partner, 'DumpFinder.limit': 60 }),
    input: `Now: ${dayText(now())} ${english(now(), { weekday: 'long' })}\nPeople: ${store.me} (speaking), ${store.partner}\nRooms: ${(rooms.length ? rooms : [L('Whole home')]).join(', ')}\nNotes:\n${notes.join('\n') || '(none)'}\n\nSaid:\n${text}`,
  }, 'emptied_head', { type: 'object', additionalProperties: false, required: ['pieces'], properties: { pieces: list({ type: 'object', additionalProperties: false, required: Object.keys(properties).sort(), properties }) } }, AI.route(store), 90)
  const found = readDump(answer, store)
  if (!found.length) throw new Error('Nothing came back')
  return found
}
function readDump({ pieces }, store) {
  const lists = dumpNotes(store)
  return pieces.slice(0, 60).map(p => {
    const things = p.items.map(t => t.trim()).filter(Boolean), title = p.title.trim() || things.join(', '), start = moment(p.start)
    if (!title) return null
    const item = newDump('task', title, person(store, p.owner) ?? store.me, { location: p.location.trim(), notes: p.notes.trim() })
    if (start && (start.date >= startOf(now()) || p.kind === 'date')) Object.assign(item, { start: start.date, timed: start.timed, end: moment(p.end)?.date ?? null })
    if (p.kind === 'event' && item.start) item.kind = 'event'
    if (p.kind === 'item') { const list = lists[+p.note.slice(1) - 1] ?? lists.find(l => l.kind === 'groceries'); if (list) Object.assign(item, { kind: 'note', list: list.id, title: (things.length ? things.map(t => t.replaceAll(', ', ' ')) : [title]).join(', ') }) }
    if (p.kind === 'message') { item.to = p.to.trim(); if (!person(store, item.to)) item.kind = 'letter' }
    if (p.kind === 'routine') { const [h, m] = p.remind.split(':').map(Number); Object.assign(item, { days: [...new Set(p.weekdays.filter(d => d >= 0 && d < 7))].sort(), interval: Math.min(365, Math.max(0, p.every_days)), remind: h < 24 && m < 60 ? h * 60 + m : null, room: p.room.trim() || L('Whole home') }); if (item.interval || item.days.length) item.kind = 'routine' }
    if (p.kind === 'date') item.kind = item.start ? 'date' : 'memory'
    if (p.kind === 'memory' || p.kind === 'unclear') item.kind = p.kind
    return item
  }).filter(Boolean)
}
/// What the made-up AI answers.
function mockDump(input, store) {
  const said = input.split('Said:\n').at(-1), piece = (kind, title, more = {}) => ({ kind, title, note: '', items: [], owner: '', start: '', end: '', location: '', to: '', every_days: 0, weekdays: [], remind: '', room: '', notes: '', ...more })
  const note = id => 'n' + (dumpNotes(store).findIndex(l => l.id === id) + 1), groceries = store.board.lists.find(l => l.kind === 'groceries')?.id, d = (en, fi) => LANG === 'fi' ? fi : en
  if (said === sampleSaid()) return { pieces: [
    piece('task', d('Buy Ella a raincoat', 'Osta Ellalle sadetakki')), piece('task', d('Pack the swimming gear', 'Pakkaa uimakamat'), { start: dayText(addDays(now(), (2 - now().getDay() + 7) % 7 || 7)) }),
    piece('item', '', { note: note(groceries), items: [d('Milk', 'Maito'), d('dish soap', 'astianpesuaine')] }), piece('message', d('Could Thursday be a shorter day?', 'Voisiko torstai olla lyhyempi päivä?'), { to: d('Daycare', 'Päiväkoti') }),
    piece('routine', d('Change the toilet freshener', 'Vaihda WC-raikastin'), { every_days: 28, room: L('Bathroom') }), piece('unclear', d('That thing with granny', 'Se juttu mummin kanssa')),
  ] }
  const time = i => i.start ? dayText(i.start) + (i.timed ? ` ${pad(i.start.getHours())}:${pad(i.start.getMinutes())}` : '') : ''
  return { pieces: findDump(said, store).map(i => piece({ note: 'item', letter: 'message' }[i.kind] ?? i.kind, i.title, { note: i.list ? note(i.list) : '', items: i.list ? i.title.split(', ') : [], start: time(i), to: i.to, every_days: i.interval, weekdays: i.days, room: i.room })) }
}

// MARK: Saving, and Undo

/// Saves everything as one change, and returns what the bar on Home can take back.
function saveDump(store, items, item) {
  const { board } = store, undo = [], at9 = i => i.start && (i.timed ? i.start : at(i.start, 9)), extra = i => [i.location, i.notes].filter(Boolean)
  const put = (key, record, first) => { board[key][first ? 'unshift' : 'push'](record); const after = JSON.stringify(record); undo.push(() => { if (JSON.stringify(board[key].find(x => x.id === record.id)) === after) board[key] = board[key].filter(x => x.id !== record.id) }) }
  for (const i of items) {
    const title = i.title.trim()
    if (i.kind === 'task' || i.kind === 'unclear') put('tasks', newTask(title, i.owner, { due: at9(i), notes: extra(i).join('\n') }))
    if (i.kind === 'event') { const id = uid(); store.addedEvents.push({ id, eventID: id, title, start: i.start, end: i.end ?? new Date(+i.start + 3600000), allDay: !i.timed, location: i.location, guests: [], members: [store.me], calendar: 'Huushold', alert: null, notes: i.notes }); undo.push(() => { store.addedEvents = store.addedEvents.filter(e => e.id !== id) }) }
    if (i.kind === 'note') {
      const list = store.find('list', i.list), before = JSON.stringify(list.items)
      for (const t of title.split(', ').map(t => t.trim()).filter(Boolean)) Planning.append(newItem(upper(t)), list.items, list.kind)
      const after = JSON.stringify(list.items)
      undo.push(() => { if (JSON.stringify(list.items) === after) list.items = JSON.parse(before) })
    }
    if (i.kind === 'letter') put('letters', newMessage(store.me, { to: i.to, about: '', ideas: [{ who: store.me, text: title }] }), true)
    if (i.kind === 'routine') put('routines', newRoutine(title, i.room || L('Whole home'), i.owner, { interval: i.interval || 7, started: now(), days: i.days.length ? i.days : null, remind: i.remind }))
    if (i.kind === 'date') put('dates', newDate(title, Object.keys(KINDS).find(k => KINDS[k].words?.test(title)) ?? 'other', dayText(i.start), { notes: extra(i).join('\n') }))
    if (i.kind === 'memory') put('memories', newMemory([title, ...extra(i)].join('. '), store.me, { added: now() }))
  }
  store.fade('savedDump', { items, item, undo })
}
/// Takes away what was saved, and what was said waits on Home again.
function undoDump(store) {
  const saved = store.savedDump
  store.savedDump = null
  for (const back of saved.undo.reverse()) back()
  keepDump(store, { ...saved.item, sorted: saved.items })
}
/// Nothing said is lost: it waits on Home until it's saved or discarded.
function keepDump(store, item) {
  const index = store.shared.findIndex(i => i.id === item.id)
  if (index < 0) store.shared.push(item); else store.shared[index] = item
}

// MARK: The view (DumpView)

/// `item` is something that waited on Home, `speech` a recording that was locked. Otherwise it starts to listen.
function openDump(app, { item = null, speech, ...values } = {}) {
  const s = app.local.dump = { step: 'saying', active: !item, text: item?.text ?? '', items: [], item: item ?? { id: uid(), title: '', text: '', link: null, spoken: true, dump: true }, problem: null, denied: false, note: null, ...values }
  if (item?.sorted) Object.assign(s, { step: 'sorted', items: item.sorted })
  app.special = SPECIAL.dump
  if (!item && !app.frame && !('active' in values) && s.step === 'saying') listenDump(app, s, speech)
}
function listenDump(app, s, speech = null) {
  s.active = true; s.problem = null
  const before = s.text
  const hear = words => { s.text = [before, words].filter(Boolean).join(' ') }
  if (speech) speech.onresult = event => app.run(() => { s.text = [...event.results].map(r => r[0].transcript).join(' ').trim() })
  // The browser stops after a while. What was heard stays.
  s.speech = speech ?? dictate(hear, () => { if (s.active && !s.speech?.deaf) s.active = false })
  // Without a microphone here, an example shows what comes next.
  setTimeout(() => { if (s.active && !s.text && (!s.speech || s.speech.deaf)) app.run(() => { s.text = sampleSaid() }) }, 1200)
}
const dumpEntry = () => `<button class="h g14" style="min-height:52px;width:100%" ${tap(() => { const app = A; app.dismiss(); openDump(app) }, 'dump.open')}><span class="w22 violet">${icon('waveform', 17)}</span><span class="v g2 grow"><span class="s16 w4">${T('Empty your head')}</span><span class="detail">${T('Speak hands-free and see what came of it.')}</span></span></button>`
const dumpIcon = i => ({ task: 'checkmark.circle', event: 'calendar', note: 'note.text', letter: 'bubble.left', routine: 'sparkles', memory: 'brain.head.profile', unclear: 'questionmark.circle' })[i.kind] ?? KINDS[Object.keys(KINDS).find(k => KINDS[k].words?.test(i.title)) ?? 'other'].icon
function dumpDetail(i, store) {
  const day = i.start && new Intl.DateTimeFormat(LANG === 'fi' ? 'fi-FI' : 'en-US', { weekday: 'short', day: 'numeric', month: 'short' }).format(i.start) + (i.timed ? ' ' + fmt(i.start, 'time') : '')
  const rhythm = i.days.length ? i.days.map(d => new Intl.DateTimeFormat(LANG === 'fi' ? 'fi-FI' : 'en-US', { weekday: 'short' }).format(new Date(2024, 0, 1 + d))).join(', ') : i.interval ? rhythmName('d' + i.interval) : ''
  return ({ task: [L('Task'), day], event: [L('Calendar'), day, i.location], note: [store.find('list', i.list)?.title ?? L('Note unavailable')], letter: [L('Message draft'), i.to], routine: [L('Routine'), rhythm, i.room], date: [L('Date'), day], memory: [L('Memory')], unclear: [L('What about this?')] })[i.kind].filter(Boolean).join(' · ')
}
SPECIAL.dump = () => {
  const { store } = A, app = A, s = A.state('dump', { step: 'saying', active: false, text: '', items: [] }), text = s.text.trim()
  const keep = () => { if (s.text.trim()) keepDump(store, Object.assign(s.item, { text: s.text.trim() }, s.step === 'sorted' ? { sorted: s.items } : {})) }
  const hush = () => { s.active = false; s.speech?.stop(); s.speech = null }
  const close = () => { hush(); keep(); s.step = 'closed'; app.special = null }
  const finish = () => { hush(); store.shared = store.shared.filter(i => i.id !== s.item.id); app.special = null }
  const sort = async here => {
    Object.assign(s, { step: 'sorting', note: null })
    let found = null
    if (!here && store.prefs.agreed && AI.route(store)) { app.update(); try { found = await sortDump(text, store) } catch { s.note = L('The AI couldn’t be reached, so this was sorted on this iPhone.') } }
    if (s.step !== 'sorting') return
    found ??= findDump(text, store)
    s.withoutCalendar = !store.calendarReady && found.some(i => i.kind === 'event')
    if (!store.calendarReady) for (const i of found) if (i.kind === 'event') i.kind = 'task'
    app.run(() => Object.assign(s, { step: 'sorted', items: found }))
  }
  const stop = () => {
    hush(); keep()
    if (AI.route(store) && !store.prefs.agreed) alertBox({ title: L('Let OpenAI manage your household?'), text: L('Huushold sends what you capture, any photos, and your tasks, notes, routines and memory to OpenAI. It then files everything right away and shows each change with Undo.'), buttons: [{ t: L('Cancel'), on: () => sort(true) }, { t: L('Continue'), main: true, on: () => { store.prefs.agreed = true; sort() } }] })
    else sort()
  }
  const quiet = (title, on, id, ic) => `<button class="h g8 s15 muted m44 center" style="width:100%;justify-content:center" ${tap(on, id)}>${ic ? icon(ic, 14) : ''}${esc(title)}</button>`
  const page = (top, body, foot = '') => `<div class="recap"><div class="h between" style="padding:10px 24px"><span class="s15 w4 muted h g8">${top}</span>${closeButton(close)}</div>${body}${foot && `<div class="v g4" style="padding:8px 24px 34px">${foot}</div>`}</div>${statusBar()}<div class="home-bar"></div>`
  if (s.step === 'sorting') return page('', scroll('dump', `<div class="dump-page"><span class="h g10 s15 w4 muted">${spinner}${T('Sorting it out…')}</span><p class="d24 muted">${esc(text)}</p></div>`))
  if (s.step !== 'sorted') return page(s.active ? icon('lock', 15) + T('You can put the phone down.') : '', scroll('dump', `<div class="dump-page">${s.active
    ? `<div class="waves" aria-hidden="true">${each(Array.from({ length: 21 }, (_, i) => i), i => `<i style="--h:${18 + Math.round(46 * Math.abs(Math.sin(i * 1.7)))}px;--n:${i}"></i>`)}</div><p class="d24 ${text ? '' : 'muted'}">${text ? esc(text) : T('Listening…')}</p><p class="s15 w4 muted">${T('Say it in any order. Nothing has to be sorted now.')}</p>`
    : `${field({ k: 'dump', id: 'dump.text', multi: true, rows: 2, cls: 'd24', value: s.text, hint: L('Write in any order…'), on: v => { s.text = v } })}${when(s.problem, () => `<div class="v g10"><p class="s15 w4 muted">${esc(s.problem)}</p>${when(s.denied, () => `<button class="s15 violet" style="align-self:flex-start" ${tap(() => note('iOS opens its Settings here.'))}>${T('Open Settings')}</button>`)}</div>`)}`}</div>`, { end: s.active }),
    primary(L('That’s everything'), stop, { ic: 'checkmark', id: 'dump.stop', off: !text }) + (s.active ? quiet(L('Type instead'), () => { hush(); app.focus = 'dump' }, 'dump.type', 'keyboard') : quiet(text ? L('Go on speaking') : L('Speak'), () => listenDump(app, s), 'dump.speak', 'mic')))
  const drop = i => { s.items = s.items.filter(x => x !== i) }, other = name => name === store.me ? store.partner : store.me, unclear = s.items.filter(i => i.kind === 'unclear')
  const title = i => field({ k: 'dump' + i.id, id: 'dump.title', multi: true, cls: 's17 w4', value: i.title, hint: L('What'), on: v => { i.title = v } })
  const row = i => `<div class="h g12 dump-row"><span class="w22 violet">${icon(dumpIcon(i), 17)}</span><span class="v g3 grow">${title(i)}<span class="detail">${esc(dumpDetail(i, store))}</span></span>${when(i.kind === 'task' || i.kind === 'routine', () => `<button class="sq" style="justify-content:center;width:40px" aria-label="${T('Change who: %@', i.owner)}" ${tap(() => { i.owner = other(i.owner) }, 'dump.owner')}>${avatar(i.owner, 28)}</button>`)}<button class="sq faint" style="width:30px;justify-content:center" aria-label="${T('Remove %@', i.title)}" ${tap(() => drop(i), 'dump.remove')}>${icon('xmark', 13)}</button></div>`
  return page(T('Nothing is saved yet'), scroll('dumped', `<div class="page edge v g24" style="padding-top:12px"><h1 class="d30">${T('Off your mind')}</h1>${when(s.note, () => `<p class="s15 w4 muted">${esc(s.note)}</p>`)}<div class="v">${each(s.items.filter(i => i.kind !== 'unclear'), row)}</div>
    ${each(unclear, i => `<div class="panel v g12"><span class="v g3"><span class="detail">${T('What about this?')}</span>${title(i)}</span><div class="h wrap g8">${little(L('Make it a task'), () => { i.kind = 'task' }, { dark: true, id: 'dump.task' })}${little(L('Forget it'), () => drop(i), { id: 'dump.forget' })}</div></div>`)}
    ${when(unclear.length, () => `<p class="detail">${T('If you leave it, it’s kept as a task to sort out later.')}</p>`)}${when(s.withoutCalendar, () => `<p class="detail">${T('To add events to a calendar, choose one in Household settings. Until then they’re added as tasks.')}</p>`)}</div>`),
    s.items.length ? primary(L('Save %lld', s.items.length), () => { Object.assign(s.item, { text }); saveDump(store, s.items, s.item); finish() }, { ic: 'checkmark', id: 'dump.save', off: s.items.some(i => !i.title.trim()) }) + quiet(L('Discard'), () => confirmBox(L('Discard what you said?'), L('Discard'), finish), 'dump.discard') : primary(L('Done'), finish, { ic: 'checkmark', id: 'dump.save' }))
}
