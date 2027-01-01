// A DRAFT, not in the app yet: responsibilities ("Vastuut"), where one keeps theirs and the other sees early where a hand is useful.
// Everything open is always visible to both. “I’ll do it” only means that no help is needed.
// It shows only in the Draft views of screens.js, which set store.help. Its texts are here, not in the app's catalog, until it's approved.
'use strict'

const D = (en, fi) => LANG === 'fi' ? fi : en
const X = (en, fi) => esc(D(en, fi))

// MARK: Every idea in one list, to choose from (also a draft)
// Ticks stay in this browser, outside the sample household, so looking at a view doesn't lose them.

const IDEAS = () => [
  [D('Doing it together', 'Yhdessä tekeminen'), [
    ['help', D('You could help', 'Voisit auttaa'), D('The suggestions show early where a hand is useful, and why.', 'Ehdotukset näyttävät ajoissa, missä voi auttaa ja miksi.'), 'draft-home'],
    ['areas', D('Responsibilities', 'Vastuut'), D('Who looks after what, and what it includes.', 'Kumpi huolehtii mistäkin ja mitä siihen kuuluu.'), 'draft-areas'],
    ['open', D('Everything open', 'Kaikki keskeneräinen'), D('Both always see what each is doing.', 'Molemmat näkevät aina, mitä kumpikin tekee.'), 'draft-now-all'],
    ['weighs', D('What weighs this week', 'Mikä painaa tällä viikolla'), D('Mark a responsibility or a routine, and the other can take it.', 'Merkitse vastuu tai rutiini, niin toinen voi ottaa osan.'), 'draft-week'],
    ['messages', D('Messages together', 'Viestit yhdessä'), D('Ideas from both, one text, then send.', 'Molempien ideat, yhteinen teksti, sitten lähetys.'), 'draft-messages'],
  ]],
  [D('Cleaning', 'Siivous'), [
    ['plan', D('Cleaning plan', 'Siivousohjelma'), D('The week by day and by room.', 'Viikko päivittäin ja huoneittain.'), 'draft-plan'],
    ['days', D('Weekdays and reminders', 'Viikonpäivät ja muistutukset'), D('Such as Thursdays at 20, from Huushold.', 'Esim. torstaisin klo 20, suoraan Huusholdista.'), 'draft-rhythm'],
    ['refill', D('Things that run out', 'Loppuvat tarvikkeet'), D('Such as the toilet freshener every four weeks.', 'Esim. WC-raikastin neljän viikon välein.'), 'draft-notice-refill'],
    ['how', D('With what and how', 'Millä ja miten'), D('What to take out, in which order, and a 5-minute version.', 'Mitä otat esiin, järjestys ja 5 minuutin versio.'), 'draft-clean'],
    ['laundry', D('Laundry', 'Pyykit'), D('One looks after it, the other is reminded to help.', 'Toinen hoitaa, toinen saa muistutuksen auttaa.'), 'draft-laundry'],
    ['canuse', D('Can I use this here?', 'Käykö tämä aine tähän?'), D('Cleaners and surfaces, yes or no.', 'Aineet ja pinnat, käy tai ei.'), 'draft-canuse'],
  ]],
  [D('Rhythm of the day', 'Päivän rytmi'), [
    ['morning', D('Morning briefing', 'Aamun briefaus'), D('The day in a minute, read or heard.', 'Päivä minuutissa, lukien tai kuunnellen.'), 'draft-brief'],
    ['evening', D('Evening briefing', 'Illan briefaus'), D('What got done and what tomorrow needs.', 'Mitä saatiin tehtyä ja mitä huominen vaatii.'), 'draft-brief-evening'],
    ['dump', D('Emptying your head', 'Ajatusten kaato'), D('Speak hands-free and see what came of it.', 'Puhu kädet vapaina ja näe, mitä siitä syntyi.'), 'draft-dump'],
    ['recap', D('The week as a house', 'Viikkokooste talona'), D('A window for every day something got done.', 'Ikkuna jokaiselle päivälle, jona tehtiin jotain.'), 'draft-recap-house'],
  ]],
  [D('The home’s affairs', 'Kodin asiat'), [
    ['homefile', D('Insurance, bills and contracts', 'Vakuutukset, laskut ja sopimukset'), D('What you have, where, for how much and until when.', 'Mitä teillä on, missä, mihin hintaan ja mihin asti.'), 'draft-homefile'],
    ['scan', D('Add from a photo', 'Lisää kuvasta'), D('Photograph a bill or contract and the details fill in.', 'Kuvaa lasku tai sopimus, niin tiedot täyttyvät.'), 'draft-homefile-scan'],
    ['places', D('Where things are', 'Missä mikäkin on'), D('The water valve, the fuse box, the receipts.', 'Veden pääsulku, sähkötaulu, kuitit.'), 'draft-homefile-home'],
    ['people', D('The family’s details', 'Perheen tiedot'), D('Birthdays, allergies, passports and sizes.', 'Syntymäpäivät, allergiat, passit ja koot.'), 'draft-homefile-people'],
  ]],
  [D('The kitchen', 'Keittiö'), [
    ['kitchen', D('The home’s display', 'Keittiönäyttö'), D('The day on an old iPhone.', 'Päivä vanhan iPhonen ruudulla.'), 'draft-kitchen'],
    ['account', D('Its own account', 'Oma tili näytölle'), D('A third account that is nobody.', 'Kolmas tili, joka ei ole kukaan teistä.'), 'draft-members'],
  ]],
  [D('The AI', 'Tekoäly'), [
    ['brain', D('Claude from home', 'Claude kotikoneelta'), D('Pair a computer once with the whole home.', 'Tietokone paritetaan kerran koko kotiin.'), 'draft-brain'],
    ['relay', D('Through the kitchen display', 'Keittiönäytön kautta'), D('Claude at home answers when you’re away too.', 'Kodin Claude vastaa myös, kun olette muualla.'), 'draft-brain-away'],
    ['spare', D('OpenAI as the spare', 'OpenAI varalla'), D('Answers when the computer can’t be reached.', 'Vastaa, kun tietokoneeseen ei saa yhteyttä.'), 'draft-brain-asleep'],
  ]],
  [D('Left to simmer', 'Hautumassa'), [
    ['kids', D('A child’s view', 'Lapsen näkymä'), D('Own tasks and the day. No draft yet.', 'Omat tehtävät ja päivä. Ei vielä vedosta.'), null],
    ['wardrobe', D('A link to the wardrobe app', 'Yhteys Vaatekaappiin'), D('What’s getting small or missing. No draft yet.', 'Mikä käy pieneksi tai puuttuu. Ei vielä vedosta.'), null],
    ['photo', D('Cleaners from a photo', 'Pesuaineet kuvasta'), D('Photograph the bottles, get the instructions. No draft yet.', 'Kuvaa pullot, saat ohjeet. Ei vielä vedosta.'), null],
  ]],
]
const chosen = { ids: saved.get('ideas', []), words: saved.get('ideas.words', ''), looking: false }
const keepChosen = () => { saved.set('ideas', chosen.ids); saved.set('ideas.words', chosen.words) }
const chosenText = () => [D('I want these in Huushold:', 'Haluan nämä Huusholdiin:'), ...IDEAS().flatMap(g => g[1]).filter(i => chosen.ids.includes(i[0])).map(i => `- ${i[1]}`), ...(chosen.words.trim() ? ['', D('Also: ', 'Lisäksi: ') + chosen.words.trim()] : [])].join('\n')
const lookAt = id => { chosen.looking = id !== 'draft-ideas'; open(id, 'app') }
/// The way back to the list, on top of any view opened from it.
const ideasPill = app => app.frame || !chosen.looking || app.store.path.at(-1)?.name === 'ideas' ? '' : `<button class="ideas-pill" ${tap(() => lookAt('draft-ideas'), 'ideas.back')}>${icon('chevron.left', 13, '', 2.4)}${X('Ideas', 'Ideat')}</button>`

PAGES.ideas = (route, { key }) => {
  const app = A, ids = app.frame ? app.state('ideas', { ids: [] }).ids : chosen.ids, all = IDEAS()
  const row = ([id, title, text, view]) => { const on = ids.includes(id); return `<div class="idea"><button class="h g14 top grow" role="checkbox" aria-checked="${on}" ${tap(() => { chosen.ids = on ? ids.filter(x => x !== id) : [...ids, id]; keepChosen() }, 'ideas.' + id)}>${tickMark(on)}<span class="v g3 grow"><span class="s17">${esc(title)}</span><span class="s15 w4 muted">${esc(text)}</span></span></button>${view ? little(D('Look', 'Katso'), () => lookAt(view), { id: 'look.' + id }) : ''}</div>` }
  return scroll(key, `<div class="page edge v g24"><div class="v g8">${pageHeader(D('Ideas', 'Ideat'))}<p class="s16 w4 muted">${X('Look at each one and tick what you want in the app. There’s no hurry.', 'Katso rauhassa ja täppää, mitä haluat sovellukseen. Kiirettä ei ole.')}</p></div>
    ${each(all, ([title, list]) => `<div class="v">${heading(title, `<span class="num">${list.filter(i => ids.includes(i[0])).length}/${list.length}</span>`)}${each(list, row)}</div>`)}
    <div class="v g10">${heading(D('Something else?', 'Muuta mielessä?'))}${field({ k: 'ideas.words', id: 'ideas.words', multi: true, rows: 3, cls: 'list-field', value: app.frame ? '' : chosen.words, hint: D('What would you change or add?', 'Mitä muuttaisit tai lisäisit?'), on: v => { chosen.words = v; keepChosen() } })}</div>
    ${primary(ids.length ? D(`Show my ${ids.length} choices`, `Näytä valintani (${ids.length})`) : D('Nothing chosen yet', 'Ei vielä valintoja'), () => app.present('chosen'), { ic: 'checkmark', id: 'ideas.done', off: !ids.length })}</div>`)
}
SHEETS.chosen = { view: (props, sheet) => {
  const app = A, s = A.state(sheet.id, { copied: false }), text = app.frame ? D('I want these in Huushold:\n- Cleaning plan\n- Morning briefing', 'Haluan nämä Huusholdiin:\n- Siivousohjelma\n- Aamun briefaus') : chosenText()
  const copy = () => { navigator.clipboard?.writeText(text).then(() => app.run(() => { s.copied = true })).catch(() => {}) }
  return scroll(sheet.id, `<div class="page v g24" style="padding-top:12px">${sheetTop(D('My choices', 'Valintani'))}<p class="s17 w4 pre select panel">${esc(text)}</p>${primary(s.copied ? D('Copied', 'Kopioitu') : D('Copy', 'Kopioi'), copy, { ic: s.copied ? 'checkmark' : 'doc.on.doc', id: 'chosen.copy' })}<p class="detail">${X('Paste this to Claude when you’re ready. If copying doesn’t work, press the text and copy it yourself.', 'Liitä tämä Claudelle, kun olet valmis. Jos kopiointi ei onnistu, paina tekstiä pohjassa ja kopioi se itse.')}</p></div>`)
} }
const ideasLink = store => when(store.briefs, () => `<button class="detail m44 violet" style="text-align:left" ${tap(() => lookAt('draft-ideas'), 'ideas.open')}>${X('All ideas in one list', 'Kaikki ideat yhdessä listassa')}</button>`)
