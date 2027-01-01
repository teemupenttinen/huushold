// Messages written together: UI/LetterViews.
'use strict'

// MARK: Messages written together (also a draft)

const newMessage = (by, more = {}) => ({ id: uid(), to: '', about: '', duty: null, by, ideas: [], text: '', edited: null, look: null, sent: null, sentBy: null, waiting: false, old: [], ...more })
const isBlank = m => !m.to.trim() && !m.text.trim() && !m.ideas.length
const signed = () => D('Best regards,\nAnna and Mikko', 'Terveisin\nAnna ja Mikko')
function sampleMessages(areas) {
  return [
    newMessage('Anna', { to: D('Daycare', 'Päiväkoti'), about: D('Ella’s meeting', 'Ellan vasukeskustelu'), duty: areas.school.id, look: 'Mikko', ideas: [{ who: 'Anna', text: D('Tuesday afternoon works for both', 'Tiistai-iltapäivä sopii molemmille') }, { who: 'Mikko', text: D('Thursday doesn’t work', 'Torstai ei käy') }], text: D('Hi!\n\nTuesday afternoon works for both of us for Ella’s meeting. Unfortunately Thursday doesn’t work.\n\n', 'Hei!\n\nEllan vasukeskusteluun sopii meille molemmille tiistai-iltapäivä. Torstai ei valitettavasti käy.\n\n') + signed(), edited: { who: 'Anna', at: new Date(now() - 25 * 60000) } }),
    newMessage('Anna', { to: D('Guests’ parents', 'Vieraiden vanhemmat'), about: D('Ella’s birthday party', 'Ellan synttärit'), duty: areas.party.id, ideas: [{ who: 'Anna', text: D('the party is on Saturday from 2 to 4', 'juhlat ovat lauantaina klo 14–16') }, { who: 'Mikko', text: D('please tell us about allergies', 'kertokaa allergioista') }, { who: 'Anna', text: D('no need to bring a big present', 'isoa lahjaa ei tarvitse tuoda') }] }),
    newMessage('Anna', { to: D('Housing company', 'Huoltoyhtiö'), about: D('Leaking tap', 'Vuotava hana'), duty: areas.home.id, text: D('Hi!\n\nOur kitchen tap is leaking. When could someone come and look at it?\n\n', 'Hei!\n\nKeittiön hanamme vuotaa. Milloin joku pääsisi katsomaan sitä?\n\n') + signed(), edited: { who: 'Mikko', at: addDays(now(), -2) }, sent: addDays(now(), -2), sentBy: 'Mikko', waiting: true }),
  ]
}
function startMessage(store, values) { const m = newMessage(store.me, values); store.board.letters.unshift(m); A.focus = 'message.to'; A.push('message', m.id) }

/// Stands in for the AI here: joins the ideas into a message, and changes the tone without touching what was written by hand.
const sentence = text => upper(text.trim()).replace(/([^.!?])$/, '$1.')
const fromIdeas = m => `${D('Hi!', 'Hei!')}\n\n${m.ideas.map(i => sentence(i.text)).join(' ')}\n\n${signed()}`
const KIND = () => [D('We hope your week has gone well.', 'Toivottavasti viikkonne on sujunut mukavasti.'), D('Thank you in advance!', 'Kiitos jo etukäteen!')]
function toned(text, kind) {
  const [open, close] = KIND()
  const plain = text.replace(open + ' ', '').replace('\n\n' + close, '')
  if (!kind) return plain
  const parts = plain.split('\n\n')
  if (parts.length < 2) return `${open} ${plain}\n\n${close}`
  parts[1] = `${open} ${parts[1]}`
  parts.splice(parts.length > 2 ? -1 : parts.length, 0, close)
  return parts.join('\n\n')
}
function rewrite(store, m, text) { if (text === m.text) return; if (m.text) m.old.push({ text: m.text, edited: m.edited }); m.text = text; m.edited = { who: store.me, at: now() } }

PAGES.messages = (route, { back, key }) => {
  const { store } = A, list = store.board.letters.filter(m => !isBlank(m)), open = list.filter(m => !m.sent), sent = list.filter(m => m.sent)
  const stand = m => m.sent ? (m.waiting ? D(`Waiting for a reply, ${between(m.sent, now())} days`, `Odottaa vastausta, ${between(m.sent, now())} päivää`) : D('Sent', 'Lähetetty')) : m.look === store.me ? D(`${store.partner} asks you to look`, `${store.partner} pyytää sinua katsomaan`) : m.look ? D(`${store.partner} will look`, `${store.partner} katsoo vielä`) : m.text ? D('Draft', 'Luonnos') : D('Ideas', 'Ideoita')
  const row = m => `<button class="row" ${tap(() => A.push('message', m.id), 'message.open')}>${rowText({ title: m.to || m.about || D('New message', 'Uusi viesti'), detail: [stand(m), m.to && m.about].filter(Boolean).join(' · '), owner: m.edited?.who ?? m.by })}${when(m.look === store.me && !m.sent, '<i class="look-dot"></i>')}</button>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g4"><h1 class="t-page">${X('Messages together', 'Viestit yhdessä')}</h1><p class="s15 w4 muted">${X('Think out loud here. Either of you can edit and send.', 'Ideoikaa täällä. Kumpi tahansa voi muokata ja lähettää.')}</p></div>
    <div class="v">${each(open, row)}${addRow(D('New message', 'Uusi viesti'), () => startMessage(store, {}), 'message.add')}</div>${when(sent.length, () => `<div class="v">${heading(D('Sent', 'Lähetetyt'))}${each(sent, row)}</div>`)}</div>`)
}

PAGES.message = ({ id }, { back, key }) => {
  const { store } = A, app = A, m = store.board.letters.find(x => x.id === id)
  if (!m) return navBar({ back })
  const s = A.state('message' + id, { idea: '', before: null }), addIdea = () => { const text = s.idea.trim(); s.idea = ''; if (text) { m.ideas.push({ who: store.me, text }); app.focus = 'message.idea' } }
  const sending = name => () => alertBox({ title: D('Did you send it?', 'Lähetitkö viestin?'), text: D(`The app would open ${name} with the text ready. It can’t see whether you sent it.`, `Sovellus avaisi kohteen ${name} teksti valmiina. Se ei näe, lähetitkö viestin.`), buttons: [{ t: D('Not yet', 'En vielä') }, { t: D('Yes', 'Kyllä'), main: true, on: () => Object.assign(m, { sent: now(), sentBy: store.me, waiting: true, look: null }) }] })
  const send = () => menu([{ t: S('Messages', 'Viestit'), icon: 'bubble.left', on: sending(S('Messages', 'Viestit')) }, { t: 'WhatsApp', icon: 'bubble.left', on: sending('WhatsApp') }, { t: S('Mail', 'Mail'), icon: 'square.and.arrow.up', on: sending('Mail') }, { t: D('Copy, for a daycare app for example', 'Kopioi, esim. päiväkodin sovellukseen'), icon: 'doc.on.doc', on: () => { navigator.clipboard?.writeText(m.text).catch(() => {}); sending(D('the other app', 'toinen sovellus'))() } }])
  const chip = (title, ic, on, tid) => `<button class="cap" ${tap(on, tid)}>${icon(ic, 14)}${esc(title)}</button>`
  const remove = () => confirmBox(D('Delete this message?', 'Poistetaanko viesti?'), L('Delete'), () => { store.board.letters = store.board.letters.filter(x => x !== m); back.on() })
  return navBar({ back, end: iconButton('trash', L('Delete'), remove, { id: 'message.delete' }) }) + scroll(key, `<div class="page edge v g24">
    <div class="v g6">${m.sent ? `<h1 class="t-page">${esc(m.to)}</h1>` : field({ k: 'message.to', id: 'message.to', cls: 't-page', value: m.to, hint: D('Who is it to?', 'Kenelle?'), on: v => { m.to = v } })}${m.sent ? `<p class="s16 w4 muted">${esc(m.about)}</p>` : field({ k: 'message.about', id: 'message.about', value: m.about, hint: D('What is it about?', 'Mitä asia koskee?'), on: v => { m.about = v } })}</div>
    ${when(m.sent, () => `<div class="panel v g10"><span class="h g8 s15">${avatar(m.sentBy)}${X(`${m.sentBy} sent this`, `${m.sentBy} lähetti`)} · ${esc(dueDay(m.sent))}</span><button class="h m44 s16 w4" role="switch" aria-checked="${m.waiting}" ${tap(() => { m.waiting = !m.waiting }, 'message.waiting')}><span class="grow">${X('Waiting for a reply', 'Odottaa vastausta')}</span><span class="toggle ${m.waiting ? 'on' : ''}"></span></button></div><p class="s17 w4 pre select">${esc(m.text)}</p>`)}
    ${when(!m.sent, () => `
    ${when(m.look === store.me, () => `<div class="panel v g12"><span class="h g8 s16 w4">${avatar(store.partner)}${X(`${store.partner} asks: does this look right?`, `${store.partner} kysyy: onko tämä hyvä?`)}</span><div>${little(D('Looks good', 'Hyvä näin'), () => { m.look = null; m.ok = store.me }, { dark: true, id: 'message.ok' })}</div></div>`)}
    <div class="v">${heading(D('What should it say?', 'Mitä pitäisi sanoa?'))}${each(m.ideas, (i, n) => `<div class="h g12" style="min-height:42px">${avatar(i.who, 22)}<span class="grow s16 w4">${esc(i.text)}</span><button class="sq faint" aria-label="${T('Remove')}" ${tap(() => { m.ideas.splice(n, 1) }, 'message.idea.remove')}>${icon('xmark', 12)}</button></div>`)}
      <div class="h g12 m44">${icon('plus', 17, 'muted')}${field({ k: 'message.idea', id: 'message.idea', value: s.idea, hint: D('Add an idea', 'Lisää idea'), on: v => { s.idea = v }, enter: addIdea, blur: () => { addIdea(); app.focus = null } })}</div>
      ${when(m.ideas.length && !m.text, () => `<div style="padding-top:10px">${primary(D('Write it from these', 'Kirjoita näistä viesti'), () => rewrite(store, m, fromIdeas(m)), { ic: 'sparkles', id: 'message.write' })}</div>`)}</div>
    ${when(m.text || !m.ideas.length, () => `<div class="v g12">${heading(D('The message', 'Viesti'), m.old.length ? `<button ${tap(() => { const last = m.old.pop(); m.text = last.text; m.edited = last.edited }, 'message.previous')}>${X('Previous version', 'Edellinen versio')}</button>` : '')}
      ${field({ k: 'message.text', id: 'message.text', multi: true, rows: 7, cls: 'list-field', value: m.text, hint: D('Write here', 'Kirjoita tähän'), focus: () => { s.before = { text: m.text, edited: m.edited } }, on: v => { m.text = v; m.edited = { who: store.me, at: now() } }, blur: () => { if (s.before?.text && s.before.text !== m.text) m.old.push(s.before); s.before = null } })}
      ${when(m.edited, () => `<span class="h g7 detail">${avatar(m.edited.who, 18)}${X(`Edited by ${m.edited.who}`, `Muokkasi ${m.edited.who}`)} · ${esc(ago(m.edited.at))}${m.ok ? ` · ${X(`${m.ok} says it’s good`, `Hyvä näin: ${m.ok}`)}` : ''}</span>`)}
      ${when(m.text, () => `<div class="h wrap g8">${m.ideas.length ? chip(D('Rewrite from ideas', 'Kirjoita ideoista uudelleen'), 'sparkles', () => rewrite(store, m, fromIdeas(m)), 'message.rewrite') : ''}${chip(D('Warmer', 'Ystävällisempi'), 'heart', () => rewrite(store, m, toned(toned(m.text), true)), 'message.warmer')}${chip(D('Shorter', 'Lyhyempi'), 'minus', () => rewrite(store, m, toned(m.text)), 'message.shorter')}</div>`)}</div>`)}
    ${when(m.text, () => `<div class="v g10">${primary(D('Send', 'Lähetä'), send, { ic: 'square.and.arrow.up', id: 'message.send' })}${m.look === store.partner ? `<p class="s15 w4 muted center m36">${X(`${store.partner} has been asked to look.`, `${store.partner} sai pyynnön katsoa.`)}</p>` : m.look ? '' : primary(D(`Ask ${store.partner} to look`, `Kysy vielä: ${store.partner}`), () => { m.look = store.partner; m.ok = null }, { plain: true, id: 'message.ask' })}</div>`)}`)}</div>`)
}
