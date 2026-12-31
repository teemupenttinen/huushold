// Merge conflicts on the canvas: both versions of each view a conflict touches, and a button to keep one. canvas.js starts it.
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
  /// The conflicts the bridge found, which one is shown, and what was picked: o is yours, t theirs, b both.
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
    Object.assign(this, { plan, n: 0, picks: before?.key === plan.key ? before.picks : plan.conflicts.map(() => null), branches: null })
    this.seen.clear()
    this.side()
    if (!plan.conflicts.length) return
    this.go(Math.max(0, this.picks.indexOf(null)))
  },
  stop() { this.plan = null; this.told = null; if (Compare.merge) Compare.close(); this.side() },

  /// The address of the page with these picks, with one conflict turned to a side.
  address(side, n = this.n) {
    const picks = this.picks.map((p, i) => i === n ? side : p ?? 'o').join(''), t = now()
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
  pick(side) {
    this.picks[this.n] = side
    saved.set('merge', { key: this.plan.key, picks: this.picks })
    const next = this.picks.indexOf(null)
    this.side()
    if (next >= 0) this.go(next); else this.draw()
  },
  async finish() {
    const { plan } = this, done = await this.call({ do: 'merge', key: plan.key, picks: this.picks.join('') }, 'Merging…')
    if (!done) { toast(this.told.text); this.draw(); return }
    saved.set('merge', null)
    this.stop()
    this.told = { bad: !!done.problem, text: done.problem ? `Merged, but the check found something to fix:\n${done.problem}` : 'Merged into your files. Look through it, then commit it in Git.' }
    try { sessionStorage.setItem('huushold.merged', JSON.stringify(this.told)) } catch { /* private window */ }
    Notes.poll()
    this.side()
  },
  async undo() { const done = await this.call({ do: 'merge-undo' }, 'Undoing…'); if (done) { this.told = null; try { sessionStorage.removeItem('huushold.merged') } catch { /* private window */ } toast('Back as it was before the merge') } Notes.poll() },

  // MARK: What's on the page

  names() { return this.plan.names },
  /// Under the two versions: the code of both, and the buttons.
  draw() {
    const foot = document.querySelector('#compare .conflict')
    if (!foot || !this.plan) return
    const { conflicts, names, branch } = this.plan, conflict = conflicts[this.n], pick = this.picks[this.n], views = this.seen.get(this.n), left = this.picks.filter(p => !p).length
    const ids = [...views?.keys() ?? []], where = !conflict.canvas ? 'Only in the code. No view on the canvas shows it.' : !views ? 'Looking for the views where it shows…' : views.error ?? (ids.length ? '' : 'Both versions look the same on the canvas.')
    const alone = conflict.canvas !== conflict.app && (conflict.canvas ? 'The app’s code has no conflict here, so check that it matches what you keep.' : conflict.app ? 'The canvas is brought in step with what you keep.' : '')
    const code = side => conflict.hunks.map(h => `<small>${esc(h.file)}</small><pre>${esc(h[side].trim() || '(nothing)')}</pre>`).join('')
    foot.innerHTML = `<div class="top"><b>Conflict ${this.n + 1} of ${conflicts.length}</b><span class="picks">${conflicts.map((_, i) => `<button data-merge="go" data-n="${i}" class="${i === this.n ? 'on' : ''} ${this.picks[i] ? 'picked' : ''}" aria-label="Conflict ${i + 1}${this.picks[i] ? ', picked' : ''}"></button>`).join('')}</span>
      ${ids.length ? `<label>Shows in ${ids.length} ${ids.length === 1 ? 'view' : 'views'} <select aria-label="View">${ids.includes(current.id) ? '' : '<option value="">Other view</option>'}${ids.map(id => `<option value="${id}" ${id === current.id ? 'selected' : ''}>${esc(byID(id).group === SYSTEM ? 'Design system: ' + byID(id).title : byID(id).title)}</option>`).join('')}</select></label>` : `<span class="where">${esc(where)}</span>`}
      <span class="spacer"></span>${left ? `<span class="where">${left} left to pick</span>` : `<button class="main" data-merge="finish" ${this.busy ? 'disabled' : ''}>${this.busy ? 'Merging…' : branch ? `Merge ${esc(branch)}` : 'Write the picks'}</button>`}</div>
      ${alone ? `<p class="where">${esc(alone)}</p>` : ''}
      <div class="choices">${[['o', 'ours'], ['t', 'theirs']].map(([key, side]) => `<div class="${pick === key ? 'on' : ''}"><header><b>${esc(names[side])}</b><button data-merge="pick" data-side="${key}" aria-pressed="${pick === key}">${pick === key ? '✓ Keeping this' : 'Keep this'}</button></header>${code(side)}</div>`).join('')}</div>
      ${conflict.both ? `<button data-merge="pick" data-side="b" aria-pressed="${pick === 'b'}">${pick === 'b' ? '✓ Keeping both' : 'Keep both, one after the other'}</button>` : ''}`
    Compare.look()
  },
  /// In the column at the side.
  side() {
    const el = $('#merge'), state = Notes.state?.merge
    if (!el) return
    el.hidden = !state && !this.told
    const { plan, told } = this, left = this.picks.filter(p => !p).length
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
    show() { this.go(Math.max(0, this.picks.indexOf(null))) }, go(button) { this.go(+button.dataset.n) }, pick(button) { this.pick(button.dataset.side) },
  },
  begin() {
    document.addEventListener('click', event => { const button = event.target.closest('[data-merge]'); if (button) this.do[button.dataset.merge].call(this, button) })
    $('#compare').addEventListener('change', ({ target }) => { if (target.matches('.conflict select') && target.value) open(target.value) })
  },
}
