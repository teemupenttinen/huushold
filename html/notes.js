// Notes on the canvas: pick a section or an element of any view, write about it, and have Claude on this computer answer or change it.
// Part of the page around the phone, not of the app. canvas.js starts it.
// With the bridge each note is a Markdown file in canvas-notes/. This browser keeps a copy, what is being typed, and everything when there's no bridge.
'use strict'

const Notes = {
  all: saved.get('notes', []),
  picking: false,
  /// The note whose card is open, why an answer didn't come, and what the bridge last said it was doing.
  open: null,
  errors: new Map(),
  state: null,
  removed: null,
  /// Where each note's element is, on the stage before zooming.
  boxes: new Map(),
  hovered: null,

  keep() { saved.set('notes', this.all.length ? this.all : null); if (this.filed && this.unsaved()) this.file(); try { this.open ? sessionStorage.setItem('huushold.note', this.open) : sessionStorage.removeItem('huushold.note') } catch { /* private window */ } },
  find(id) { return this.all.find(n => n.id === id) },
  phone(note) { return stills.get(note.screen)?.el.querySelector('.phone') },

  // MARK: Finding an element, and finding it again after the view is drawn anew

  text: el => (el.innerText ?? el.textContent ?? '').replace(/\s+/g, ' ').trim(),
  kind(el) {
    if (!el || el.matches('.phone')) return 'Whole view'
    for (const [selector, name] of [['.sheet', 'Sheet'], ['.dock', 'Tab bar'], ['.nav', 'Navigation bar'], ['.menu', 'Menu'], ['.alert', 'Alert'], ['.screen, .scroll', 'Page'], ['button', 'Button'], ['input, textarea', 'Field'], ['h1, h2, h3, .heading, .sec-head', 'Heading'], ['.avatar', 'Initial'], ['svg', 'Icon'], ['img, canvas', 'Picture']]) if (el.matches(selector)) return name
    return el.children.length ? 'Section' : 'Text'
  },
  name(el) {
    const kind = this.kind(el)
    if (['Whole view', 'Page', 'Tab bar'].includes(kind)) return kind
    const words = el.getAttribute('aria-label') || el.placeholder || this.text(el)
    return words ? `${kind} “${words.length > 48 ? words.slice(0, 47).trimEnd() + '…' : words}”` : kind
  },
  marks: el => ({ tag: el.tagName, cls: (el.getAttribute('class') ?? '').trim().split(/\s+/)[0], id: el.dataset?.id ?? '' }),
  /// The place of an element: the way down to it from the phone, and what it looks like in case the view changes.
  place(el, phone) {
    const path = []
    for (let at = el; at !== phone; at = at.parentElement) path.unshift([...at.parentElement.children].indexOf(at))
    return { path, ...this.marks(el), text: el === phone ? '' : this.text(el).slice(0, 200) }
  },
  locate(at, phone) {
    if (!phone?.firstElementChild) return null
    if (!at.path.length) return phone
    const alike = el => { const is = this.marks(el); return is.tag === at.tag && is.cls === at.cls && is.id === at.id }, worded = el => this.text(el).slice(0, 200) === at.text
    const there = at.path.reduce((el, n) => el?.children[n], phone), same = there && alike(there)
    if (same && worded(there)) return there
    // It moved: the one with the same words. In the other language the words differ, so its old place counts.
    return [...phone.querySelectorAll(at.tag)].find(el => alike(el) && worded(el)) ?? (same ? there : null)
  },
  /// Ancestors that look the same size are one step.
  around(el, phone) {
    const size = e => { const b = e.getBoundingClientRect(); return [b.left, b.top, b.width, b.height] }, was = size(el), z = camera.z
    let at = el
    while (at !== phone) { at = at.parentElement; if (size(at).some((v, n) => Math.abs(v - was[n]) > 2 * z)) return at }
    return el === phone ? null : phone
  },
  /// What is under the pointer. Stills are inert, so the one pointed at is let in for just this question.
  under(event) {
    const still = event.target.closest?.('.still'), phone = still?.querySelector('.phone')
    if (!phone) return null
    phone.inert = false
    let el = document.elementFromPoint(event.clientX, event.clientY)
    phone.inert = true
    if (!el || !phone.contains(el)) return { screen: still.dataset.id, phone, el: phone }
    el = el.closest('svg') ?? el
    return { screen: still.dataset.id, phone, el: el.matches('svg, i') ? el.closest('button') ?? el : el }
  },

  // MARK: On the canvas

  start() {
    this.layer = document.createElement('div')
    this.layer.id = 'marks'
    this.layer.innerHTML = '<div class="pick" hidden><span></span></div><div class="pins"></div><div class="note-card" role="dialog" aria-label="Note" hidden></div>'
    const canvas = $('#canvas')
    canvas.append(this.layer)
    this.card = this.layer.querySelector('.note-card')
    // The card scrolls, selects and types like any page, without moving the canvas.
    for (const kind of ['wheel', 'pointerdown', 'click', 'keydown']) this.card.addEventListener(kind, event => event.stopPropagation())
    this.card.addEventListener('click', event => { const button = event.target.closest('[data-note-do]'); if (button) this.do[button.dataset.noteDo].call(this, this.find(this.open), button) })
    this.card.addEventListener('input', ({ target }) => { const note = this.find(this.open); if (note) { note.draft = target.value; this.grow(target); this.keep() } })
    this.card.addEventListener('keydown', event => {
      if (event.key === 'Escape') this.show(null)
      if (event.key === 'Enter' && (event.metaKey || event.ctrlKey)) { event.preventDefault(); this.do[PUBLISHED ? 'save' : 'ask'].call(this, this.find(this.open)) }
    })
    canvas.addEventListener('pointermove', event => { if (this.picking && !event.buttons) this.hover(event.target.closest('#marks') ? null : this.under(event)) })
    canvas.addEventListener('pointerleave', () => this.hover(null))
    $('#notes').addEventListener('click', event => {
      const button = event.target.closest('button')
      if (button?.dataset.note) this.go(button.dataset.note)
    })
    addEventListener('keydown', event => { if (event.key === 'Escape' && !Compare.on) { if (this.open) this.show(null); else if (this.picking) this.pick(false) } })
    new ResizeObserver(() => this.measure()).observe($('#stage'))
    try { this.open = sessionStorage.getItem('huushold.note') } catch { /* private window */ }
    if (!this.find(this.open)) this.open = null
    for (const note of this.all) delete note.sending
    try { if (sessionStorage.getItem('huushold.picking')) this.pick(true) } catch { /* private window */ }
    this.list()
    this.draw()
    this.poll()
  },
  pick(on) {
    this.picking = on
    document.body.classList.toggle('noting', on)
    try { on ? sessionStorage.setItem('huushold.picking', 'yes') : sessionStorage.removeItem('huushold.picking') } catch { /* private window */ }
    $('[data-do=notes]').setAttribute('aria-pressed', on)
    if (!on) this.hover(null)
    this.list()
  },
  hover(target) { this.hovered = target; this.follow() },
  /// A click on the canvas. True when it was about notes.
  click(event) {
    const pin = event.target.closest('[data-note]')
    if (pin) { this.show(pin.dataset.note); this.bring(pin.dataset.note); return true }
    if (!this.picking) return false
    const target = this.under(event)
    if (!target) { this.show(null); return true }
    const at = this.place(target.el, target.phone), note = { id: this.newID(target.screen), screen: target.screen, at, from: at, label: this.name(target.el), turns: [], draft: '', created: Date.now() }
    this.show(null)
    this.all.push(note)
    this.hover(null)
    this.show(note.id)
    this.bring(note.id)
    return true
  },
  /// Opens a note's card and closes the one before. What was typed there is kept, and an empty note goes away.
  show(id) {
    const before = this.find(this.open)
    if (before && before.id !== id) { if (before.draft.trim()) this.say(before); else if (!before.turns.length && !before.version) this.all = this.all.filter(n => n !== before) }
    this.open = id
    this.keep()
    this.measure()
    this.list()
    this.draw(true)
  },
  /// To a note from the side, with its element in sight.
  go(id) {
    const note = this.find(id)
    if (!byID(note.screen)) { toast(`The view “${note.screen}” is no longer on the canvas`); return }
    this.show(id)
    if (view === 'canvas' && !stills.get(note.screen)?.el.hidden) { reveal(byID(note.screen)); this.bring(id) } else { if (stills.get(note.screen)?.el.hidden) { $('#search').value = ''; list() } open(note.screen, 'canvas'); setTimeout(() => this.bring(id), 50) }
  },
  bring(id) {
    const box = this.boxes.get(id), height = $('#canvas').clientHeight
    if (!box) return
    const y = camera.y + box.y * camera.z, right = camera.x + (box.x + box.w) * camera.z, left = right - box.w * camera.z
    if (y < 0 || y > height - 80) camera.y += height / 3 - y
    // Room for the card beside it, where there's enough width for both.
    const width = this.card.offsetWidth + 26, over = right + width - $('#canvas').clientWidth
    if (over > 0 && left - width < 0 && left - over > 8) camera.x -= over
    move()
  },

  measure() {
    const stage = $('#stage').getBoundingClientRect(), z = camera.z
    this.boxes.clear()
    if (stage.width) for (const note of this.all) {
      const phone = this.phone(note), frame = phone?.getBoundingClientRect()
      if (!frame?.width) continue
      const el = this.locate(note.at, phone), box = el?.getBoundingClientRect(), seen = box?.width > 0
      const is = seen ? box : frame, top = Math.min(Math.max(is.top, frame.top), frame.bottom - 20 * z), bottom = Math.max(top + 10 * z, Math.min(is.bottom, frame.bottom))
      this.boxes.set(note.id, { x: (is.left - stage.left) / z, y: (top - stage.top) / z, w: is.width / z, h: (bottom - top) / z, lost: !el })
    }
    this.follow()
  },
  /// Keeps marks and the card where their elements are, at the same size at every zoom.
  follow() {
    if (!this.layer) return
    const { x, y, z } = camera, pick = this.layer.querySelector('.pick'), canvas = $('#canvas')
    this.layer.querySelector('.pins').innerHTML = this.all.map((note, n) => { const box = this.boxes.get(note.id); return box ? `<button class="pin ${note.id === this.open ? 'on' : ''} ${note.job ? 'busy' : ''}" data-note="${esc(note.id)}" aria-label="Note ${n + 1}: ${esc(note.label)}" style="left:${x + (box.x + box.w) * z}px;top:${y + box.y * z}px">${n + 1}</button>` : '' }).join('')
    let box = null, label = ''
    if (this.hovered) {
      const at = this.hovered.el.getBoundingClientRect(), page = canvas.getBoundingClientRect()
      box = { left: at.left - page.left, top: at.top - page.top, width: at.width, height: at.height }
      label = this.name(this.hovered.el)
    } else if (this.boxes.get(this.open)) { const b = this.boxes.get(this.open); box = { left: x + b.x * z, top: y + b.y * z, width: b.w * z, height: b.h * z } }
    pick.hidden = !box
    if (box) { for (const side in box) pick.style[side] = box[side] + 'px'; pick.firstElementChild.textContent = label }
    const b = this.boxes.get(this.open)
    this.card.hidden = !b
    if (!b) return
    const width = this.card.offsetWidth, height = this.card.offsetHeight, right = x + (b.x + b.w) * z + 18, left = x + b.x * z - width - 18
    const onRight = right + width <= canvas.clientWidth - 8, onLeft = left >= 8, top = y + b.y * z, bottom = top + b.h * z
    // Beside it, or on a narrow screen under or over it.
    const at = onRight || onLeft ? top : bottom + 14 + height < canvas.clientHeight ? bottom + 14 : top - height - 14 > 0 ? top - height - 14 : top
    this.card.style.left = Math.max(8, Math.min(canvas.clientWidth - width - 8, onRight ? right : onLeft ? left : right)) + 'px'
    this.card.style.top = Math.max(8, Math.min(canvas.clientHeight - height - 8, at)) + 'px'
  },

  // MARK: The card and the list

  /// The few marks Claude uses in short answers. Everything else stays as text.
  rich: text => text.split(/```[^\n]*\n([\s\S]*?)```/).map((part, n) => n % 2 ? `<pre>${esc(part.trimEnd())}</pre>` : esc(part.trim()).replace(/`([^`\n]+)`/g, '<code>$1</code>').replace(/\*\*([^*\n]+)\*\*/g, '<b>$1</b>')).filter(Boolean).join('\n'),
  grow(field) { field.style.height = 'auto'; field.style.height = Math.min(180, field.scrollHeight + 2) + 'px'; this.follow() },
  draw(focus = false) {
    if (!this.layer) return
    const note = this.find(this.open)
    if (!note) { this.card.innerHTML = ''; this.follow(); return }
    const field = this.card.querySelector('textarea'), typing = focus || document.activeElement === field, caret = !focus && field ? [field.selectionStart, field.selectionEnd] : null
    const error = this.errors.get(note.id), busy = !!(note.job || note.sending), doing = this.state?.jobs[note.job], last = note.turns.at(-1), unanswered = last?.asked && !busy
    const phone = this.phone(note), el = this.locate(note.at, phone)
    this.card.innerHTML = `<header><b>${esc(note.label)}</b><button data-note-do="close" aria-label="Close">×</button></header>
      <p class="where">${esc(byID(note.screen)?.title ?? note.screen)}${el ? '' : ' · This part is no longer found in the view.'}</p>
      ${el ? this.system(note, el, phone) : ''}
      ${busy ? '' : `<div class="actions"><button data-note-do="wider" ${el && el !== phone ? '' : 'disabled'}>Select around</button><button data-note-do="narrower" ${el && note.at.path.length < note.from.path.length ? '' : 'disabled'}>Select inside</button></div>`}
      <div class="turns">${note.turns.map(turn => `<div class="${turn.by}">${turn.by === 'claude' ? `<small>Claude</small>${this.rich(turn.text)}${turn.files?.length ? `<small class="files">Changed ${turn.files.map(f => `<code>${esc(f.split('/').pop())}</code>`).join(' ')}</small>` : ''}${this.state?.jobs[turn.job]?.undo ? `<div class="actions"><button data-note-do="compare" data-job="${esc(turn.job)}">Compare</button>${turn.kind === 'preview' ? `<button data-note-do="apply" data-job="${esc(turn.job)}">Make it in the app</button>` : ''}<button data-note-do="revert" data-job="${esc(turn.job)}">Undo</button></div>` : ''}` : esc(turn.text)}</div>`).join('')}${busy ? `<p class="busy">${doing?.kind === 'preview' ? 'Making a preview' : doing?.kind === 'change' ? 'Changing html/ and the app' : 'Looking at the code'}${doing?.doing ? ' · ' + esc(doing.doing) : '…'}</p>` : ''}${error ? `<p class="bad">${esc(error)}</p>` : ''}</div>
      <textarea rows="2" aria-label="Note" placeholder="${note.turns.length ? 'Write more, or ask again' : 'Write a note, a question or a change'}">${esc(note.draft)}</textarea>
      <div class="actions">${PUBLISHED ? '' : busy ? '<button data-note-do="stop">Stop</button>' : `<button class="main" data-note-do="ask" title="⌘ or Ctrl + Enter">${unanswered ? 'Ask again' : 'Ask Claude'}</button><button data-note-do="preview" title="Changes only html/, to compare first">Preview</button><button data-note-do="change" title="Changes html/ and the SwiftUI code">Make the change</button>`}<button data-note-do="save">Save note</button><button data-note-do="remove">Delete</button></div>`
    const next = this.card.querySelector('textarea')
    this.grow(next)
    if (typing) { next.focus({ preventScroll: true }); if (caret) next.setSelectionRange(...caret); else next.setSelectionRange(next.value.length, next.value.length) }
    const turns = this.card.querySelector('.turns')
    turns.scrollTop = turns.lastElementChild?.matches('.claude') ? turns.lastElementChild.offsetTop - turns.offsetTop : turns.scrollHeight
  },
  list() {
    const written = this.all.filter(n => n.turns.length || n.draft)
    document.body.classList.toggle('has-notes', !!written.length || this.picking || !!this.removed)
    this.sync()
    $('#notes').innerHTML = `<h2>Notes</h2><p>${this.picking ? 'Click any part of a view to write about it. Esc stops.' : 'Click <b>Notes</b> above, then any part of a view.'} ${this.filed ? 'Notes are saved in <code>canvas-notes/</code>.' : 'Notes stay in this browser.'}${PUBLISHED ? ' Claude answers only in the copy on your own computer.' : ''}</p>${this.fileError ? `<p class="bad">Not saved in canvas-notes/ yet: ${esc(this.fileError)}</p>` : ''}${this.unread.length ? `<p class="bad">Not shown, because <code>view</code> is missing at the top: ${esc(this.unread.join(', '))}</p>` : ''}
      ${written.length || this.removed ? `<div class="actions">${written.length ? '<button data-do="copy-notes">Copy notes</button>' : ''}${this.removed ? '<button data-do="undo-note">Undo delete</button>' : ''}</div>` : ''}
      ${written.map(note => { const error = this.errors.get(note.id), said = note.turns.find(t => t.by === 'you')?.text ?? note.draft; return `<button class="note ${note.id === this.open ? 'on' : ''}" data-note="${esc(note.id)}"><small>${this.all.indexOf(note) + 1} · ${esc(byID(note.screen)?.title ?? note.screen)} · ${esc(note.label)}</small><span>${esc(said)}</span>${note.job ? '<small>Claude is on it…</small>' : error ? '<small class="bad">No answer</small>' : note.turns.at(-1)?.by === 'claude' ? `<small class="good">${note.turns.at(-1).files?.length ? 'Changed' : 'Claude answered'}</small>` : ''}</button>` }).join('')}`
  },
  /// What the picked part is in the design system, or where a part of the design system is used.
  system(note, el, phone) {
    const part = inSystem(byID(note.screen)) && Links.piece(el), links = part ? [] : inSystem(byID(note.screen)) ? [] : Links.of(el, phone)
    if (part) { const n = Links.views(part).length; return `<p class="system">Used in ${n} views ${n ? `<button data-used="${esc(part.name)}">Show them</button>` : ''}</p>` }
    return links.length ? `<p class="system">Design system: ${Links.buttons(links)}</p>` : ''
  },
  /// A note about the values tried under Design, which goes straight to Claude.
  values(text, tried) {
    const at = { path: [], tag: 'DIV', cls: 'phone', id: '', text: '' }, note = { id: this.newID('ds-colours'), screen: 'ds-colours', at, from: at, label: 'Design values', turns: [], draft: text, tried, created: Date.now() }
    this.all.push(note)
    this.begin(note, 'change')
    this.go(note.id)
  },
  refresh() { this.keep(); this.list(); this.draw(); this.measure() },

  // MARK: Writing and asking

  /// Moves what was typed into the note.
  say(note, asked = null) { const text = note.draft.trim(); if (text) note.turns.push({ by: 'you', text, asked }); note.draft = ''; return !!text },
  aim(note, el, phone) { note.at = this.place(el, phone); note.label = this.name(el); this.refresh(); this.bring(note.id) },
  do: {
    close() { this.show(null) },
    wider(note) { const phone = this.phone(note), el = this.locate(note.at, phone), next = el && this.around(el, phone); if (next) this.aim(note, next, phone) },
    /// One step back towards what was clicked first.
    narrower(note) {
      const phone = this.phone(note), el = this.locate(note.at, phone), first = this.locate(note.from, phone)
      if (!first || !el?.contains(first)) { toast('That part is no longer there'); return }
      let at = first
      for (let next = at; next && next !== el; next = this.around(next, phone)) { if (!el.contains(next)) break; at = next }
      this.aim(note, at, phone)
    },
    save(note) { if (this.say(note)) this.refresh(); else this.show(null) },
    remove(note) { if (note.job) { this.call({ do: 'stop', id: note.job }).catch(() => {}); delete note.job } this.errors.delete(note.id); this.removed = { note }; if (note.version) { this.gone[note.id] = note.version; saved.set('notes-gone', this.gone) } this.all = this.all.filter(n => n !== note); this.show(null) },
    stop(note) { if (note.job) this.call({ do: 'stop', id: note.job }).catch(error => toast(error.message)).then(() => this.poll()) },
    ask(note) { this.begin(note, 'ask') },
    change(note) { this.begin(note, 'change') },
    preview(note) { this.begin(note, 'preview') },
    compare(note, button) { current = byID(note.screen); Compare.open(button.dataset.job) },
    /// The preview was good: the same in SwiftUI.
    apply(note) { note.draft = 'Make this preview in the app too.'; this.begin(note, 'change') },
    revert(note, button) { this.undoChange(button.dataset.job) },
  },
  undo() {
    const { note } = this.removed
    delete this.gone[note.id]
    saved.set('notes-gone', this.gone)
    // Its file may be gone already, so it's saved as a new one.
    delete note.version
    delete note.saved
    this.all.push(note)
    this.order()
    this.removed = null
    this.show(note.id)
  },

  // MARK: Files in canvas-notes/

  /// Whether the bridge keeps the notes as files, why it couldn't, and files that aren't notes.
  filed: false,
  fileError: null,
  unread: [],
  /// Deleted here, with the version that was deleted, until the file is gone too.
  gone: saved.get('notes-gone', {}),

  newID: screen => `${screen}-${uid()}`.toLowerCase().replace(/[^a-z0-9]+/g, '-').slice(0, 70),
  order() { this.all.sort((a, b) => a.created - b.created) },
  /// What a file holds of a note. What is being typed and jobs under way stay in the browser.
  core: note => JSON.stringify([note.screen, note.label, note.at, note.from, note.turns.map(t => [t.by, t.text.trim(), t.asked ?? null, t.kind ?? null, t.job ?? null, t.files ?? []])]),
  unsaved() { return Object.keys(this.gone).length > 0 || this.all.some(n => n.turns.length && n.saved !== this.core(n)) },

  markdown(note) {
    // A line that would read as the file's own marks gets a backslash.
    const s = byID(note.screen), plain = text => text.trim().replace(/^(?=\\*(?:## (?:You|Claude)\s*$|<!-- \{|Changed: `))/gm, '\\')
    return `---\nview: ${note.screen}\npart: ${JSON.stringify(note.label)}\ncreated: ${new Date(note.created).toISOString()}\nat: ${JSON.stringify(note.at)}\nfrom: ${JSON.stringify(note.from)}\n---\n\n# ${s?.title ?? note.screen}: ${note.label}\n\nSwiftUI: ${s?.swift.map(n => '`' + n + '`').join(', ') ?? ''}\n` + note.turns.map(turn => {
      const more = Object.fromEntries(['asked', 'kind', 'job'].filter(k => turn[k]).map(k => [k, turn[k]]))
      return `\n## ${turn.by === 'claude' ? 'Claude' : 'You'}\n${Object.keys(more).length ? `<!-- ${JSON.stringify(more)} -->\n` : ''}\n${plain(turn.text)}\n${turn.files?.length ? `\nChanged: ${turn.files.map(f => '`' + f + '`').join(', ')}\n` : ''}`
    }).join('')
  },
  /// A note from its file, which a person or another Claude may have written. Null without a view.
  parse(id, text) {
    const [, top, body] = text.replace(/\r\n?/g, '\n').match(/^---\n([\s\S]*?)\n---\n?([\s\S]*)$/) ?? [], head = {}
    for (const line of top?.split('\n') ?? []) { const [, key, value] = line.match(/^(\w+):\s*(.*)$/) ?? []; if (key) try { head[key] = JSON.parse(value) } catch { head[key] = value.trim() } }
    if (typeof head.view !== 'string' || !head.view) return null
    const whole = { path: [], tag: 'DIV', cls: 'phone', id: '', text: '' }
    const at = a => a && Array.isArray(a.path) && a.path.every(Number.isInteger) && /^[\w-]+$/.test(a.tag) ? { path: a.path, tag: a.tag, cls: String(a.cls ?? ''), id: String(a.id ?? ''), text: String(a.text ?? '') } : whole
    const turns = body.split(/^(?=## (?:You|Claude)\s*$)/m).filter(part => /^## (?:You|Claude)\s*(?:\n|$)/.test(part)).map(part => {
      const [first, ...lines] = part.trim().split('\n'), turn = { by: first.includes('Claude') ? 'claude' : 'you' }
      const more = lines[0]?.match(/^<!-- (\{.*\}) -->$/)
      if (more) { lines.shift(); try { const { asked, kind, job } = JSON.parse(more[1]); Object.assign(turn, asked && { asked: String(asked) }, kind && { kind: String(kind) }, job && { job: String(job) }) } catch { /* written by hand */ } }
      if (/^Changed: `/.test(lines.at(-1) ?? '')) turn.files = [...lines.pop().matchAll(/`([^`]+)`/g)].map(m => m[1])
      return { ...turn, text: lines.join('\n').trim().replace(/^\\(?=\\*(?:## (?:You|Claude)\s*$|<!-- \{|Changed: `))/gm, '') }
    }).filter(turn => turn.text || turn.files)
    return { id, screen: head.view, label: String(head.part ?? 'Whole view'), at: at(head.at), from: at(head.from ?? head.at), created: Date.parse(head.created) || Date.now(), turns, draft: '' }
  },

  /// Brings the notes here and their files in step, one round at a time.
  async file() {
    if (this.filing) { this.again = true; return }
    this.filing = true
    this.again = false
    const error = this.fileError
    try {
      this.read((await this.call({ do: 'notes' })).notes)
      for (const [id, was] of Object.entries(this.gone)) {
        const { changed } = await this.call({ do: 'note', id, was, text: null })
        if (changed) toast('That note was changed in its file, so it came back')
        if (changed) this.again = true
        delete this.gone[id]
        saved.set('notes-gone', this.gone)
      }
      for (const note of [...this.all]) {
        const core = this.core(note)
        if (!note.turns.length || note.saved === core || this.unread.includes(note.id + '.md')) continue
        const done = await this.call({ do: 'note', id: note.id, was: note.version ?? null, text: this.markdown(note) })
        if (done.changed) { this.again = true; continue }
        // Deleted while it was being saved.
        if (note.id in this.gone || !this.all.includes(note)) { if (this.removed?.note === note) this.gone[note.id] = done.version; this.again = true }
        Object.assign(note, { version: done.version, saved: core })
      }
      this.fileError = null
    } catch (problem) { this.fileError = problem.message }
    this.filing = false
    saved.set('notes', this.all.length ? this.all : null)
    if (error !== this.fileError) this.list()
    if (this.again && !this.fileError) this.file()
  },
  read(files) {
    let news = false
    const unread = []
    for (const [id, { text, version }] of Object.entries(files)) {
      const note = this.find(id)
      if (id in this.gone || note?.version === version) continue
      const is = this.parse(id, text)
      if (!is) { unread.push(id + '.md'); continue }
      news = true
      if (!note) { this.all.push(Object.assign(is, { version, saved: this.core(is) })); continue }
      // Written in both places: the file's turns, then what is only here.
      const core = this.core(is), old = note.saved ? JSON.parse(note.saved)[4].length : 0, same = (a, b) => a.job && b.job ? a.job === b.job : a.by === b.by && a.text.trim() === b.text
      const added = note.turns.slice(old).filter(turn => !is.turns.some(t => same(turn, t))), moved = note.saved && JSON.stringify(JSON.parse(note.saved).slice(0, 4)) !== JSON.stringify(JSON.parse(this.core(note)).slice(0, 4))
      Object.assign(note, moved ? {} : { screen: is.screen, label: is.label, at: is.at, from: is.from }, { turns: [...is.turns, ...added], created: is.created, version, saved: core })
    }
    for (const note of [...this.all]) if (note.version && !(note.id in files)) {
      news = true
      // Its file was deleted. What isn't in the file yet is kept.
      if (note.draft.trim() || note.job || note.sending || note.saved !== this.core(note)) { delete note.version; delete note.saved; continue }
      this.all = this.all.filter(n => n !== note)
      if (this.open === note.id) this.open = null
    }
    if (String(unread) !== String(this.unread)) { this.unread = unread; news = true }
    if (news) { this.order(); this.refresh() }
  },

  /// One request to the bridge on this computer. It works in the background, so the page can reload meanwhile.
  async call(body) {
    let response
    try { response = await fetch(AI.address + '/canvas', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }) } catch { throw new Error('Claude can’t be reached. Run python3 Tools/claude-bridge.py and open http://127.0.0.1:8787.') }
    const json = await response.json().catch(() => ({}))
    if (response.status === 404) throw new Error('The bridge is an older version. Stop it and run python3 Tools/claude-bridge.py again.')
    if (!response.ok) throw new Error(json.error?.message ?? 'Claude couldn’t do that.')
    return json
  },
  async begin(note, kind) {
    if (note.job || note.sending) return
    const last = note.turns.at(-1)
    if (!this.say(note, kind)) { if (!last || (last.by !== 'you' && kind === 'ask')) { toast(kind === 'ask' ? 'Write a question first' : 'Write what to change first'); return } if (last.by === 'you') last.asked = kind }
    this.errors.delete(note.id)
    note.sending = true
    this.refresh()
    try { note.job = (await this.call({ do: kind, input: this.input(note) })).id } catch (error) { this.errors.set(note.id, error.message) }
    delete note.sending
    this.refresh()
    this.poll()
  },
  async undoChange(job) { try { await this.call({ do: 'undo', id: job }); toast('Put back as it was') } catch (error) { toast(error.message) } this.poll() },

  // MARK: What the bridge is doing

  /// Follows the jobs and whether the app has changed. canvas.js doesn't reload the page while files are being written.
  async poll() {
    clearTimeout(this.timer)
    if (PUBLISHED || !location.protocol.startsWith('http')) return
    let state = null
    if (!document.hidden) {
      try { const response = await fetch(AI.address + '/canvas', { signal: AbortSignal.timeout(5000) }); state = response.ok ? await response.json() : null } catch { /* the bridge is away for a moment */ }
      if (state?.jobs) this.take(state)
    }
    this.timer = setTimeout(() => this.poll(), this.all.some(n => n.job) || state?.writing ? 700 : 2500)
  },
  take(state) {
    const before = JSON.stringify(this.state)
    this.state = state
    this.filed = !!state.notes
    for (const note of this.all) if (note.job) {
      const job = state.jobs[note.job]
      if (job?.state === 'running') continue
      // The files have these values now.
      if (job?.state === 'done' && note.tried) { for (const name in note.tried) if (changed[name] === note.tried[name]) delete changed[name]; saved.set('design', Object.keys(changed).length ? changed : null); delete note.tried }
      if (job?.state === 'done') note.turns.push({ by: 'claude', text: job.text || 'Done.', files: job.files, job: note.job, kind: job.kind })
      else if (job?.state !== 'stopped') this.errors.set(note.id, job?.text || 'The bridge was restarted before Claude finished.')
      delete note.job
    }
    if (JSON.stringify(state) !== before) { this.refresh(); Merge.side() }
    // Files written, changed or deleted by someone else, or not saved yet.
    if (this.filed) {
      const known = Object.fromEntries(this.all.filter(n => n.version).map(n => [n.id, n.version])), ids = Object.keys(state.notes).filter(id => !this.unread.includes(id + '.md') || known[id])
      if (this.unsaved() || this.unread.some(name => !(name.slice(0, -3) in state.notes)) || JSON.stringify(state) !== before || ids.length !== Object.keys(known).length || ids.some(id => known[id] !== state.notes[id])) this.file()
    }
  },
  /// Whether the canvas is in step with the app.
  sync() {
    const { state } = this, job = state?.jobs[state.sync], names = state?.behind.map(n => n.split('/').pop()) ?? [], some = names.length > 3 ? `${names.slice(0, 3).join(', ')} and ${names.length - 3} more` : names.join(', ')
    $('#sync').hidden = !state
    if (!state) return
    const seen = saved.get('sync-seen'), news = job && job.state !== 'running' && seen !== state.sync ? job : null
    $('#sync').innerHTML = `<h2>App and canvas</h2>` + (job?.state === 'running' ? `<p class="busy">Updating the canvas from the app. ${esc(job.doing)}</p><div class="actions"><button data-do="sync-stop">Stop</button></div>`
      : `<p>${names.length ? `Changed in the app: ${esc(some)}. ${state.auto && job?.state !== 'failed' && job?.state !== 'stopped' ? 'The canvas follows after a minute without changes.' : ''}` : `<span class="good">In step.</span> ${state.auto ? 'Changes in the Swift code come here by themselves.' : 'When the Swift code changes, sync it from here.'}`}</p>
        ${news && news.state !== 'stopped' && (news.files.length || news.state === 'failed') ? `<p class="${news.state === 'failed' ? 'bad' : 'said'}">${this.rich(news.text)}</p>` : ''}
        <div class="actions">${names.length ? '<button data-do="sync-now">Sync now</button>' : ''}${news?.undo ? '<button data-do="sync-undo">Undo sync</button>' : ''}${news ? '<button data-do="sync-seen">OK</button>' : ''}</div>`)
  },

  about(note) {
    const s = byID(note.screen), phone = this.phone(note), el = this.locate(note.at, phone)
    const lines = [`View: “${s?.title}” (html/screens.js: ${note.screen}, SwiftUI: ${s?.swift.join(', ')})`, `Part: ${note.label}${note.at.id ? ` (accessibility identifier ${note.at.id})` : ''}`]
    return { lines, el, phone }
  },
  /// The conversation so far, with what was picked as it is drawn now.
  input(note) {
    const { lines, el, phone } = this.about(note)
    if (el) {
      const style = getComputedStyle(el), chain = []
      for (let at = el; at !== phone; at = at.parentElement) chain.unshift(at.tagName.toLowerCase() + [...at.classList].map(c => '.' + c).join(''))
      const html = el.outerHTML.replace(/(<svg[^>]*>)[\s\S]*?<\/svg>/g, '$1</svg>').replace(/ data-(?:h|ctx)="\d+"/g, '')
      lines.push(`Language shown: ${LANG === 'fi' ? 'Finnish' : 'English'}`, `Where: ${chain.join(' > ') || 'the whole phone'}`, `Size: ${el.offsetWidth ?? '?'} × ${el.offsetHeight ?? '?'} px on a 430 px wide phone`,
        `Style: ${['font-size', 'font-weight', 'line-height', 'color', 'background-color', 'padding', 'margin', 'gap', 'border-radius'].map(p => `${p}: ${style.getPropertyValue(p)}`).join('; ')}`)
      if (Object.keys(changed).length) lines.push(`Design values tried in the browser, not in the files: ${Object.entries(changed).map(([n, v]) => `--${n}: ${v}`).join('; ')}`)
      lines.push('HTML:', html.length > 7000 ? html.slice(0, 7000) + '… (cut)' : html)
    } else lines.push('This part is no longer found in the view.')
    return [{ role: 'user', content: 'Picked part\n' + lines.join('\n') }, ...note.turns.map(turn => ({ role: turn.by === 'claude' ? 'assistant' : 'user', content: turn.text }))]
  },
  copied() { return 'Notes on the design of Huushold, from the canvas in html/:\n\n' + this.all.filter(n => n.turns.length || n.draft.trim()).map((note, n) => `${n + 1}. ${this.about(note).lines.join('\n   ')}\n${[...note.turns, ...(note.draft.trim() ? [{ by: 'you', text: note.draft.trim() }] : [])].map(t => `   ${t.by === 'claude' ? 'Claude answered' : 'Note'}: ${t.text.replace(/\n/g, '\n   ')}`).join('\n')}`).join('\n\n') },
}
