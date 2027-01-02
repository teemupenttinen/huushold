// Messages written together: UI/LetterViews, Core/LetterWork and Ask/LetterWriter.
'use strict'

// MARK: What it does (Core/LetterWork.swift)

const newMessage = (by, { ideas = [], ...more } = {}) => ({ id: uid(), to: '', about: '', duty: null, by, text: '', editedBy: null, editedAt: null, look: null, ok: null, sent: null, sentBy: null, waiting: false, old: [], created: now(), ...more, ideas: ideas.map(i => ({ id: uid(), ...i })) })
const isBlank = m => !m.ideas.length && ![m.to, m.about, m.text].some(t => t.trim())
const namesOf = store => [store.board.household.first, store.board.household.second]
const letterOf = (store, id) => store.board.letters.find(m => m.id === id) ?? (store.newLetter?.id === id ? store.newLetter : null)

/// Without ideas it joins the household with the first thing written in it.
function makeLetter(store, { ideas = [], ...values } = {}) {
  const m = newMessage(store.me, { ...values, ideas: ideas.map(i => typeof i === 'string' ? { who: store.me, text: i } : i) })
  if (m.ideas.length) store.board.letters.unshift(m); else store.newLetter = m
  return m.id
}
function startMessage(store, values) { const id = makeLetter(store, values); A.focus = 'message.to'; A.push('message', id) }
function changeLetter(store, m, change) {
  const before = JSON.stringify(m)
  change(m)
  if (store.newLetter === m && JSON.stringify(m) !== before && !isBlank(m)) { store.board.letters.unshift(m); store.newLetter = null }
}

/// The text as it was becomes an earlier version.
const KEPT_VERSIONS = 20
function keepVersion(m, { text, who, at }) { if (text.trim()) m.old = [...m.old, { id: uid(), text, who, at }].slice(-KEPT_VERSIONS) }
const versionOf = m => ({ text: m.text, who: m.editedBy ?? m.by, at: m.editedAt ?? m.created })
function rewrite(store, m, text) { if (text === m.text) return; keepVersion(m, versionOf(m)); Object.assign(m, { text, editedBy: store.me, editedAt: now(), ok: null }) }
function takeBack(m) { const last = m.old.pop(); if (last) Object.assign(m, { text: last.text, editedBy: last.who, editedAt: last.at, ok: null }) }
const markSent = (store, m) => Object.assign(m, { sent: now(), sentBy: store.me, waiting: true, look: null })

/// Without an AI: joins the ideas, and adds or takes away the kind words, without touching what was written by hand.
function letterWork(work, m, names) {
  const open = L('We hope your week has gone well.'), close = L('Thank you in advance!')
  const sentence = text => upper(text.trim()).replace(/([^.!?])$/, '$1.')
  if (work === 'write') return [L('Hi!'), m.ideas.map(i => sentence(i.text)).filter(Boolean).join(' '), L('Best regards,\n%@ and %@', ...names)].join('\n\n')
  const plain = m.text.replaceAll(open + ' ', '').replaceAll('\n\n' + close, '')
  if (work === 'shorter') return plain
  const parts = plain.split('\n\n')
  if (parts.length < 2) return `${open} ${plain}\n\n${close}`
  parts[1] = `${open} ${parts[1]}`
  parts.splice(parts.length > 2 ? parts.length - 1 : parts.length, 0, close)
  return parts.join('\n\n')
}

/// How it stands, for the list.
function letterStands(store, m) {
  if (m.sent) { const days = between(m.sent, now()); return !m.waiting ? L('Sent') : days < 1 ? L('Waiting for a reply') : days === 1 ? L('Waiting for a reply, 1 day') : L('Waiting for a reply, %lld days', days) }
  return m.look === store.me ? L('%@ asks you to look', store.partner) : m.look ? L('%@ will look', m.look) : m.text.trim() ? L('Draft') : L('Ideas')
}

// MARK: Sample data

/// Without the responsibilities they belong to.
const sampleMessagesFor = store => { store.board.letters = sampleMessages({ school: {}, party: {}, home: {} }) }
function sampleMessages(areas) {
  const fi = (finnish, english) => LANG === 'fi' ? finnish : english, signed = '\n\n' + L('Best regards,\n%@ and %@', 'Anna', 'Mikko')
  return [
    newMessage('Anna', { to: L('Daycare'), about: L('Ella’s meeting'), duty: areas.school.id, look: 'Mikko', ideas: [{ who: 'Anna', text: L('Tuesday afternoon works for both of us') }, { who: 'Mikko', text: L('Thursday doesn’t work') }], text: fi('Hei!\n\nEllan vasukeskusteluun sopii meille molemmille tiistai-iltapäivä. Torstai ei valitettavasti käy.', 'Hi!\n\nTuesday afternoon works for both of us for Ella’s meeting. Unfortunately Thursday doesn’t work.') + signed, editedBy: 'Anna', editedAt: new Date(now() - 25 * 60000) }),
    newMessage('Anna', { to: fi('Vieraiden vanhemmat', 'Guests’ parents'), about: fi('Ellan synttärit', 'Ella’s birthday party'), duty: areas.party.id, ideas: [{ who: 'Anna', text: fi('juhlat ovat lauantaina klo 14–16', 'the party is on Saturday from 2 to 4') }, { who: 'Mikko', text: fi('kertokaa allergioista', 'please tell us about allergies') }, { who: 'Anna', text: fi('isoa lahjaa ei tarvitse tuoda', 'no need to bring a big present') }] }),
    newMessage('Anna', { to: fi('Huoltoyhtiö', 'Housing company'), about: fi('Vuotava hana', 'Leaking tap'), duty: areas.home.id, text: fi('Hei!\n\nKeittiön hanamme vuotaa. Milloin joku pääsisi katsomaan sitä?', 'Hi!\n\nOur kitchen tap is leaking. When could someone come and look at it?') + signed, editedBy: 'Mikko', editedAt: addDays(now(), -2), sent: addDays(now(), -2), sentBy: 'Mikko', waiting: true }),
  ]
}

// MARK: The list (LettersView)

/// On Home: the other one would like an opinion before sending.
const letterAsks = store => each(store.board.letters.filter(m => m.look === store.me && !m.sent), m => `<button class="panel h g14" style="width:100%;text-align:left" ${tap(() => store.path.push({ name: 'message', id: m.id }), 'message.look')}><span class="w22 violet">${icon('bubble.left', 18)}</span><span class="v g3 grow"><span class="s16 w4">${T('%@ asks: does this look right?', store.partner)}</span><span class="detail">${esc([m.to, m.about].filter(Boolean).join(' · ') || L('New message'))}</span></span></button>`)
const lettersLink = store => linkRow(L('Messages together'), 'bubble.left', () => store.path.push({ name: 'messages' }), 'letters.open')

PAGES.messages = (route, { back, key }) => {
  const { store } = A, list = store.board.letters.filter(m => !isBlank(m)), open = list.filter(m => !m.sent), sent = list.filter(m => m.sent)
  const row = m => `<button class="row" ${tap(() => A.push('message', m.id), 'message.open')}>${rowText({ title: m.to.trim() || m.about.trim() || L('New message'), detail: [letterStands(store, m), m.to.trim() && m.about.trim()].filter(Boolean).join(' · '), owner: m.sentBy ?? m.editedBy ?? m.by })}${when(m.look === store.me && !m.sent, '<i class="look-dot"></i>')}</button>`
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g4"><h1 class="t-page">${T('Messages together')}</h1><p class="s15 w4 muted">${T('Think out loud here. Either of you can edit and send.')}</p></div>
    <div class="v">${each(open, row)}${addRow(L('New message'), () => startMessage(store, {}), 'message.add')}</div>${when(sent.length, () => `<div class="v">${heading(L('Sent messages'))}${each(sent, row)}</div>`)}</div>`)
}

// MARK: One message (LetterView, LetterPage)

PAGES.message = ({ id }, { back, key }) => {
  const { store } = A, app = A, m = letterOf(store, id)
  if (!m) return navBar({ back }) + emptyView(L('Message removed'), 'bubble.left')
  const s = A.state('message' + id, { idea: '', before: null, writing: false, problem: null }), ai = AI.route(store), service = AI.service(store), names = namesOf(store)
  const change = work => changeLetter(store, m, work)
  const addIdea = () => { const text = s.idea.trim(); s.idea = ''; if (text) change(() => m.ideas.push({ id: uid(), who: store.me, text })); return text }
  // One go at the text leaves one earlier version, kept when typing ends. Buttons end it too.
  const commit = () => { const { before } = s; s.before = null; if (before && before.text !== m.text) keepVersion(m, before) }
  const finish = () => { addIdea(); commit() }
  const write = async (work, route) => {
    s.problem = null
    if (!route) { change(() => rewrite(store, m, letterWork(work, m, names))); return }
    s.writing = true
    app.update()
    try { const text = await AI.letter(app, work, m, names); change(() => rewrite(store, m, text)) } catch (error) { s.problem = error.message }
    s.writing = false
    app.update()
  }
  const start = work => () => {
    finish()
    if (!ai || store.prefs.agreed) { write(work, ai); return }
    alertBox({ title: L('Let %@ write with you?', service), text: L('Huushold sends the ideas, the message and both your names to %@. This also lets Huushold use %@ elsewhere in the app, where it can send your tasks, notes, routines and memory and file what you ask for.', service, service), buttons: [{ t: L('Without AI'), on: () => { write(work, null) } }, { t: L('Continue'), main: true, on: () => { store.prefs.agreed = true; write(work, ai) } }] })
  }
  // In the app this is the iOS share sheet.
  const sent = () => alertBox({ title: L('Did you send it?'), text: L('Huushold can’t see whether the message was sent.'), buttons: [{ t: L('Not yet') }, { t: L('Yes'), main: true, on: () => markSent(store, m) }] })
  const send = () => { finish(); menu([{ t: S('Messages', 'Viestit'), icon: 'bubble.left', on: sent }, { t: 'WhatsApp', icon: 'bubble.left', on: sent }, { t: 'Mail', icon: 'square.and.arrow.up', on: sent }, { t: S('Copy', 'Kopioi'), icon: 'doc.on.doc', on: () => { navigator.clipboard?.writeText(m.text).catch(() => {}); sent() } }]) }
  const chip = (title, ic, work, tid) => `<button class="cap" ${s.writing ? 'disabled' : ''} ${tap(start(work), tid)}>${icon(ic, 14)}${esc(title)}</button>`
  const changes = work => ai || letterWork(work, m, names) !== m.text, hasText = !!m.text.trim()
  const remove = () => confirmBox(L('Delete this message?'), L('Delete'), () => { store.board.letters = store.board.letters.filter(x => x !== m); if (store.newLetter === m) store.newLetter = null; back.on() })
  const leave = back && { ...back, on: () => { finish(); if (isBlank(m)) store.board.letters = store.board.letters.filter(x => x !== m); back.on() } }
  const status = s.writing ? `<div class="h g10 s15 w4 muted">${spinner}${T('Writing…')}</div>` : when(s.problem, () => `<p class="s14 w4 red">${esc(s.problem)}</p>`)
  const fields = () => field({ k: 'message.to', id: 'message.to', cls: 't-page', value: m.to, hint: L('Who is it to?'), on: v => change(() => { m.to = v }), enter: () => { app.focus = 'message.about' } }) + field({ k: 'message.about', id: 'message.about', value: m.about, hint: L('What is it about?'), on: v => change(() => { m.about = v }), enter: () => { app.focus = 'message.idea' } })
  const title = () => `<h1 class="t-page">${esc(m.to.trim() || m.about.trim() || L('New message'))}</h1>${when(m.to.trim() && m.about.trim(), () => `<p class="s16 w4 muted">${esc(m.about)}</p>`)}`
  return navBar({ back: leave, end: iconButton('trash', L('Delete'), remove, { id: 'message.delete' }) }) + scroll(key, `<div class="page edge v g24">
    <div class="v g6">${m.sent ? title() : fields()}</div>
    ${when(m.sent, () => `<div class="panel v g10"><span class="h g8 s15">${avatar(m.sentBy)}${T('%@ sent this · %@', m.sentBy, dueDay(m.sent))}</span><button class="h m44 s16 w4" role="switch" aria-checked="${m.waiting}" ${tap(() => { m.waiting = !m.waiting }, 'message.waiting')}><span class="grow">${T('Waiting for a reply')}</span><span class="toggle ${m.waiting ? 'on' : ''}"></span></button></div><p class="s17 w4 pre select">${esc(m.text)}</p>`)}
    ${when(!m.sent, () => `
    ${when(m.look === store.me, () => `<div class="panel v g12"><span class="h g8 s16 w4">${avatar(store.partner)}${T('%@ asks: does this look right?', store.partner)}</span><div>${little(L('Looks good'), () => { finish(); m.look = null; m.ok = store.me }, { dark: true, id: 'message.ok' })}</div></div>`)}
    <div class="v">${heading(L('What should it say?'))}${each(m.ideas, i => `<div class="h g12" style="min-height:42px">${avatar(i.who, 22)}<span class="grow s16 w4">${esc(i.text)}</span><button class="sq faint" aria-label="${T('Remove')}" ${tap(() => { m.ideas = m.ideas.filter(x => x !== i) }, 'message.idea.remove')}>${icon('xmark', 12)}</button></div>`)}
      <div class="h g12 m44">${icon('plus', 17, 'muted')}${field({ k: 'message.idea', id: 'message.idea', value: s.idea, hint: L('Add an idea'), on: v => { s.idea = v }, enter: () => { if (addIdea()) app.focus = 'message.idea' }, blur: addIdea })}</div>
      ${when(m.ideas.length && !hasText, () => `<div class="v g10" style="padding-top:10px">${primary(L('Write it from these'), start('write'), { ic: 'sparkles', id: 'message.write', off: s.writing })}${status}</div>`)}</div>
    ${when(hasText || !m.ideas.length || s.before, () => `<div class="v g12">${heading(L('The message'), m.old.length ? `<button ${s.writing ? 'disabled' : ''} ${tap(() => { finish(); takeBack(m) }, 'message.previous')}>${T('Previous version')}</button>` : '')}
      ${field({ k: 'message.text', id: 'message.text', multi: true, rows: 7, cls: 'list-field', value: m.text, hint: L('Write here'), disabled: s.writing, focus: () => { s.before = versionOf(m) }, on: v => { s.before ??= versionOf(m); change(() => Object.assign(m, { text: v, editedBy: store.me, editedAt: now(), ok: null })) }, blur: commit })}
      ${when(m.editedBy, () => `<span class="h g7 detail">${avatar(m.editedBy, 18)}${T('Edited by %@ · %@', m.editedBy, ago(m.editedAt))}${when(m.ok, () => ' · ' + T('%@ says it’s good', m.ok))}</span>`)}
      ${when(hasText, () => `<div class="h wrap g8">${when(m.ideas.length, () => chip(L('Rewrite from ideas'), 'sparkles', 'write', 'message.rewrite'))}${when(changes('warmer'), () => chip(L('Warmer'), 'heart', 'warmer', 'message.warmer'))}${when(changes('shorter'), () => chip(L('Shorter'), 'minus', 'shorter', 'message.shorter'))}</div>${status}`)}</div>`)}
    ${when(hasText, () => `<div class="v g10">${primary(L('Send'), send, { ic: 'square.and.arrow.up', id: 'message.send', off: s.writing })}${m.look === store.partner ? `<p class="s15 w4 muted center m36">${T('%@ has been asked to look.', store.partner)}</p>` : m.look || m.ok === store.partner ? '' : primary(L('Ask %@ to look', store.partner), () => { finish(); m.look = store.partner; m.ok = null }, { plain: true, id: 'message.ask', off: s.writing })}</div>`)}`)}</div>`)
}

/// On a task's page, when it belongs to a responsibility (TaskLetterButton).
const taskLetter = (store, task) => when(!task.completed && task.duty && store.board.duties.some(d => d.id === task.duty), () => `<div>${little(L('Write a message together'), () => {
  const open = store.board.letters.find(m => !m.sent && m.duty === task.duty && m.about === task.title)
  if (open) A.push('message', open.id); else startMessage(store, { about: task.title, duty: task.duty })
}, { id: 'message.fromTask' })}</div>`)
