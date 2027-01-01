// The cleaning plan, with what and how to clean, and the lock screen’s reminders: UI/CleaningViews.
'use strict'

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
