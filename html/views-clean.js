// Cleaning: the plan, with what and how, cleaners and surfaces, and the lock screen’s reminders. UI/CleaningViews, the rhythm in UI/HouseholdEditors,
// and Core/RoutineRhythm, ReadyRoutines, Cleaners, GuideChanges and RoutineNotices.
'use strict'

// MARK: When a routine comes round (Core/RoutineRhythm.swift)
// A routine can have weekdays instead of a number of days, and a time when whoever's turn it is gets a reminder. `remind` is minutes from midnight.

const WEEK = [0, 1, 2, 3, 4, 5, 6], weekdayOf = date => (date.getDay() + 6) % 7
const dayShort = day => upper(fmt(new Date(2026, 0, 5 + day), 'narrow'))
const clockText = minutes => fmt(at(now(), Math.floor(minutes / 60), minutes % 60), 'time')
const isDaily = r => r.days?.length ? r.days.length === 7 : r.interval === 1
const countsFrom = r => [r.lastDone, r.started].filter(Boolean).sort((a, b) => b - a)[0]
/// The day it's next due, or the day it has been due since. A missed one waits and isn't counted twice.
function nextDueDay(r) {
  const today = startOf(now()), from = countsFrom(r), on = date => r.days.includes(weekdayOf(date))
  if (!r.days?.length) return from ? addDays(startOf(from), r.interval) : today
  const latest = WEEK.map(n => addDays(today, -n)).find(on)
  return !from || from < latest ? latest : WEEK.map(n => addDays(today, n + 1)).find(on)
}
const dueOnDays = r => nextDueDay(r) <= startOf(now())
const daysText = r => isDaily(r) ? L('Daily') : r.days?.length ? r.days.map(dayShort).join(', ') : L('Every %lld days', r.interval)
const rhythmText = r => r.remind == null ? daysText(r) : L('%@ at %@', daysText(r), clockText(r.remind))
/// A new one counts from today, so it isn't due at once. With weekdays it counts from the day before, so one added on its own day is for today too.
const beginRoutine = r => { r.started = r.days?.length ? addDays(now(), -1) : now(); return r }
/// The routines as a week. CleaningPlan in the app.
function cleaningPlan(routines) {
  const weekly = routines.filter(r => !isDaily(r) && r.days?.length)
  return {
    daily: routines.filter(isDaily), weekly, rest: routines.filter(r => !isDaily(r) && !r.days?.length).sort((a, b) => a.paused - b.paused || nextDueDay(a) - nextDueDay(b) || a.title.localeCompare(b.title, LANG)),
    minutes: weekly.filter(r => !r.paused).reduce((sum, r) => sum + r.minutes * r.days.length, 0),
  }
}

/// RhythmFields in the routine's editor.
function rhythmFields(r, step, toggle) {
  const byDay = !!r.days?.length, note = key => `<p class="detail">${T(key)}</p>`
  return `${segments([[true, L('On weekdays')], [false, L('Every so many days')]], byDay, v => { r.days = v ? [weekdayOf(now())] : []; if (v) r.refill = false }, 'routine.rhythm')}
    ${byDay ? `<div class="day-row">${each(WEEK, d => { const on = r.days.includes(d); return `<button class="${on ? 'on' : ''}" aria-pressed="${on}" aria-label="${esc(dayName(d))}" ${tap(() => { const next = on ? r.days.filter(x => x !== d) : [...r.days, d].sort(); if (next.length) r.days = next }, 'routine.day')}>${esc(dayShort(d))}</button>` })}</div>`
      : `<div class="v g10">${step(r.interval === 1 ? L('Every day') : L('Every %lld days', r.interval), r.interval, v => { r.interval = v }, 1, 1, 365)}${note('Counted from when it was last ticked. Good for things that run out.')}</div>${toggle(L('Something that runs out'), 'refill')}`}
    <div class="v g10"><button class="h" style="min-height:40px" role="switch" aria-checked="${r.remind != null}" ${tap(() => { r.remind = r.remind == null ? 1200 : null }, 'routine.remind')}><span class="grow">${T('Send a reminder')}</span><span class="toggle ${r.remind != null ? 'on' : ''}"></span></button>
    ${when(r.remind != null, () => step(L('At %@', clockText(r.remind)), r.remind, v => { r.remind = v }, 15, 300, 1425) + note('The reminder goes to whoever’s turn it is, from Huushold.') + when(r.refill, note('The reminder can then be answered “Still some left”, or the thing added to the groceries.')))}</div>`
}

// MARK: Chores the app knows (Core/ReadyRoutines.swift)
// `words`: a name fits when it has a word starting with one from every group. A space at the end means the whole word.

const guideStep = (title, how = '', quick = false) => ({ id: uid(), title, how, quick })
const guideOf = (take, steps, kid = '') => ({ take, steps: steps.map(s => guideStep(...s)), kid, own: '' })
const READY = () => [
  { id: 'freshener', title: L('Change the toilet freshener'), room: L('Bathroom'), minutes: 5, interval: 28, remind: 1080, refill: true, words: [['freshener', 'raikast', 'wc raikast']], guide: guideOf([L('New freshener')], [
    [L('Take the old one out'), L('Straight into the bin.'), true],
    [L('Put the new one in'), L('Write it on the groceries if it was the last one.'), true],
  ], '') },
  { id: 'filter', title: L('Clean the dishwasher filter'), room: L('Kitchen'), minutes: 5, interval: 14, words: [['dishwasher', 'tiskikone', 'astianpesukone'], ['filter', 'suodat']], guide: guideOf([L('Dish soap'), L('Soft brush')], [
    [L('Lift the filter out'), L('From the bottom of the machine. It usually turns open.'), true],
    [L('Wash it'), L('Warm water, a drop of dish soap and the brush.'), true],
    [L('Put it back tight'), L('A loose filter lets crumbs into the pump.'), true],
  ], '') },
  { id: 'fridge', title: L('Go through the fridge'), room: L('Kitchen'), minutes: 10, days: [3], words: [['fridge', 'refrigerator', 'jääkaap']], guide: guideOf([L('Bin bag'), L('Cloth'), L('Dish soap')], [
    [L('Out with what has gone off'), L('Leftovers first. Rinse the jars for recycling.'), true],
    [L('What should be eaten first, to the front'), L('What’s opened or soon out of date, where you both see it.'), true],
    [L('Wipe the shelf'), L('A drop of dish soap in warm water, then dry.')],
    [L('Missing things to the groceries'), L('Before the next trip to the shop.'), true],
  ], L('Count the eggs and the yoghurts.')) },
  { id: 'sheets', title: L('Change the sheets'), room: L('Bedroom'), minutes: 10, interval: 14, alternating: true, words: [['sheets', 'bed linen', 'lakan']], guide: guideOf([L('Clean sheets')], [
    [L('Strip the bed'), L('Straight into the washing machine.'), true],
    [L('Put on the clean ones'), L('Sheet first, then pillows and duvets.'), true],
  ], L('Put the pillows in place.')) },
  { id: 'shower', title: L('Shower glass and drain'), room: L('Bathroom'), minutes: 15, interval: 28, words: [['shower', 'suihku']], guide: guideOf([L('Bathroom cleaner'), L('Squeegee'), L('Gloves')], [
    [L('Open the door'), L('So the air moves.'), true],
    [L('Glass and tiles'), L('Bathroom cleaner on limescale. Not on marble.'), true],
    [L('Rinse and dry'), L('Lots of water, then the squeegee.'), true],
    [L('Drain'), L('Lift out the hair.')],
  ], '') },
  { id: 'round', title: L('Evening round'), room: L('Whole home'), minutes: 15, days: [0, 1, 2, 3, 4, 5, 6], words: [['evening round', 'daily round', 'iltakierro', 'päivän kierro']], guide: guideOf([], [
    [L('Kitchen tops and table'), L('A damp cloth and a drop of dish soap.'), true],
    [L('Crumbs under the table'), L('Brush and dustpan.'), true],
    [L('Bathroom sink'), L('One wipe.')],
    [L('Shower glass dry'), L('With the squeegee.')],
    [L('Toys and shoes'), L('Into their boxes and rack.'), true],
  ], L('Put the toys in their boxes, racing the timer.')) },
  { id: 'doors', title: L('Cabinet doors'), room: L('Kitchen'), minutes: 20, interval: 28, words: [['cabinet door', 'cupboard door', 'kaapinov', 'kaapin ov']], guide: guideOf([L('Dish soap'), L('2 cloths')], [
    [L('Around the handles'), L('A drop of dish soap in warm water. The grease is mostly here.'), true],
    [L('The whole doors'), L('A damp cloth, from the top down.')],
    [L('Wipe dry'), L('So the edges don’t swell.'), true],
  ], '') },
  { id: 'hob', title: L('Hob, hood and nearest cabinets'), room: L('Kitchen'), minutes: 15, days: [1], words: [['hob ', 'stove', 'cooker', 'extractor', 'liesi', 'lieden', 'liede', 'tuulet', 'liesituulet']], guide: guideOf([L('Dish soap'), L('2 cloths')], [
    [L('Let the hob cool'), L('Then a damp cloth and a drop of dish soap.'), true],
    [L('The hood from below'), L('The same water. Wash the grease filter when it feels sticky.')],
    [L('Cabinets next to the hob'), L('Wipe the splashes and dry.'), true],
  ], '') },
  { id: 'kids', title: L('Dust and tidy'), room: L('Children’s room'), minutes: 15, days: [2], words: [['tidy', 'toys', 'lelu', 'tavarat', 'järjestä'], ['dust', 'pöly', 'room', 'huone']], guide: guideOf([L('Damp cloth'), L('A box for what’s left over')], [
    [L('Floor clear'), L('Toys into their boxes, the rest into one.'), true],
    [L('Shelves and windowsill'), L('A damp cloth is enough.'), true],
    [L('What’s too small'), L('Put them aside when you notice them.')],
  ], L('Put the toys in their boxes.')) },
  { id: 'dust', title: L('Dust the surfaces'), room: L('Living room'), minutes: 15, days: [0], words: [['dust ', 'dusting', 'pölyt', 'pölyj']], guide: guideOf([L('Damp cloth'), L('Dry cloth')], [
    [L('From the top down'), L('Shelves first, low tables last.'), true],
    [L('Screens'), L('Only the dry cloth, no cleaner.'), true],
    [L('Lamps and windowsills'), L('Lamps only when they’re off and cool.')],
  ], L('Dust the low shelves with a sock on the hand.')) },
  { id: 'floors', title: L('Vacuum and mop'), room: L('Whole home'), minutes: 60, days: [5], words: [['vacuum', 'mop ', 'mopping', 'floors', 'imuro', 'moppa', 'lattiat', 'lattioi']], guide: guideOf([L('Vacuum cleaner'), L('Mop'), L('Dish soap')], [
    [L('Things off the floor'), L('One box for everything is quickest.'), true],
    [L('Vacuum the rooms'), L('From the far end towards the door.'), true],
    [L('Mop the floors'), L('A damp mop and only a drop of dish soap. Less water on wood.')],
  ], L('Lift the small things off the floor.')) },
  { id: 'bathroom', title: L('Clean the bathroom'), room: L('Bathroom'), minutes: 15, days: [3], words: [['bathroom', 'toilet', 'wc ', 'kylpyhuone', 'kylppäri', 'vessa', 'pönt']], guide: guideOf([L('Dish soap'), L('Toilet cleaner'), L('2 cloths'), L('Toilet brush'), L('Mop')], [
    [L('Toilet, inside'), L('Toilet cleaner in. Leave it while you do the rest.'), true],
    [L('Sink and tap'), L('A drop of dish soap in warm water. Rinse and wipe dry.'), true],
    [L('Mirror'), L('A damp cloth, then a dry one.')],
    [L('Tiles and shower'), L('The same dish soap water. Rinse well, it gets slippery.')],
    [L('Finish the toilet'), L('Brush and flush. Wipe the outside with its own cloth.'), true],
    [L('Floor'), L('A damp mop, from the back towards the door.')],
  ], L('Take the towels to the laundry. Cleaners stay with the adults.')) },
  { id: 'counters', words: [['counter', 'worktop', 'kitchen top', 'tasot', 'tasoj', 'työtas']], guide: guideOf([L('Dish soap'), L('Cloth')], [
    [L('Clear the top'), L('Move things to one end.'), true],
    [L('Wipe'), L('A damp cloth and a drop of dish soap.'), true],
    [L('Behind things'), L('The kettle and the toaster too.')],
  ], L('Wipe the table.')) },
  { id: 'windows', words: [['window', 'ikkun']], guide: guideOf([L('Bucket'), L('Dish soap'), L('Squeegee'), L('Dry cloth')], [
    [L('One window at a time'), L('That’s already enough for a day.'), true],
    [L('Wash'), L('Lukewarm water and a few drops of dish soap.'), true],
    [L('Pull dry'), L('The squeegee from the top down, then the edges with the cloth.'), true],
  ], '') },
  { id: 'kettle', words: [['kettle', 'vedenkeit']], guide: guideOf([L('Citric acid')], [
    [L('Water and citric acid in'), L('As much as the package says.'), true],
    [L('Heat and leave it'), L('Until the limescale lets go.'), true],
    [L('Rinse well'), L('Boil clean water once before you make tea.'), true],
  ], '') },
]
const readyFits = (ready, title) => { const text = ' ' + title.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean).join(' ') + ' '; return ready.words.every(group => group.some(word => text.includes(' ' + word))) }
const readyFor = title => READY().find(x => readyFits(x, title))
/// Those the home doesn't have yet, in the order of the week, then the ones that come round less often.
function readyMissing(routines) {
  const known = READY(), there = routines.map(r => known.find(x => readyFits(x, r.title))?.id), rank = x => x.days ? (x.days.length === 7 ? 0 : 1 + x.days[0]) : 100 + (x.interval ?? 7)
  return known.filter(x => x.title && !there.includes(x.id)).sort((a, b) => rank(a) - rank(b))
}
const readyRoutine = ({ title, room, minutes, days = [], interval = 7, remind = null, refill = false, alternating = false, guide }, owner) => beginRoutine(newRoutine(title, room, owner, { minutes, days, interval, remind, refill, alternating, guide }))

// MARK: With what and how (RoutineGuideView)
// Opening a routine tells what to take out and what each surface is washed with, so nothing has to be worked out before starting.

/// Which sheet a routine opens.
const routineSheet = () => 'clean'
const guideBlank = g => !g || (!g.take.length && !g.steps.length && !g.kid)
const neverMix = () => `<p class="never h g10 top"><span class="fix" style="padding-top:2px">${icon('exclamationmark.triangle', 16)}</span><span>${T('Never mix chlorine with other cleaners, acids above all. It makes a poisonous gas.')}</span></p>`

SHEETS.clean = { view: ({ id }, sheet) => {
  const { store } = A, app = A, r = store.find('routine', id), g = r?.guide, s = A.state(sheet.id, { quick: false, done: [] })
  if (!r) return ''
  const quiet = (title, on, tapID) => `<button class="s15 muted m44" style="text-align:left" ${tap(on, tapID)}>${esc(title)}</button>`, write = () => app.present('guide', { id })
  const links = `<div class="v">${when(!guideBlank(g), () => quiet(L('Edit the instructions'), write, 'clean.write'))}${quiet(L('Edit the routine'), () => app.present('routine', { id }), 'clean.edit')}</div>`
  const finish = () => { if (!doneToday(r)) store.finishRoutine(r); A.dismiss() }, top = `<div class="v g4">${sheetTop(r.title)}<span class="s15 w4 muted">${esc(r.room)} · ${T('%lld min', r.minutes)}</span></div>`
  const doneButton = steps => {
    if (doneToday(r) || r.paused) return `<p class="s15 w4 muted">${r.paused ? T('Paused') : T('Done today')}</p>`
    const all = steps.every(x => s.done.includes(x.id))
    return primary(!steps.length ? L('It’s done') : all ? L('All done') : L('This is enough for today'), finish, { ic: 'checkmark', id: 'clean.done', plain: !all, off: steps.length && !s.done.length })
  }
  if (guideBlank(g)) {
    const ready = readyFor(r.title)
    return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${top}<div class="panel v g12"><p class="s16 w4">${T('No instructions yet. Write them once, and neither of you has to think about it again.')}</p>${when(ready, () => primary(L('Suggest instructions'), () => { r.guide = { ...ready.guide, own: g?.own ?? '' } }, { ic: 'sparkles', id: 'clean.suggest' }))}<div>${little(L('Write them yourself'), write, { id: 'clean.write' })}</div></div>${doneButton([])}${links}</div>`)
  }
  const steps = g.steps.filter(x => x.quick || !s.quick)
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${top}
    ${when(g.steps.some(x => x.quick) && g.steps.some(x => !x.quick), () => segments([[false, L('The whole clean')], [true, L('Only 5 minutes')]], s.quick, v => { s.quick = v }, 'clean.quick'))}
    ${when(g.take.length, () => `<div class="v g10"><h2 class="s15 w4 muted">${T('Take these')}</h2><div class="h wrap g8">${each(g.take, x => `<span class="take">${esc(x)}</span>`)}</div></div>`)}
    ${when(steps.length, () => `<div class="v">${each(steps, x => { const on = s.done.includes(x.id); return `<button class="clean-step ${on ? 'on' : ''}" aria-pressed="${on}" ${tap(() => { s.done = on ? s.done.filter(d => d !== x.id) : [...s.done, x.id] }, 'clean.step')}>${tickMark(on)}<span class="v g3 grow"><span class="s17">${esc(x.title)}</span>${when(x.how, `<span class="s15 w4 muted">${esc(x.how)}</span>`)}</span></button>` })}</div>`)}
    ${doneButton(steps)}
    ${when(g.kid, () => `<div class="panel h g12 top"><span class="w22 violet">${icon('heart', 17)}</span><span class="v g3"><span class="s16">${T('A child can help')}</span><span class="s15 w4 muted">${esc(g.kid)}</span></span></div>`)}
    <div class="v g10">${linkRow(L('Can I use this here?'), 'questionmark.circle', () => app.present('canuse'), 'clean.canuse')}${neverMix()}</div>
    <div class="v g8">${heading(L('Our own notes'))}${field({ k: 'clean.own', id: 'clean.own', multi: true, rows: 2, cls: 'list-field', value: g.own, hint: L('Such as where the cloths are'), on: v => { g.own = v } })}</div>${links}</div>`)
} }

/// Writing or changing how a routine is done. GuideEditor in the app.
SHEETS.guide = { view: ({ id }, sheet) => {
  const { store } = A, r = store.find('routine', id), g = r?.guide, s = A.state(sheet.id, { take: (g?.take ?? []).join('\n'), steps: g?.steps.length ? g.steps.map(x => ({ ...x })) : [guideStep('', '', true)], kid: g?.kid ?? '' })
  if (!r) return ''
  const label = key => `<h2 class="s15 w4 muted">${T(key)}</h2>`
  const save = () => {
    const next = { take: s.take.split('\n').map(x => x.trim()).filter(Boolean), steps: s.steps.filter(x => x.title.trim()).map(x => ({ ...x, title: x.title.trim(), how: x.how.trim() })), kid: s.kid.trim(), own: g?.own ?? '' }
    r.guide = guideBlank(next) && !next.own ? null : next
    A.dismiss()
  }
  const options = (x, i) => menu([i && { t: L('Move up'), icon: 'arrow.up', id: 'guide.up', on: () => { [s.steps[i - 1], s.steps[i]] = [s.steps[i], s.steps[i - 1]] } }, { t: L('Remove the step'), icon: 'trash', danger: true, id: 'guide.remove', on: () => { s.steps = s.steps.filter(y => y !== x) } }].filter(Boolean))
  const row = (x, i) => `<div class="list-field v g10"><div class="h">${field({ k: 'guide.title' + x.id, id: 'guide.title', multi: true, cls: 's17', value: x.title, hint: L('What to do'), on: v => { x.title = v } })}${iconButton('ellipsis', L('Step options'), () => options(x, i), { id: 'guide.options', color: 'muted' })}</div>${field({ k: 'guide.how' + x.id, id: 'guide.how', multi: true, cls: 's15', value: x.how, hint: L('With what and how'), on: v => { x.how = v } })}<button class="h" role="switch" aria-checked="${x.quick}" style="min-height:36px" ${tap(() => { x.quick = !x.quick }, 'guide.quick')}><span class="grow s15 w4 muted">${T('Also when there are only 5 minutes')}</span><span class="toggle ${x.quick ? 'on' : ''}"></span></button></div>`
  return libraryFrame(sheet.id, L('Instructions'), `<div class="v g8">${label('Take these')}${field({ k: 'guide.take', id: 'guide.take', multi: true, rows: 2, cls: 'list-field', value: s.take, hint: L('One thing per line'), on: v => { s.take = v } })}</div>
    <div class="v g10">${label('In this order')}${each(s.steps, row)}${addRow(L('Add a step'), () => { s.steps.push(guideStep('')) }, 'guide.add')}</div>
    <div class="v g8">${label('What a child can do')}${field({ k: 'guide.kid', id: 'guide.kid', multi: true, cls: 'list-field', value: s.kid, hint: L('Such as taking the towels to the laundry'), on: v => { s.kid = v } })}</div>`, L('Save the instructions'), save)
} }

// MARK: Cleaners and surfaces (CleanersView, Core/Cleaners.swift)

const PRODUCTS = () => ({
  dish: [L('Dish soap'), L('Such as Fairy. Takes off grease, not limescale.')],
  acid: [L('Bathroom cleaner'), L('Acidic. For limescale.')],
  toilet: [L('Toilet cleaner'), L('For the inside of the toilet only.')],
  soda: [L('Baking soda'), L('Scours gently.')],
})
const SURFACES = () => ({ tiles: L('Glazed tiles'), grout: L('Grout'), taps: L('Taps'), glass: L('Shower glass'), sink: L('Porcelain sink'), toilet: L('Toilet'), stone: L('Marble and limestone') })
/// yes, care or no, and why.
const CAN_USE = () => ({
  dish: { tiles: ['yes', L('A drop in warm water, then rinse')], grout: ['yes', L('Rinse well')], taps: ['yes', L('Wipe dry so no marks stay')], glass: ['yes', L('Only a drop, then wipe dry')], sink: ['yes', L('Rinse')], toilet: ['care', L('Fine outside. Toilet cleaner inside')], stone: ['care', L('Very mild, rinse well and dry')] },
  acid: { tiles: ['yes', L('Takes off limescale. Rinse well')], grout: ['care', L('Wet the grout first, rinse soon')], taps: ['care', L('A short while only, rinse at once')], glass: ['yes', L('Rinse and wipe dry')], sink: ['yes', L('Rinse well')], toilet: ['yes', L('Not together with other cleaners')], stone: ['no', L('Acid eats into the stone')] },
  toilet: { tiles: ['no', L('Made for the toilet only')], grout: ['no', L('Made for the toilet only')], taps: ['no', L('Made for the toilet only')], glass: ['no', L('Made for the toilet only')], sink: ['no', L('Made for the toilet only')], toilet: ['yes', L('Leave it in for as long as the label says')], stone: ['no', L('Can eat into the stone')] },
  soda: { tiles: ['care', L('Can scratch a shiny tile. Try a hidden spot')], grout: ['yes', L('With a brush and a little water')], taps: ['no', L('Can scratch the chrome')], glass: ['no', L('Can scratch the glass')], sink: ['care', L('Rub gently')], toilet: ['yes', L('With a brush')], stone: ['no', L('Can scratch the stone')] },
})
SHEETS.canuse = { view: (props, sheet) => {
  const s = A.state(sheet.id, { product: 'dish' }), products = PRODUCTS(), surfaces = SURFACES(), answers = CAN_USE()[s.product]
  const word = { yes: L('Fine'), care: L('With care'), no: L('Not here') }, mark = { yes: 'checkmark', care: 'exclamationmark.triangle', no: 'xmark' }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(L('Can I use this here?'))}
    <div class="h wrap g8">${each(Object.entries(products), ([key, [name]]) => `<button class="cap ${s.product === key ? 'on' : ''}" aria-pressed="${s.product === key}" ${tap(() => { s.product = key }, 'canuse.' + key)}>${esc(name)}</button>`)}</div><p class="s16 w4 muted">${esc(products[s.product][1])}</p>
    <div class="v">${each(Object.entries(surfaces), ([key, name]) => { const [verdict, why] = answers[key]; return `<div class="use-row"><span class="use ${verdict}">${icon(mark[verdict], 14, '', 2.6)}</span><span class="v g3 grow"><span class="s17">${esc(name)}</span><span class="s15 w4 muted">${esc(why)}</span></span><span class="s15 use-word ${verdict}">${esc(word[verdict])}</span></div>` })}</div>
    ${neverMix()}<p class="detail">${T('The label on the bottle and the surface’s own care instructions come first.')}</p></div>`)
} }
const canuseLink = () => linkRow(L('Cleaners and surfaces'), 'sparkles', () => A.present('canuse'), 'cleaners.open')

// MARK: The plan (CleaningPlanView)

const planLink = store => linkRow(L('Cleaning plan'), 'calendar', () => store.path.push({ name: 'plan' }), 'plan.open')

PAGES.plan = (route, { back, key }) => {
  const { store } = A, app = A, s = A.state('plan', { by: 'week', offering: false }), { routines } = store.board, today = weekdayOf(now()), plan = cleaningPlan(routines), ready = readyMissing(routines)
  const open = r => () => app.present('clean', { id: r.id }), row = (r, detail) => `<button class="row" ${tap(open(r), 'plan.routine')}>${rowText({ title: r.title, detail, owner: r.owner, done: r.paused })}</button>`
  const left = r => { const n = between(now(), nextDueDay(r)); return n <= 0 ? L('Today') : n === 1 ? L('Tomorrow') : L('in %lld days', n) }
  const detail = r => r.paused ? `${r.room} · ${L('Paused')}` : [r.room, L('%lld min', r.minutes), r.remind != null && clockText(r.remind)].filter(Boolean).join(' · ')
  const week = () => `${when(plan.daily.length, () => `<div class="panel v g10"><div class="h between"><span class="s17">${T('Every day, along the way')}</span><span class="s14 muted num">${T('%lld min', minutesOf(plan.daily))}</span></div>${each(plan.daily, r => { const steps = r.paused ? L('Paused') : (r.guide?.steps ?? []).map(x => x.title).join(' · '); return `<button class="v g3" style="min-height:36px;justify-content:center;text-align:left" ${tap(open(r), 'plan.round')}><span class="s16 w4">${esc(r.title)}</span>${when(steps, `<span class="s15 w4 muted">${esc(steps)}</span>`)}</button>` })}</div>`)}
    ${when(plan.weekly.length, () => `<div class="v g12"><div class="v">${each(WEEK, d => { const list = plan.weekly.filter(r => r.days.includes(d)); return `<div class="plan-day ${d === today ? 'today' : ''}"><span class="plan-name" aria-label="${esc(dayName(d))}">${esc(dayShort(d))}</span><div class="v grow">${list.length ? each(list, r => row(r, detail(r))) : `<span class="s16 w4 muted m44 h">${T('Free')}</span>`}</div></div>` })}</div>
    ${when(plan.minutes, () => `<p class="s15 w4 muted">${T('%lld minutes a week, besides the daily things.', plan.minutes)}</p>`)}</div>`)}
    ${when(plan.rest.length, () => `<div class="v">${heading(L('Every so many days'))}${each(plan.rest, r => row(r, r.paused ? L('Paused') : `${left(r)} · ${rhythmText(r)}`))}</div>`)}`
  const rooms = () => each([...new Set(routines.map(r => r.room))].sort((a, b) => a.localeCompare(b, LANG)), name => `<div class="v">${heading(name)}${each(routines.filter(r => r.room === name), r => row(r, `${r.paused ? L('Paused') : rhythmText(r)} · ${L('%lld min', r.minutes)}`))}</div>`)
  const offer = x => `<button class="row" ${tap(() => { s.offering = true; store.board.routines.push(readyRoutine(x, store.me)) }, 'plan.ready.add')}><span class="w22 muted">${icon('plus.circle', 19)}</span>${rowText({ title: x.title, detail: `${x.room} · ${daysText({ interval: 7, ...x })} · ${L('%lld min', x.minutes)}` })}</button>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g12"><h1 class="t-page">${T('Cleaning plan')}</h1>${routines.length ? segments([['week', L('By day')], ['rooms', L('By room')]], s.by, v => { s.by = v }, 'plan.by') : `<p class="s16 w4 muted">${T('Nothing here yet. Add what suits you with one tap, and change it as you like.')}</p>`}</div>${when(routines.length, () => s.by === 'week' ? week() : rooms())}
    <div class="v">${!routines.length || s.offering ? each(ready, offer) : when(ready.length, () => addRow(L('Add something ready-made'), () => { s.offering = true }, 'plan.ready'))}${addRow(L('Add a routine'), () => app.present('routine', { room: '' }), 'plan.add')}</div></div>`)
}

// MARK: The lock screen (Core/RoutineNotices.swift)
// Everything is reminded by Huushold, nothing by Apple's Reminders. The laundry's and the morning's are in Core/LaundryNotices and BriefingNotices.

/// What's bought when it runs out: “WC-raikastin” from “Vaihda WC-raikastin”.
const refillThing = title => upper(title.replace(/^(?:vaihda uusi|vaihda|osta|lisää|change the|change|replace the|replace|buy|refill the|refill) (?=\S)/i, ''))
function addToGroceries(store, thing) {
  const list = store.openLists.find(l => l.kind === 'groceries'), old = list && checksOf(list).find(i => listKey(i.title) === listKey(thing))
  if (old) old.checked = false; else if (list) list.items.push(newItem(thing)); else store.board.lists.unshift(newList(L('Groceries'), 'groceries', { pinned: true, items: [newItem(thing)] }))
}
function routineNotice(store, refill) {
  const r = store.board.routines.find(r => r.remind != null && !!r.refill === refill) ?? store.board.routines[0]
  if (!r) return null
  const steps = r.guide?.steps ?? [], days = r.lastDone ? between(r.lastDone, now()) : 0
  const work = !steps.length ? `${r.room} · ${L('%lld min', r.minutes)}` : r.minutes > 5 && steps.some(x => x.quick) && steps.some(x => !x.quick) ? L('%lld min, or only 5. Everything you need is listed.', r.minutes) : L('%lld min. Everything you need is listed.', r.minutes)
  const changed = days < 2 ? L('Is there still some left?') : days < 7 ? L('The last one was changed %lld days ago.', days) : days < 14 ? L('The last one was changed a week ago.') : L('The last one was changed %lld weeks ago.', Math.floor(days / 7))
  const finish = [L('It’s done'), () => store.finishRoutine(r)]
  return { time: r.remind ?? 1200, title: r.title, text: refill ? changed : work, acts: refill
    ? [finish, [L('Still some left'), () => { r.started = r.days?.length ? now() : addDays(startOf(now()), 7 - r.interval) }], [L('Add to groceries'), () => addToGroceries(store, refillThing(r.title))]]
    : [finish, [L('In an hour')], [L('Tomorrow')]] }
}
const NOTICES = {
  routine: store => routineNotice(store, false),
  refill: store => routineNotice(store, true),
  laundry: store => { const l = store.laundry ?? store.board.laundry, ready = l?.ready instanceof Date ? l.ready.getHours() * 60 + l.ready.getMinutes() : l?.ready ?? 690; return l && { time: ready, title: D('The laundry is done', 'Pyykit ovat valmiit'), text: D(`${l.owner} put the machine on. Could you hang it?`, `${l.owner} laittoi koneen päälle. Ehditkö ripustaa?`), acts: [[D('I’ll hang it', 'Minä ripustan'), () => takeStep(store, 'hang', store.me)], [D('In 30 min', '30 min päästä')], [D('Can’t now', 'En ehdi')]] } },
  morning: () => ({ time: 435, title: D('Good morning. One minute for the day?', 'Huomenta. Minuutti päivälle?'), text: D('Concert at 17:00, bring indoor shoes.', 'Konsertti klo 17.00, mukaan sisäkengät.'), acts: [[D('Read', 'Lue'), () => openBrief(A, 'morning')], [D('Listen', 'Kuuntele'), () => { openBrief(A, 'morning'); A.local.brief.playing = true }]] }),
}
/// A reminder on the lock screen. Tapping the alert opens what it's about.
SPECIAL.notice = () => {
  const { store } = A, app = A, s = A.state('notice', { kind: 'routine', did: '' }), n = NOTICES[s.kind](store)
  if (!n) return `<div class="wall"></div>${statusBar()}`
  return `<div class="wall" style="padding-top:104px;gap:4px"><span class="s18">${esc(upper(fmt(now(), 'full')))}</span><span style="font:600 104px/1.05 var(--system)">${esc(clockText(n.time))}</span>
    <div class="note-card"><button class="h g10" style="text-align:left" ${tap(() => { app.special = null }, 'notice.open')}><span class="display-mark" style="width:36px;height:36px;border-radius:9px">${icon('house', 19)}</span><span class="v grow"><span class="s16">${esc(n.title)}</span><span class="s15 w4">${esc(n.text)}</span></span></button>${s.did ? `<p class="s15 w4 h g8">${icon('checkmark', 14, '', 2.4)}${esc(s.did)}</p>` : `<div class="h g8">${each(n.acts, ([title, on]) => `<button ${tap(() => { s.did = title; on?.() }, 'notice.act')}>${esc(title)}</button>`)}</div>`}</div></div><div class="home-bar"></div>`
}

// MARK: Sample data for the canvas

function sampleGuides(store) {
  const bath = readyRoutine(readyFor(L('Clean the bathroom')), 'Mikko')
  Object.assign(bath, { days: [], started: null })
  store.board.routines.unshift(bath)
}
function samplePlan(store) {
  const ago = n => addDays(now(), -n), known = READY()
  const add = (id, owner, more) => { const r = Object.assign(readyRoutine(known.find(x => x.id === id), owner), { started: null, lastDone: ago(3), ...more }); store.board.routines.push(r); return r }
  const bath = store.board.routines[0]
  Object.assign(bath, { days: [3], remind: 1200 })
  store.board.routines = [bath]
  add('round', 'Mikko', { remind: 1110, lastDone: ago(1) })
  add('dust', 'Mikko', { remind: 1200 })
  add('hob', 'Mikko', { remind: 1200, lastDone: ago(2) })
  add('kids', 'Anna', { remind: 1200, lastDone: ago(1) })
  add('fridge', 'Anna', { lastDone: ago(7) })
  add('floors', 'Mikko', { remind: 600, lastDone: ago(5) })
  add('sheets', 'Anna', { lastDone: ago(11) })
  add('freshener', 'Mikko', { lastDone: ago(22) })
  add('filter', 'Mikko', { lastDone: ago(9) })
  add('shower', 'Mikko', { lastDone: ago(12) })
  add('doors', 'Anna', { lastDone: ago(19) })
}
