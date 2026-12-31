// Merge conflicts on the canvas: both versions of each view a conflict touches, and buttons to keep one or parts of each. canvas.js starts it.
// The bridge finds the conflicts and writes what's picked. See Tools/canvas_merge.py.
'use strict'

/// What every element of every view looks like, so two versions can be told apart. Runs in a page that shows one version.
async function looks() {
  const found = {}, phone = document.querySelector('#phone')
  for (const [n, s] of SCREENS.entries()) {
    show(live, s)
    found[s.id] = [...phone.querySelectorAll('*')].map(el => {
      const style = getComputedStyle(el), own = [...el.childNodes].filter(c => c.nodeType === 3).map(c => c.data).join('')
      return [el.tagName, own, el.tagName === 'path' ? el.getAttribute('d') : '', ...['color', 'backgroundColor', 'fontSize', 'fontWeight', 'fontFamily', 'lineHeight', 'paddingTop', 'paddingLeft', 'marginTop', 'marginBottom', 'gap', 'borderRadius', 'borderColor', 'opacity', 'boxShadow', 'display'].map(p => style[p])].join('|')
    })
    if (n % 8 === 7) await new Promise(done => setTimeout(done))
  }
  show(live, current)
  return found
}

const Merge = {
  /// The conflicts the bridge found, which one is shown, and what was picked for each part of them:
  /// o is yours, t theirs, b both, and v a value of one's own as UTF-8 in hex.
  plan: null,
  n: 0,
  picks: [],
  /// For each conflict, the views where its two versions differ and which elements of them do.
  seen: new Map(),
  branches: null,
  busy: '',
  told: null,

  async call(body, wait) {
    this.busy = wait
    this.side()
    try { return await Notes.call(body) } catch (error) { this.told = { bad: true, text: error.message }; return null } finally { this.busy = ''; this.side() }
  },
  async choose() { this.told = null; const found = await this.call({ do: 'branches' }, 'Looking for branches…'); if (found) { this.branches = found.branches; this.side() } },
  async start(branch = null) {
    this.told = null
    const plan = await this.call({ do: 'merge-plan', branch }, 'Looking for conflicts…')
    if (!plan) return
    const before = saved.get('merge')
    const parts = plan.conflicts.flatMap(c => c.parts)
    Object.assign(this, { plan, n: 0, picks: before?.key === plan.key && before.picks.length === parts.length ? before.picks : parts.map(() => null), branches: null })
    this.seen.clear()
    this.side()
    if (!plan.conflicts.length) return
    this.go(this.next())
  },
  stop() { this.plan = null; this.told = null; if (Compare.merge) Compare.close(); this.side() },

  parts(n = this.n) { return this.plan.conflicts[n].parts },
  done(n) { return this.parts(n).every(p => this.picks[p.n]) },
  left() { return this.plan ? this.plan.conflicts.filter((_, n) => !this.done(n)).length : 0 },
  /// The first conflict with something to pick, or the first one.
  next() { return Math.max(0, this.plan.conflicts.findIndex((_, n) => !this.done(n))) },
  /// Whether the conflict shown has parts of both versions, or a value of one's own.
  mixed() {
    const found = new Set(this.parts().map(p => this.picks[p.n] ?? null))
    return !(found.size === 1 && [null, 'o', 't'].includes([...found][0]))
  },
  /// The address of the page with these picks, or with the whole of one conflict from a side.
  address(side = null, n = this.n) {
    const own = new Set(side ? this.parts(n).map(p => p.n) : []), t = now()
    const picks = this.picks.map((p, i) => own.has(i) ? side : p ?? 'o').join('-')
    return `/merge/${this.plan.key}/${picks || 'o'}/html/index.html?bare&lang=${LANG}&now=${dayText(t)}T${pad(t.getHours())}:${pad(t.getMinutes())}:00`
  },
  go(n) {
    this.n = n
    Compare.open(null, this)
    this.draw()
    this.find(n)
  },
  /// Which views show the conflict: both versions draw every view, and their elements are compared.
  async find(n) {
    const { plan } = this, conflict = plan.conflicts[n]
    if (this.seen.has(n) || !conflict.canvas) { this.land(n); return }
    const looksOf = side => new Promise((done, fail) => {
      const frame = document.createElement('iframe')
      frame.className = 'looking'
      frame.src = this.address(side, n) + '#view-home'
      const end = work => { clearTimeout(late); work(); frame.remove() }, late = setTimeout(() => end(() => fail(new Error('One version doesn’t open.'))), 40000)
      frame.onload = async () => { try { await frame.contentDocument.fonts.ready; const found = await frame.contentWindow.looks(); end(() => done(found)) } catch { end(() => fail(new Error('One version doesn’t open. Its code has an error.'))) } }
      document.body.append(frame)
    })
    try {
      const [a, b] = await Promise.all([looksOf('o'), looksOf('t')]), views = new Map()
      for (const s of SCREENS) {
        const x = a[s.id], y = b[s.id]
        if (!x || !y || x.length !== y.length) { views.set(s.id, null); continue }
        const differ = x.flatMap((look, i) => look === y[i] ? [] : [i])
        if (differ.length) views.set(s.id, differ)
      }
      if (this.plan === plan) this.seen.set(n, views)
    } catch (error) { if (this.plan === plan) this.seen.set(n, Object.assign(new Map(), { error: error.message })) }
    if (this.plan === plan && this.n === n) this.land(n)
  },
  land(n) {
    const views = this.seen.get(n), app = [...views?.keys() ?? []].filter(id => !inSystem(byID(id)))
    if (views?.size && !views.has(current.id)) { open(app[0] ?? views.keys().next().value); if (!Compare.on) this.go(n) }
    this.draw()
    this.outline()
  },
  /// Marks what differs in both versions.
  outline() {
    const differ = this.seen.get(this.n)?.get(current.id)
    if (!differ || !Compare.merge) return
    for (const frame of document.querySelectorAll('#compare iframe')) {
      const page = frame.contentDocument, all = [...page?.querySelectorAll('#phone *') ?? []], els = new Set(differ.map(i => all[i]).filter(Boolean))
      if (!page?.head) continue
      // The outermost ones are enough.
      for (const el of els) if (!el.closest('svg svg') && ![...els].some(o => o !== el && o.contains(el)) && !el.matches('.screen, .scroll, .body')) el.setAttribute('data-differs', '')
      if (!page.querySelector('#differs')) page.head.insertAdjacentHTML('beforeend', '<style id="differs">[data-differs] { outline: 2px solid #F2C14E; outline-offset: 4px; border-radius: 5px }</style>')
    }
  },
  /// The whole conflict from one side goes on to the next one. A part stays, so the mix can be looked at.
  pick(side, part = null) {
    for (const p of part === null ? this.parts() : [{ n: part }]) this.picks[p.n] = side === 'mix' ? p.by ?? this.picks[p.n] : side
    saved.set('merge', { key: this.plan.key, picks: this.picks })
    this.side()
    if (part === null && side !== 'mix' && this.left()) this.go(this.next()); else Compare.mixed()
  },
  /// A value typed or chosen in place of both versions.
  own(input) {
    const n = +input.dataset.bit, { own } = this.parts().find(p => p.n === n), value = own.kind === 'colour' ? input.value.slice(1).toUpperCase() : input.value.trim().replace(own.kind === 'number' ? ',' : /$^/, '.')
    const fits = { number: /^\d{1,5}(\.\d{1,3})?$/, colour: /^[0-9A-F]{6}$/, text: /^[^"'\\`<>{}$\x00-\x1f]{1,200}$/ }[own.kind].test(value)
    if (!fits) { toast(own.kind === 'number' ? 'Write a number, such as 24' : 'Quotes, brackets and line breaks can’t be used here'); this.draw(); return }
    this.pick(value === own.ours ? 'o' : value === own.theirs ? 't' : 'v' + [...new TextEncoder().encode(value)].map(b => b.toString(16).padStart(2, '0')).join(''), n)
  },
  written(n) { const pick = this.picks[n]; return pick?.[0] === 'v' ? new TextDecoder().decode(new Uint8Array(pick.slice(1).match(/../g).map(b => parseInt(b, 16)))) : null },
  async finish() {
    const { plan } = this, done = await this.call({ do: 'merge', key: plan.key, picks: this.picks.join('-') }, 'Merging…')
    if (!done) { toast(this.told.text); this.draw(); return }
    saved.set('merge', null)
    this.stop()
    this.told = { bad: !!done.problem, text: (done.problem ? `Merged, but the check found something to fix:\n${done.problem}` : 'Merged into your files. Look through it, then commit it in Git.') + (done.record ? `\nYour picks are in ${done.record}.` : '') }
    try { sessionStorage.setItem('huushold.merged', JSON.stringify(this.told)) } catch { /* private window */ }
    Notes.poll()
    this.side()
  },
  async undo() { const done = await this.call({ do: 'merge-undo' }, 'Undoing…'); if (done) { this.told = null; try { sessionStorage.removeItem('huushold.merged') } catch { /* private window */ } toast('Back as it was before the merge') } Notes.poll() },

  // MARK: What's on the page

  names() { return this.plan.names },
  /// One side's code of a part, with the rest of its line. Each file once.
  code(part, side) {
    return this.plan.conflicts[this.n].hunks.map(({ file, pieces }) => {
      const text = pieces.map(p => typeof p === 'string' ? p : p[side]), short = (s, end) => s.length <= 70 ? s : end ? '…' + s.slice(-70) : s.slice(0, 70) + '…'
      const found = pieces.flatMap((p, i) => {
        if (p.part !== part) return []
        const before = text.slice(0, i).join('').split('\n').at(-1).trimStart(), rest = text.slice(i + 1).join('').split('\n')[0], own = text[i].trim() ? text[i].replace(/\n$/, '') : ''
        const whole = pieces[i].ours.endsWith('\n') || pieces[i].theirs.endsWith('\n')
        return own ? [`${esc(short(before, true))}<mark>${esc(before ? own : own.trimStart())}</mark>${text[i].endsWith('\n') ? '' : esc(short(rest))}`] : !whole && (before || rest.trim()) ? [`<i>without</i> ${esc(pieces[i][side === 'ours' ? 'theirs' : 'ours'].trim())}`] : []
      })
      return pieces.some(p => p.part === part) ? `<small>${esc(file)}</small><pre>${found.join('\n') || '<i>left out</i>'}</pre>` : ''
    }).join('')
  },
  /// A value to write in place of both, when the versions differ by only a number, a colour or a text.
  input({ n, own }) {
    if (!own) return ''
    const value = this.written(n), is = value ?? (this.picks[n] === 't' ? own.theirs : own.ours), kind = own.kind
    return `<label class="${value === null ? '' : 'on'}">${value === null ? 'Or your own' : '✓ Your own'} <input data-bit="${n}" ${kind === 'colour' ? `type="color" value="#${esc(is)}"` : kind === 'number' ? `type="number" step="any" min="0" value="${esc(is)}"` : `type="text" maxlength="200" value="${esc(is)}"`} aria-label="Your own ${kind}">${kind === 'colour' && value !== null ? `<code>#${esc(value)}</code>` : ''}</label>`
  },
  /// Under the two versions: the code of both, and the buttons.
  draw() {
    const foot = document.querySelector('#compare .conflict')
    if (!foot || !this.plan) return
    const { conflicts, names, branch } = this.plan, conflict = conflicts[this.n], { parts } = conflict, many = parts.length > 1, views = this.seen.get(this.n), left = this.left(), at = foot.scrollTop
    const whole = name => name === 'Yours' ? 'All yours' : `All of ${name === 'The other branch' ? 'the other branch' : name}`
    const all = side => parts.every(p => this.picks[p.n] === side), open = parts.filter(p => !this.picks[p.n]).length
    const ids = [...views?.keys() ?? []], where = !conflict.canvas ? 'Only in the code. No view on the canvas shows it.' : !views ? 'Looking for the views where it shows…' : views.error ?? (ids.length ? '' : 'Both versions look the same on the canvas.')
    const alone = conflict.canvas !== conflict.app && (conflict.canvas ? 'The app’s code has no conflict here, so check that it matches what you keep.' : conflict.app ? 'The canvas is brought in step with what you keep.' : '')
    const button = (side, name, n = '') => { const on = n === '' ? all(side) : this.picks[n] === side; return `<button data-merge="pick" data-side="${side}" data-bit="${n}" aria-pressed="${on}">${on ? '✓ ' : ''}${esc(on ? name.replace('Keep ', 'Keeping ') : name)}</button>` }
    const row = p => `<div class="part"><div class="choices">${[['o', 'ours'], ['t', 'theirs']].map(([key, side]) => `<div class="${this.picks[p.n] === key || this.picks[p.n] === 'b' ? 'on' : ''}"><header><b>${esc(names[side])}</b>${many ? button(key, 'Keep this part', p.n) : button(key, 'Keep this')}</header>${this.code(p.n, side)}</div>`).join('')}</div>
      ${p.own || p.both || conflict.canvas && conflict.app && p.canvas !== p.app ? `<div class="more">${this.input(p)}${p.both ? button('b', 'Keep both, one after the other', p.n) : ''}${conflict.canvas && conflict.app && p.canvas !== p.app ? `<span class="where">${p.app ? 'Only in the app’s code' : 'Only on the canvas'}</span>` : ''}</div>` : ''}</div>`
    foot.innerHTML = `<div class="top"><b>Conflict ${this.n + 1} of ${conflicts.length}</b><span class="picks">${conflicts.map((_, i) => `<button data-merge="go" data-n="${i}" class="${i === this.n ? 'on' : ''} ${this.done(i) ? 'picked' : ''}" aria-label="Conflict ${i + 1}${this.done(i) ? ', picked' : ''}"></button>`).join('')}</span>
      ${ids.length ? `<label>Shows in ${ids.length} ${ids.length === 1 ? 'view' : 'views'} <select aria-label="View">${ids.includes(current.id) ? '' : '<option value="">Other view</option>'}${ids.map(id => `<option value="${id}" ${id === current.id ? 'selected' : ''}>${esc(byID(id).group === SYSTEM ? 'Design system: ' + byID(id).title : byID(id).title)}</option>`).join('')}</select></label>` : `<span class="where">${esc(where)}</span>`}
      <span class="spacer"></span>${left ? `<span class="where">${left} left to pick</span>${open ? '' : '<button class="main" data-merge="show">Next conflict</button>'}` : `<button class="main" data-merge="finish" ${this.busy ? 'disabled' : ''}>${this.busy ? 'Merging…' : branch ? `Merge ${esc(branch)}` : 'Write the picks'}</button>`}</div>
      ${alone ? `<p class="where">${esc(alone)}</p>` : ''}
      ${many ? `<div class="all"><span>${parts.length} parts${open && open < parts.length ? `, ${open} left` : ''}. Pick each one, or</span>${button('o', whole(names.ours))}${button('t', whole(names.theirs))}${parts.some(p => p.by === 'o') && parts.some(p => p.by === 't') ? '<button data-merge="pick" data-side="mix" data-bit="">Take both changes</button>' : ''}</div>` : ''}
      ${parts.map(row).join('')}`
    foot.scrollTop = at
    Compare.look()
  },
  /// In the column at the side.
  side() {
    const el = $('#merge'), state = Notes.state?.merge
    if (!el) return
    el.hidden = !state && !this.told
    const { plan, told } = this, left = this.left()
    if (told === null) try { this.told = JSON.parse(sessionStorage.getItem('huushold.merged')) } catch { /* private window */ }
    el.innerHTML = `<h2>Merge</h2>${this.told ? `<p class="${this.told.bad ? 'bad' : 'said'}">${esc(this.told.text)}</p>` : ''}` + (this.busy ? `<p class="busy">${esc(this.busy)}</p>`
      : plan ? (plan.conflicts.length ? `<p>${left ? `${left} of ${plan.conflicts.length} conflicts left to pick` : 'Every conflict is picked'}${plan.branch ? ` before merging <code>${esc(plan.branch)}</code>` : ''}.</p><div class="actions"><button data-merge="show">${left ? 'Pick' : 'Look through'}</button><button data-merge="stop">Not now</button></div>`
        : `<p>No conflicts. <code>${esc(plan.branch ?? '')}</code> changes ${plan.files} ${plan.files === 1 ? 'file' : 'files'}.</p><div class="actions"><button data-merge="finish">Merge</button><button data-merge="stop">Not now</button></div>`)
      : state?.stopped.length ? `<p>Git stopped on conflicts in ${state.stopped.length} ${state.stopped.length === 1 ? 'file' : 'files'}.</p><div class="actions"><button data-merge="start">Pick on the canvas</button></div>`
      : this.branches ? (this.branches.length ? `<p>See what conflicts before anything is merged.</p><div class="actions"><select id="branch" aria-label="Branch">${this.branches.map(b => `<option>${esc(b)}</option>`).join('')}</select><button data-merge="branch">Look</button></div>` : '<p>No other branch has anything new.</p>')
      : `<p>Bring in another branch, and pick between versions where both changed the same thing.</p><div class="actions"><button data-merge="choose">Choose a branch</button>${state?.undo ? '<button data-merge="undo">Undo the merge</button>' : ''}</div>`)
  },
  do: {
    choose() { this.choose() }, start() { this.start() }, branch() { this.start($('#branch').value) }, stop() { this.stop() }, undo() { this.undo() }, finish() { this.finish() },
    show() { this.go(this.next()) }, go(button) { this.go(+button.dataset.n) }, pick(button) { this.pick(button.dataset.side, button.dataset.bit === '' ? null : +button.dataset.bit) },
  },
  begin() {
    document.addEventListener('click', event => { const button = event.target.closest('[data-merge]'); if (button) this.do[button.dataset.merge].call(this, button) })
    $('#compare').addEventListener('change', ({ target }) => { if (target.matches('.conflict select') && target.value) open(target.value); if (target.matches('.conflict input[data-bit]')) this.own(target) })
  },
}
