// Before and after on top of each other, and where each part of the design system is used. canvas.js starts these.
'use strict'

/// Part of the page that shows one earlier view for Compare: only the phone, nothing kept, nothing asked.
const BARE = query.has('bare')

// MARK: Onion skin

const Compare = {
  on: false,
  /// The change Claude made that is being compared, or null for the values tried under Design.
  job: null,
  mode: saved.get('compare', 'onion'),
  mix: 50,

  /// The merge conflicts being picked, when it's those that are compared.
  merge: null,
  open(job = null, merge = null) {
    if (!job && !merge && !Object.keys(changed).length) { toast('Change a value first'); return }
    Object.assign(this, { on: true, job, merge })
    const { ours: before, theirs: after } = merge?.names() ?? { ours: 'Before', theirs: 'After' }
    document.body.classList.add('comparing')
    $('#compare').innerHTML = `<header><b></b><span class="switch" role="group" aria-label="How to compare">${[['onion', 'Onion skin'], ['difference', 'Differences'], ['side', 'Side by side']].map(([mode, title]) => `<button data-mode="${mode}">${title}</button>`).join('')}</span>
      <label class="mix">${esc(before)} <input type="range" min="0" max="100" value="${this.mix}" aria-label="${esc(before)} to ${esc(after)}"> ${esc(after)}</label><span class="spacer"></span><button data-close>Close</button></header>
      <div class="pair"><figure><div class="before"></div><figcaption>${esc(before)}</figcaption></figure>${merge ? '<figure class="mixed"><div class="now"></div><figcaption>Your mix</figcaption></figure>' : ''}<figure><div class="after"><div class="phone" inert></div></div><figcaption>${esc(after)}</figcaption></figure></div>${merge ? '<div class="conflict"></div>' : ''}`
    this.after = merge ? null : new App($('#compare .after .phone'), { frame: true })
    this.show()
  },
  close() { this.on = false; $('#compare').classList.remove('mixing'); this.after = this.before = this.merge = null; document.body.classList.remove('comparing'); $('#compare').innerHTML = ''; if (view === 'canvas') { reveal(current); Notes.measure() } },
  /// Draws the current view in both versions.
  show() {
    if (!this.on) return
    $('#compare header b').textContent = current.title
    const holder = $('#compare .before')
    if (this.merge) {
      for (const [box, side] of [[holder, 'o'], [$('#compare .after'), 't']]) {
        box.innerHTML = `<iframe src="${esc(this.merge.address(side))}#view-${current.id}"></iframe>`
        box.firstChild.onload = () => this.merge?.outline()
      }
      this.mixed()
      return
    }
    show(this.after, current)
    if (this.job) {
      // The earlier files are served by the bridge, at the same minute as here.
      const t = now(), at = `${dayText(t)}T${pad(t.getHours())}:${pad(t.getMinutes())}:00`
      holder.innerHTML = `<iframe title="Before" src="/before/${encodeURIComponent(this.job)}/html/index.html?bare&lang=${LANG}&now=${at}#view-${current.id}"></iframe>`
    } else {
      holder.innerHTML = '<div class="phone" inert></div>'
      for (const name in original) holder.firstElementChild.style.setProperty('--' + name, original[name])
      show(this.before = new App(holder.firstElementChild, { frame: true }), current)
    }
    this.look()
  },
  /// The two versions of a merge conflict put together from parts, between them.
  mixed() {
    const box = $('#compare .now'), on = this.merge.mixed()
    if (on && !$('#compare').classList.contains('mixing')) this.mode = 'side'
    $('#compare').classList.toggle('mixing', on)
    const src = on ? `${this.merge.address()}#view-${current.id}` : ''
    if ((box.firstChild?.getAttribute('src') ?? '') !== src) {
      box.innerHTML = on ? `<iframe src="${esc(src)}"></iframe>` : ''
      if (on) box.firstChild.onload = () => this.merge?.outline()
    }
    this.merge.draw()
    this.look()
  },
  look() {
    const box = $('#compare'), { mode } = this
    if (!this.on) return
    box.dataset.mode = mode
    for (const b of box.querySelectorAll('[data-mode]')) b.classList.toggle('on', b.dataset.mode === mode)
    const room = box.querySelector('.pair'), size = Math.min(1, (room.clientHeight - 46) / 932, (room.clientWidth - 40) / (mode !== 'side' ? 430 : box.classList.contains('mixing') ? 1370 : 900))
    box.style.setProperty('--size', size)
    box.querySelector('.after').style.opacity = mode === 'onion' ? this.mix / 100 : 1
  },
  /// Scrolls both versions the same way.
  scroll(by) { for (const page of this.merge ? [...document.querySelectorAll('#compare iframe')].map(f => f.contentDocument) : [$('#compare .after'), this.job ? $('#compare iframe')?.contentDocument : $('#compare .before')]) for (const s of page?.querySelectorAll('.scroll') ?? []) s.scrollTop += by },
  start() {
    const box = $('#compare')
    box.addEventListener('click', event => {
      const button = event.target.closest('button')
      if (button?.dataset.mode) { this.mode = button.dataset.mode; saved.set('compare', this.mode); this.look() }
      if (button && 'close' in button.dataset) this.close()
    })
    box.addEventListener('input', ({ target }) => { if (!target.matches('.mix input')) return; this.mix = +target.value; this.look() })
    box.addEventListener('wheel', event => { if (event.target.closest('.conflict')) return; event.preventDefault(); this.scroll(event.deltaY) }, { passive: false })
    addEventListener('keydown', event => { if (this.on && event.key === 'Escape') { event.stopImmediatePropagation(); this.close() } }, true)
    addEventListener('resize', () => this.look())
  },
}

// MARK: Links between the screens and the design system

const Links = {
  using: null,
  /// The parts and colours an element is made of, nearest first.
  of(el, phone) {
    const found = []
    for (let at = el; at && at !== phone; at = at.parentElement) for (const link of SYSTEM_PARTS) if (at.matches(link.selector) && !found.includes(link)) found.push(link)
    const style = getComputedStyle(el), hex = value => { const n = value.match(/[\d.]+/g)?.map(Number) ?? []; return n.length === 3 || n[3] === 1 ? '#' + n.slice(0, 3).map(v => Math.round(v).toString(16).padStart(2, '0')).join('').toUpperCase() : '' }
    const names = [['color', ['ink', 'paper']], ['background-color', ['snow']]].map(([property, first]) => { const is = hex(style.getPropertyValue(property)); return is && [...first, ...Object.keys(VALUES[0][1])].find(name => token(name).toUpperCase() === is) }).filter(Boolean)
    return [...found.slice(0, 3), ...[...new Set(names)].map(name => ({ name, board: 'ds-colours', colour: true }))]
  },
  /// What a part of a board is, when a note is on the design system itself.
  piece: el => SYSTEM_PARTS.find(p => p.name === el?.closest('[data-piece]')?.dataset.piece),
  views: part => [...stills].filter(([id, { el }]) => !inSystem(byID(id)) && el.querySelector('.phone').querySelector(part.selector)).map(([id]) => id),
  buttons(links) { return links.map(l => `<button data-part="${esc(l.name)}" data-board="${l.board}">${l.colour ? `<i style="background:var(--${l.name})"></i>` : ''}${esc(l.name)}</button>`).join('') },

  /// To a part's place on its board.
  go(name, id) {
    this.show(null)
    open(id, 'canvas')
    setTimeout(() => {
      const el = [...stills.get(id).el.querySelectorAll('[data-piece]')].find(e => e.dataset.piece === name)
      if (!el) return
      const box = el.getBoundingClientRect(), page = $('#canvas').getBoundingClientRect()
      if (box.bottom > page.bottom - 40 || box.top < page.top) { camera.y += page.top + page.height / 3 - box.top; move() }
      el.classList.add('found')
      setTimeout(() => el.classList.remove('found'), 2600)
    }, 60)
  },
  /// Only the views that use a part, with each place marked. Null shows everything again.
  show(name) {
    const part = SYSTEM_PARTS.find(p => p.name === name) ?? null
    if (!part && !this.using) return
    this.using = part
    if (part) {
      $('#search').value = ''
      const ids = this.views(part)
      if (!ids.length) { this.using = null; toast('No view on the canvas uses it'); return }
      if (inSystem(current)) location.hash = '#canvas-' + ids[0]
    }
    $('#using-style').textContent = part ? `.still .phone :is(${part.selector}) { outline: 3px solid var(--note); outline-offset: 3px; border-radius: 4px }` : ''
    setTimeout(() => { list(); if (view === 'canvas') part ? fitAll() : reveal(current) }, 30)
  },
  bar() { const { using } = this, el = $('#using'); el.hidden = !using; if (using) el.innerHTML = `<b>${esc(using.name)}</b> in ${this.views(using).length} views <button data-part="${esc(using.name)}" data-board="${using.board}">Design system</button><button data-part-off>Show all</button>` },
  /// At the side, for the board that is open.
  about() { return SYSTEM_PARTS.filter(p => p.board === current.id).map(p => { const n = this.views(p).length; return `<button data-used="${esc(p.name)}" ${n ? '' : 'disabled'}><span>${esc(p.name)}</span><small>${n} views</small></button>` }).join('') },
  start() {
    document.addEventListener('click', event => {
      const button = event.target.closest('button')
      if (!button) return
      if (button.dataset.part) this.go(button.dataset.part, button.dataset.board)
      if (button.dataset.used) this.show(button.dataset.used)
      if ('partOff' in button.dataset) this.show(null)
    }, true)
  },
}
