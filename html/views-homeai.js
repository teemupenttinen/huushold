// The home’s AI: UI/HomeAIViews, Core/HomeAI and what Ask/HomeClaude knows. Claude on a computer at home is paired once with the
// whole home (store.board.setup.bridge), and OpenAI may stand in for it on a phone that allows it (prefs.spare).
'use strict'

const sampleBridge = () => ({ name: 'mac-mini', address: 'http://mac-mini.local:8787/v1', token: 'ABCDEFGHJKMNPQRS', added: now() })
/// Pairs a computer. `reach` is how it answers: awake, silent, away or refused. The app finds that out by asking it.
function sampleBrain(store, { paired = true, reach = 'awake', ...prefs } = {}) {
  store.board.setup = { detailsToAI: false, display: null, ...store.board.setup, bridge: paired ? sampleBridge() : null }
  Object.assign(store, { reach }); Object.assign(store.prefs, prefs)
}
const brainLink = store => linkRow(L('The home’s AI'), 'desktopcomputer', () => store.path.push({ name: 'homeai' }), 'homeai.open')
const bridgeName = bridge => bridge.name.trim() || L('Computer at home')

/// Who answers a question now, and why it isn't Claude at home: HomeAnswer.
function homeAnswer({ paired, usesHome, reach, spare, own }) {
  const reason = !paired ? 'unpaired' : !usesHome ? 'chosen' : reach
  const why = { unpaired: L('No computer has been paired.'), chosen: L('You chose this in Ask.'), silent: L('The computer doesn’t answer. It may be asleep, or you’re on another Wi-Fi.'), away: L('You’re not on the home’s Wi-Fi.'), refused: L('The computer has a new code. Pair it again.') }[reason]
  if (!why) return { who: 'home', icon: 'desktopcomputer', title: L('Claude at home answers'), text: L('Straight from the computer, over the home’s Wi-Fi.'), via: L('Claude at home') }
  if (paired && usesHome ? spare : own) return { who: 'openai', icon: 'bubble.left', title: L('OpenAI answers'), text: why, via: { silent: L('OpenAI, because the computer didn’t answer'), away: L('OpenAI, because you weren’t on the home’s Wi-Fi'), refused: L('OpenAI, because the computer needs pairing again') }[reason] ?? 'OpenAI' }
  return { who: 'phone', icon: 'iphone', title: L('Only simple answers now'), text: `${why} ${L('This iPhone answers by itself.')}`, via: L('On this iPhone') }
}
/// With a computer at home it isn't always the same one who answers, so each answer says it.
const answeredBy = (store, line) => when(store.board.setup?.bridge && line.via, () => `<span class="detail" data-id="reply.via">${esc(line.via)}</span>`)

PAGES.homeai = (route, { back, key }) => {
  const { store } = A, app = A, { prefs } = store, bridge = store.board.setup?.bridge, looking = bridge && prefs.home && !store.reach, connected = !!AI.keyOf(store).value
  const answer = looking ? { icon: 'desktopcomputer', title: L('Looking for the computer…'), text: '' } : homeAnswer({ paired: !!bridge, usesHome: prefs.home, reach: store.reach, spare: prefs.spare && connected, own: prefs.source === 'mock' || (prefs.source === 'key' && connected) })
  const ask = () => { const draft = store.draft('general'); if (!draft.text.trim() && !draft.images.length) draft.text = L('What’s on tomorrow?'); store.path = []; store.tab = 'ask' }
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><h1 class="t-page">${T('The home’s AI')}</h1>
    <div class="panel v g16"><div class="h g14 top"><span class="w22 brief-ic">${icon(answer.icon, 21)}</span><span class="v g3 grow"><span class="d20">${esc(answer.title)}</span>${when(answer.text, () => `<span class="s15 w4 muted">${esc(answer.text)}</span>`)}</span></div><div class="h g10">${little(L('Try a question'), ask, { dark: true, id: 'homeai.try' })}${when(bridge && !prefs.home, () => little(L('Use Claude at home'), () => { prefs.home = true }, { id: 'homeai.use' }))}</div></div>
    ${bridge ? cells([cellToggle(L('OpenAI as the spare'), prefs.spare, on => { if (on) app.present('spare'); else prefs.spare = false }, { ic: 'bubble.left', id: 'homeai.spare' }), prefs.spare && !connected && cellButton(L('Add an OpenAI API key'), () => app.present('key'), { id: 'homeai.key', color: 'violet' })], { head: L('When Claude can’t be reached'), foot: !prefs.spare ? L('Nothing is sent to OpenAI from this iPhone when the computer is asleep.') : connected ? L('OpenAI then sees the question and what it needs from your home. Each answer says who gave it.') : L('It needs your own OpenAI key or ChatGPT account.') })
      + cells([cell(`<span class="w22">${icon('desktopcomputer', 17)}</span><span class="v g3 grow"><span>${esc(bridgeName(bridge))}</span><span class="detail">${{ awake: T('Awake'), refused: T('Has a new code') }[store.reach] ?? (looking ? T('Looking for the computer…') : T('Doesn’t answer'))}</span></span>`), store.reach === 'refused' && cellButton(L('Pair again'), () => app.present('pair'), { id: 'homeai.again', color: 'violet' }), cellButton(L('Unpair'), () => confirmBox(L('Unpair the computer?'), L('Unpair'), () => { store.board.setup.bridge = null }, L('Claude at home then stops answering on both of your phones.')), { id: 'homeai.unpair', color: 'red' })], { head: L('Paired with this home'), foot: L('Only the devices of this home can use it. The computer has to be on and awake, and your phone on the home’s Wi-Fi.') })
      : `<div class="v g12"><p class="s16 w4 muted">${T('Claude can answer from a computer at home. Pair it once, and both of your phones can use it.')}</p>${primary(L('Pair a computer'), () => app.present('pair'), { ic: 'desktopcomputer', id: 'homeai.pair' })}</div>`}</div>`)
}

/// A made-up code to look at in place of the camera's picture, not one that can be read.
const pairCode = () => { const n = 17, eye = (x, y) => `<path d="M${x} ${y}h5v5h-5zM${x + 1} ${y + 1}v3h3v-3z" fill-rule="evenodd"/><path d="M${x + 2} ${y + 2}h1v1h-1z"/>`, inEye = (x, y) => (x < 6 && y < 6) || (x > 10 && y < 6) || (x < 6 && y > 10); let dots = ''; for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (!inEye(x, y) && (x * 7 + y * 13 + x * y * 3) % 5 < 2) dots += `M${x} ${y}h1v1h-1z`; return `<svg viewBox="0 0 17 17" aria-hidden="true"><path d="${dots}"/>${eye(0, 0)}${eye(12, 0)}${eye(0, 12)}</svg>` }
/// The address and code as typed, in the same places as HomeSetup.Bridge(pairing:) accepts them, or null.
function pairing(text) {
  const link = /^huushold:\/\/pair\?(.*)$/i.exec(text.trim()), from = link && new URLSearchParams(link[1]), [place = '', ...rest] = link ? [from.get('address') ?? '', from.get('token') ?? ''] : text.trim().split(/\s+/)
  const [, host, port] = /^(?:http:\/\/)?([a-z0-9._-]+)(?::(\d+))?(?:\/(?:v1\/?)?)?$/i.exec(place) ?? [], token = rest.join('').toUpperCase().replaceAll('-', '').replaceAll('O', '0').replace(/[IL]/g, '1')
  const local = /^(localhost|([a-z0-9_-]+\.)+local|10(\.\d{1,3}){3}|127(\.\d{1,3}){3}|192\.168(\.\d{1,3}){2}|169\.254(\.\d{1,3}){2}|172\.(1[6-9]|2\d|3[01])(\.\d{1,3}){2})$/i
  return host && local.test(host) && /^[0-9A-HJKMNP-TV-Z]{16,64}$/.test(token) ? { ...sampleBridge(), name: from?.get('name') ?? '', address: `http://${host.toLowerCase()}:${port ?? 8787}/v1`, token } : null
}
SHEETS.pair = { view: (props, sheet) => {
  const app = A, { store } = A, s = A.state(sheet.id, { found: null, trying: false, typed: '', problem: null, ...props })
  const look = bridge => { s.problem = null; s.trying = true; setTimeout(() => app.run(() => { s.trying = false; s.found = bridge }), 900) }
  const read = () => { const bridge = pairing(s.typed); if (bridge) look(bridge); else s.problem = L('That isn’t a code from Huushold’s bridge on a computer in this home.') }
  const pair = () => { store.board.setup = { detailsToAI: false, display: null, ...store.board.setup, bridge: s.found }; store.reach = 'awake'; store.prefs.home = true; app.dismiss() }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(s.found ? L('Found it') : L('Pair a computer'))}
    ${s.found ? `<div class="panel h g14">${icon('desktopcomputer', 24, 'violet')}<span class="v g3 grow"><span class="s17">${esc(bridgeName(s.found))}</span><span class="detail">${T('Claude is ready')}</span></span></div><p class="s16 w4 muted">${T('It will be paired with the whole home. The other phone doesn’t have to do anything.')}</p>${primary(L('Pair with our home'), pair, { ic: 'checkmark', id: 'pair.done' })}`
      : `<p class="s16 w4 muted">${T('Start Huushold’s bridge on the computer. It shows a code. Point the camera at it.')}</p>${s.trying ? `<div class="h g10 s15 w4 muted" style="justify-content:center;min-height:240px">${spinner}${T('Looking for the computer…')}</div>` : `<button class="pair-view" aria-label="${T('Camera for the code')}" ${tap(() => look(sampleBridge()), 'pair.scan')}>${pairCode()}</button>`}${when(s.problem, () => `<div class="v g10"><p class="s14 w4 red">${esc(s.problem)}</p><div>${little(L('Try again'), () => s.typed.trim() ? read() : look(sampleBridge()), { id: 'pair.retry' })}</div></div>`)}
      <div class="v g10"><span class="detail">${T('Or type the line under the code, or paste the link.')}</span><div class="cells">${cellField({ k: 'pair.typed', id: 'pair.typed', value: s.typed, hint: 'mac-mini.local ABCD-EFGH-JKMN-PQRS', on: v => { s.typed = v }, enter: read })}</div><div>${little(L('Find the computer'), read, { id: 'pair.find', off: !s.typed.trim() || s.trying })}</div></div>`}</div>`)
} }
SHEETS.spare = { view: (props, sheet) => {
  const app = A, { prefs } = A.store
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(L('OpenAI as the spare?'))}<p class="s17 w4">${T('When Claude at home can’t be reached, your question and the tasks, notes and dates it needs go to OpenAI.')}</p><p class="s16 w4 muted">${T('It uses your own OpenAI key or ChatGPT account. You can turn this off at any time.')}</p><div class="v g6">${primary(L('Allow'), () => { prefs.spare = true; app.dismiss() }, { id: 'spare.allow' })}<button class="s16 muted m44 center" ${tap(() => app.dismiss(), 'spare.no')}>${T('Not now')}</button></div></div>`)
} }
