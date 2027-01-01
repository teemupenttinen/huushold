// Ask Huushold: Ask/ChatView, Chats, ReplyFormat, UI/WebCard, PeekView.
'use strict'

// MARK: Web pages as cards (Core/WebLink, UI/WebCard)

function webLink(address, { title = '', price = '', detail = '', note = '' } = {}) {
  let url
  try { url = new URL(address.trim()) } catch { return null }
  if (!/^https?:$/.test(url.protocol) || url.username || url.password || !/^[^.].*\.[^.]+$/.test(url.hostname) || /\s/.test(address.trim()) || address.length > 2000) return null
  for (const key of [...url.searchParams.keys()]) if (/^utm_/i.test(key)) url.searchParams.delete(key)
  const line = (text, limit) => text.replaceAll('|', '/').replace(/\s*\n\s*/g, ' ').trim().slice(0, limit)
  const id = url.href.replaceAll('(', '%28').replaceAll(')', '%29')
  return { id, title: line(title, 200) || siteOf({ id }), price: line(price, 40), detail: line(detail, 200), note: line(note, 400) }
}
const siteOf = link => { try { return new URL(link.id).hostname.replace(/^www\./, '') } catch { return '' } }
/// Typed by hand, prisma.fi/kengat is enough.
const typedLink = text => webLink(text.includes('://') ? text : 'https://' + text.trim())
const linkMarkdown = link => [`[${link.title.replace(/([\\[\]])/g, '\\$1')}](${link.id})`, link.price, link.detail, link.note].filter(Boolean).join(' | ')
/// A line that is a web link, with or without details after it. Null for a link inside a sentence.
function linkOf(line) {
  if (/^https?:\/\/\S+$/.test(line)) return webLink(line)
  const m = /^\[((?:\\.|[^\]\\])+)\]\((https?:\/\/[^\s)]+)\)[.,;]?(?:\s*([|·–—:-])\s*(.+))?$/.exec(line)
  if (!m || m[4]?.includes('](')) return null
  const parts = (m[4] ?? '').split(m[3] === '|' ? '|' : '·').map(p => p.trim()).filter(Boolean)
  const price = /^(?:[€$£]\s?)?\d[\d\s.,]*\s?(?:€|e|eur|kr|\$|£)?(?:\s?\/\s?\w+)?$/i.test(parts[0] ?? '') && /[€$£]|eur|kr|e$/i.test(parts[0]) ? parts.shift() : ''
  return webLink(m[2], { title: m[1].replace(/\\(.)/g, '$1'), price, detail: parts[0] ?? '', note: parts.slice(1).join(' · ') })
}
const webCard = (link, actions = '') => `<div class="web"><a class="h top g12 grow" href="${esc(link.id)}" target="_blank" rel="noopener noreferrer"><span class="web-thumb faint">${icon(link.price ? 'bag' : 'link', 19)}</span><span class="v g3 grow"><span class="s16 w5">${esc(link.title)}</span>${when(link.price || link.detail, () => `<span class="s14 w4 muted">${when(link.price, `<b class="s15 w7" style="color:var(--ink)">${esc(link.price)}</b>&ensp;`)}${esc(link.detail)}</span>`)}${when(link.note, `<span class="s14 w4 muted">${esc(link.note)}</span>`)}<span class="h g4 s13 w4 muted" style="padding-top:1px">${esc(siteOf(link))}${icon('arrow.up.right', 9, '', 2.6)}</span></span></a><span class="v g2">${actions}</span></div>`
const linkMenu = link => [{ t: S('Share…', 'Jaa…'), icon: 'square.and.arrow.up', on: () => navigator.share?.({ url: link.id }).catch(() => {}) }, { t: L('Copy link'), icon: 'doc.on.doc', on: () => navigator.clipboard?.writeText(link.id).catch(() => {}) }]

function saveLinkButton(link, thread) {
  const { store } = A, kind = thread.task ? 'task' : 'list', home = (thread.task || thread.list) && store.find(kind, thread[kind])
  const button = (saved, on) => `<button class="card-ic ${saved ? 'violet' : 'muted'}" aria-label="${saved ? T('Remove') : T('Save')}" ${tap(on, 'web.save')}>${icon(saved ? 'bookmark.fill' : 'bookmark', 16)}</button>`
  if (home) { const saved = (kind === 'task' ? home.links : home.items.map(i => i.link)).some(l => l?.id === link.id); return button(saved, () => saved ? store.removeLink(link.id, kind, home.id) : store.saveLink(link, kind, home.id)) }
  const anywhere = store.board.tasks.some(t => t.links.some(l => l.id === link.id)) || store.board.lists.some(l => l.items.some(i => i.link?.id === link.id))
  return button(anywhere, () => menu([{ t: L('Save to a task'), icon: 'checkmark.circle', sub: store.board.tasks.filter(t => !t.completed).map(t => ({ t: t.title, on: () => store.saveLink(link, 'task', t.id) })) }, { t: L('Save to a note'), icon: 'note.text', sub: store.openLists.map(l => ({ t: l.title, icon: LIST_KINDS[l.kind].icon, on: () => store.saveLink(link, 'list', l.id) })) }]))
}

// MARK: A reply (ReplyFormat)

const recordLink = url => { const m = /^huushold:\/\/(\w+)\/([^/?\s]+)$/.exec(url); return m && { kind: m[1], id: decodeURIComponent(m[2]) } }
const recordMarkdown = (title, kind, id) => `[${title.replace(/([\\[\]])/g, '\\$1')}](huushold://${kind}/${encodeURIComponent(id)})`
function replyBlocks(reply) {
  const blocks = []
  let plain = [], rows = []
  const flush = () => { if (plain.length) blocks.push({ text: plain.join('\n') }); if (rows.length) blocks.push({ table: rows }); plain = []; rows = [] }
  const card = line => { const m = /^\[((?:\\.|[^\]\\])+)\]\((\w+:\/\/[^)\s]+)\)[.,;]?$/.exec(line), link = m && recordLink(m[2]); return link && { card: link, title: m[1].replace(/\\(.)/g, '$1') } }
  for (const raw of reply.split('\n')) {
    const line = raw.trim()
    let m
    if (!line) flush()
    else if (/^\|.*\|/.test(line)) { if (plain.length) flush(); const cells = line.replace(/^\|+|\|+$/g, '').split('|').map(c => c.trim()); if (!cells.every(c => /^[-: ]+$/.test(c))) rows.push(cells) } else if ((m = /^#{1,6}\s+(.+)$/.exec(line))) { flush(); blocks.push({ heading: m[1].replaceAll('**', '') }) } else {
      const item = /^([-*•]|\d{1,3}[.)])\s+(.+)$/.exec(line), body = item?.[2] ?? line, found = card(body), web = !found && linkOf(body)
      if (found) { flush(); blocks.push(found) } else if (web) { flush(); blocks.push({ web }) } else if (item) { flush(); blocks.push({ bullet: body, marker: /\d/.test(item[1]) ? item[1] : '•' }) } else { if (rows.length) flush(); plain.push(line) }
    }
  }
  flush()
  return blocks
}
/// Bold, italic, code and links, as SwiftUI's inline Markdown.
function inlineText(text) {
  return text.split(/(\[(?:\\.|[^\]\\])+\]\(\w+:\/\/[^)\s]+\))/).map(part => {
    const m = /^\[((?:\\.|[^\]\\])+)\]\((\w+:\/\/[^)\s]+)\)$/.exec(part)
    if (!m) return esc(part).replace(/\*\*([^*]+)\*\*/g, '<b>$1</b>').replace(/(^|[\s(])\*([^*\s][^*]*)\*/g, '$1<em>$2</em>').replace(/`([^`]+)`/g, '<code>$1</code>')
    const title = esc(m[1].replace(/\\(.)/g, '$1')), link = recordLink(m[2])
    return link ? `<button class="violet" style="display:inline;font:inherit" ${tap(() => A.store.open(link))}>${title}</button>` : /^https?:/.test(m[2]) ? `<a class="violet" href="${esc(m[2])}" target="_blank" rel="noopener noreferrer">${title}</a>` : title
  }).join('')
}
function replyText(text, line = null) {
  const { store } = A, blocks = replyBlocks(text), s = A.state('reply' + (line?.id ?? ''), { turned: null })
  let grouped = false
  return `<div class="v g6 s16 w4 answer">${each(blocks, (b, i) => {
    if (b.text) return `<p class="pre">${inlineText(b.text)}</p>`
    if (b.heading) { grouped = true; return `<p class="s14 w5 muted" ${i ? 'style="padding-top:10px"' : ''}>${inlineText(b.heading)}</p>` }
    if (b.bullet) return `<div class="h base g8"><span class="muted">${esc(b.marker)}</span><span class="grow">${inlineText(b.bullet)}</span></div>`
    if (b.table) return `<div class="reply-table"><table>${each(b.table, (r, n) => `<tr>${each(r, c => n ? `<td>${inlineText(c)}</td>` : `<th>${inlineText(c)}</th>`)}</tr>`)}</table></div>`
    if (b.card) return replyCard(b.card, b.title, !grouped)
    const { web } = b
    if (!line?.hidden?.some(h => h.id === web.id)) return `<div style="padding:2px 0">${webCard(web, line ? saveLinkButton(web, store.thread(line)) + `<button class="card-ic muted" aria-label="${T('Options for %@', web.title)}" ${tap(() => menu([...linkMenu(web), { t: L('Not this one'), icon: 'hand.thumbsdown', danger: true, on: () => { line.hidden = [...line.hidden ?? [], web]; s.turned = web.id } }]), 'web.more')}>${icon('ellipsis', 16)}</button>` : '')}</div>`
    return when(s.turned === web.id, () => `<div class="h between s14 w6" style="min-height:40px"><span class="muted">${T('Won’t suggest it again')}</span><button class="violet" ${tap(() => { line.hidden = line.hidden.filter(h => h.id !== web.id); s.turned = null })}>${T('Undo')}</button></div>`)
  })}</div>`
}
/// One thing from Huushold in a reply, as it is now.
function replyCard(link, title, showsDay) {
  const { store } = A, open = () => store.open(link), item = store.find(link.kind, link.id)
  if (!item) return `<p class="muted" style="text-decoration:line-through">${esc(title)}</p>`
  const row = (ic, name, detail, owner) => `<button class="h g14" style="width:100%" ${tap(open, 'reply.card')}><span class="w22 muted">${icon(ic, 17)}</span>${rowText({ title: name, detail, owner })}</button>`
  if (link.kind === 'event') return `<div class="v">${when(showsDay, () => `<span class="s13 w5 muted" style="padding-top:4px">${esc(upper(fmt(item.start, 'full')))}</span>`)}${eventRow(item, open)}</div>`
  if (link.kind === 'task') { const done = !!item.completed, detail = item.due ? dueDay(item.due) + (+item.due === +startOf(item.due) ? '' : ' ' + fmt(item.due, 'time')) : ''; return `<div class="h g14">${tickButton(done, item.title, () => done ? store.reopen(item.id) : store.complete(item), { id: 'reply.tick' })}<button class="grow" ${tap(open, 'reply.card')}>${rowText({ title: item.title, detail, owner: doer(item), done })}</button></div>` }
  if (link.kind === 'list') return libraryRow(item.title, listSubtitle(item), LIST_KINDS[item.kind].icon, open, 'reply.card')
  if (link.kind === 'routine') return row('arrow.trianglehead.2.clockwise', item.title, `${item.room} · ${L('%lld min', item.minutes)}${isDue(item) ? L(' · due') : ''}`, item.owner)
  if (link.kind === 'memory') return row('brain.head.profile', item.text, item.topic ?? '')
  if (link.kind === 'duty') return row(item.icon, item.title, item.about, item.owner)
  if (link.kind === 'letter') return row('bubble.left', nameOfLetter(item), item.to)
  if (link.kind === 'affair') return row('doc.plaintext', item.title, item.company, item.owner)
  if (link.kind === 'person') return row('person.text.rectangle', item.name, L('The home’s details'))
  if (link.kind === 'week') return row('heart', item.words, L('This week'), item.by)
  if (link.kind === 'laundry') return row('tshirt', L('Laundry'), '', item.owner)
  return row(KINDS[item.kind].icon, item.title, fmt(occurrence(item) ?? dayDate(item.day), 'shortYear'))
}

// MARK: What changed (ActionsCard, ReviewCard)

function actionsCard(line) {
  const { store } = A, log = line.actions, s = A.state('actions' + line.id, { all: false }), shown = s.all ? log.lines : log.lines.slice(0, 6)
  return `<div class="v g8" style="background:var(--mist);border-radius:16px;padding:14px"><div class="h between s14 violet"><span class="h g7 w7">${icon(log.undone ? 'arrow.uturn.backward.circle' : 'checkmark.circle.fill', 16)}${log.undone ? T('Undone') : log.lines.length === 1 ? T('1 change') : T('%lld changes', log.lines.length)}</span>${when(!log.undone, () => `<button class="w6" ${tap(() => AgentRun.undo(store, line), 'actions.undo')}>${T('Undo')}</button>`)}</div>
    ${each(shown, (text, i) => { const link = !log.undone && log.links[i]; return link && store.find(link.kind, link.id) ? `<button class="h base g6 s14" ${tap(() => store.open(link), 'actions.open')}><span class="grow">${esc(text)}</span><span class="faint">${icon('chevron.right', 12, '', 2.2)}</span></button>` : `<span class="s14 ${log.undone ? 'muted' : ''}" ${log.undone ? 'style="text-decoration:line-through"' : ''}>${esc(text)}</span>` })}${when(log.lines.length > 6 && !s.all, () => `<button class="s13 w6 violet" ${tap(() => { s.all = true })}>${T('Show all %lld', log.lines.length)}</button>`)}</div>`
}
const reviewLabel = card => ({ tasks: L('Add to Tasks'), add: L('Add to note'), list: L('Create note'), link: L('Link to day'), memory: L('Remember'), due: L('Set a due date'), routine: L('Add routine') })[card.kind] ?? (card.lines.length === 1 ? L('Add step') : L('Add %lld steps', card.lines.length))
function reviewCard(line) {
  const { store } = A, card = line.suggestion
  if (card.applied) return `<div class="panel v g12"><div class="h between s15 w7"><span class="h g7">${icon('checkmark.circle.fill', 16)}${card.kind === 'link' ? T('Linked to schedule') : T('Saved')}</span><button class="s14 w6 violet" ${tap(() => store.review(line, true), 'review.undo')}>${T('Undo')}</button></div><span class="s14 muted">${esc(card.title)}</span></div>`
  return `<div class="panel v g12"><span class="h g7 s15 w7 violet">${icon(['link', 'due'].includes(card.kind) ? 'calendar' : 'checklist', 16)}${esc(card.title)}</span>${card.kind === 'due' ? `<span class="s15">${esc(upper(`${fmt(card.due, 'full')} ${card.due.getFullYear()} ${fmt(card.due, 'time')}`))}</span>` : each(card.lines, l => `<span class="s15">${esc(l)}</span>`)}
    <div class="h g8">${little(reviewLabel(card), () => store.review(line), { dark: true, id: 'review.apply' })}${when(card.kind !== 'due', () => little(L('Edit'), () => A.present('suggestion', { line }), { id: 'review.edit' }))}<span class="grow"></span><button class="m36 h" aria-label="${T('Dismiss')}" ${tap(() => { line.suggestion = null })}>${icon('xmark', 14)}</button></div></div>`
}
SHEETS.suggestion = { view: ({ line }, sheet) => {
  const card = line.suggestion, s = A.state(sheet.id, { name: card.title, lines: card.lines.join('\n') })
  return formSheet(sheet.id, { title: L('Review suggestion'), save: { t: reviewLabel(card), off: !s.lines.trim() || !s.name.trim(), on: () => { card.lines = s.lines.split('\n'); if (card.kind === 'list') card.title = s.name.trim(); A.store.review(line) } }, form: cells([card.kind === 'list' && cellField({ k: 'name', value: s.name, hint: L('Note name'), on: v => { s.name = v } }), cellField({ k: 'lines', multi: true, rows: 8, value: s.lines, hint: L('Title'), on: v => { s.lines = v } })]) })
} }

// MARK: Messages

function messageText(author, created, text, question, options) {
  return `<div class="h top g12" ${context(options)}><span style="padding-top:1px">${avatar(author, 26)}</span><div class="v g4 grow"><div class="h g6"><span class="s14 w5">${esc(author === A.store.me ? L('You') : author)}</span><span class="s13 w4 muted">${esc(ago(created))}</span></div><p class="s15 w4 pre">${question ? '<span class="violet">@Huushold </span>' : ''}${esc(text)}</p></div></div>`
}
const copyItem = text => ({ t: L('Copy'), icon: 'doc.on.doc', on: () => navigator.clipboard?.writeText(text).catch(() => {}) })
const commentRow = (comment, remove) => messageText(comment.author, comment.created, comment.text, false, () => menu([copyItem(comment.text), comment.author === A.store.me && { t: L('Delete comment'), icon: 'trash', danger: true, on: remove }]))

// MARK: The chat

const asksHuushold = text => { const post = text.trim(), body = post.replace(/(^|\s)(?:@Huushold|\(@Huushold\))[,:;.!?…]*(?=\s|$)[ \t]*/gi, '$1').trim(); return { asks: body !== post, body } }

/// style: 'tab' on the Ask page, 'sheet' over a page, 'inline' at the end of a task or note.
function chatView(start, style, key) {
  const { store } = A, app = A, s = A.state(key, { browsing: false, all: false, deleted: [], error: null, thread: null, work: null, seeded: false })
  s.thread ??= { ...start }
  const { thread } = s, inline = style === 'inline', discussion = inline && !!thread.task, messages = store.messages(thread), draft = store.draft((discussion ? 'd' : '') + threadKey(thread)), remote = AI.remote(store), first = isFirst(thread)
  if (start.prompt && !s.seeded) { s.seeded = true; if (!draft.text) draft.text = start.prompt }
  const deleteLabel = discussion ? L('Delete AI messages') : first ? L('Clear chat') : L('Delete chat')
  const remove = lines => { const ids = new Set(lines.map(l => l.id)); store.board.messages = store.board.messages.filter(m => !ids.has(m.id)); s.deleted = lines }
  const clear = (t = thread) => alertBox({ title: discussion ? L('Delete all AI questions and answers?') : L('Delete all messages in this chat?'), text: [L('Messages are deleted for both of you. Tasks, notes and events made from the chat stay.'), discussion && L('Other messages in the discussion will stay.')].filter(Boolean).join(' '), sheet: true, buttons: [{ t: discussion ? deleteLabel : isFirst(t) ? L('Clear chat') : L('Delete chat'), danger: true, on: () => remove(store.messages(t)) }, cancelButton()] })
  const rename = (t = thread) => alertBox({ title: L('Rename chat'), text: L('Leave it empty to go back to the automatic name.'), field: { value: store.chatTitle(t), hint: '' }, buttons: [cancelButton(), { t: L('Rename'), main: true, on: name => store.rename(t, name) }] })
  const open = t => { if (s.work) return; Object.assign(s, { thread: t, error: null, deleted: [], all: false, browsing: false }); app.scrollEnd = true }
  const own = on => () => { on(); if (store.board.setup?.bridge) store.prefs.home = false }, atHome = AI.atHome(store)
  const answers = () => [store.board.setup?.bridge && { t: L('Claude at home'), checked: atHome, on: () => { store.prefs.home = true; if (store.prefs.source === 'claude') store.prefs.source = 'local' } }, { t: L('This iPhone'), checked: !atHome && !remote, on: own(() => { store.prefs.source = 'local' }) }, AI.keyOf(store).value && { t: L('My OpenAI key (%@)', AI.keyOf(store).model), checked: remote === 'key', on: own(() => { store.prefs.source = 'key' }) }, store.prefs.claude && { t: 'Claude on this Mac', checked: remote === 'claude', on: own(() => { store.prefs.source = 'claude' }) }, remote === 'mock' && { t: AI.route(store).via, checked: true, on: () => {} }, { line: true }, { t: store.prefs.account === 'connected' ? L('ChatGPT account') : L('Sign in with ChatGPT'), on: () => app.present('connection') }, { t: AI.keyOf(store).value ? L('OpenAI API key') : L('Add an OpenAI API key'), on: () => app.present('key') }]
  const options = height => `<button class="sq muted" style="height:${height}px" aria-label="${T('Chat options')}" ${tap(() => menu([!thread.list && !thread.task && messages.length && { t: L('Rename chat'), icon: 'pencil', on: () => rename() }, { t: L('Answers from'), icon: 'sparkles', sub: answers() }, messages.length && { t: deleteLabel, icon: 'trash', danger: true, on: () => clear() }]), 'chat.options')}>${icon('ellipsis', 15, '', 2)}</button>`
  const lineMenu = line => () => { const pair = store.exchange(line); menu([copyItem(plainReply(line.text)), !s.work && pair.length > 1 && { t: L('Delete question and answer'), icon: 'trash', danger: true, on: () => remove(pair) }, !s.work && { t: pair.length === 1 ? L('Delete message') : line.assistant ? L('Delete only the answer') : L('Delete only the question'), icon: 'trash', danger: true, on: () => remove([line]) }]) }
  const bot = `<span class="h violet s14 w5" style="gap:${discussion ? 12 : 6}px">${icon('sparkles', discussion ? 18 : 14)}${discussion ? T('Huushold · AI') : 'Huushold'}</span>`
  const row = line => {
    if (line.assistant) return `<div class="v g10"><div class="h g8">${bot}${discussion ? `<span class="s13 w4 muted">${esc(ago(line.created))}</span>` : ''}<span class="grow"></span><button class="sq muted" style="height:28px" aria-label="${S('Message options', 'Viestin valinnat')}" ${tap(lineMenu(line), 'message.options')}>${icon('ellipsis', 15, '', 2)}</button></div><div ${discussion ? 'style="padding-left:38px"' : ''}>${replyText(line.text, line)}</div>${answeredBy(store, line)}${line.suggestion ? reviewCard(line) : ''}${line.actions ? actionsCard(line) : ''}</div>`
    if (discussion) return messageText(line.author, line.created, line.text, true, lineMenu(line))
    const mine = line.author === store.me
    return `<div class="h g9" style="align-items:flex-end;gap:9px;${mine ? 'padding-left:37px;justify-content:flex-end' : 'padding-right:37px'}">${mine ? '' : avatar(line.author)}<div class="v g5 msg ${mine ? '' : 'theirs'}" ${context(lineMenu(line))}>${mine ? '' : `<span class="s13 w5 violet">${esc(line.author)}</span>`}<span class="pre">${esc(line.text)}</span></div></div>`
  }
  const earlier = count => when(count > 0, () => `<button class="violet s14 m36" style="align-self:flex-start" ${tap(() => { s.all = true })}>${T('Show %lld earlier', count)}</button>`)
  const working = when(s.work, () => `<div class="v g10">${bot}${s.work.lines.length ? `<p class="s15 pre">${esc(s.work.lines.slice(-6).map(l => '• ' + l).join('\n'))}</p>` : spinner}</div>`)
  const undone = when(s.deleted.length, () => `<div class="h between s14 w6 m36"><span class="muted">${s.deleted.length === 1 ? T('Message deleted') : T('%lld messages deleted', s.deleted.length)}</span><button class="h g6 violet" ${tap(() => { store.board.messages.push(...s.deleted); store.board.messages.sort((a, b) => a.created - b.created); s.deleted = [] }, 'chat.undo')}>${icon('arrow.uturn.backward', 14)}${T('Undo')}</button></div>`)
  const failed = when(s.error, () => `<p class="s13 red">${esc(s.error)}</p>`)

  // Sending
  const send = async text => {
    const images = draft.images, work = s.work = { lines: [], stop: new AbortController() }
    Object.assign(draft, { text: '', images: [], invited: false }); Object.assign(s, { error: null, deleted: [] })
    app.scrollEnd = true
    const extra = { listID: thread.list ?? null, taskID: thread.task ?? null, topic: thread.topic ?? null }
    if (remote) {
      const { error } = await AI.ask(app, text, { images, extra, signal: work.stop.signal, progress: lines => { work.lines = lines; app.scrollEnd = true; app.update() } })
      if (error !== undefined) { if (!draft.text) { draft.text = text; draft.images = images; draft.invited = discussion } s.error = error }
    } else {
      const question = newLine(store.me, text.trim(), extra)
      store.board.messages.push(question)
      await new Promise(done => setTimeout(done, 450))
      if (work.stop.signal.aborted) { store.board.messages = store.board.messages.filter(m => m !== question); draft.text ||= text } else {
        app.run(() => { const answer = localAnswer(text, thread, store); store.board.messages.push(newLine('Huushold', answer.text, { assistant: true, via: answer.via, suggestion: answer.suggestion && { applied: null, ...answer.suggestion }, replyTo: question.id, ...extra })) })
      }
    }
    s.work = null
    app.scrollEnd = true
    app.update()
  }
  const submit = text => {
    if (s.work || (!text.trim() && !draft.images.length)) return
    if (!remote || AI.agreed(store)) { send(text); return }
    const service = AI.service(store)
    alertBox({ title: L('Let %@ manage your household?', service), text: L(ASK_CONSENT, service), buttons: [cancelButton(), { t: L('Continue'), main: true, on: () => { AI.agree(store); send(text) } }] })
  }
  const stop = `<button class="sq" style="justify-content:center" aria-label="${T('Stop')}" ${tap(() => s.work.stop.abort(), 'chat.stop')}>${icon('stop.fill', 15)}</button>`
  const plus = `<button class="sq muted" style="width:38px;justify-content:center" aria-label="${T('Add')}" ${tap(() => attachMenu(draft, remote), 'chat.attach')}>${icon('plus', 18)}</button>`
  const entry = (more, hint, enter) => field({ k: key + '.field', id: 'chat.field', multi: true, value: draft.text, hint, on: v => { draft.text = v }, enter, ...more })
  const composer = () => `<div class="v g7">${photoTray(draft)}<div class="composer">${plus}${entry({ cls: 's15' }, inline && !messages.length ? L('Ask about this note…') : messages.length ? L('Ask a follow-up…') : L('Ask Huushold'), () => submit(draft.text))}${s.work ? stop : micButton(key + '.field', draft.text, v => { draft.text = v }) + when(draft.text.trim() || draft.images.length, () => `<button class="violet s15 w6 m44" style="min-width:44px;text-align:center" ${!remote && draft.images.length ? 'disabled' : ''} ${tap(() => submit(draft.text), 'chat.send')}>${T('Ask')}</button>`)}</div></div>`

  if (discussion) {
    const task = store.find('task', thread.task), items = [...task.comments.map(c => ({ at: c.created, html: () => commentRow(c, () => { task.comments = task.comments.filter(x => x.id !== c.id) }) })), ...messages.map(l => ({ at: l.created, html: () => row(l) }))].sort((a, b) => a.at - b.at), shown = s.all ? items : items.slice(-8)
    const typed = asksHuushold(draft.text), asking = draft.invited || typed.asks, body = typed.body
    const post = () => { if (asking) { submit(body); return } if (!body) return; task.comments.push({ id: uid(), author: store.me, text: body, created: now() }); Object.assign(draft, { text: '', images: [], invited: false }) }
    return `<div class="v g15" style="gap:15px">${heading(L('Discussion'), options(32))}${earlier(items.length - shown.length)}${each(shown, i => i.html())}${working}${undone}${failed}<div class="v g8">${photoTray(draft)}<div class="talk">${entry({ cls: 'talk-field' }, asking ? L('Ask about this task…') : L('Write a message…'), post)}<div class="h g5" style="gap:5px"><button class="h violet s14 w5 m44" style="gap:5px" ${tap(() => { if (asking) Object.assign(draft, { invited: false, text: body, images: [] }); else draft.invited = true; A.focus = key + '.field' }, 'discussion.ask')}>${icon('sparkles', 14)}${asking ? `@Huushold${icon('xmark', 11, '', 2.2)}` : T('Ask Huushold')}</button><span class="grow"></span>${s.work ? stop : `${asking ? plus : ''}${micButton(key + '.field', draft.text, v => { draft.text = v })}${when(body || draft.images.length, () => `<button class="violet s15 w6 m44" style="min-width:44px;text-align:center;margin-right:7px" ${tap(post, 'discussion.send')}>${asking ? T('Ask') : T('Send')}</button>`)}`}</div></div></div></div>`
  }
  if (inline) {
    const shown = s.all ? messages : messages.slice(-4)
    return `<div class="v g14" style="padding-top:12px;border-top:1px solid var(--hairline)"><div class="h between"><span></span>${options(32)}</div>${when(!A.sheets.some(x => x.type === 'chat'), () => `${earlier(messages.length - shown.length)}${each(shown, row)}${working}${undone}${failed}${composer()}`)}</div>`
  }

  const plusChat = height => when(messages.length || draft.text, () => `<button class="sq muted" style="height:${height}px" aria-label="${T('New chat')}" ${s.work ? 'disabled' : ''} ${tap(() => { open({ topic: uid() }); A.focus = key + '.field' }, 'chat.new')}>${icon('plus.bubble', height > 32 ? 19 : 17)}</button>`)
  if (s.browsing) return `<div class="v g18 chat-page">${style === 'tab' ? pageHeader(L('Chats'), '', iconButton('xmark', L('Close'), () => { s.browsing = false }, { size: 19, id: 'chats.close' })) : sheetTop(L('Chats'))}<button class="h g8 violet s16 w5 m44" ${tap(() => menu([{ t: L('New chat'), icon: 'plus.bubble', on: () => open({ topic: uid() }) }, { section: L('About a note') }, ...store.openLists.map(l => ({ t: l.title, icon: LIST_KINDS[l.kind].icon, on: () => open({ list: l.id }) })), { section: L('About a task') }, ...store.board.tasks.filter(t => !t.completed).map(t => ({ t: t.title, icon: 'checkmark.circle', on: () => open({ task: t.id }) }))]), 'chats.new')}>${icon('plus.bubble', 16)}${T('New chat')}</button>${scroll(key + '.chats', each(store.chats(), c => {
    const text = c.draft ? L('Unsent draft') : !c.last ? L('Ask about anything at home') : c.last.author === store.me ? L('You: %@', plainReply(c.last.text).replaceAll('\n', ' ')) : `${c.last.author}: ${plainReply(c.last.text).replaceAll('\n', ' ')}`
    return `<button class="h g14" style="min-height:60px;width:100%" ${tap(() => open(c.thread), 'chats.open')} ${context(() => c.last && menu([!c.thread.list && !c.thread.task && { t: L('Rename chat'), icon: 'pencil', on: () => rename(c.thread) }, { t: isFirst(c.thread) ? L('Clear chat') : L('Delete chat'), icon: 'trash', danger: true, on: () => clear(c.thread) }]))}><span class="w22 muted">${icon(c.icon, 17)}</span><span class="v g3 grow"><span class="h base between g8"><span class="s17 w4 one">${esc(c.title)}</span>${when(c.last, () => `<span class="s13 w4 faint fix">${esc(isToday(c.last.created) ? fmt(c.last.created, 'time') : dueDay(c.last.created))}</span>`)}</span><span class="s13 w4 muted one">${esc(text)}</span></span></button>`
  }))}${undone}</div>`

  const list = thread.list && store.find('list', thread.list)
  const prompts = thread.task ? [L('Draft an email'), L('Break it into steps')] : list?.kind === 'packing' ? [L('What’s left to pack?'), L('Make a new packing list')] : list?.linkedID ? [L('Check the schedule'), L('What’s left to do?')] : list ? [L('What’s left?'), L('Add an item')] : [L('What’s left today?'), L('Make a packing list'), L('Split the cleaning')]
  const title = first && !messages.some(m => m.chatName) ? (style === 'tab' ? L('Ask') : L('Ask Huushold')) : store.chatTitle(thread)
  const chats = `<button class="h g6 ${style === 'tab' ? 'violet m44' : 'muted'} s15 w5" style="${style === 'tab' ? 'padding-left:14px!important' : 'min-height:32px'}" ${s.work ? 'disabled' : ''} ${tap(() => { s.browsing = true }, 'chats.browse')}>${style === 'tab' ? '' : icon('chevron.left', 12, '', 2.2)}${T('Chats')}</button>`
  const shown = s.all ? messages : messages.slice(-30)
  return `<div class="v g12 chat-page">${style === 'tab' ? pageHeader(title, '', `<span class="h">${options(40)}${plusChat(40)}${chats}</span>`) : `<div class="v g4"><div class="h">${chats}<span class="grow"></span>${options(32)}${plusChat(32)}</div>${sheetTop(title)}</div>`}
    ${scroll(key + '.thread', `<div class="v g16" style="padding:1px 1px 2px">${earlier(messages.length - shown.length)}${when(!messages.length && !draft.text && !s.work, () => each(prompts, t => `<button class="s16 w4 m44" style="align-self:flex-start;padding:0 16px!important;border-radius:22px;background:var(--field)" ${tap(() => { if (t === L('Add an item')) { draft.text = L('ask.add'); A.focus = key + '.field' } else submit(t) }, 'chat.prompt')}>${esc(t)}</button>`))}${each(shown, row)}${working}</div>`, { end: true })}${undone}${failed}${composer()}</div>`
}
const ASK_CONSENT = Object.keys(STRINGS).find(k => k.startsWith('Each question sends this chat’s tasks'))

PAGES.ask = () => chatView({}, 'tab', 'chat-tab')
/// Over a page the chat leaves the top of it in view.
SHEETS.chat = { size: () => A.store.path.length ? 'most' : '', view: ({ thread }, sheet) => chatView(thread, 'sheet', sheet.id) }
SHEETS.key = { view: (props, sheet) => navBar({ title: L('OpenAI API key'), end: navText(L('Done'), () => A.dismiss(), { bold: true, id: 'key.done' }) }) + scroll(sheet.id, `<div class="form">${apiKeyForm()}</div>`) }
/// A page opened from a chat, over it.
SHEETS.peek = { stack: true, view: ({ route }, sheet) => PAGES[route.name](route, { back: { t: '', down: true, on: () => A.dismiss() }, key: sheet.id }) }
