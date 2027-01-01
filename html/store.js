// What the app does with the household: the same rules as Core/, Lists/ListPlanning.swift and Ask/LocalAssistant.swift.
'use strict'

const LIST_KINDS = {
  checklist: { name: 'Note', icon: 'checklist' }, packing: { name: 'Packing list', icon: 'suitcase' }, schedule: { name: 'Schedule', icon: 'calendar' },
  template: { name: 'Template', icon: 'square.on.square' }, groceries: { name: 'Groceries', icon: 'basket' },
}
const KINDS = {
  birthday: { name: 'Birthday', icon: 'gift', example: 'Ella’s birthday', lead: 21, margin: 4, years: 1, words: /birthday|syntymäpäiv|synttär/i },
  inspection: { name: 'Car inspection', icon: 'car', example: 'Car inspection', lead: 30, margin: 7, years: 1, words: /inspection|katsastu/i },
  insurance: { name: 'Insurance', icon: 'umbrella', example: 'Home insurance', lead: 30, margin: 7, years: 1, words: /insurance|vakuutu/i },
  passport: { name: 'Passport or ID', icon: 'person.text.rectangle', example: 'Ella’s passport', lead: 90, margin: 45, years: 5, words: /passport|passi|id card|henkilökor/i },
  holiday: { name: 'School holiday', icon: 'backpack', example: 'Winter holiday', lead: 42, margin: 21, years: 0, words: /holidays?\b|\bloma\b|\w+loma\b/i },
  other: { name: 'Something else', icon: 'calendar', example: 'What is it?', lead: 14, margin: 7, years: 0, words: null },
}

// MARK: Notes

const isCheck = item => item.style === 'check'
const checksOf = list => list.items.filter(isCheck)
const checkedCount = list => list.items.filter(i => i.checked).length
const remaining = list => checksOf(list).filter(i => !i.checked).length
/// Every section, also ones without items, in their order.
function headings(list, items = list.items) {
  const order = [...list.sections]
  for (const item of list.items) if (item.section && !order.includes(item.section)) order.push(item.section)
  const used = order.filter(name => items.some(i => i.section === name) || (items === list.items ? list.sections.includes(name) : list.sections.includes(name) && !list.items.some(i => i.section === name)))
  return items.some(i => !i.section) ? ['', ...used] : used
}
const allHeadings = list => headings(list).filter(Boolean)
const itemLabel = item => item.table ? L('Table') : item.title
function listSubtitle(list) {
  if (list.archived) return L('Archived')
  if (list.kind === 'schedule') {
    const days = new Set(list.items.map(i => i.section).filter(Boolean)).size
    return days === 0 ? L('Schedule') : days === 1 ? L('1 day') : L('%lld days', days)
  }
  if (list.kind === 'packing' || list.kind === 'groceries') return L('%lld left', remaining(list))
  if (list.kind === 'template') return L('%lld items', list.items.length)
  return checksOf(list).length ? L('%lld of %lld', checkedCount(list), checksOf(list).length) : ''
}

const listKey = text => text.trim().toLowerCase().replaceAll('’', "'").replace(/\s+/g, ' ')
const Planning = {
  parse(body, kind, section = '') {
    let group = section
    const entries = []
    for (const part of body.split(/\r?\n/)) {
      let text = part.trim()
      const marker = (/^(?:[-*]\s+)?(?:\[[ xX]\]|☐|☑|☒|○|◯|◉|●|✓|✔|✅|▫|•|[-*] |[0-9]+[.)] )\s*/.exec(text) ?? [''])[0]
      text = text.slice(marker.length).trim()
      if (!text) continue
      const day = kind === 'schedule' && /^(?:mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)(?:\s+\d{1,2}\s+[a-z]{3,9})?$/i.test(text)
      if (!marker && (text.endsWith(':') || text.startsWith('# ') || day)) { group = text.replace(/^[# :]+|[# :]+$/g, ''); continue }
      let detail = ''
      const time = kind === 'schedule' && /^(?:[01]?\d|2[0-3]):[0-5]\d(?=\s)/.exec(text)
      if (time) { detail = time[0]; text = text.slice(detail.length).trim() }
      this.append(newItem(text, group, detail, { checked: /\[[xX]\]|☑|☒|◉|●|✓|✔|✅/.test(marker) }), entries, kind)
    }
    return entries
  },
  append(item, items, kind) {
    if (kind !== 'groceries' || !isCheck(item)) { items.push(item); return }
    const next = { ...item }
    const amount = /\s+(\d{1,4})[x×]$/i.exec(next.title)
    if (amount && !next.detail) { next.title = next.title.slice(0, amount.index).trim(); next.detail = amount[1] + '×' }
    if (!next.section) {
      const groups = [
        ['Fresh produce', ['apple', 'orange', 'banana', 'salad', 'spinach', 'avocado', 'onion', 'potato', 'tomato', 'clementine', 'omena', 'appelsiini', 'banaani', 'salaatti', 'pinaatti', 'sipuli', 'peruna', 'tomaatti', 'klementiini', 'kurkku', 'porkkana']],
        ['Chilled', ['egg', 'milk', 'butter', 'cream', 'cheese', 'yogurt', 'muna', 'maito', 'kerma', 'juusto', 'jogurtti', 'jugurtti', 'rahka']],
        ['Bakery', ['bread', 'bun', 'loaf', 'bagel', 'leipä', 'sämpylä', 'pulla']],
        ['Pantry', ['coffee', 'oat', 'rice', 'flour', 'sugar', 'pasta', 'kahvi', 'kaura', 'riisi', 'jauho', 'sokeri']],
      ]
      const found = groups.find(([, words]) => words.some(word => listKey(next.title).includes(word)))
      if (found) next.section = L(found[0])
    }
    const count = detail => !detail ? 1 : /^\d{1,7}[x×]?$/i.test(detail) ? parseInt(detail) : null
    const known = items.find(i => isCheck(i) && !i.checked && listKey(i.title) === listKey(next.title))
    if (known && !next.checked && count(known.detail) !== null && count(next.detail) !== null) known.detail = `${count(known.detail) + count(next.detail)}×`
    else items.push(next)
  },
  day(text) {
    const key = listKey(text)
    const english = /\b\d{1,2}\s+[a-z]{3}/.exec(key), numbers = /\b\d{1,2}\.\s?\d{1,2}(?=\.)/.exec(key), words = /\b(\d{1,2})\.\s?([a-zä]+)(?=kuuta)/.exec(key)
    if (english) return english[0]
    if (numbers) return numbers[0].replaceAll(' ', '')
    const months = ['tammi', 'helmi', 'maalis', 'huhti', 'touko', 'kesä', 'heinä', 'elo', 'syys', 'loka', 'marras', 'joulu']
    return words && months.includes(words[2]) ? `${words[1]}.${months.indexOf(words[2]) + 1}` : null
  },
  matches: (day, item) => { const value = Planning.day(day); return value !== null && Planning.day(item.detail) === value },
  time: detail => (/\b(?:[01]?\d|2[0-3]):[0-5]\d\b/.exec(detail) ?? /(?<=klo )(?:[01]?\d|2[0-3])(?:\.[0-5]\d)?\b/.exec(detail) ?? [''])[0],
  scheduleName(name) { const year = /\b20\d\d\b/.exec(name); return year ? name.replace(year[0], L('schedule %@', year[0])) : L('%@ schedule', name) },
  copies(sources, keep, title) {
    const lists = new Map(sources.map(l => [l.id, uid()])), items = new Map(sources.flatMap(l => l.items).filter(i => keep.has(i.id)).map(i => [i.id, uid()]))
    return sources.map((source, index) => ({
      ...structuredClone(source), id: lists.get(source.id), created: now(), linkedID: lists.get(source.linkedID) ?? null, title: index ? L('%@ copy', source.title) : title,
      kind: source.kind === 'template' ? 'checklist' : source.kind, pinned: false, archived: null,
      items: source.items.filter(i => keep.has(i.id)).map(i => ({ ...structuredClone(i), id: items.get(i.id), checked: false, source: '', linkedItemID: items.get(i.linkedItemID) ?? null })),
    }))
  },
  /// Something on two packing lists, worth remembering.
  repeated(board, subject, dismissed) {
    const active = board.lists.filter(l => l.kind === 'packing' && l.useForSuggestions)
    for (const list of active) {
      if (subject && list.id !== subject) continue
      for (const item of checksOf(list)) {
        const key = listKey(item.title)
        if (!key || dismissed.includes(key) || board.memories.some(m => listKey(m.text).includes(key))) continue
        const other = active.find(l => l.id !== list.id && checksOf(l).some(i => listKey(i.title) === key))
        if (other) return { key, text: L('Pack %@ for overnight trips.', item.title), source: L('%@ and %@', list.title, other.title) }
      }
    }
    return null
  },
}

// MARK: Tasks and routines

const doer = task => task.completed ? task.completedBy ?? task.owner : task.owner
const helped = (task, name) => !!(task.completed && task.completedBy) && (task.completedBy === name || task.steps.some(s => s.done && (s.doneBy ?? s.owner) === name))
const canThank = (task, partner) => !task.thankedBy && helped(task, partner)
const rhythm = task => task.repeatMonths ? 'm' + task.repeatMonths : task.repeatDays ? 'd' + task.repeatDays : ''
function rhythmName(value) {
  const n = +value.slice(1)
  if (!value) return L('Never')
  if (value[0] === 'm') return n === 1 ? L('Every month') : n === 12 ? L('Every year') : L('Every %lld months', n)
  return n === 1 ? L('Every day') : n === 7 ? L('Every week') : n % 7 === 0 ? L('Every %lld weeks', n / 7) : L('Every %lld days', n)
}
function setRhythm(task, value) { task.repeatDays = value[0] === 'd' ? +value.slice(1) : 0; task.repeatMonths = value[0] === 'm' ? +value.slice(1) : 0 }
/// The next round of a repeating task, due on the first day of its rhythm after `date`.
function nextRound(task, date) {
  if (!rhythm(task)) return null
  let due = task.due ?? startOf(date)
  const first = due
  for (let round = 1; startOf(due) <= startOf(date); round++) {
    due = task.repeatMonths ? monthLater(first, task.repeatMonths * round) : addDays(first, task.repeatDays * round)
  }
  if (+due === +first) due = task.repeatMonths ? monthLater(first, task.repeatMonths) : addDays(first, task.repeatDays)
  return { ...structuredClone(task), id: 'next-' + task.id, previous: task.id, created: date, due, completed: null, completedBy: null, autoDone: null, thankedBy: null, comments: [], steps: task.steps.map(s => ({ ...s, done: false, doneBy: null })) }
}
function monthLater(date, months) {
  const d = new Date(date.getFullYear(), date.getMonth() + months, 1, date.getHours(), date.getMinutes())
  d.setDate(Math.min(date.getDate(), new Date(d.getFullYear(), d.getMonth() + 1, 0).getDate()))
  return d
}
function nextHour(after = now()) { const d = new Date(after); d.setHours(d.getHours() + 1, 0, 0, 0); return sameDay(d, after) ? d : after }

const doneToday = routine => !!routine.lastDone && isToday(routine.lastDone)
function elapsed(routine) {
  const from = [routine.lastDone, routine.started].filter(Boolean).sort((a, b) => b - a)[0]
  return from ? Math.max(0, between(from, now())) : routine.interval
}
const isDue = routine => !routine.paused && (routine.days?.length ? dueOnDays(routine) : elapsed(routine) >= routine.interval)
/// About how many days there are between two times.
const spacing = routine => routine.days?.length ? Math.max(1, Math.floor(7 / routine.days.length)) : Math.max(1, routine.interval)
const freshness = routine => Math.max(0, 1 - elapsed(routine) / spacing(routine))
const minutesOf = routines => routines.reduce((sum, r) => sum + r.minutes, 0)
function homeFreshness(routines) { const on = routines.filter(r => !r.paused); return on.length ? on.reduce((sum, r) => sum + freshness(r), 0) / on.length : null }
function pauseRoutine(routine, on, together = false) {
  if (on === routine.paused) return
  routine.paused = on
  if (on) { routine.pausedAt = startOf(now()); routine.pausedTogether = together } else {
    const from = [routine.lastDone, routine.started].filter(Boolean).sort((a, b) => b - a)[0]
    if (routine.pausedAt && from) routine.started = addDays(from, Math.max(0, between(Math.max(from, routine.pausedAt), now())))
    routine.pausedAt = null; routine.pausedTogether = false
  }
}
function routineStatus(routines) {
  const due = routines.filter(isDue)
  if (due.length) return { due: due.length, minutes: minutesOf(due) }
  if (routines.some(r => !r.paused && doneToday(r))) return { text: L('All done today') }
  if (routines.length && routines.every(r => r.paused)) return { text: L('Paused') }
  return { text: L('Nothing to do') }
}

/// What Home shows of a list, and how much waits behind "Show all". HomeSection in Core/HomeThing.swift.
function homeSection(items, showing) { const extra = items.length - showing; return { items, hidden: extra > 1 ? extra : 0 } }
const FAR = new Date(8e15)
function homeTasks(board, me, adding) {
  const today = startOf(now()), tomorrow = addDays(today, 1), soon = addDays(today, 4)
  const open = board.tasks.filter(t => !t.completed)
  const concerns = t => t.steps.some(s => !s.done && s.owner === me) || (t.owner === me && t.steps.every(s => s.done))
  const rank = t => { const begun = t.steps.some(s => s.done); return t.due && t.due < tomorrow ? (begun ? 0 : 1) : begun ? 2 : t.due && t.due < soon ? 3 : !t.due ? 4 : 5 }
  const mine = open.filter(concerns).sort((a, b) => rank(a) - rank(b) || (a.due ?? FAR) - (b.due ?? FAR) || a.created - b.created)
  const all = [...mine, ...open.filter(t => !mine.includes(t))]
  const recent = open.filter(t => !t.previous && now() - t.created < 600000).sort((a, b) => b.created - a.created).slice(0, adding ? undefined : 3)
  const shown = all.filter(t => all.indexOf(t) < 3 || recent.includes(t))
  return homeSection([...shown, ...all.filter(t => !shown.includes(t))], shown.length)
}
function homeRoutines(board, me) {
  const due = board.routines.filter(isDue)
  return homeSection([...due.filter(r => r.owner === me).sort((a, b) => (a.lastDone ?? 0) - (b.lastDone ?? 0)), ...due.filter(r => r.owner !== me)], 3)
}

// MARK: Dates ahead

function occurrence(item) {
  const first = dayDate(item.day), today = startOf(now())
  if (!first) return null
  let date = first
  if (item.years > 0) for (let n = 1; date < today; n++) date = new Date(first.getFullYear() + item.years * n, first.getMonth(), first.getDate())
  return date >= today ? date : null
}
function turns(item, date) { const first = dayDate(item.day); return item.kind === 'birthday' && first && first.getFullYear() < item.added.getFullYear() ? date.getFullYear() - first.getFullYear() : null }
function distance(days) {
  return days <= 0 ? L('today') : days === 1 ? L('tomorrow') : days < 14 ? L('in %lld days', days) : days < 60 ? L('in %lld weeks', Math.floor((days + 3) / 7)) : L('in %lld months', Math.floor((days + 15) / 30))
}
const comingWords = (text, kind) => text.toLowerCase().split(/[^\p{L}]+/u).filter(w => w.length > 2 && !KINDS[kind].words?.test(w))
const shareWord = (a, b) => a.some(x => b.some(y => x === y || (x.length > 3 && y.length > 3 && x.slice(0, 4) === y.slice(0, 4))))

function comingDates(store) {
  const found = store.board.dates.map(item => { const date = occurrence(item); return date && { key: `date|${item.id}|${dayText(date)}`, source: { date: item.id }, kind: item.kind, title: item.title, date, lead: item.lead, turns: turns(item, date), notes: item.notes, skipped: item.skipped === dayText(date) } }).filter(Boolean)
  for (const event of store.events) {
    const kind = Object.keys(KINDS).find(k => KINDS[k].words?.test(event.title))
    if (kind && event.start >= startOf(now())) found.push({ key: `event|${event.title.toLowerCase()}|${dayText(event.start)}`, source: { event: event.id }, kind, title: event.title, date: startOf(event.start), lead: KINDS[kind].lead, notes: '' })
  }
  for (const memory of store.board.memories) {
    const kind = Object.keys(KINDS).find(k => KINDS[k].words?.test(memory.text)), when = kind && findDate(memory.text)
    if (when) found.push({ key: `memory|${memory.id}`, source: { memory: memory.id }, kind, title: when.rest || memory.text, date: startOf(when.start), lead: KINDS[kind].lead, notes: '' })
  }
  return found.sort((a, b) => a.date - b.date)
}
function aheadFrom(item) {
  const { title, kind } = item, away = distance(between(now(), item.date))
  const person = title.replace(/(?:’s|'s)?\s+(?:\d+\w*\s+)?birthday$/i, '')
  const named = kind === 'birthday' && person !== title && person
  const [message, task] = {
    birthday: () => [named && item.turns != null ? L('%@ turns %lld %@. There’s no task for a gift yet.', person, item.turns, away) : L('%@ is %@. There’s no task for a gift yet.', title, away), named ? L('Figure out a gift for %@', person) : L('Figure out a gift: %@', title)],
    inspection: () => [L('%@ is due %@. Nobody has booked it yet.', title, away), L('Book: %@', title)],
    insurance: () => [L('%@ renews %@. There’s still time to compare prices.', title, away), L('Compare prices: %@', title)],
    passport: () => [L('%@ expires %@. A new one can take weeks.', title, away), L('Renew: %@', title)],
    holiday: () => [L('%@ starts %@. Nobody has a plan for it yet.', title, away), L('Plan: %@', title)],
    other: () => [L('%@ is %@. Is there something to do first?', title, away), L('Prepare for %@', title)],
  }[kind]()
  const planned = addDays(item.date, -KINDS[kind].margin), tomorrow = addDays(startOf(now()), 1)
  const by = new Date(Math.min(Math.max(planned, tomorrow), Math.max(item.date, startOf(now()))))
  return { id: item.key, kind, title, date: item.date, message, task, by, steps: [], notes: item.notes, origin: item.source.memory ? L('From a memory') : item.source.event ? L('From your calendar') : '', link: item.source.date ? { kind: 'date', id: item.source.date } : item.source.memory ? { kind: 'memory', id: item.source.memory } : null, options: null }
}

// MARK: Reading dates

/// Dates as people write them in Finnish and English. Simpler than the app, which uses iOS's own reader.
function findDate(text) {
  const names = [['sunnuntai', 'sunday'], ['maanantai', 'monday'], ['tiistai', 'tuesday'], ['keskiviik', 'wednesday'], ['torstai', 'thursday'], ['perjantai', 'friday'], ['lauantai', 'saturday']]
  const months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec']
  const today = startOf(now())
  let day = null, match = null, m
  if ((m = /\b(\d{1,2})\.\s?(\d{1,2})\.(\d{4})?/.exec(text))) { match = m; day = new Date(m[3] ? +m[3] : today.getFullYear(), m[2] - 1, +m[1]); if (!m[3] && day < today) day.setFullYear(day.getFullYear() + 1) }
  else if ((m = /\b(\d{4})-(\d\d)-(\d\d)\b/.exec(text))) { match = m; day = dayDate(m[0]) }
  else if ((m = new RegExp(`\\b(\\d{1,2})\\s+(${months.join('|')})[a-z]*(?:\\s+(\\d{4}))?|\\b(${months.join('|')})[a-z]*\\s+(\\d{1,2})\\b`, 'i').exec(text))) {
    match = m; day = new Date(m[3] ? +m[3] : today.getFullYear(), months.indexOf((m[2] ?? m[4]).toLowerCase()), +(m[1] ?? m[5])); if (!m[3] && day < today) day.setFullYear(day.getFullYear() + 1)
  }
  else if ((m = /\b(today|tänään|tomorrow|huomenna|huomiseksi)\b/i.exec(text))) { match = m; day = addDays(today, /tom|huo/i.test(m[0]) ? 1 : 0) }
  else for (const [index, pair] of names.entries()) if ((m = new RegExp(`\\b(?:${pair[0]}\\S*|${pair[1]})`, 'i').exec(text))) { match = m; day = addDays(today, (index - today.getDay() + 7) % 7 || 7); break }
  const time = /(?:\bklo\s*|\bat\s+)?\b([01]?\d|2[0-3])[:.]([0-5]\d)(?!\d|\.\d)(?:\s*[-–]\s*([01]?\d|2[0-3])[:.]([0-5]\d))?/i.exec(match ? text.replace(match[0], ' '.repeat(match[0].length)) : text) ?? /\b(?:klo|at)\s+([01]?\d|2[0-3])\b/i.exec(match ? text.replace(match[0], ' '.repeat(match[0].length)) : text)
  if (!day && !time) return null
  day ??= today
  const rest = [match?.[0], time?.[0]].filter(Boolean).reduce((left, part) => left.replace(part, ' '), text).replace(/\s+/g, ' ').trim()
  return { start: time ? at(day, +time[1], +(time[2] ?? 0)) : day, end: time?.[3] ? at(day, +time[3], +time[4]) : null, timed: !!time, rest }
}
const newDraft = (title, owner, more = {}) => ({ id: uid(), kind: 'task', title, date: null, timed: false, end: null, location: '', owner, notes: '', chosen: true, ...more })
function sharedDrafts(item, me) {
  const lines = item.text.split('\n').map(l => l.trim()).filter(Boolean), found = []
  for (const line of lines) {
    const when = findDate(line)
    if (!when || found.length >= 8) continue
    const name = when.rest.replace(/\b(?:is|on|the|by|at|viimeistään|klo|please)\b(?=\s*(?:in|liikunta|\.|$))/gi, '').replace(/\s+(?:on|is)\s*$|\s+(?:in the gym|liikuntasalissa)\.?$/i, '').replace(/^please\s+/i, '').replace(/\s+(?:by|viimeistään|is on at|on at|is on|on)\s*\.?$/i, '').replace(/[ .,:]+$/, '').trim() || item.title || line
    const deadline = /\b(by|before|deadline|due|return|rsvp|viimeistään|mennessä|palauta\w*|ilmoittau\w*)/i.test(line)
    const event = !deadline && (when.timed || when.end)
    found.push(newDraft(upper(name), me, { kind: event ? 'event' : 'task', date: when.start, timed: when.timed, end: event ? when.end : null, notes: line }))
  }
  return found
}
/// What was said, cut into things to do and things for a note.
function spokenDrafts(text, store) {
  const groceries = store.board.lists.find(l => l.kind === 'groceries' && !l.archived)
  return text.split(/[;\n]|\.(?=\s|$)|,?\s+(?:ja sitten|and then|and|ja)\s+(?=(?:remind|buy|book|call|muistuta|osta|varaa|soita)\b)/i).map(p => p.trim()).filter(Boolean).slice(0, 14).flatMap(part => {
    const buy = /^(?:we need|buy|add|osta|ostetaan|tarvitaan|lisää)\s+(.+)$/i.exec(part)
    if (buy && groceries) return buy[1].replace(/\s+(?:to|kauppa).*$/i, '').split(/,|\s+(?:and|ja)\s+/).map(name => newDraft(upper(name.trim()), store.me, { kind: groceries.id }))
    const remember = /^(?:remember that|remember|muista että|muista)\s+(.+)$/i.exec(part)
    if (remember && /that|että/i.test(part)) return [newDraft(upper(remember[1]), store.me, { kind: 'memory' })]
    const when = findDate(part)
    return [newDraft(upper((when?.rest || part).replace(/^(?:remind me to|muistuta minua)\s+/i, '').replace(/\s+(?:at|on|klo)$/i, '')), store.me, { date: when?.start ?? null, timed: when?.timed ?? false })]
  })
}

// MARK: Chats

const threadKey = t => t.list ? 'l' + t.list : t.task ? 't' + t.task : t.topic ? 'o' + t.topic : 'general'
const isFirst = t => !t.list && !t.task && !t.topic
const LINK = /\[((?:\\.|[^\]\\])+)\]\((\w+:\/\/[^)\s]+)\)/g
const plainReply = text => text.replace(LINK, '$1').replace(/^#{1,6}\s+/gm, '').replaceAll('**', '')

// MARK: The store

class Store {
  constructor(app) {
    this.app = app
    this.start(exampleBoard(), true)
  }
  start(board, demo) {
    Object.assign(this, {
      board, demo, started: true, joining: null, loadError: null, tab: 'home', path: [], notice: null, shared: [], drafts: {}, finished: null, removedTask: null, removedNote: null, newNote: null, newLetter: null,
      addedEvents: [], isDisplay: false, ahead: { answered: {}, later: {}, today: [], done: null, writing: false, ideas: [], problem: null }, introduced: false, aiOffered: false, help: { done: null, later: {} }, viewer: null, recap: null, kitchen: null, briefs: null, reach: 'awake',
      prefs: { source: 'local', agreed: false, dust: true, reminders: true, devnotes: false, tailored: false, dismissed: [], calendars: [], calendarAccess: 'none', claude: false, sync: false, account: 'setup', home: true, spare: false, homeAgreed: false, homeAhead: null, ...(this.prefs && !demo ? this.prefs : {}) },
      devNotes: [],
    })
    this.before = this.snapshot()
  }
  /// `viewer` is for the views that show the other one's iPhone (screens.js).
  get me() { return this.viewer ?? this.board.household.first }
  get partner() { const { first, second } = this.board.household; return this.me === first ? second : first }
  get openLists() { return this.board.lists.filter(l => !l.archived) }
  get archivedLists() { return this.board.lists.filter(l => l.archived).sort((a, b) => b.archived - a.archived) }
  get events() { return this.demo ? [...sampleEvents(), ...this.addedEvents] : this.addedEvents }
  get calendarReady() { return this.demo || this.prefs.calendars.length > 0 }
  eventsOn(date) { const start = startOf(date), end = addDays(start, 1); return this.events.filter(e => e.start < end && e.end > start).sort((a, b) => b.allDay - a.allDay || a.start - b.start) }
  find(kind, id) { return ({ task: this.board.tasks, list: this.board.lists, routine: this.board.routines, memory: this.board.memories, date: this.board.dates, event: this.events, duty: this.board.duties, letter: this.board.letters, affair: this.board.affairs, person: this.board.people, week: this.board.weekNotes })[kind]?.find(x => x.id === id) ?? (kind === 'laundry' ? this.board.laundry ?? undefined : undefined) }
  comments(event) { return this.board.eventComments.filter(c => c.event === event.id).map(c => c.comment) }

  /// For a few seconds, as Undo shows in the app.
  fade(key, value) {
    this[key] = value
    if (!this.app.frame) setTimeout(() => { if (this[key] === value) { this[key] = null; this.app.update() } }, 8000)
  }

  // Tasks
  complete(task, by = this.me, quiet = false) {
    if (task.completed) return
    task.completed = now(); task.completedBy = by
    task.autoDone = task.steps.filter(s => !s.done).map(s => s.id)
    for (const s of task.steps) if (!s.done) { s.done = true; s.doneBy = by }
    const next = nextRound(task, task.completed)
    if (next && !this.find('task', next.id)) this.board.tasks.push(next)
    if (!quiet) this.fade('finished', task.id)
  }
  reopen(id) {
    if (this.finished === id) this.finished = null
    const task = this.find('task', id)
    if (!task?.completed) return
    for (const s of task.steps) if (task.autoDone?.includes(s.id)) { s.done = false; s.doneBy = null }
    this.board.tasks = this.board.tasks.filter(t => t.previous !== id || t.completed)
    Object.assign(task, { completed: null, completedBy: null, thankedBy: null, autoDone: null })
  }
  credit(task, name) { if (task.completed && task.completedBy !== name) { task.completedBy = name; task.thankedBy = null; for (const s of task.steps) if (task.autoDone?.includes(s.id)) s.doneBy = name } }
  thank(id) { const task = this.find('task', id); if (task && canThank(task, this.partner)) task.thankedBy = this.me }
  deleteTask(id) { const index = this.board.tasks.findIndex(t => t.id === id); if (index < 0) return; const [task] = this.board.tasks.splice(index, 1); this.fade('removedTask', { task, index }) }
  undoRemovedTask() { const last = this.removedTask; this.removedTask = null; if (last) this.board.tasks.splice(last.index, 0, last.task) }
  finishRoutine(routine) { routine.lastDone = now(); routine.heavy = null; if (routine.helping) { routine.owner = routine.helping; routine.helping = null } else if (routine.alternating) routine.owner = routine.owner === this.me ? this.partner : this.me }
  pauseRoutines(on) { for (const r of this.board.routines) if (on || r.pausedTogether) pauseRoutine(r, on, true) }

  // Notes
  startNote(pinned = false) { this.newNote = newList('', 'checklist', { pinned }); this.path.push({ name: 'list', id: this.newNote.id }); this.app.focus = 'note.title' }
  note(id) { return this.find('list', id) ?? (this.newNote?.id === id ? this.newNote : null) }
  /// A new note joins the household with its first change.
  changeNote(id, update) {
    let list = this.note(id)
    if (!list) return
    const before = structuredClone(list)
    update(list)
    if (JSON.stringify(before) === JSON.stringify(list)) return
    if (this.newNote === list) { if (!list.title.trim()) list.title = L('New note'); this.board.lists.unshift(list); this.newNote = null; return }
    this.app.state('note' + id).previous = before
  }
  archive(id) { const list = this.find('list', id); if (!list || list.archived) return; this.fade('removedNote', { note: structuredClone(list), index: this.board.lists.indexOf(list), deleted: false }); list.archived = now() }
  unarchive(id) { const list = this.find('list', id); if (list) list.archived = null; this.removedNote = null }
  deleteNote(id) {
    const index = this.board.lists.findIndex(l => l.id === id)
    if (index < 0) { if (this.newNote?.id === id) this.newNote = null; return }
    const [note] = this.board.lists.splice(index, 1)
    const linked = this.board.lists.filter(l => l.linkedID === id)
    for (const l of linked) { l.linkedID = null; for (const i of l.items) i.linkedItemID = null }
    this.fade('removedNote', { note, index, deleted: true, linked: linked.map(l => l.id) })
  }
  undoRemovedNote() {
    const last = this.removedNote
    this.removedNote = null
    if (!last) return
    if (last.deleted) { this.board.lists.splice(last.index, 0, last.note); for (const id of last.linked) { const l = this.find('list', id); if (l) l.linkedID = last.note.id } } else { const l = this.find('list', last.note.id); if (l) l.archived = null }
  }

  // Links
  saveLink(link, kind, id) {
    const home = this.find(kind, id)
    if (!home) return
    if (kind === 'task') { const index = home.links.findIndex(l => l.id === link.id); index < 0 ? home.links.push(link) : home.links[index] = link } else {
      const item = home.items.find(i => i.link?.id === link.id)
      item ? Object.assign(item, { title: link.title, link }) : home.items.push(newItem(link.title, allHeadings(home).at(-1) ?? '', '', { style: 'link', link }))
    }
  }
  removeLink(link, kind, id) { const home = this.find(kind, id); if (kind === 'task') home.links = home.links.filter(l => l.id !== link); else home.items = home.items.filter(i => i.link?.id !== link) }

  // Suggestions at the end of Home: at most two a day from the dates alone, three with AI.
  get suggestions() {
    const { answered, later, today, ideas } = this.ahead, all = comingDates(this)
    const covered = item => this.board.tasks.some(t => t.ahead === item.key || ((!t.completed || t.completed > addDays(item.date, -item.lead - 14)) && (KINDS[item.kind].words?.test(t.title) || (item.kind === 'birthday' && /\b(?:gifts?|presents?|\w*lahja\w*)\b/i.test(t.title))) && (!comingWords(item.title, item.kind).length || shareWord(comingWords(item.title, item.kind), comingWords(t.title, item.kind)) || item.kind !== 'birthday')))
    const ready = all.filter(item => !item.skipped && !this.isMine(item) && addDays(item.date, -item.lead) <= now() && !covered(item)).map(aheadFrom)
    const list = [...ideas, ...ready].filter(s => !answered[s.id] && !(later[s.id] && later[s.id] > dayText(now())))
    const limit = ideas.length ? 3 : 2
    for (const s of list) if (today.length < limit && !today.includes(s.id)) today.push(s.id)
    return today.map(id => list.find(s => s.id === id)).filter(Boolean)
  }
  /// Refresh on Home: those dealt with make room for the next ones.
  lookAgain() { this.ahead.today = [] }
  isMine(item) { const name = this.me.toLowerCase(); return item.kind === 'birthday' && item.title.toLowerCase().split(/[^\p{L}]+/u).some(w => [name, name + 'n', name + 's'].includes(w)) }
  take(s, owner) {
    let due = s.timed ? s.by : at(s.by, 9)
    if (due <= now()) due = nextHour()
    const day = s.anyDay ? '' : `${s.title}, ${fmt(s.date, 'full')}`
    const task = newTask(s.task, owner, { notes: [day, s.notes].filter(Boolean).join('\n'), due, steps: s.steps.map(t => step(t, owner)), ahead: s.id })
    this.board.tasks.push(task)
    this.ahead.answered[s.id] = true
    this.ahead.done = { text: owner === this.me ? L('Added “%@”', task.title) : L('Added “%@” for %@', task.title, owner), undo: () => { this.board.tasks = this.board.tasks.filter(t => t !== task); delete this.ahead.answered[s.id] } }
  }
  choose(s, option) {
    const before = structuredClone(this.board)
    for (const change of option) change.make(this)
    this.ahead.answered[s.id] = true
    this.ahead.done = { text: option.map(c => c.result ?? c.summary).join('. '), undo: () => { this.board = before; delete this.ahead.answered[s.id] } }
  }
  decline(s) { this.ahead.done = null; this.ahead.answered[s.id] = true; const date = s.link?.kind === 'date' && !s.options && this.find('date', s.link.id); if (date) date.skipped = dayText(s.date) }
  postpone(s) { this.ahead.later[s.id] = dayText(addDays(now(), between(now(), s.date) > 10 ? 7 : 1)) }

  /// Opens a record from a reply, a change or a suggestion. Over a chat it opens on top.
  open(link) {
    const { app } = this, over = app.sheets.length > 0 || this.tab === 'ask'
    if (['task', 'list', 'event'].includes(link.kind)) over ? app.present('peek', { route: { name: link.kind, id: link.id, event: link.event } }) : this.path.push({ name: link.kind, id: link.id, event: link.event })
    else if (link.kind === 'routine') app.present('clean', { id: link.id })
    else if (link.kind === 'memory') app.present('memory', { id: link.id })
    else if (link.kind === 'date') app.present('date', { id: link.id })
    else if (link.kind === 'affair') app.present('affair', { id: link.id })
    else if (link.kind === 'week') app.present('helpweek')
    else {
      const name = { duty: ['duty', 'area'], letter: ['letter', 'message'], laundry: ['laundry'] }[link.kind]?.find(n => PAGES[n]) ?? 'homefile'
      over ? app.present('peek', { route: { name, id: link.id } }) : this.path.push({ name, id: link.id })
    }
  }

  // Chats
  thread(line) {
    if (line.listID && this.find('list', line.listID)) return { list: line.listID }
    if (line.taskID && this.find('task', line.taskID)) return { task: line.taskID }
    return line.topic ? { topic: line.topic } : {}
  }
  messages(thread) { const key = threadKey(thread); return this.board.messages.filter(m => threadKey(this.thread(m)) === key) }
  chatTitle(thread) {
    if (thread.list) return this.find('list', thread.list)?.title ?? ''
    if (thread.task) return this.find('task', thread.task)?.title ?? ''
    const lines = this.messages(thread), name = lines.find(l => l.chatName)?.chatName
    if (name) return name
    if (isFirst(thread)) return L('General')
    const first = plainReply((lines.find(l => !l.assistant) ?? lines[0])?.text ?? '').trim().split('\n')[0]
    return !first ? L('New chat') : first.length > 60 ? first.slice(0, 60).trim() + '…' : first
  }
  rename(thread, name) { const lines = this.messages(thread); for (const l of lines) l.chatName = null; if (name.trim() && lines[0]) lines[0].chatName = name.trim().slice(0, 60) }
  exchange(line) { const lines = this.messages(this.thread(line)), asked = line.assistant ? line.replyTo : line.id; return lines.filter(l => l.id === line.id || (asked && (l.id === asked || l.replyTo === asked))) }
  chats() {
    const latest = new Map()
    for (const line of this.board.messages) latest.set(threadKey(this.thread(line)), line)
    const row = (thread, last) => ({ thread, last, title: this.chatTitle(thread), icon: thread.list ? LIST_KINDS[this.find('list', thread.list).kind].icon : thread.task ? 'checkmark.circle' : 'bubble.left', draft: !!this.drafts[threadKey(thread)]?.text })
    const found = [...latest.values()].map(line => row(this.thread(line), line)).filter(c => !isFirst(c.thread)).sort((a, b) => b.last.created - a.last.created)
    return [row({}, latest.get('general')), ...found]
  }
  draft(key) { return this.drafts[key] ??= { text: '', images: [], invited: false } }

  /// The review card under a local reply: apply it, or take it back.
  review(line, undo = false) {
    const card = line.suggestion, { board } = this
    if (undo) {
      for (const id of card.applied) {
        board.tasks = board.tasks.filter(t => t.id !== id); board.lists = board.lists.filter(l => l.id !== id); board.memories = board.memories.filter(m => m.id !== id)
        for (const l of board.lists) l.items = l.items.filter(i => i.id !== id)
        for (const t of board.tasks) t.steps = t.steps.filter(s => s.id !== id)
        board.routines = board.routines.filter(r => r.id !== id)
      }
      if (card.kind === 'due') this.find('task', card.target).due = card.was
      card.applied = null
      return
    }
    const lines = card.lines.map(l => l.trim()).filter(Boolean)
    if (!lines.length && card.kind !== 'due') return
    let made = []
    if (card.kind === 'tasks') { made = lines.map(t => newTask(t, this.me)); board.tasks.unshift(...made) }
    if (card.kind === 'list') { made = [newList(card.title, /pack|pakka/i.test(card.title) ? 'packing' : 'checklist', { items: lines.map(t => newItem(t)) })]; board.lists.unshift(...made) }
    if (card.kind === 'memory') { made = [newMemory(lines.join(' '), L('Ask Huushold · %@', this.me), { added: now() })]; board.memories.push(...made) }
    if (card.kind === 'steps') { made = lines.map(t => step(t, this.me)); this.find('task', card.target).steps.push(...made) }
    if (card.kind === 'routine') { made = [newRoutine(lines[0], L('Whole home'), this.me, { started: now(), days: card.days, remind: card.remind })]; board.routines.push(...made) }
    if (card.kind === 'due') { const task = this.find('task', card.target); card.was = task.due; task.due = card.due; made = [{ id: 'due' }] }
    if (card.kind === 'add') { const list = this.find('list', card.target); made = lines.map(t => newItem(t, allHeadings(list).at(-1) ?? '')); list.items.push(...made) }
    if (card.kind === 'link') {
      const list = this.find('list', card.target), item = this.find('list', list.linkedID).items.find(i => i.id === card.source)
      const day = list.items.find(i => Planning.matches(i.section, item)).section
      made = [newItem(item.title, day, Planning.time(item.detail), { linkedItemID: item.id })]
      const last = list.items.findLastIndex(i => i.section === day)
      list.items.splice(last + 1, 0, ...made)
    }
    card.lines = lines.length ? lines : card.lines
    card.applied = made.map(m => m.id)
  }

  // History: what changed since last time, in the words of Core/History.swift.
  snapshot() { return JSON.stringify([this.board.tasks, this.board.lists, this.board.routines, this.board.memories, this.board.dates]) }
  record(author = this.me) {
    const after = this.snapshot()
    if (after === this.before) return
    const [was, is] = [JSON.parse(this.before), JSON.parse(after)]
    this.before = after
    const q = text => `“${text.length > 60 ? text.slice(0, 57) + '…' : text}”`
    const add = (kind, key, summary, undo) => this.board.history.unshift({ id: uid(), kind, key, summary, at: now(), author, undo })
    const kinds = ['tasks', 'lists', 'routines', 'memories', 'dates'], singles = ['task', 'list', 'routine', 'memory', 'date']
    const words = [['added the task %@', 'deleted the task %@'], ['created the note %@', 'deleted the note %@'], ['added the routine %@', 'deleted the routine %@'], ['saved the memory %@', 'forgot %@'], ['added the date %@', 'deleted the date %@']]
    kinds.forEach((collection, n) => {
      const name = x => q(x.text ?? x.title), old = new Map(was[n].map(x => [x.id, x])), fresh = new Map(is[n].map(x => [x.id, x]))
      const live = id => this.board[collection].find(x => x.id === id)
      for (const x of is[n]) if (!old.has(x.id)) add('added', singles[n] + x.id, L(words[n][0], name(x)), () => { this.board[collection] = this.board[collection].filter(y => y.id !== x.id) })
      for (const x of was[n]) if (!fresh.has(x.id)) add('removed', singles[n] + x.id, L(words[n][1], name(x)), () => { if (!live(x.id)) this.board[collection].push(revive(x)) })
      for (const a of is[n]) {
        const b = old.get(a.id)
        if (!b || JSON.stringify(a) === JSON.stringify(b)) continue
        const back = () => { const now = live(a.id); if (now) Object.assign(now, revive(b)) }
        const edited = (key, ...values) => add('edited', singles[n] + a.id, L(key, ...values), back)
        const list = q(a.title ?? '')
        if (n === 0) {
          if (!b.completed && a.completed) edited('completed %@', q(a.title)); else if (b.completed && !a.completed) edited('reopened %@', q(a.title))
          else if (b.title !== a.title) edited('renamed the task %@ to %@', q(b.title), q(a.title)); else if (b.owner !== a.owner) edited('gave %@ to %@', q(a.title), a.owner)
          else if (b.due !== a.due) edited('changed the due date of %@', q(a.title)); else if (!b.thankedBy && a.thankedBy) edited('said thanks for %@', q(a.title))
          else if (b.completedBy !== a.completedBy) edited('changed who did %@', q(a.title)); else if (rhythm(a) !== rhythm(b)) edited('changed how often %@ repeats', q(a.title))
          else if (JSON.stringify(b.steps) !== JSON.stringify(a.steps)) edited('updated the steps of %@', q(a.title)); else if (a.comments.length > b.comments.length) edited('commented on %@', q(a.title))
          else if (a.comments.length < b.comments.length) edited('edited the comments on %@', q(a.title)); else if (a.links.length > b.links.length) edited('saved a link to %@', q(a.title))
          else if (a.links.length < b.links.length) edited('changed the links of %@', q(a.title)); else if (b.notes !== a.notes) edited('edited the notes of %@', q(a.title)); else edited('edited the task %@', q(a.title))
        } else if (n === 1) {
          if (b.title !== a.title) edited('renamed the note %@ to %@', q(b.title), q(a.title)); else if (!b.archived && a.archived) edited('archived the note %@', list)
          else if (b.archived && !a.archived) edited('took the note %@ out of the archive', list)
          else {
            const items = new Map(b.items.map(i => [i.id, i])), title = i => i.table ? L('a table') : q(i.title)
            let told = false
            for (const i of a.items) {
              const o = items.get(i.id)
              items.delete(i.id)
              if (o && JSON.stringify(o) === JSON.stringify(i)) continue
              told = true
              if (!o) edited('added %@ to %@', title(i), list); else if (!o.checked && i.checked) edited('ticked %@ in %@', title(i), list); else if (o.checked && !i.checked) edited('unticked %@ in %@', title(i), list)
              else if (o.title !== i.title && isCheck(i)) edited('renamed %@ to %@ in %@', q(o.title), q(i.title), list); else edited('edited %@ in %@', title(i), list)
            }
            for (const i of items.values()) { told = true; edited('removed %@ from %@', title(i), list) }
            if (!told) edited('changed the note %@', list)
          }
        } else if (n === 2) edited(b.lastDone !== a.lastDone && a.lastDone ? 'did %@' : a.paused !== b.paused ? (a.paused ? 'paused the routine %@' : 'resumed the routine %@') : 'edited the routine %@', q(a.title))
        else if (n === 3) edited('edited the memory %@', q(a.text)); else edited('edited the date %@', q(a.title))
      }
    })
    this.board.history.length = Math.min(this.board.history.length, 300)
  }
}
/// Dates come back from JSON as text.
const revive = value => JSON.parse(JSON.stringify(value), (key, v) => ['due', 'completed', 'created', 'lastDone', 'started', 'pausedAt', 'archived', 'added', 'waiting', 'heavy', 'at', 'editedAt', 'sent', 'ready', 'hung'].includes(key) && /^\d{4}-\d\d-\d\dT/.test(v) ? new Date(v) : v)

// MARK: Answers on this iPhone

const FINNISH = [['siivo', 'clean'], ['tänään', 'today'], ['jäljellä', 'left'], ['tekemättä', 'left'], ['pakkaamatta', 'left'], ['tehtäv', 'task'], ['viikko', 'week'], ['viikon', 'week'], ['viikolla', 'week'], ['aikataulu', 'schedule'], ['kakku', 'cake'], ['pakkauslista', 'packing list'], ['tee ', 'make'], ['luo ', 'make'], ['uusi', 'new'], ['vaihe', 'step'], ['sähköposti', 'email'], ['luonnos', 'draft']]
/// "Imurointi lauantaisin kello kymmenen" or "vacuum every Saturday at 10" (SpokenReminder.routine). Null for anything else.
function spokenRoutine(spoken) {
  let text = spoken.trim().replace(/^(?:please\s+)?(?:add|lisää)\s+/i, '')
  if (text.includes('?') || /^(?:what|when|who|which|how|do|does|is|are|mitä|mikä|mitkä|milloin|koska|kuka|ketkä|montako|onko)(?!\p{L})/iu.test(text)) return null
  const finnish = ['maanantai', 'tiistai', 'keskiviikko', 'torstai', 'perjantai', 'lauantai', 'sunnuntai'], english = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday']
  const fi = finnish.join('|'), en = english.join('|'), name = `(?:(?:${fi})(?:sin|isin)|(?:${en})s)`, every = `(?:(?:joka|every)\\s+(?:${fi}|${en})(?:\\s+(?:ja|and)\\s+(?:${fi}|${en}))*)`
  const when = new RegExp(`(?<!\\p{L})(?:on\\s+)?(${name}(?:(?:\\s*,\\s*|\\s+(?:ja|and)\\s+)${name})*|${every})(?!\\p{L})`, 'iu').exec(text)
  if (!when) return null
  const said = when[1].toLowerCase(), days = [0, 1, 2, 3, 4, 5, 6].filter(d => said.includes(finnish[d]) || said.includes(english[d]))
  const hours = ['yksi', 'kaksi', 'kolme', 'neljä', 'viisi', 'kuusi', 'seitsemän', 'kahdeksan', 'yhdeksän', 'kymmenen', 'yksitoista', 'kaksitoista', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve']
  let remind = null
  text = text.replace(when[0], ' ')
  const clock = new RegExp(`(?<!\\p{L})(?:kello|klo|at)\\s+(\\d{1,2}|${[...hours].sort((a, b) => b.length - a.length).join('|')})(?:[.:](\\d{2}))?(?:\\s*([ap])\\.?m(?!\\p{L})\\.?)?`, 'iu').exec(text)
  if (clock) {
    const word = hours.indexOf(clock[1].toLowerCase()), half = clock[3]?.toLowerCase(), minute = +(clock[2] ?? 0)
    let hour = word < 0 ? +clock[1] : word % 12 + 1
    if (hour > 23 || minute > 59) return null
    if (half === 'p' && hour < 12) hour += 12; else if (half === 'a' && hour === 12) hour = 0
    if (word >= 0 && !half && hour < 7) hour += 12
    remind = hour * 60 + minute
    text = text.replace(clock[0], ' ')
  }
  const title = upper(text.replace(/\s+/g, ' ').replace(/^[ ,.!]+|[ ,.!]+$/g, ''))
  return title ? { title, days, remind } : null
}
function localAnswer(prompt, thread, store) {
  const { board } = store, question = prompt.trim()
  let q = question.toLowerCase()
  for (const [word, english] of [['muista ', 'remember '], ['lisää ', 'add '], ['luo tehtävä ', 'create task ']]) if (q.startsWith(word)) q = english + q.slice(word.length)
  q = FINNISH.filter(([word]) => q.includes(word)).reduce((all, [, english]) => `${all} ${english}`, q)
  const rest = words => question.split(/\s+/).slice(words).join(' ').trim()
  const own = board.lists.find(l => l.id === thread.list), task = board.tasks.find(t => t.id === thread.task)
  const terms = new Set(question.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(w => w.length > 3))
  const score = l => l.title.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(w => terms.has(w)).length
  const ranked = board.lists.filter(l => !l.archived || l === own).map(l => [l, score(l)]).sort((a, b) => b[1] - a[1])
  const current = own && (!ranked.length || score(own) >= ranked[0][1]) ? own : ranked[0]?.[1] > 0 ? ranked[0][0] : own
  const reply = (text, suggestion = null) => ({ text, suggestion, via: L('On this iPhone') })
  const split = text => Planning.parse(text.replaceAll('; ', '\n').replaceAll(', then ', '\n').replaceAll(', sitten ', '\n'), 'checklist').map(i => i.title)

  if (q.startsWith('remember ')) return rest(1) ? reply(L('Save this for future suggestions?'), { kind: 'memory', title: L('Household memory'), lines: [rest(1)] }) : reply(L('What would you like to remember?'))
  if (task) {
    if (/\bsteps?\b|\bbreak\s+.+\s+down\b/.test(q)) {
      const given = /^(?:please\s+)?(?:add(?: a)? steps?|lisää vaihe(?:et|ita)?)\s*[:-]?\s*(.+)/i.exec(question)
      const parts = split(task.title)
      const lines = (given ? split(given[1].replaceAll(',', '\n')) : parts.length > 1 ? parts : [L('Gather what you need'), task.title, L('Confirm the details')]).filter(t => !task.steps.some(s => same(s.title, t)))
      if (!lines.length) return reply(L('There are no new steps to add.'))
      if (task.completed) return reply(lines.map(l => '• ' + l).join('\n'))
      return reply(lines.length === 1 ? L('Add this step to the task?') : L('Add these steps to this task?'), { kind: 'steps', title: task.title, lines, target: task.id })
    }
    const due = /^(?:please\s+)?(?:(?:set|move|change|make|add|aseta|siirrä|muuta|lisää)\s+.*?)?\b(?:due(?: date)?|deadline|määräpäiv\S*|määräa\S*|eräpäiv\S*)\s*(.*)$/i.exec(question)
    if (due) {
      const when = findDate(due[1]), date = when && (when.timed ? when.start : at(when.start, 9))
      return date && date > now() ? reply(L('Set this due date?'), { kind: 'due', title: task.title, lines: [], due: date, target: task.id }) : reply(L('Choose a future date and time.'))
    }
    if (q.includes('email') || q.includes('draft')) return reply(L('Hi,\n\nI’m getting in touch about %@. %@\n\nCould you let me know what works best?\n\nThanks,\n%@', task.title.toLowerCase(), task.notes, task.owner))
  }
  const chore = !task && !own && spokenRoutine(question)
  if (chore) {
    const known = board.routines.find(r => listKey(r.title) === listKey(chore.title))
    if (known) return reply(L('“%@” is already a routine. You can change its days in Household.', known.title))
    return reply(L('Add this routine?'), { kind: 'routine', title: [L('New routine'), spokenDays(chore.days), chore.remind != null && spokenTime(chore.remind)].filter(Boolean).join(' · '), lines: [chore.title], days: chore.days, remind: chore.remind })
  }
  if (/schedule|pickup|cake/.test(q)) {
    const source = current?.kind === 'schedule' ? board.lists.find(l => l.id === current.linkedID) : current
    const schedule = source && board.lists.find(l => l.id === source.linkedID && l.kind === 'schedule')
    if (schedule) {
      for (const item of source.items.filter(i => !i.checked && i.detail && !schedule.items.some(s => s.linkedItemID === i.id))) {
        const day = schedule.items.find(s => Planning.matches(s.section, item))?.section
        if (day) return reply(L('“%@” is on your checklist. Link it to %@ at %@?', item.title, day, Planning.time(item.detail)), { kind: 'link', title: schedule.title, lines: [item.title], target: schedule.id, source: item.id })
      }
      return reply(`${schedule.title}\n` + schedule.items.map(i => `${i.section} · ${i.detail} ${i.title}`).join('\n'))
    }
  }
  if (q.startsWith('add ') || q.startsWith('create task ')) {
    const raw = rest(q.startsWith('add ') ? 1 : 2), title = raw.split(' to ')[0]
    if (current && !q.startsWith('create task ')) return reply(L('Add these to %@?', current.title), { kind: 'add', title: current.title, lines: title.split(',').map(t => t.trim()).filter(Boolean), target: current.id })
    return reply(L('Add to Tasks?'), { kind: 'tasks', title: L('New tasks'), lines: split(raw) })
  }
  if (q.includes('packing list') && /make|create|new/.test(q)) {
    const before = board.lists.filter(l => l.kind === 'packing').flatMap(checksOf).map(i => i.title)
    const remembered = board.memories.filter(m => /^(?:pack|pakkaa)\s/i.test(m.text)).map(m => upper(m.text.replace(/^(?:pack\s+(?:the\s+)?|pakkaa\s+)/i, '').replace(/\s+(?:for|on|when|kun)\s+.*$|\s+\S*matk\S*$|:.*$/i, '').replace(/[.,]+$/, '').trim()))
    const lines = [...remembered, ...before, L('Toothbrushes'), L('Clothes'), L('Phone charger')].filter((t, i, all) => all.findIndex(o => listKey(o) === listKey(t)) === i).slice(0, 30)
    return reply(before.length ? L('I used your previous packing lists. Edit this before saving.') : L('Here’s a starting point.'), { kind: 'list', title: L('New packing list'), lines })
  }
  if (current) {
    const open = checksOf(current).filter(i => !i.checked)
    if (!checksOf(current).length) return reply(`${current.title}\n` + current.items.filter(i => i.style === 'text').map(i => i.title).join('\n'))
    return reply(open.length ? L('%lld left on %@\n', open.length, current.title) + open.slice(0, 30).map(i => `• ${i.title}${i.source ? ' · ' + i.source : ''}`).join('\n') : L('%@ is all done.', current.title))
  }
  const chores = board.routines.filter(isDue)
  if (/clean|reset/.test(q)) return reply(chores.length ? chores.map(r => `${r.owner} · ${r.title} · ${r.minutes} min`).join('\n') : L('No routines are due.'))
  if (/today|left|task|week/.test(q)) { const names = [...board.tasks.filter(t => !t.completed), ...chores].map(x => x.title); return reply(names.length ? names.map(n => '• ' + n).join('\n') : L('You’re all caught up.')) }
  return reply(L('On this iPhone I can check what’s left, compare a linked schedule, draft a packing list or add tasks. Try “Add book the dentist” or ask about a note by name.'))
}
