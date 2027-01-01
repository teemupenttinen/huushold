// The laundry: UI/LaundryViews.
'use strict'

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
