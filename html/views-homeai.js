// The home’s AI: UI/HomeAIViews.
'use strict'

// MARK: The home's AI: Claude on a computer at home, OpenAI as the spare (also a draft)
// An iPhone can't run Claude Code, so the computer answers. It's paired once with the home, not with each phone, and the kitchen display can carry questions to it from elsewhere.

const sampleBrain = (store, more) => { store.brain = { paired: true, place: 'home', relay: true, spare: true, ...more } }
const brainLink = store => when(store.brain, () => linkRow(D('The home’s AI', 'Kodin tekoäly'), 'desktopcomputer', () => store.path.push({ name: 'brain' }), 'brain.open'))
/// Who answers now: the computer directly, through the kitchen display, OpenAI, or only the phone itself.
function whoAnswers({ paired, place, relay, spare }) {
  if (paired && place === 'home') return { who: 'claude', title: D('Claude at home answers', 'Claude vastaa kotoa'), text: D('Straight from the computer, over the home’s Wi-Fi.', 'Suoraan tietokoneelta kodin wifin kautta.'), via: D('Claude at home', 'Claude kotoa') }
  if (paired && place === 'away' && relay) return { who: 'claude', title: D('Claude at home answers', 'Claude vastaa kotoa'), text: D('The kitchen display carries the question. It takes a little longer.', 'Keittiönäyttö välittää kysymyksen. Vastaus kestää vähän kauemmin.'), via: D('Claude at home, through the kitchen display', 'Claude kotoa keittiönäytön kautta') }
  const why = !paired ? D('No computer has been paired.', 'Tietokonetta ei ole paritettu.') : place === 'asleep' ? D('The computer is asleep.', 'Tietokone nukkuu.') : D('You’re away from home.', 'Et ole kotona.')
  return spare ? { who: 'openai', title: D('OpenAI answers', 'OpenAI vastaa'), text: why, via: !paired ? 'OpenAI' : place === 'asleep' ? D('OpenAI, because the computer was asleep', 'OpenAI, koska tietokone nukkui') : D('OpenAI, because you weren’t home', 'OpenAI, koska et ollut kotona') }
    : { who: 'phone', title: D('Only simple answers now', 'Nyt vain yksinkertaisia vastauksia'), text: `${why} ${D('This iPhone answers by itself.', 'Tämä iPhone vastaa itse.')}`, via: L('On this iPhone') }
}
const answeredBy = (store, line) => when(store.brain && line.via, () => `<span class="detail">${esc(line.via)}</span>`)
function tryBrain(app) {
  const { store } = app, asked = newLine(store.me, D('What’s on tomorrow?', 'Mitä huomenna on?')), now = whoAnswers(store.brain)
  store.board.messages.push(asked, newLine('Huushold', D('Ella has library day at 9:00. Pack the library books tonight.', 'Ellalla on kirjastopäivä klo 9.00. Pakkaa kirjaston kirjat jo illalla.'), { assistant: true, via: now.via, replyTo: asked.id }))
  store.path = []; store.tab = 'ask'
}

PAGES.brain = (route, { back, key }) => {
  const { store } = A, app = A, { brain: b } = store, now = whoAnswers(b), look = { claude: 'desktopcomputer', openai: 'bubble.left', phone: 'iphone' }
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><h1 class="t-page">${X('The home’s AI', 'Kodin tekoäly')}</h1>
    <div class="panel v g16"><div class="h g14 top"><span class="w22 brief-ic">${icon(look[now.who], 21)}</span><span class="v g3 grow"><span class="d20">${esc(now.title)}</span><span class="s15 w4 muted">${esc(now.text)}</span></span></div><div>${little(D('Try a question', 'Kokeile kysymystä'), () => tryBrain(app), { dark: true, id: 'brain.try' })}</div></div>
    ${when(b.paired, () => `<div class="v g8"><span class="detail">${X('Draft: where are you?', 'Vedos: missä olet?')}</span>${segments([['home', D('At home', 'Kotona')], ['asleep', D('PC asleep', 'Kone nukkuu')], ['away', D('Away', 'Muualla')]], b.place, v => { b.place = v }, 'brain.place')}</div>`)}
    ${b.paired ? cells([cellToggle(D('Through the kitchen display', 'Keittiönäytön kautta'), b.relay, v => { b.relay = v }, { ic: 'house', id: 'brain.relay' })], { head: D('When you’re away', 'Kun olette muualla'), foot: D('The display is always on at home, so it can pass your question to the computer and the answer back.', 'Näyttö on aina päällä kotona, joten se voi viedä kysymyksen tietokoneelle ja tuoda vastauksen.') })
      : `<div class="v g12"><p class="s16 w4 muted">${X('Claude can answer from a computer at home. Pair it once, and both of your phones and the kitchen display can use it.', 'Claude voi vastata kotona olevalta tietokoneelta. Parita se kerran, niin molempien puhelimet ja keittiönäyttö voivat käyttää sitä.')}</p>${primary(D('Pair a computer', 'Parita tietokone'), () => app.present('pair'), { ic: 'desktopcomputer', id: 'brain.pair' })}</div>`}
    ${cells([cellToggle(D('OpenAI as the spare', 'OpenAI varalla'), b.spare, v => { if (v) app.present('spare'); else b.spare = false }, { ic: 'bubble.left', id: 'brain.spare' })], { head: D('When Claude can’t be reached', 'Kun Claudeen ei saa yhteyttä'), foot: b.spare ? D('OpenAI then sees the question and what it needs from your home. Each answer says who gave it.', 'Silloin OpenAI näkee kysymyksen ja siihen tarvittavat kodin tiedot. Vastauksessa lukee aina, kumpi vastasi.') : D('Nothing is sent to OpenAI.', 'OpenAI:lle ei lähetetä mitään.') })}
    ${when(b.paired, () => cells([cell(`<span class="w22">${icon('desktopcomputer', 17)}</span><span class="v g3 grow"><span>${X('Computer at home', 'Kodin tietokone')}</span><span class="detail">${b.place === 'asleep' ? X('Asleep', 'Nukkuu') : X('Awake', 'Hereillä')}</span></span>`), cellButton(D('Unpair', 'Poista paritus'), () => { b.paired = false; b.place = 'home' }, { id: 'brain.unpair', color: 'red' })], { head: D('Paired with this home', 'Paritettu tähän kotiin'), foot: D('Only the devices of this home can use it. The computer has to be on and awake.', 'Vain tämän kodin laitteet voivat käyttää sitä. Tietokoneen pitää olla päällä ja hereillä.') }))}</div>`)
}
/// A made-up code to look at, not one that can be read.
const pairCode = () => { const n = 17, eye = (x, y) => `<path d="M${x} ${y}h5v5h-5zM${x + 1} ${y + 1}v3h3v-3z" fill-rule="evenodd"/><path d="M${x + 2} ${y + 2}h1v1h-1z"/>`, inEye = (x, y) => (x < 6 && y < 6) || (x > 10 && y < 6) || (x < 6 && y > 10); let dots = ''; for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (!inEye(x, y) && (x * 7 + y * 13 + x * y * 3) % 5 < 2) dots += `M${x} ${y}h1v1h-1z`; return `<svg viewBox="0 0 17 17" aria-hidden="true"><path d="${dots}"/>${eye(0, 0)}${eye(12, 0)}${eye(0, 12)}</svg>` }
SHEETS.pair = { view: (props, sheet) => {
  const app = A, { brain: b } = A.store, s = A.state(sheet.id, { found: props.found ?? false })
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(s.found ? D('Found it', 'Tietokone löytyi') : D('Pair a computer', 'Parita tietokone'))}
    ${s.found ? `<div class="panel h g14">${icon('desktopcomputer', 24, 'violet')}<span class="v g3 grow"><span class="s17">${X('Computer at home', 'Kodin tietokone')}</span><span class="detail">${X('Claude is ready', 'Claude on valmiina')}</span></span></div><p class="s16 w4 muted">${X('It will be paired with the whole home. The other phone and the kitchen display don’t have to do anything.', 'Se paritetaan koko kotiin. Toisen puhelimen ja keittiönäytön ei tarvitse tehdä mitään.')}</p>${primary(D('Pair with our home', 'Parita kotiimme'), () => { b.paired = true; b.place = 'home'; app.dismiss() }, { ic: 'checkmark', id: 'pair.done' })}`
      : `<p class="s16 w4 muted">${X('Start Huushold’s bridge on the computer. It shows a code. Point the camera at it.', 'Käynnistä tietokoneella Huusholdin silta. Se näyttää koodin. Osoita koodia kameralla.')}</p><button class="pair-view" aria-label="${X('Draft: scan the code', 'Vedos: lue koodi')}" ${tap(() => { s.found = true }, 'pair.scan')}>${pairCode()}</button><p class="detail center">${X('Draft: tap the code to scan it', 'Vedos: lue koodi napauttamalla sitä')}</p>`}</div>`)
} }
SHEETS.spare = { view: (props, sheet) => {
  const app = A, { brain: b } = A.store
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(D('OpenAI as the spare?', 'OpenAI varalle?'))}<p class="s17 w4">${X('When Claude at home can’t be reached, your question and the tasks, notes and dates it needs go to OpenAI.', 'Kun kodin Claudeen ei saa yhteyttä, kysymys ja siihen tarvittavat tehtävät, muistiot ja päivät menevät OpenAI:lle.')}</p><p class="s16 w4 muted">${X('It uses your own OpenAI key or ChatGPT account. You can turn this off at any time.', 'Käytössä on oma OpenAI-avaimesi tai ChatGPT-tilisi. Voit ottaa tämän pois milloin vain.')}</p><div class="v g6">${primary(D('Allow', 'Salli'), () => { b.spare = true; app.dismiss() }, { id: 'spare.allow' })}<button class="s16 muted m44 center" ${tap(() => app.dismiss(), 'spare.no')}>${X('Not now', 'Ei nyt')}</button></div></div>`)
} }
