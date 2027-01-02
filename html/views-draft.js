// A DRAFT, not in the app yet: the list of ideas and what the views of other drafts share.
// It shows only in the Draft views of screens.js. Its texts are here, not in the app's catalog, until it's approved.
'use strict'

const D = (en, fi) => LANG === 'fi' ? fi : en
const X = (en, fi) => esc(D(en, fi))

// MARK: Every idea in one list, to choose from (also a draft)
// Ticks stay in this browser, outside the sample household, so looking at a view doesn't lose them.

const IDEAS = () => [
  [D('Doing it together', 'Yhdessä tekeminen'), [
    ['open', D('Everything open', 'Kaikki keskeneräinen'), D('Both always see what each is doing.', 'Molemmat näkevät aina, mitä kumpikin tekee.'), 'draft-now-all'],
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
