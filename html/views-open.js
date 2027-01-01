// A DRAFT, not in the app yet: everything open, whoever has it.
'use strict'

// MARK: Everything open, whoever has it (also a draft)

/// Tasks, parts of them, routines due and messages not finished, each with who has it and how it stands.
function openThings(store) {
  const all = [], add = (who, title, state, detail, ic, open) => all.push({ who, title, state, detail, ic, open })
  const stands = t => t.doing ? 'doing' : t.waiting ? 'waiting' : 'next'
  for (const t of store.board.tasks.filter(t => !t.completed)) {
    const area = areaOf(store, t.duty), open = () => store.open({ kind: 'task', id: t.id }), waited = t.waiting ? between(t.waiting, now()) : 0
    add(t.owner, t.title, stands(t), [waited > 0 && D(`${waited} days`, `${waited} päivää`), t.due && dueDay(t.due), area?.title].filter(Boolean).join(' · '), area?.icon ?? 'checkmark.circle', open)
    for (const s of t.steps) if (!s.done && s.owner !== t.owner) add(s.owner, s.title, 'next', t.title, area?.icon ?? 'checkmark.circle', open)
  }
  for (const m of store.board.letters.filter(m => !isBlank(m) && (!m.sent || m.waiting))) add(m.sent ? m.sentBy : m.by, D(`Message: ${m.to || m.about}`, `Viesti: ${m.to || m.about}`), m.sent ? 'waiting' : 'doing', m.about, 'bubble.left', () => { store.path.push({ name: 'message', id: m.id }) })
  for (const r of store.board.routines.filter(isDue)) add(r.owner, r.title, 'next', `${r.room} · ${L('%lld min', r.minutes)}`, 'sparkles', () => A.present(routineSheet(store), { id: r.id }))
  return all
}
function nowHome(store) {
  const all = openThings(store), looks = store.board.letters.filter(m => m.look === store.me && !m.sent)
  const row = name => {
    const theirs = all.filter(x => x.who === name), now = theirs.filter(x => x.state === 'doing'), rest = theirs.length - now.length
    return `<button class="h top g14" style="width:100%;padding:9px 0" ${tap(() => { A.state('open', { who: '' }).who = name; store.path.push({ name: 'open' }) }, 'open.person')}><span style="width:30px" class="fix">${avatar(name, 30)}</span><span class="v g4 grow">${now.length ? each(now, x => `<span class="s17 w4">${esc(x.title)}</span>`) : `<span class="s17 w4 muted">${X('Nothing in progress', 'Ei mitään työn alla')}</span>`}<span class="detail">${rest ? X(`${rest} more open`, `${rest} muuta kesken`) : X('Nothing else open', 'Ei muuta kesken')}</span></span></button>`
  }
  return `<div class="v">${heading(D('In progress now', 'Työn alla nyt'), `<button ${tap(() => { A.state('open', { who: '' }).who = ''; store.path.push({ name: 'open' }) }, 'open.all')}>${T('See all')}</button>`)}${row(store.partner)}${row(store.me)}</div>`
    + when(looks.length, () => `<div class="v">${each(looks, m => `<button class="panel h g14" style="width:100%" ${tap(() => store.path.push({ name: 'message', id: m.id }), 'message.look')}><span class="w22 violet">${icon('bubble.left', 18)}</span><span class="v g3 grow"><span class="s16 w4">${X(`${store.partner} asks: does this look right?`, `${store.partner} kysyy: onko tämä hyvä?`)}</span><span class="detail">${esc([m.to, m.about].filter(Boolean).join(' · '))}</span></span>${icon('chevron.right', 13, 'muted', 2)}</button>`)}</div>`)
}
PAGES.open = (route, { back, key }) => {
  const { store } = A, s = A.state('open', { who: '' }), all = openThings(store).filter(x => !s.who || x.who === s.who)
  const groups = [['doing', D('In progress', 'Työn alla')], ['waiting', D('Waiting for a reply', 'Odottaa vastausta')], ['next', D('Not started', 'Aloittamatta')]].map(([state, title]) => [title, all.filter(x => x.state === state)]).filter(g => g[1].length)
  return navBar({ back }) + scroll(key, `<div class="page edge v g24"><div class="v g12"><h1 class="t-page">${X('Open', 'Kesken')}</h1><p class="s15 w4 muted">${X('Everything unfinished, whoever has it. You both see the same.', 'Kaikki keskeneräinen, olipa se kummalla tahansa. Näette molemmat saman.')}</p>${segments([['', L('Everyone')], [store.partner, store.partner], [store.me, store.me]], s.who, v => { s.who = v }, 'open.who')}</div>
    ${each(groups, ([title, list]) => `<div class="v">${heading(title, `<span>${list.length}</span>`)}${each(list, x => `<button class="row" ${tap(x.open, 'open.thing')}><span class="w22 muted">${icon(x.ic, 17)}</span>${rowText({ title: x.title, detail: x.detail, owner: x.who })}</button>`)}</div>`)}
    ${when(!groups.length, `<p class="s15 w4 muted">${T('Nothing open. Nice.')}</p>`)}</div>`)
}
