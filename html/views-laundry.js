// The laundry: UI/LaundryViews, Core/LaundryWork and Core/LaundryNotices.
// The owner keeps the whole and says where help is welcome. The other gets the reminder, so the owner doesn't have to ask.
'use strict'

// MARK: What it does

const LAUNDRY_PARTS = { wash: 'Sort and wash', hang: 'Hang up to dry', fold: 'Fold', away: 'Put away' }
const newLaundry = (owner, more = {}) => ({ owner, days: [], stage: 'none', ready: null, minutes: 120, hung: null, dries: 24, steps: Object.keys(LAUNDRY_PARTS).map(id => ({ id, welcome: id !== 'wash', by: null })), ...more })
/// What this person wants to be reminded of, on this phone.
const laundryTells = store => store.prefs.laundry ??= { day: false, ready: true, fold: true }

const laundryPart = (l, id) => l.steps.find(x => x.id === id)
const isWashed = l => l.stage === 'washing' && l.ready <= now()
const dryAt = l => l.stage === 'drying' && l.hung ? new Date(+l.hung + l.dries * 3600000) : null
const isDry = l => l.stage === 'drying' && dryAt(l) <= now()
/// What a hand is useful for next.
const laundryTurn = l => l.stage === 'washing' ? 'hang' : isDry(l) ? 'fold' : null
const partDone = (l, id) => id === 'wash' ? l.stage === 'drying' || isWashed(l) : id === 'hang' && l.stage === 'drying'
const openTo = (l, id, name) => { const step = laundryPart(l, id); return name !== l.owner && (step.by === name || (!step.by && step.welcome)) }
const canDo = (l, id, name) => name === l.owner || openTo(l, id, name)
/// Takes a part, or gives it back.
const takeStep = (store, id, name) => { const l = store.board.laundry, step = laundryPart(l, id); if (step.by === name) step.by = null; else if (openTo(l, id, name)) step.by = name }
function laundryStart(store) { const l = store.board.laundry; Object.assign(l, { stage: 'washing', ready: new Date(+now() + l.minutes * 60000), hung: null }); laundryPart(l, 'wash').by = store.me }
function laundryHung(store) { const l = store.board.laundry; Object.assign(l, { stage: 'drying', hung: now() }); laundryPart(l, 'hang').by = store.me }
function laundryAway(store) { const l = store.board.laundry; Object.assign(l, { stage: 'none', ready: null, hung: null }); for (const x of l.steps) x.by = null }

function laundryText(l) {
  if (l.stage === 'none') return L('Nothing in the machine.')
  if (l.stage === 'washing') return isWashed(l) ? L('The machine is done.') : L('The machine is done around %@.', fmt(l.ready, 'time'))
  return isDry(l) ? L('The laundry is dry.') : L('Drying · %@ %@', dueDay(dryAt(l)), fmt(dryAt(l), 'time'))
}

/// The reminder on the lock screen, for the one who helps (LaundryNotices). Null when there is nothing to ask.
function laundryNotice(store, kind = 'ready') {
  const l = store.board.laundry, id = kind === 'fold' ? 'fold' : 'hang'
  if (!l || !openTo(l, id, store.me)) return null
  const mine = laundryPart(l, id).by === store.me, time = kind === 'ready' ? l.ready : kind === 'fold' ? dryAt(l) : at(now(), 8)
  if (!time) return null
  const [title, text] = {
    day: [L('%@’s laundry day', l.owner), L('It will need hanging up later. Could you?')],
    ready: [L('The laundry is done'), mine ? L('You took the hanging this time.') : L('%@ would be glad if you hung it up.', l.owner)],
    fold: [L('The laundry is dry'), mine ? L('You took the folding this time.') : L('%@ would be glad if you folded it.', l.owner)],
  }[kind]
  return { time: time.getHours() * 60 + time.getMinutes(), title, text, acts: [id === 'hang' ? L('I’ll hang it') : L('I’ll fold it'), ...(kind === 'day' ? [] : [L('In 30 min')]), L('Can’t now')], take: () => { if (laundryPart(l, id).by !== store.me) takeStep(store, id, store.me) } }
}

// MARK: Sample data

const sampleLaundry = (store, more = {}) => { store.board.laundry = newLaundry('Anna', { days: [1, 3, 5], stage: 'washing', ready: at(now(), 11, 30), ...more }) }

// MARK: Views

const laundryLink = store => linkRow(L('Laundry'), 'tshirt', () => store.path.push({ name: 'laundry' }), 'laundry.open')
const hungButton = (store, dark) => little(L('Hung up'), () => laundryHung(store), { dark, id: 'laundry.hung' })
const awayButton = (store, dark) => little(L('All put away'), () => laundryAway(store), { dark, id: 'laundry.end' })

/// On Home while there is something the other one could do (LaundryHome).
function laundryHome(store) {
  const l = store.board.laundry, part = l && laundryTurn(l)
  if (!part) return ''
  const { by } = laundryPart(l, part), hang = part === 'hang'
  if (store.me === l.owner) return by && by !== store.me ? `<div class="panel h g14">${avatar(by, 32)}<span class="v g3 grow"><span class="s17">${hang ? T('%@ will hang the laundry', by) : T('%@ will fold the laundry', by)}</span><span class="detail">${esc(laundryText(l))}</span></span></div>` : ''
  if (!openTo(l, part, store.me)) return ''
  const taken = () => `<div class="v g8"><button class="s15 h g8 m36" ${tap(() => takeStep(store, part, store.me), 'laundry.undo')}><span class="violet">${icon('checkmark', 14, '', 2.4)}</span>${hang ? T('You’ll hang it. Change') : T('You’ll fold it. Change')}</button>${when(!hang, () => `<div>${awayButton(store, true)}</div>`)}${when(hang && isWashed(l), () => `<div>${hungButton(store, true)}</div>`)}</div>`
  return `<div class="panel v g12"><button class="h g14 top" style="text-align:left" ${tap(() => store.path.push({ name: 'laundry' }), 'laundry.home')}><span class="w22 violet" style="padding-top:2px">${icon('tshirt', 20)}</span><span class="v g3 grow"><span class="s17">${hang ? T('%@’s laundry day', l.owner) : T('Laundry')}</span><span class="s15 w4 muted">${esc(laundryText(l))}</span></span></button>${by === store.me ? taken() : `<div>${little(hang ? L('I’ll hang it') : L('I’ll fold it'), () => takeStep(store, part, store.me), { dark: true, id: 'laundry.take' })}</div>`}</div>`
}

/// Before anyone has said who looks after it (LaundryStart).
function laundryFirst(store) {
  const person = (name, id) => `<button class="h g14" style="min-height:56px;width:100%" ${tap(() => { store.board.laundry ??= newLaundry(name) }, id)}>${avatar(name, 32)}<span class="s17 w4">${esc(name)}</span></button>`
  return `<div class="v g8"><h1 class="t-page">${T('Laundry')}</h1><p class="s16 w4 muted">${T('One of you looks after the whole, and the other gets a reminder when a hand is useful.')}</p></div>
    <div class="v g4">${heading(L('Who looks after it?'))}${person(store.me, 'laundry.owner.me')}${person(store.partner, 'laundry.owner.partner')}</div>`
}

/// Where the load is, and what moves it on (LaundryStatus).
function laundryStatus(store, l) {
  const mine = store.me === l.owner
  const stepper = (title, value, set, min, max, by, id) => `<div class="h g12 s15 w4" data-id="${id}"><span class="grow">${esc(title)}</span><span class="stepper"><button aria-label="−" ${tap(() => set(Math.max(min, value - by)), id + '.less')}>−</button><button aria-label="+" ${tap(() => set(Math.min(max, value + by)), id + '.more')}>+</button></span></div>`
  const times = !mine ? '' : l.stage === 'washing' && !isWashed(l) ? stepper(L('The wash takes %lld min', l.minutes), l.minutes, v => { l.ready = new Date(+l.ready + (v - l.minutes) * 60000); l.minutes = v }, 15, 300, 15, 'laundry.minutes')
    : l.stage === 'drying' && !isDry(l) ? stepper(L('Dries in %lld h', l.dries), l.dries, v => { l.dries = v }, 2, 72, 2, 'laundry.dries') : ''
  const buttons = l.stage === 'none' ? when(canDo(l, 'wash', store.me), () => little(L('Machine on'), () => laundryStart(store), { dark: true, id: 'laundry.start' }))
    : l.stage === 'washing' ? when(canDo(l, 'hang', store.me), () => hungButton(store, isWashed(l))) + when(mine, () => awayButton(store, false))
      : when(canDo(l, 'fold', store.me) || canDo(l, 'away', store.me), () => awayButton(store, isDry(l)))
  return `<div class="panel v g12"><div class="h g14"><span class="w22 violet">${icon('tshirt', 20)}</span><span class="s17 grow">${esc(laundryText(l))}</span></div>${times}${when(buttons, () => `<div class="h g8">${buttons}</div>`)}</div>`
}

PAGES.laundry = (route, { back, key }) => {
  const { store } = A, l = store.board.laundry
  if (!l) return navBar({ back }) + scroll(key, `<div class="page edge v g24">${laundryFirst(store)}</div>`)
  const mine = store.me === l.owner, tells = laundryTells(store)
  const step = x => {
    const done = partDone(l, x.id), detail = done ? L('Done') : x.by ? L('%@ does this', x.by) : x.welcome ? L('Help is welcome') : L('%@ likes to do this', l.owner)
    const choice = done ? '' : mine ? when(!x.by, () => little(x.welcome ? L('I’ll do it myself') : L('Help welcome'), () => { x.welcome = !x.welcome }, { id: 'laundry.welcome.' + x.id })) : when(x.by === store.me || (l.stage !== 'none' && openTo(l, x.id, store.me)), () => little(x.by === store.me ? L('Undo') : L('I’ll take it'), () => takeStep(store, x.id, store.me), { id: 'laundry.step.' + x.id }))
    return `<div class="h g12 dump-row"><span class="v g3 grow"><span class="s17 w4 ${done ? 'muted' : ''}">${T(LAUNDRY_PARTS[x.id])}</span><span class="detail">${esc(detail)}</span></span>${x.by ? avatar(x.by, 28) : ''}${choice}</div>`
  }
  const day = d => { const on = l.days.includes(d); return `<button class="${on ? 'on' : ''}" aria-pressed="${on}" aria-label="${esc(dayName(d))}" ${mine ? '' : 'disabled'} ${tap(() => { l.days = on ? l.days.filter(x => x !== d) : [...l.days, d].sort() }, 'laundry.day')}>${esc(dayShort(d))}</button>` }
  const tell = (k, title) => `<button class="h m44 s16 w4" role="switch" aria-checked="${tells[k]}" ${tap(() => { tells[k] = !tells[k] }, 'laundry.tell.' + k)}><span class="grow">${esc(title)}</span><span class="toggle ${tells[k] ? 'on' : ''}"></span></button>`
  const options = () => menu([{ t: L('%@ looks after this from now on', store.partner), icon: 'person.2', id: 'laundry.handover', on: () => { l.owner = store.partner; for (const x of l.steps) x.by = null } }])
  return navBar({ back, end: mine ? iconButton('ellipsis', L('Laundry options'), options, { id: 'laundry.options' }) : '' }) + scroll(key, `<div class="page edge v g24"><div class="v g8"><h1 class="t-page">${T('Laundry')}</h1><p class="s16 w4 muted">${mine ? T('This is yours. %@ is reminded of the parts where help is welcome.', store.partner) : T('%@ looks after this. You’re reminded when a hand is useful.', l.owner)}</p></div>
    ${laundryStatus(store, l)}
    <div class="v">${heading(L('This load'))}${each(l.steps, step)}</div>
    <div class="v g12">${heading(L('Laundry days'))}<div class="day-row">${each(WEEK, day)}</div>${when(!mine, () => `<p class="detail">${T('%@ chooses the days.', l.owner)}</p>`)}</div>
    ${when(!mine, () => `<div class="v g8">${heading(L('Remind me'))}<div class="panel v g4">${tell('day', L('In the morning of a laundry day'))}${tell('ready', L('When the machine is done'))}${tell('fold', L('When it’s dry and can be folded'))}</div><p class="detail">${T('Only you get these. If %@ has already done it, nothing comes.', l.owner)}</p></div>`)}</div>`)
}
