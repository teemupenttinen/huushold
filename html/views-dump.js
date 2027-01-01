// Emptying your head: UI/DumpView.
'use strict'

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
    if (i.kind === 'message') { const [to, text] = i.title.split(': '); store.board.letters.unshift(newMessage(store.me, { to, about: '', ideas: [{ who: store.me, text }] })) }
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
